import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../native.dart';
import 'events.dart';
import 'money.dart';
import 'seasons.dart';
import 'wellness.dart';
import 'settings.dart';
import '../wrapped/wrapped_store.dart';
import '../ui/kit.dart' show cleanScreenText;

/// Everything Mise remembers besides the recipe folders: what's in your kitchen,
/// the meal plan, the grocery list, the cook log. One JSON file on the phone.
final app = AppState();

/// Same link, however it was shared: lower-case host, no tracking params or trailing slash.
String normalUrl(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || u.host.isEmpty) return '';
  final keep = {for (final e in u.queryParameters.entries) if (const {'v', 'id', 'p'}.contains(e.key)) e.key: e.value};
  var path = u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
  return '${u.host.toLowerCase().replaceFirst('www.', '').replaceFirst('m.', '')}$path${keep.isEmpty ? '' : '?${Uri(queryParameters: keep).query}'}';
}

String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime dayOf(String k) => DateTime.parse(k);
String weekdayName(DateTime d) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];

DateTime today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

const shopOrder = ['Mama mboga', 'Butchery', 'Supermarket'];
String shopFor(String cat) => switch (cat) {
      'veg' || 'fruit' || 'herb' => 'Mama mboga',
      'meat' || 'seafood' => 'Butchery',
      _ => 'Supermarket',
    };

/// Kitchen sections on "Your kitchen".
String shelfFor(String cat) => switch (cat) {
      'veg' || 'fruit' || 'herb' || 'meat' || 'seafood' || 'dairy' => 'Fresh',
      'spice' => 'Spices',
      _ => 'Cupboard',
    };
const _perishable = {'veg', 'fruit', 'herb', 'meat', 'seafood', 'dairy'};
const alwaysHave = {'water', 'ice'};

class PantryItem {
  PantryItem(this.key, this.name, this.cat, this.added, {this.low = false});
  final String key;
  final String name;
  final String cat;
  final int added; // ms since epoch
  bool low;
  int get days => DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(added)).inDays;
  bool get perishable => _perishable.contains(cat);
  bool get useSoon => perishable && days >= (cat == 'meat' || cat == 'seafood' ? 2 : 4);
  String get art => Art.pathFor(key.startsWith('x_') ? null : key, cat);
  Map<String, dynamic> toJson() => {'key': key, 'name': name, 'cat': cat, 'added': added, 'low': low};
  static PantryItem from(Map j) =>
      PantryItem(j['key'], j['name'], j['cat'] ?? 'other', j['added'] ?? 0, low: j['low'] == true);
}

class Meal {
  Meal(this.recipeId, {this.eatAt, this.leftover = false, this.remind = false});
  final String recipeId;
  String? eatAt; // "19:00"
  bool leftover;
  bool remind;
  Map<String, dynamic> toJson() => {'r': recipeId, 'at': eatAt, 'lo': leftover, 'rm': remind};
  static Meal from(Map j) => Meal(j['r'], eatAt: j['at'], leftover: j['lo'] == true, remind: j['rm'] == true);
}

const slots = ['breakfast', 'lunch', 'dinner'];
const defaultEat = {'breakfast': '08:00', 'lunch': '13:00', 'dinner': '19:00'};

class GroceryItem {
  GroceryItem({
    required this.key,
    required this.name,
    required this.cat,
    this.amount,
    this.unit,
    this.text,
    List<String>? recipes,
    this.done = false,
    this.maybeHave = false,
  }) : recipes = recipes ?? [];
  final String? key;
  final String name;
  final String cat;
  double? amount;
  String? unit;
  String? text;
  final List<String> recipes;
  bool done;
  bool maybeHave;
  String get shop => shopFor(cat);
  String get art => Art.pathFor(key, cat);
  String get qty {
    if (amount != null) {
      final a = amount! == amount!.roundToDouble() ? amount!.round().toString() : amount!.toStringAsFixed(1);
      final main = unit == null || unit == 'pcs' ? a : '$a $unit';
      // amounts in another unit from other recipes ride along: "200 g + 2"
      return text == null || text!.isEmpty ? main : '$main $text';
    }
    return text ?? '';
  }

  Map<String, dynamic> toJson() => {
        'key': key, 'name': name, 'cat': cat, 'amount': amount, 'unit': unit, 'text': text,
        'recipes': recipes, 'done': done, 'maybe': maybeHave,
      };
  static GroceryItem from(Map j) => GroceryItem(
        key: j['key'], name: j['name'], cat: j['cat'] ?? 'other', amount: (j['amount'] as num?)?.toDouble(),
        unit: j['unit'], text: j['text'], recipes: List<String>.from(j['recipes'] ?? const []),
        done: j['done'] == true, maybeHave: j['maybe'] == true,
      );
}

class CookEntry {
  CookEntry(this.recipeId, this.at, {this.rating = 0, this.again = false, this.note = '', this.photo, this.servings = 1, this.slot, this.how});
  final String recipeId;
  final int at;
  /// breakfast | lunch | dinner | snack, when you said which meal it was
  final String? slot;
  /// cook (cook mode) | photo (snapped) | ate (marked "I ate this"); null on older entries
  final String? how;
  double servings; // how much of one serving you ate (wellness)
  int rating;
  bool again;
  String note;
  String? photo; // path of your own photo of the dish
  File? get photoFile => photo != null && File(photo!).existsSync() ? File(photo!) : null;
  DateTime get date => DateTime.fromMillisecondsSinceEpoch(at);
  Map<String, dynamic> toJson() =>
      {'r': recipeId, 'at': at, 'rating': rating, 'again': again, 'note': note, 'photo': photo, if (servings != 1) 'sv': servings, if (slot != null) 'slot': slot, if (how != null) 'how': how};
  static CookEntry from(Map j) => CookEntry(j['r'], j['at'],
      rating: j['rating'] ?? 0, again: j['again'] == true, note: j['note'] ?? '', photo: j['photo'], servings: (j['sv'] as num?)?.toDouble() ?? 1,
      slot: j['slot'] as String?, how: j['how'] as String?);
}

class AppState extends ChangeNotifier {
  List<SavedRecipe> recipes = [];
  final Map<String, PantryItem> pantry = {};
  final Map<String, Map<String, Meal>> plan = {}; // day -> slot -> meal
  final List<GroceryItem> grocery = [];
  final List<CookEntry> log = [];
  final Map<String, List<String>> collections = {}; // your own: name -> recipe ids
  final Set<String> _skipped = {};
  String _skippedDay = '';

  /// An import running in the background (shown as a progress card on home).
  Importer? active;

  File? _file;
  bool loaded = false;

  /// Imports waiting their turn (one runs at a time: free-tier limits + one yt-dlp).
  final List<Importer> queue = [];
  final List<String> failed = []; // links that didn't work this session

  /// Start an import, or line it up behind the one running. It carries on in the
  /// background (foreground service) if you leave the screen or close the app.
  Importer startImport(String url, {List<String>? images}) {
    for (final i in [if (active != null) active!, ...queue]) {
      if (i.url == url && i.state.value.error == null) return i;
    }
    failed.remove(url);
    final imp = Importer(url, images: images);
    imp.state.addListener(() {
      final s = imp.state.value;
      if (s.stage == Stage.done && s.card != null) {
        if (active == imp) active = null;
        final c = s.card!;
        if (!s.already) Events.log('save', {
          'id': s.dir?.split('/').last, 'src': url.startsWith('photo:') ? 'Photo' : null, 'url': url,
          'cuisine': c['cuisine'], 'course': c['course'], 'minutes': c['total_minutes'],
          'ings': (c['ingredients'] as List).length,
        });
        reloadRecipes();
        _pump();
        WrappedStore.schedule();
      } else if (s.error != null && active == imp && !imp.retired) {
        imp.retired = true;
        failed.add(url);
        notifyListeners();
        _pump(); // move on; the failed one stays viewable from its screen
      }
    });
    if (active == null || active!.retired || active!.state.value.stage == Stage.done) {
      active = imp;
      imp.run();
    } else {
      queue.add(imp);
      imp.markQueued(queue.length);
    }
    _service();
    save();
    notifyListeners();
    return imp;
  }

  void dropFailed(String url) {
    failed.remove(url);
    notifyListeners();
  }

  /// Retry a failed import (from its screen).
  Importer retryImport(Importer old) {
    failed.remove(old.url);
    if (active == old) active = null;
    return startImport(old.url, images: old.images);
  }

  void _pump() {
    if (queue.isNotEmpty) {
      active = queue.removeAt(0);
      for (var k = 0; k < queue.length; k++) {
        queue[k].markQueued(k + 1);
      }
      active!.run();
    }
    _service();
    save();
    notifyListeners();
  }

  int get importsLeft => queue.length + (active != null && !active!.retired && active!.state.value.stage != Stage.done ? 1 : 0);

  /// Keep a foreground service (and its notification) up while anything is importing.
  void _service() {
    final n = importsLeft;
    Native.importService(n > 0, n <= 1 ? 'Saving a recipe…' : 'Saving recipes · $n to go');
  }

  Future<void> load() async {
    Importer.alreadySaved = (u) => u.isEmpty ? null : byUrl(u)?.dir;
    await Art.load();
    await Settings.load();
    await Events.init();
    await WrappedStore.load();
    Events.log('open');
    final root = await Store.root();
    _file = File('${root.parent.path}/mise_state.json');
    if (_file!.existsSync()) {
      try {
        final j = jsonDecode(_file!.readAsStringSync()) as Map<String, dynamic>;
        for (final p in (j['pantry'] as List? ?? const [])) {
          final it = PantryItem.from(p as Map);
          pantry[it.key] = it;
        }
        (j['plan'] as Map? ?? const {}).forEach((d, m) {
          plan[d as String] = {for (final e in (m as Map).entries) e.key as String: Meal.from(e.value as Map)};
        });
        grocery.addAll([for (final g in (j['grocery'] as List? ?? const [])) GroceryItem.from(g as Map)]);
        log.addAll([for (final c in (j['log'] as List? ?? const [])) CookEntry.from(c as Map)]);
        (j['collections'] as Map? ?? const {}).forEach((k, v) => collections['$k'] = List<String>.from(v as List));
        _skippedDay = j['skippedDay'] ?? '';
        opened.addAll(List<String>.from(j['opened'] ?? const []));
        _openedSeeded = j['opened_v1'] == true;
        _skipped.addAll(List<String>.from(j['skipped'] ?? const []));
        if (j['cleaned_v1'] != true) await _clearTestData();
        _deduped = j['dedup_v2'] == true; // v2: short share links had slipped past and saved twice
        _resume.addAll(List<String>.from(j['queue'] ?? const []));
        (j['prices'] as Map? ?? const {}).forEach((k, v) => prices['$k'] = Map<String, dynamic>.from(v as Map));
        budgetKes = (j['budgetKes'] as num?)?.toDouble() ?? (j['budget'] as num?)?.toDouble(); // old: weekly only
        budgetPeriod = PeriodX.parse(j['budgetPeriod'] as String?);
        budgetSince = j['budgetSince'] as int?;
        // a budget from before this was tracked: count from the first spend, else from now
        if (budgetKes != null && budgetSince == null) {
          final ts = [for (final x in (j['spend'] as List? ?? const [])) (x as Map)['t'] as int];
          budgetSince = ts.isEmpty ? DateTime.now().millisecondsSinceEpoch : ts.reduce((a, b) => a < b ? a : b);
        }
        receipts.addAll([for (final x in (j['receipts'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)]);
        if (j['body'] is Map) body = Body.from(j['body'] as Map);
        weights.addAll([for (final x in (j['weights'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)]);
        (j['water'] as Map? ?? const {}).forEach((k, v) => water['$k'] = (v as num).toInt());
        snacks.addAll([for (final x in (j['snacks'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)]);
        lastMpesa = (j['lastMpesa'] as num?)?.toInt() ?? 0;
        (j['catBudgets'] as Map? ?? const {}).forEach((k, v) => catBudgets['$k'] = (v as num).toDouble());
        spend.addAll([for (final x in (j['spend'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)]);
      } catch (e) {
        debugPrint('state load failed: $e');
      }
    } else {
      _seedPantry();
    }
    if (_cleaned) debugPrint('cleared test data');
    await reloadRecipes();
    if (!_openedSeeded) {
      opened.addAll(recipes.map((r) => r.id)); // everything saved before the burst existed counts as seen
      _openedSeeded = true;
    }
    if (!_deduped) await _dedupe();
    for (final u in _resume) {
      if (byUrl(u) == null) startImport(u); // pick up imports the app was closed during
    }
    _resume.clear();
    WrappedStore.schedule();
    loaded = true;
    pushWidget();
    notifyListeners();
  }

  bool _cleaned = false;
  bool _deduped = false;
  final List<String> _resume = [];

  /// Same link imported more than once: keep the copy your plan / grocery / log /
  /// collections point to (else the newest) and delete the rest. Runs once.
  Future<void> _dedupe() async {
    final groups = <String, List<SavedRecipe>>{};
    for (final r in recipes) {
      final u = normalUrl('${r.meta?['webpage_url'] ?? ''}');
      if (u.isNotEmpty) (groups[u] ??= []).add(r);
    }
    bool used(String id) =>
        grocery.any((g) => g.recipes.contains(id)) ||
        log.any((c) => c.recipeId == id) ||
        plan.values.any((d) => d.values.any((m) => m.recipeId == id)) ||
        collections.values.any((l) => l.contains(id));
    for (final g in groups.values.where((g) => g.length > 1)) {
      g.sort((a, b) => b.saved.compareTo(a.saved));
      final keep = g.firstWhere((r) => used(r.id), orElse: () => g.first);
      for (final r in g) {
        if (r.id != keep.id) Directory(r.dir).deleteSync(recursive: true);
      }
    }
    _deduped = true;
    save();
    await reloadRecipes();
  }

  /// The recipe already saved from this link, if any.
  SavedRecipe? byUrl(String url) {
    final n = normalUrl(url);
    for (final r in recipes) {
      final m = r.meta;
      if (m == null) continue;
      for (final u in [m['webpage_url'], m['shared_url'], ...(m['links'] as List? ?? const [])]) {
        if (u != null && normalUrl('$u') == n) return r;
      }
    }
    return null;
  }

  /// One-off (2026-11-28): wipe the data left by on-device testing, keep real imports.
  Future<void> _clearTestData() async {
    plan.clear();
    grocery.clear();
    log.clear();
    _skipped.clear();
    pantry.clear();
    final root = await Store.root();
    for (final d in root.listSync().whereType<Directory>()) {
      final meta = File('${d.path}/meta.json');
      if (meta.existsSync() && meta.readAsStringSync().contains('"Mise idea"')) d.deleteSync(recursive: true);
      final scr = File('${d.path}/on_screen.txt');
      if (scr.existsSync()) scr.writeAsStringSync(cleanScreenText(scr.readAsStringSync()));
    }
    _cleaned = true;
    _seedPantry();
  }

  /// A Kenyan kitchen's usual basics, so matching means something on day one.
  void _seedPantry() {
    for (final k in ['salt', 'black_pepper', 'vegetable_oil', 'sugar', 'red_onion', 'tomato', 'garlic', 'white_rice',
      'maize_flour', 'wheat_flour', 'tea_leaves', 'milk', 'egg', 'stock_cube', 'curry_powder', 'pilau_masala']) {
      pantry[k] = PantryItem(k, Art.label(k), Art.catOf(k), DateTime.now().millisecondsSinceEpoch);
    }
    save();
  }

  Future<void> reloadRecipes() async {
    recipes = await Store.all();
    for (final r in recipes) {
      await Store.ensureCover(r);
    }
    notifyListeners();
  }

  void save() {
    _file?.writeAsStringSync(jsonEncode({
      'pantry': [for (final p in pantry.values) p.toJson()],
      'plan': {for (final d in plan.entries) d.key: {for (final m in d.value.entries) m.key: m.value.toJson()}},
      'grocery': [for (final g in grocery) g.toJson()],
      'log': [for (final c in log) c.toJson()],
      'skippedDay': _skippedDay,
      'opened': opened.toList(),
      'opened_v1': true,
      'skipped': _skipped.toList(),
      'cleaned_v1': true,
      'dedup_v2': _deduped,
      'collections': collections,
      'prices': prices,
      'budgetKes': budgetKes,
      'budgetPeriod': budgetPeriod.name,
      'budgetSince': budgetSince,
      'spend': spend,
      'receipts': receipts,
      if (body != null) 'body': body!.toJson(),
      'weights': weights,
      'water': water,
      'snacks': snacks,
      'lastMpesa': lastMpesa,
      'catBudgets': catBudgets,
      'queue': [
        for (final i in [if (active != null && !active!.retired && active!.state.value.stage != Stage.done) active!, ...queue])
          if (i.images == null) i.url
      ],
    }));
  }

  void changed() {
    save();
    notifyListeners();
    _widgetSoon();
  }

  Timer? _widgetT;
  void _widgetSoon() {
    _widgetT?.cancel();
    _widgetT = Timer(const Duration(seconds: 2), () {
      pushWidget();
      scheduleNudge();
    });
  }

  static const nudgeId = 9200;

  /// Tomorrow 08:00 (today if it's still early): "your X is about to turn",
  /// with the saved recipe that uses the most of what's turning. Rescheduled
  /// whenever the kitchen changes; cancelled when nothing is turning.
  void scheduleNudge() {
    final soon = pantry.values.where((p) => p.useSoon).toList()..sort((a, b) => b.days.compareTo(a.days));
    if (!Settings.nudge || soon.isEmpty) {
      Native.cancel(nudgeId).catchError((_) {});
      return;
    }
    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, 8);
    if (!now.isBefore(at)) at = at.add(const Duration(days: 1));
    final keys = {for (final p in soon) p.key};
    SavedRecipe? best;
    var bestN = 0;
    for (final r in recipes) {
      final n = r.ingredients.where((i) => keys.contains(Art.keyFor(i))).length;
      if (n > bestN) (best, bestN) = (r, n);
    }
    final first = soon.first.name.toLowerCase();
    final more = soon.length > 1 ? ' and ${soon.length - 1} more' : '';
    Native.schedule(
      nudgeId,
      at,
      'Use it or lose it',
      best == null ? 'Your $first$more should be used soon.' : 'Your $first$more should be used soon. ${best.title} would do it.',
      quiet: true,
      route: best == null ? null : 'recipe:${best.id}',
    ).catchError((_) {});
  }

  /// The home-screen widget: tonight's dinner, else the next planned meal,
  /// else a suggestion from the deck.
  /// The home-screen widget picks the meal by the clock itself (breakfast,
  /// lunch, dinner), so it gets the whole day plus four ideas for when a meal
  /// isn't planned.
  void pushWidget() {
    if (!loaded) return;
    final t = today();
    final data = <String, dynamic>{'date': dayKey(t)};
    for (final s in slots) {
      final m = meal(t, s);
      final r = m == null ? null : recipe(m.recipeId);
      if (r == null) continue;
      data[s] = {'title': r.title, 'photo': r.thumb?.path, 'recipe': r.id, 'time': m!.eatAt ?? defaultEat[s]};
    }
    data['ideas'] = [
      for (final r in deck('Tonight').where((r) => r.thumb != null).take(4)) {'title': r.title, 'photo': r.thumb!.path, 'recipe': r.id}
    ];
    Native.widgetData(jsonEncode(data));
  }

  SavedRecipe? recipe(String id) {
    for (final r in recipes) {
      if (r.id == id) return r;
    }
    return null;
  }

  // ---------- kitchen ----------

  bool have(Map ingredient) {
    final k = Art.keyFor(ingredient);
    if (k != null) return alwaysHave.contains(k) || pantry.containsKey(k);
    final n = '${ingredient['name']}'.toLowerCase();
    return pantry.values.any((p) => p.name.toLowerCase() == n);
  }

  (int, int) haveCount(SavedRecipe r) {
    final ings = r.ingredients;
    return (ings.where(have).length, ings.length);
  }

  List<Map> missing(SavedRecipe r) => r.ingredients.where((i) => !have(i)).toList();

  /// On the shelf but flagged "running low" (long-press in Your kitchen).
  bool runningLow(Map ingredient) {
    final k = Art.keyFor(ingredient);
    return k != null && pantry[k]?.low == true;
  }

  /// What to shop for a recipe: what's missing, plus what's running low.
  List<Map> toShop(SavedRecipe r) => r.ingredients.where((i) => !have(i) || runningLow(i)).toList();

  void addToKitchen(String key, {String? name, String? cat}) {
    pantry[key] = PantryItem(key, name ?? Art.label(key), cat ?? Art.catOf(key), DateTime.now().millisecondsSinceEpoch);
    changed();
  }

  void removeFromKitchen(String key) {
    final it = pantry.remove(key);
    if (it != null) Events.log('pantry_out', {'key': key, 'cat': it.cat, 'soon': it.useSoon, 'why': 'removed'});
    changed();
  }

  void toggleKitchen(String key) => pantry.containsKey(key) ? removeFromKitchen(key) : addToKitchen(key);

  /// After cooking: take the recipe's perishables off the shelf.
  void useUp(SavedRecipe r) {
    for (final i in r.ingredients) {
      final k = Art.keyFor(i);
      if (k != null && pantry[k]?.perishable == true) {
        final it = pantry.remove(k)!;
        Events.log('pantry_out', {'key': k, 'cat': it.cat, 'soon': it.useSoon, 'why': 'used', 'id': r.id});
      }
    }
    changed();
  }

  List<PantryItem> get shelf {
    final l = pantry.values.toList()
      ..sort((a, b) {
        if (a.useSoon != b.useSoon) return a.useSoon ? -1 : 1;
        if (a.perishable != b.perishable) return a.perishable ? -1 : 1;
        return b.added.compareTo(a.added);
      });
    return l;
  }

  // ---------- grocery ----------

  int get toBuy => grocery.where((g) => !g.done).length;

  /// Add a recipe's missing ingredients, merging with what's already on the list.
  int addMissing(SavedRecipe r, {List<Map>? only, double factor = 1}) {
    var n = 0;
    for (final i in only ?? toShop(r)) {
      final key = Art.keyFor(i);
      if (key != null && alwaysHave.contains(key)) continue;
      final cat = key != null ? Art.catOf(key) : '${i['category'] ?? 'other'}';
      final name = '${i['name']}';
      final q = (i['metric_qty'] as num?)?.toDouble();
      final amount = q == null ? null : (q * factor * 10).round() / 10;
      final unit = i['metric_unit'] as String?;
      GroceryItem? same;
      for (final g in grocery) {
        if (!g.done && ((key != null && g.key == key) || g.name.toLowerCase() == name.toLowerCase())) same = g;
      }
      if (same != null) {
        if (!same.recipes.contains(r.id)) same.recipes.add(r.id);
        if (same.amount != null && amount != null && same.unit == unit) {
          same.amount = same.amount! + amount;
        } else if (amount != null && same.amount != null) {
          // different units can't be added: keep both so nothing is dropped
          final a = amount == amount.roundToDouble() ? amount.round().toString() : amount.toStringAsFixed(1);
          final extra = '+ $a${unit == null || unit == 'pcs' ? '' : ' $unit'}';
          same.text = same.text == null || same.text!.isEmpty ? extra : '${same.text} $extra';
        } else if (amount != null && same.amount == null) {
          same.amount = amount;
          same.unit = unit;
          same.text = null;
        }
      } else {
        grocery.add(GroceryItem(
          key: key, name: name, cat: cat, amount: amount, unit: unit,
          text: amount == null ? (i['to_taste'] == true ? 'to taste' : null) : null,
          recipes: [r.id], maybeHave: cat == 'spice',
        ));
        n++;
      }
    }
    changed();
    return n;
  }

  void addGroceryText(String text) {
    final key = Art.keyForText(text);
    grocery.add(GroceryItem(key: key, name: text.trim(), cat: key != null ? Art.catOf(key) : 'other'));
    changed();
  }

  /// Ticking an item bought puts it in the kitchen.
  /// Delete a recipe for good: its files (video, photos of the import), and
  /// every place it's used (plan, grocery list, collections, cook log).
  Future<void> deleteRecipe(String id) async {
    final r = recipe(id);
    if (r == null) return;
    try {
      Directory(r.dir).deleteSync(recursive: true);
    } catch (_) {}
    for (final day in plan.values) {
      day.removeWhere((_, m) => m.recipeId == id);
    }
    plan.removeWhere((_, day) => day.isEmpty);
    for (final g in grocery) {
      g.recipes.remove(id);
    }
    for (final c in collections.values) {
      c.remove(id);
    }
    log.removeWhere((c) => c.recipeId == id);
    Events.log('delete', {'id': id});
    await reloadRecipes();
    changed();
  }

  // ---------------- prices & budget (KES) ----------------

  /// What one buy of an item costs: key -> {kes, est (AI guess), shop}.
  final Map<String, Map<String, dynamic>> prices = {};
  /// Budget for a period of your choosing (day, week, month or year).
  double? budgetKes;
  Period budgetPeriod = Period.week;

  /// When the budget was first set (days before it aren't judged).
  int? budgetSince;

  /// The budget as a weekly amount (grocery card, shopping mode, Ask Mise).
  double? get budget => budgetKes == null ? null : convertBudget(budgetKes!, budgetPeriod, Period.week, DateTime.now());

  void setBudget(double? kes, Period p) {
    final was = budgetKes;
    budgetKes = kes == null || kes <= 0 ? null : kes;
    budgetPeriod = p;
    if (budgetKes == null) {
      budgetSince = null;
    } else if (was == null) {
      budgetSince = DateTime.now().millisecondsSinceEpoch;
    }
    Events.log('budget', {'kes': budgetKes, 'p': p.name});
    changed();
  }

  /// {t, kes, key, name, cat, shop, src: tick|receipt|manual, rid?, kind?}
  final List<Map<String, dynamic>> spend = [];

  /// Scanned receipts: {id, t, store, total, food, n}.
  final List<Map<String, dynamic>> receipts = [];

  List<Spend> get spends => [for (final m in spend) Spend.from(m, label: Art.label, catOf: Art.catOf)];

  void addSpend(num kes, String name, String kind) {
    spend.add({'t': DateTime.now().millisecondsSinceEpoch, 'kes': kes, 'name': name, 'cat': 'other', 'src': 'manual', 'kind': kind});
    Events.log('spend_manual', {'kes': kes, 'kind': kind});
    changed();
  }

  /// M-Pesa payments you chose to add (each code once).
  Set<String> get mpesaCodes => {for (final m in spend) if (m['mc'] != null) '${m['mc']}'};
  int lastMpesa = 0; // newest message already looked at

  void addMpesa(List<({String code, double kes, String merchant, DateTime at, String kind})> pays, int newest) {
    final have = mpesaCodes;
    for (final p in pays) {
      if (have.contains(p.code)) continue;
      spend.add({'t': p.at.millisecondsSinceEpoch, 'kes': p.kes, 'name': p.merchant, 'cat': 'other', 'src': 'mpesa', 'kind': p.kind, 'mc': p.code});
    }
    if (newest > lastMpesa) lastMpesa = newest;
    Events.log('mpesa', {'n': pays.length});
    changed();
  }

  void removeSpendAt(int t) {
    spend.removeWhere((m) => m['t'] == t);
    changed();
  }

  /// Lines read off one receipt (already filtered to food), plus what the receipt says in total.
  void addReceipt(List<({String key, String name, String cat, num kes})> lines, {String? store, num? total}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rid = 'r$now';
    for (final l in lines) {
      spend.add({'t': now, 'kes': l.kes, 'key': l.key, 'name': l.name, 'cat': l.cat, 'shop': shopFor(l.cat), 'src': 'receipt', 'rid': rid});
    }
    final food = lines.fold<num>(0, (a, l) => a + l.kes);
    receipts.add({'id': rid, 't': now, 'store': store, 'total': total ?? food, 'food': food, 'n': lines.length});
    changed();
  }

  void removeReceipt(String rid) {
    receipts.removeWhere((r) => r['id'] == rid);
    spend.removeWhere((m) => m['rid'] == rid);
    changed();
  }

  /// Cooked meals as (when, ingredient keys) for "never made it into a meal".
  List<CookedKeys> get cookedKeys => [
        for (final c in log)
          if (recipe(c.recipeId) case final r?)
            (c.date, {for (final i in r.ingredients) if (Art.keyFor(i) case final k?) k})
      ];

  // ---------------- body & wellness ----------------

  Body? body;
  final List<Map<String, dynamic>> weights = []; // {t, kg}

  void setBody(Body b) {
    final first = body == null;
    final weightChanged = body?.weightKg != b.weightKg;
    body = b;
    if (first || weightChanged) weights.add({'t': DateTime.now().millisecondsSinceEpoch, 'kg': b.weightKg});
    Events.log('body', {'first': first});
    changed();
  }

  void logWeight(double kg) {
    if (body == null) return;
    body!.weightKg = kg;
    weights.add({'t': DateTime.now().millisecondsSinceEpoch, 'kg': kg});
    changed();
  }

  /// Logged meals with their per-serving nutrition, for the wellness page.
  List<MealIn> mealsBetween(DateTime from, DateTime to) => [
        for (final c in log)
          if (!c.date.isBefore(from) && c.date.isBefore(to))
            MealIn(c.recipeId, recipe(c.recipeId)?.title ?? 'A meal', c.date, c.servings,
                recipe(c.recipeId)?.card['nutrition'] as Map<String, dynamic>?),
        for (final s in snacks)
          if (!DateTime.fromMillisecondsSinceEpoch(s['t'] as int).isBefore(from) && DateTime.fromMillisecondsSinceEpoch(s['t'] as int).isBefore(to))
            MealIn('p:${s['code']}', '${s['name']}', DateTime.fromMillisecondsSinceEpoch(s['t'] as int), ((s['sv'] as num?) ?? 1).toDouble(),
                s['n'] == null ? null : Map<String, dynamic>.from(s['n'] as Map)),
      ];

  /// Monthly budgets per spending category (e.g. "Eating out": 2000).
  final Map<String, double> catBudgets = {};
  void setCatBudget(String kind, double? kes) {
    if (kes == null || kes <= 0) {
      catBudgets.remove(kind);
    } else {
      catBudgets[kind] = kes;
    }
    changed();
  }

  /// Packaged things you ate (scanned barcodes): {t, code, name, brand, sv, slot, n: nutrition per serving}.
  /// Not recipes and not cooking, but they count in Wellness.
  final List<Map<String, dynamic>> snacks = [];
  void addSnack(Map<String, dynamic> s) {
    snacks.add(s);
    Events.log('snack', {'slot': s['slot']});
    changed();
  }

  void removeSnackAt(int t) {
    snacks.removeWhere((s) => s['t'] == t);
    changed();
  }

  /// Glasses of water by day (dayKey -> count).
  final Map<String, int> water = {};
  int waterOn(DateTime d) => water[dayKey(d)] ?? 0;
  void addWater(DateTime d, int by) {
    final k = dayKey(d);
    water[k] = ((water[k] ?? 0) + by).clamp(0, 40);
    if (by > 0) Events.log('water', {'n': water[k]});
    changed();
  }

  void setServings(CookEntry c, double v) {
    c.servings = v;
    changed();
  }

  String priceKey(GroceryItem g) => g.key ?? 'x_${g.name.toLowerCase().trim()}';
  num? priceOf(GroceryItem g) => prices[priceKey(g)]?['kes'] as num?;
  bool priceIsGuess(GroceryItem g) => prices[priceKey(g)]?['est'] == true;

  void setPrice(String key, num? kes, {bool est = false, String? shop}) {
    if (kes == null || kes <= 0) {
      prices.remove(key);
    } else if (est && prices[key] != null && prices[key]!['est'] != true) {
      return; // never overwrite a price you entered with a guess
    } else {
      prices[key] = {'kes': kes, 'est': est, 'shop': shop};
    }
    changed();
  }

  /// Cost of everything still to buy that has a price, and how many don't.
  (double, int) get listCost {
    var sum = 0.0, unknown = 0;
    for (final g in grocery.where((g) => !g.done)) {
      final p = priceOf(g);
      p == null ? unknown++ : sum += p;
    }
    return (sum, unknown);
  }

  double get spentThisWeek {
    final mon = weekOf(DateTime.now()).first.millisecondsSinceEpoch;
    return spend.where((x) => (x['t'] as int) >= mon).fold(0.0, (a, x) => a + (x['kes'] as num));
  }

  /// What it would cost to buy a recipe's missing ingredients: (KES, priced, missing).
  (double, int, int) costToShop(SavedRecipe r) {
    var sum = 0.0, priced = 0;
    final miss = missing(r);
    for (final i in miss) {
      final k = Art.keyFor(i) ?? 'x_${'${i['name']}'.toLowerCase().trim()}';
      final p = prices[k]?['kes'] as num?;
      if (p != null) {
        sum += p;
        priced++;
      }
    }
    return (sum, priced, miss.length);
  }

  void toggleBought(GroceryItem g) {
    g.done = !g.done;
    final price = priceOf(g);
    if (g.done && price != null) {
      spend.add({'t': DateTime.now().millisecondsSinceEpoch, 'kes': price, 'key': priceKey(g), 'name': g.name, 'cat': g.cat, 'shop': g.shop, 'src': 'tick'});
    } else if (!g.done) {
      final i = spend.lastIndexWhere((x) => x['key'] == priceKey(g));
      if (i >= 0) spend.removeAt(i); // un-ticking takes the spend back
    }
    Events.log(g.done ? 'bought' : 'unbought', {'item': g.key ?? g.name, 'shop': g.shop, 'cat': g.cat});
    if (g.key != null) {
      if (g.done) {
        pantry[g.key!] = PantryItem(g.key!, Art.label(g.key!), g.cat, DateTime.now().millisecondsSinceEpoch);
      } else {
        pantry.remove(g.key);
      }
    }
    changed();
  }

  /// Undo ticks made by mistake: everything in "Bought" goes back to "to buy".
  /// Kitchen items are taken back only if the tick itself put them there
  /// (added in the last [within]); anything you already had stays.
  int unbuyAll({Duration within = const Duration(hours: 36)}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    var n = 0;
    for (final g in grocery.where((g) => g.done).toList()) {
      g.done = false;
      n++;
      Events.log('unbought', {'item': g.key ?? g.name, 'shop': g.shop, 'cat': g.cat});
      final p = g.key == null ? null : pantry[g.key];
      if (p != null && now - p.added < within.inMilliseconds) pantry.remove(g.key);
      final i = spend.lastIndexWhere((x) => x['key'] == priceKey(g));
      if (i >= 0) spend.removeAt(i);
    }
    changed();
    return n;
  }

  /// Where a new cook-log photo goes.
  Future<String> newPhotoPath() async {
    final root = await Store.root();
    return '${root.parent.path}/photos/${DateTime.now().millisecondsSinceEpoch}.jpg';
  }

  void removeGrocery(GroceryItem g) {
    grocery.remove(g);
    changed();
  }

  void clearDone() {
    grocery.removeWhere((g) => g.done);
    changed();
  }

  String groceryText() {
    final b = StringBuffer('Shopping list (Mise)\n');
    for (final shop in shopOrder) {
      final items = grocery.where((g) => !g.done && g.shop == shop).toList();
      if (items.isEmpty) continue;
      b.writeln('\n$shop');
      for (final g in items) {
        b.writeln('- ${g.qty.isEmpty ? '' : '${g.qty} '}${g.name}');
      }
    }
    return b.toString().trim();
  }

  // ---------- plan ----------

  Meal? meal(DateTime d, String slot) => plan[dayKey(d)]?[slot];

  void setMeal(DateTime d, String slot, String recipeId) {
    Events.log('plan', {'id': recipeId, 'day': dayKey(d), 'slot': slot});
    final r = recipe(recipeId);
    (plan[dayKey(d)] ??= {})[slot] = Meal(recipeId, eatAt: defaultEat[slot]);
    // a recipe that serves more than you makes tomorrow's lunch
    final serves = (r?.card['servings'] as num?) ?? 0;
    if (slot == 'dinner' && serves >= 3) {
      final next = d.add(const Duration(days: 1));
      final day = plan[dayKey(next)] ??= {};
      day['lunch'] ??= Meal(recipeId, eatAt: defaultEat['lunch'], leftover: true);
    }
    changed();
  }

  /// Leftovers from tonight: put them on the next free meal (tomorrow's lunch,
  /// else tomorrow's dinner). Returns where they went, or null if both are taken.
  (DateTime, String)? saveLeftovers(String recipeId) {
    final next = today().add(const Duration(days: 1));
    for (final slot in ['lunch', 'dinner']) {
      final day = plan[dayKey(next)] ??= {};
      final cur = day[slot];
      if (cur == null || (cur.leftover && cur.recipeId == recipeId)) {
        day[slot] = Meal(recipeId, eatAt: defaultEat[slot], leftover: true);
        Events.log('leftovers', {'id': recipeId, 'day': dayKey(next), 'slot': slot});
        changed();
        return (next, slot);
      }
    }
    return null;
  }

  void clearMeal(DateTime d, String slot) {
    Native.cancel(_alarmId(d, slot));
    plan[dayKey(d)]?.remove(slot);
    changed();
  }

  int _alarmId(DateTime d, String slot) => (dayKey(d) + slot).hashCode & 0x3fffffff;

  /// When to start cooking for this meal (eat-at minus the recipe's time), or null.
  DateTime? startTime(DateTime d, Meal m) {
    final s = startAt(m);
    if (s == null) return null;
    final p = s.split(':');
    return DateTime(d.year, d.month, d.day, int.parse(p[0]), int.parse(p[1]));
  }

  /// Toggle a "time to start cooking" notification for a planned meal.
  bool toggleRemind(DateTime d, String slot) {
    final m = meal(d, slot);
    if (m == null) return false;
    final at = startTime(d, m);
    if (m.remind) {
      m.remind = false;
      Native.cancel(_alarmId(d, slot));
    } else {
      if (at == null || at.isBefore(DateTime.now())) return false;
      m.remind = true;
      Native.schedule(_alarmId(d, slot), at, 'Time to start cooking',
          '${recipe(m.recipeId)?.title ?? 'Dinner'} · eat at ${m.eatAt}');
    }
    changed();
    return true;
  }

  /// Eat-at changed: move the reminder with it.
  void rescheduleRemind(DateTime d, String slot) {
    final m = meal(d, slot);
    if (m == null || !m.remind) return;
    final at = startTime(d, m);
    Native.cancel(_alarmId(d, slot));
    if (at != null && at.isAfter(DateTime.now())) {
      Native.schedule(_alarmId(d, slot), at, 'Time to start cooking',
          '${recipe(m.recipeId)?.title ?? 'Dinner'} · eat at ${m.eatAt}');
    } else {
      m.remind = false;
    }
    changed();
  }

  List<DateTime> weekOf(DateTime d) {
    final mon = DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
    return [for (var i = 0; i < 7; i++) mon.add(Duration(days: i))];
  }

  int plannedDinners(List<DateTime> week) => week.where((d) => meal(d, 'dinner') != null).length;

  /// Shop for the rest of the week's planned meals.
  int shopForWeek(List<DateTime> week) {
    var n = 0;
    final t = today();
    final seen = <String>{};
    for (final d in week) {
      if (d.isBefore(t)) continue;
      for (final m in (plan[dayKey(d)] ?? const <String, Meal>{}).values) {
        if (m.leftover || !seen.add(m.recipeId)) continue;
        final r = recipe(m.recipeId);
        if (r != null) n += addMissing(r);
      }
    }
    return n;
  }

  /// "Start at 18:15" from eat-at minus the recipe's total time.
  String? startAt(Meal m) {
    final r = recipe(m.recipeId);
    final mins = r?.minutes;
    if (mins == null || m.eatAt == null) return null;
    final p = m.eatAt!.split(':');
    final eat = DateTime(2000, 1, 1, int.parse(p[0]), int.parse(p[1]));
    final s = eat.subtract(Duration(minutes: mins.round()));
    return '${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')}';
  }

  // ---------- cooked ----------

  bool cooked(String id) => log.any((c) => c.recipeId == id);
  List<SavedRecipe> get untried => recipes.where((r) => !cooked(r.id)).toList();

  // ---------- first opens (the ingredient burst plays once per new recipe) ----------

  final Set<String> opened = {};
  bool _openedSeeded = false;

  /// True the first time a recipe is opened (and remembers it). Recipes saved
  /// before this existed count as already opened, so only new saves burst.
  bool firstOpen(String id) {
    if (!opened.add(id)) return false;
    save();
    return true;
  }

  // ---------- "I ate this" ----------

  /// A meal you ate (cooked by you or not, no photo): when and which meal.
  CookEntry logAte(String id, DateTime at, String slot, {double servings = 1}) {
    Events.log('ate', {'id': id, 'slot': slot});
    final e = CookEntry(id, at.millisecondsSinceEpoch, slot: slot, how: 'ate', servings: servings);
    log.add(e);
    changed();
    WrappedStore.schedule();
    return e;
  }

  /// The "ate" entry for a planned meal, if you marked it.
  CookEntry? ateFor(DateTime day, String slot, String recipeId) {
    for (final c in log) {
      final d = c.date;
      if (c.recipeId == recipeId && c.slot == slot && d.year == day.year && d.month == day.month && d.day == day.day) return c;
    }
    return null;
  }

  void removeEntry(CookEntry c) {
    log.remove(c);
    Events.log('ate_undo', {'id': c.recipeId});
    changed();
  }

  /// Your most recent meal of a recipe.
  CookEntry? lastAte(String id) {
    CookEntry? best;
    for (final c in log) {
      if (c.recipeId == id && (best == null || c.at > best.at)) best = c;
    }
    return best;
  }

  void logCooked(String id, {int rating = 0, bool again = false, String note = '', String? photo, String? slot, String? how}) {
    Events.log('cooked', {'id': id, 'rating': rating, 'again': again, 'photo': photo != null, 'how': how});
    log.add(CookEntry(id, DateTime.now().millisecondsSinceEpoch, rating: rating, again: again, note: note, photo: photo, slot: slot, how: how));
    changed();
    WrappedStore.schedule(); // the Sunday note quotes this week's numbers
  }

  List<CookEntry> cookedIn(int year, int month) =>
      log.where((c) => c.date.year == year && c.date.month == month).toList();

  /// Last note you left on a recipe, shown next time you cook it.
  String? lastNote(String id) {
    for (final c in log.reversed) {
      if (c.recipeId == id && c.note.isNotEmpty) return c.note;
    }
    return null;
  }

  // ---------- collections ----------

  /// Automatic collections: (name, matching recipes).
  List<(String, List<SavedRecipe>)> get smartCollections {
    String src(SavedRecipe r) => '${r.meta?['extractor_key'] ?? ''}'.toLowerCase();
    final made = <String, int>{};
    for (final c in log) {
      made[c.recipeId] = (made[c.recipeId] ?? 0) + 1;
    }
    return [
      ('Under 30 min', recipes.where((r) => (r.minutes ?? 99) <= 30).toList()),
      ('Untried', untried),
      ('Kenyan', recipes.where((r) => '${r.card['cuisine']}'.toLowerCase().contains(RegExp('kenya|swahili|east african'))).toList()),
      ('Made it twice+', recipes.where((r) => (made[r.id] ?? 0) >= 2).toList()),
      ('From TikTok', recipes.where((r) => src(r).contains('tiktok')).toList()),
      ('From Instagram', recipes.where((r) => src(r).contains('instagram')).toList()),
      ('From the web', recipes.where((r) => src(r) == 'web').toList()),
      ('From photos', recipes.where((r) => src(r) == 'photo').toList()),
    ].where((c) => c.$2.isNotEmpty).toList();
  }

  List<SavedRecipe> inCollection(String name) =>
      [for (final id in collections[name] ?? const <String>[]) if (recipe(id) != null) recipe(id)!];

  void createCollection(String name, {String? withRecipe}) {
    final n = name.trim();
    if (n.isEmpty) return;
    final l = collections[n] ??= [];
    if (withRecipe != null && !l.contains(withRecipe)) l.add(withRecipe);
    changed();
  }

  void toggleInCollection(String name, String id) {
    final l = collections[name] ??= [];
    l.contains(id) ? l.remove(id) : l.add(id);
    changed();
  }

  void deleteCollection(String name) {
    collections.remove(name);
    changed();
  }

  /// Rename a collection, keeping its place in the row. False if the name is taken.
  bool renameCollection(String from, String to) {
    to = to.trim();
    if (to.isEmpty || to == from) return to == from;
    if (collections.containsKey(to)) return false;
    final e = [for (final x in collections.entries) x.key == from ? MapEntry(to, x.value) : x];
    collections
      ..clear()
      ..addEntries(e);
    changed();
    return true;
  }

  /// Move a collection one place left (-1) or right (+1) in the row.
  void moveCollection(String name, int by) {
    final e = collections.entries.toList();
    final i = e.indexWhere((x) => x.key == name);
    final j = i + by;
    if (i < 0 || j < 0 || j >= e.length) return;
    final x = e.removeAt(i);
    e.insert(j, x);
    collections
      ..clear()
      ..addEntries(e);
    changed();
  }

  /// Throw away everything in memory and read it all again (after a restore).
  Future<void> reloadAll() async {
    pantry.clear();
    plan.clear();
    grocery.clear();
    log.clear();
    collections.clear();
    _skipped.clear();
    await load();
  }

  void resetKitchen() {
    pantry.clear();
    _seedPantry();
    notifyListeners();
  }

  // ---------- swipe deck ----------

  void _rollSkips() {
    final k = dayKey(today());
    if (_skippedDay != k) {
      _skippedDay = k;
      _skipped.clear();
    }
  }

  void skip(String id) {
    Events.log('swipe', {'id': id, 'dir': 'left'});
    _rollSkips();
    _skipped.add(id);
    changed();
  }

  void unskip(String id) {
    _skipped.remove(id);
    changed();
  }

  /// Recipes ordered for tonight: most of it at home, quick on weekdays, untried first.
  /// What you've paid per item over time (from your spending), for "cheaper now".
  Set<String> get cheaperKeys {
    final h = <String, List<num>>{};
    final l = [...spend]..sort((a, b) => (a['t'] as int).compareTo(b['t'] as int));
    for (final m in l) {
      final k = m['key'] as String?;
      if (k == null || m['src'] == 'manual') continue;
      (h[k] ??= []).add(m['kes'] as num);
    }
    return cheaperForYou(h).keys.toSet();
  }

  Set<String> recipeKeys(SavedRecipe r) => {for (final i in r.ingredients) if (Art.keyFor(i) case final k?) k};

  double seasonOf(SavedRecipe r, [Set<String>? cheaper]) => seasonScore(recipeKeys(r), DateTime.now().month, cheaper ?? cheaperKeys);

  List<SavedRecipe> deck(String filter) {
    _rollSkips();
    final weekday = DateTime.now().weekday <= 5;
    double score(SavedRecipe r) {
      final (h, n) = haveCount(r);
      final mins = r.minutes ?? 45;
      var s = n == 0 ? 0.0 : h / n * 3;
      if (!cooked(r.id)) s += 1;
      if (weekday && mins <= 40) s += .8;
      if (r.ingredients.any((i) => pantry[Art.keyFor(i)]?.useSoon == true)) s += 1;
      return s;
    }

    var l = recipes.where((r) => !_skipped.contains(r.id)).toList();
    switch (filter) {
      case 'Under 30 min':
        l = l.where((r) => (r.minutes ?? 99) <= 30).toList();
      case 'Untried':
        l = l.where((r) => !cooked(r.id)).toList();
      case 'Kenyan':
        l = l.where((r) => '${r.card['cuisine']}'.toLowerCase().contains('kenya') ||
            '${r.card['cuisine']}'.toLowerCase().contains('swahili') ||
            '${r.card['cuisine']}'.toLowerCase().contains('east african')).toList();
      case 'In season':
        // in season in Kenya now, or cheaper than you used to pay
        final cheaper = cheaperKeys;
        l = l.where((r) => seasonOf(r, cheaper) > 0).toList()..sort((a, b) => seasonOf(b, cheaper).compareTo(seasonOf(a, cheaper)));
        return l;
      case 'Cheapest':
        // only recipes whose whole shopping cost is known, cheapest to finish first
        l = l.where((r) {
          final (_, priced, miss) = costToShop(r);
          return priced == miss;
        }).toList()
          ..sort((a, b) => costToShop(a).$1.compareTo(costToShop(b).$1));
        return l;
    }
    l.sort((a, b) => score(b).compareTo(score(a)));
    return l;
  }

  List<String> get skippedToday {
    _rollSkips();
    return _skipped.toList();
  }
}
