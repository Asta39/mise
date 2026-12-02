import 'dart:math' as math;
import 'wrapped_life.dart' show WMoney, WHealth;

/// Mise Wrapped — the numbers. Pure functions over a [Snapshot]: no I/O, no
/// clock (`now` is passed in), so a week always builds the same way and the
/// sample data in Settings exercises exactly the code your real week does.
///
/// Spec: docs/wrapped-spec.md (Spotify Wrapped / Apple Replay / YouTube Recap
/// study). Every number on a slide comes from here; nothing is compared with
/// other people; each slide builder returns null when the data is too thin.

// ---------------------------------------------------------------- inputs

class WRecipe {
  WRecipe({
    required this.id,
    required this.title,
    required this.saved,
    this.minutes,
    this.cuisine,
    this.course,
    this.ings = const [],
    this.creator,
    this.platform,
    this.thumb,
    this.art,
  });
  final String id, title;
  final DateTime saved;
  final num? minutes;
  final String? cuisine, course, creator, platform;
  final List<(String key, String cat)> ings; // catalog keys, staples included
  final String? thumb; // cover image path
  final String? art; // signature ingredient asset
}

class WCook {
  WCook({required this.recipeId, required this.at, this.rating = 0, this.again = false, this.photo, this.secs});
  final String recipeId;
  final DateTime at;
  final int rating;
  final bool again;
  final String? photo;
  final int? secs; // measured in cook mode
}

class WPlanned {
  WPlanned(this.day, this.slot, this.recipeId, {this.leftover = false});
  final DateTime day;
  final String slot;
  final String recipeId;
  final bool leftover;
}

class WEvent {
  WEvent(this.at, this.type, this.data);
  final DateTime at;
  final String type;
  final Map<String, dynamic> data;
}

class Snapshot {
  Snapshot({
    required this.recipes,
    required this.cooks,
    this.plan = const [],
    this.events = const [],
    this.useSoon = const [],
    this.pantry = const [],
    this.since,
  });
  final Map<String, WRecipe> recipes;
  final List<WCook> cooks; // all time, any order
  final List<WPlanned> plan;
  final List<WEvent> events;
  final List<String> useSoon; // pantry keys to use soon (now)
  final List<String> pantry; // pantry keys (now)
  final DateTime? since; // first day Mise was used

  late final List<WCook> sorted = [...cooks]..sort((a, b) => a.at.compareTo(b.at));
  late final DateTime start = since ??
      [
        if (sorted.isNotEmpty) sorted.first.at,
        ...recipes.values.map((r) => r.saved),
      ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a) ??
      DateTime(2000);
}

// ---------------------------------------------------------------- periods

class Period {
  Period(this.from, this.to, {this.yearly = false});
  final DateTime from, to; // [from, to)
  final bool yearly;

  /// Monday 00:00 → next Monday 00:00 (local, Nairobi on Ian's phone).
  factory Period.week(DateTime any) {
    final d = DateTime(any.year, any.month, any.day);
    final mon = d.subtract(Duration(days: d.weekday - 1));
    return Period(mon, DateTime(mon.year, mon.month, mon.day + 7));
  }

  /// 1 Dec of the year before → 1 Dec, so December's cooking is never lost.
  factory Period.year(int y) => Period(DateTime(y - 1, 12, 1), DateTime(y, 12, 1), yearly: true);

  int get year => yearly ? to.year : from.year;
  bool contains(DateTime t) => !t.isBefore(from) && t.isBefore(to);
  Period get previous => yearly ? Period.year(year - 1) : Period.week(from.subtract(const Duration(days: 1)));

  /// ISO week number of the Monday.
  int get week {
    final th = from.add(const Duration(days: 3)); // Thursday decides the ISO year
    final jan1 = DateTime(th.year, 1, 1);
    return 1 + th.difference(jan1).inDays ~/ 7;
  }

  String get key => yearly ? '$year' : '${from.add(const Duration(days: 3)).year}-W${week.toString().padLeft(2, '0')}';
  String get label => yearly ? '$year' : 'Week $week';

  /// The weekly drops Sunday 18:00 (Sunday supper still counts — it's live till Monday).
  static DateTime dropOf(Period w) => w.to.subtract(const Duration(hours: 6));

  /// Which week Home should offer: this week from Sunday 18:00, else last week.
  static Period homeWeek(DateTime now) {
    final w = Period.week(now);
    return now.isBefore(dropOf(w)) ? w.previous : w;
  }

  /// The yearly drops 1 Dec 18:00 and stays pinned through January.
  static Period? homeYear(DateTime now) {
    final drop = DateTime(now.year, 12, 1, 18);
    if (!now.isBefore(drop)) return Period.year(now.year);
    if (now.month == 1) return Period.year(now.year - 1);
    return null;
  }
}

// ---------------------------------------------------------------- helpers

const staples = {'salt', 'water', 'ice', 'vegetable_oil', 'olive_oil', 'cooking_oil', 'oil', 'black_pepper', 'sugar'};
const slotNames = ['breakfast', 'lunch', 'dinner'];

String slotOfHour(DateTime t) => t.hour < 11 ? 'breakfast' : (t.hour < 16 ? 'lunch' : 'dinner');
DateTime dayStart(DateTime t) => DateTime(t.year, t.month, t.day);
double median(List<num> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m].toDouble() : (s[m - 1] + s[m]) / 2;
}

/// "Creamy Garlic Tuscan Chicken Pasta" → "Tuscan Chicken Pasta"-ish short name for personas.
String shortDish(String title) {
  final t = title.replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final w = t.split(' ');
  if (w.length <= 2) return t;
  final drop = {'easy', 'best', 'quick', 'simple', 'creamy', 'the', 'my', 'homemade', 'perfect', 'ultimate', 'classic'};
  final keep = w.where((x) => !drop.contains(x.toLowerCase())).toList();
  final k = keep.isEmpty ? w : keep;
  return k.length <= 2 ? k.join(' ') : k.sublist(k.length - 2).join(' ');
}

String platformOf(WRecipe r) {
  final p = (r.platform ?? '').toLowerCase();
  if (p.contains('tiktok')) return 'TikTok';
  if (p.contains('insta')) return 'Instagram';
  if (p.contains('youtube')) return 'YouTube';
  if (p == 'photo') return 'Photos';
  if (p == 'web' || p.isEmpty) return r.platform == null ? 'Mise' : 'Web';
  return r.platform!;
}

bool isNyumbani(String? cuisine) {
  final c = (cuisine ?? '').toLowerCase();
  return c.contains('kenya') || c.contains('east africa') || c.contains('swahili') || c.contains('somali') || c.contains('ethiop');
}

// ---------------------------------------------------------------- slide data

class Cook {
  Cook(this.c, this.r, this.minutes, this.timed, this.slot, this.planned, this.firstTime);
  final WCook c;
  final WRecipe? r;
  final double minutes;
  final bool timed;
  final String slot;
  final bool planned;
  final bool firstTime;
}

class DotDay {
  DotDay(this.day, this.cells);
  final DateTime day;
  final List<String> cells; // per slot: cooked | leftover | planned | empty
}

class Persona {
  Persona(this.id, this.name, this.line, this.why, this.art);
  final String id, name, line, why;
  final List<String> art; // three ingredient keys
}

class Milestone {
  Milestone(this.label);
  final String label;
}

class Ranked {
  Ranked(this.recipe, this.count, {this.avg = 0, this.photo});
  final WRecipe recipe;
  final int count;
  final double avg;
  final String? photo;
}

class Remarkable {
  Remarkable(this.day, this.title, this.sub, {this.photo, this.recipe});
  final DateTime day;
  final String title, sub;
  final String? photo;
  final WRecipe? recipe;
}

class Intention {
  Intention(this.kind, this.target, this.label);
  final String kind;
  final int target;
  final String label;
}

/// Everything one Wrapped shows. Nullable members = that slide is hidden.
class WrappedData {
  WrappedData(this.p);
  final Period p;

  // volume
  List<Cook> cooks = [];
  int get n => cooks.length;
  int daysCooked = 0;
  int tier = 0; // 0: none, 1: 1–2, 2: 3–9, 3: 10+
  int streak = 0; // consecutive weeks with ≥1 cook, ending this one

  // week grid
  List<DotDay> grid = [];
  int planned = 0, plannedCooked = 0;
  (DateTime, int)? busiest;

  // dishes
  Cook? dish; // dish of the week
  List<Ranked> top = [];

  // ingredients
  (String key, int count, String cat)? hero;
  List<(String, int)> runners = [];
  List<(String, int)> topIngs = [];

  // time
  double totalMin = 0;
  bool timedMostly = false;
  Cook? fastest, longest;
  double? baselineMin; // median of previous 4 weeks
  int? baselineN;

  // saves
  List<WRecipe> saves = [];
  int savesCooked = 0;
  Map<String, int> bySource = {};
  (WRecipe, int days)? longestWait;
  List<WRecipe> waiting = []; // oldest uncooked saves
  String? topCreator;
  List<(String, int)> creators = [];
  Map<String, int> platforms = {};

  // shops / pantry
  Map<String, int> bought = {};
  List<String> rescued = [];

  // year
  List<int> months = List.filled(12, 0);
  List<WRecipe?> monthTop = List.filled(12, null);
  List<int> yearGrid = []; // cooks per day from p.from
  List<Remarkable> days = [];
  List<String> plates = []; // photo paths
  List<WRecipe> plateCovers = [];
  int? lastYearN;
  int firstTimers = 0;
  int? lastYearFirstTimers;
  int cuisines = 0;
  (int, int)? halves; // first half vs second half cooks (first year)
  List<(WRecipe, bool)> quiz = []; // top 3 shuffled, true = the number one
  DateTime? firstEver;

  /// Pictures for the finish card's fan, best first: your own snapped plates,
  /// then covers of what you cooked, then covers of what you saved.
  List<(String? photo, WRecipe? recipe)> fan = [];

  // money and health (real Wraps only; filled by attachLife)
  WMoney? money;
  WHealth? health;

  // finale
  Persona? persona;
  (WRecipe, String?)? suggestion; // recipe + an item you already have
  List<Milestone> milestones = [];
  List<Intention> intentions = [];

  bool get mini => p.yearly && (n < 12 || activeWeeks < 8);
  int activeWeeks = 0;
}

// ---------------------------------------------------------------- the builder

WrappedData buildWrapped(Snapshot s, Period p, {required DateTime now}) {
  final d = WrappedData(p);
  final rec = s.recipes;
  final end = now.isBefore(p.to) ? now : p.to;

  // first cook of each recipe, all time
  final firstCook = <String, DateTime>{};
  for (final c in s.sorted) {
    firstCook.putIfAbsent(c.recipeId, () => c.at);
  }
  final planIdx = <String, WPlanned>{
    for (final m in s.plan) '${dayStart(m.day).toIso8601String()}|${m.recipeId}': m,
  };

  Cook wrap(WCook c) {
    final r = rec[c.recipeId];
    final timed = c.secs != null && c.secs! >= 120;
    final mins = timed ? c.secs! / 60 : (r?.minutes?.toDouble() ?? 30);
    final pm = planIdx['${dayStart(c.at).toIso8601String()}|${c.recipeId}'];
    return Cook(c, r, mins, timed, pm?.slot ?? slotOfHour(c.at), pm != null, firstCook[c.recipeId] == c.at);
  }

  d.cooks = [for (final c in s.sorted) if (p.contains(c.at)) wrap(c)];
  d.daysCooked = {for (final c in d.cooks) dayStart(c.c.at)}.length;
  d.tier = d.n == 0 ? 0 : (d.n <= 2 ? 1 : (d.n <= 9 ? 2 : 3));
  d.firstEver = s.start;

  // streak of weeks with at least one cook, ending at this period's last week
  var w = Period.week(p.to.subtract(const Duration(days: 1)));
  if (!p.yearly && w.from.isAfter(now)) w = w.previous;
  while (s.sorted.any((c) => w.contains(c.at))) {
    d.streak++;
    w = w.previous;
  }

  // ---- grid (weekly)
  if (!p.yearly) {
    for (var k = 0; k < 7; k++) {
      final day = DateTime(p.from.year, p.from.month, p.from.day + k);
      final cells = <String>[];
      for (final slot in slotNames) {
        final cooked = d.cooks.any((c) => dayStart(c.c.at) == day && c.slot == slot);
        final pl = s.plan.where((m) => dayStart(m.day) == day && m.slot == slot).firstOrNull;
        cells.add(cooked ? 'cooked' : (pl?.leftover == true ? 'leftover' : (pl != null ? 'planned' : 'empty')));
      }
      d.grid.add(DotDay(day, cells));
    }
    final inWeek = s.plan.where((m) => p.contains(m.day) && !m.leftover).toList();
    d.planned = inWeek.length;
    d.plannedCooked = d.cooks.where((c) => c.planned).length;
  }
  final perDay = <DateTime, int>{};
  for (final c in d.cooks) {
    perDay.update(dayStart(c.c.at), (v) => v + 1, ifAbsent: () => 1);
  }
  if (perDay.isNotEmpty) {
    final b = perDay.entries.reduce((a, b) => b.value > a.value ? b : a);
    if (b.value >= 2) d.busiest = (b.key, b.value);
  }

  // ---- dish of the week / top dishes
  final counts = <String, List<Cook>>{};
  for (final c in d.cooks) {
    if (c.r != null) counts.putIfAbsent(c.c.recipeId, () => []).add(c);
  }
  if (d.cooks.isNotEmpty) {
    final rated = d.cooks.where((c) => c.r != null && c.c.rating >= 4).toList();
    int score(Cook c) => c.c.rating * 1000 + (c.c.again ? 100 : 0) + (c.c.photo != null ? 10 : 0);
    if (rated.isNotEmpty) {
      rated.sort((a, b) {
        final x = score(b).compareTo(score(a));
        return x != 0 ? x : b.c.at.compareTo(a.c.at);
      });
      d.dish = rated.first;
    } else {
      final most = counts.values.fold<List<Cook>?>(null, (a, b) => a == null || b.length > a.length ? b : a);
      d.dish = most != null && most.length > 1 ? most.last : d.cooks.lastWhere((c) => c.r != null, orElse: () => d.cooks.last);
    }
  }
  d.top = [
    for (final e in counts.entries)
      Ranked(
        rec[e.key]!,
        e.value.length,
        avg: e.value.where((c) => c.c.rating > 0).map((c) => c.c.rating).fold<double>(0, (a, b) => a + b) /
            math.max(1, e.value.where((c) => c.c.rating > 0).length),
        photo: (e.value.where((c) => c.c.photo != null).toList()..sort((a, b) => b.c.rating.compareTo(a.c.rating)))
            .firstOrNull
            ?.c
            .photo,
      )
  ]..sort((a, b) {
      var x = b.count.compareTo(a.count);
      if (x == 0) x = b.avg.compareTo(a.avg);
      if (x == 0) x = (counts[b.recipe.id]!.last.c.at).compareTo(counts[a.recipe.id]!.last.c.at);
      return x;
    });
  if (d.top.length >= 3 && d.top.first.count >= 3) {
    d.quiz = [for (var k = 0; k < 3; k++) (d.top[k].recipe, k == 0)]..shuffle(math.Random(p.key.hashCode));
  }

  // ---- ingredients
  (Map<String, int>, Map<String, String>) ingCounts(Iterable<Cook> cs) {
    final m = <String, int>{}, cats = <String, String>{};
    for (final c in cs) {
      for (final (k, cat) in {...?c.r?.ings}) {
        if (staples.contains(k)) continue;
        m.update(k, (v) => v + 1, ifAbsent: () => 1);
        cats[k] = cat;
      }
    }
    return (m, cats);
  }

  final (wk, cats) = ingCounts(d.cooks);
  if (wk.isNotEmpty) {
    final (all, _) = ingCounts(s.sorted.map(wrap));
    final allN = math.max(1, s.sorted.length);
    double lift(String k) => (wk[k]! / math.max(1, d.n)) / ((all[k] ?? 0) / allN + .1);
    final order = wk.keys.toList()
      ..sort((a, b) {
        final x = wk[b]!.compareTo(wk[a]!);
        return x != 0 ? x : lift(b).compareTo(lift(a));
      });
    var pick = order.first;
    if (!p.yearly && order.length > 1) {
      // don't crown the same hero two weeks running if the runner-up is close
      final prev = Period.week(p.from.subtract(const Duration(days: 1)));
      final (pw, _) = ingCounts([for (final c in s.sorted) if (prev.contains(c.at)) wrap(c)]);
      if (pw.isNotEmpty) {
        final lastHero = (pw.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
        if (lastHero == pick && wk[order[1]]! >= wk[pick]! - 1) pick = order[1];
      }
    }
    d.hero = (pick, wk[pick]!, cats[pick] ?? 'other');
    d.runners = [for (final k in order.where((k) => k != pick).take(3)) (k, wk[k]!)];
    d.topIngs = [for (final k in order.take(5)) (k, wk[k]!)];
  }

  // ---- time
  if (d.cooks.isNotEmpty) {
    d.totalMin = d.cooks.fold(0, (a, c) => a + c.minutes);
    d.timedMostly = d.cooks.where((c) => c.timed).length * 2 >= d.n;
    d.fastest = d.cooks.reduce((a, b) => b.minutes < a.minutes ? b : a);
    d.longest = d.cooks.reduce((a, b) => b.minutes > a.minutes ? b : a);
  }
  if (!p.yearly) {
    final prev = <(double, int)>[];
    var q = p.previous;
    for (var k = 0; k < 4; k++) {
      if (q.to.isBefore(s.start) || q.to.isAtSameMomentAs(s.start)) break;
      final cs = [for (final c in s.sorted) if (q.contains(c.at)) wrap(c)];
      prev.add((cs.fold(0.0, (a, c) => a + c.minutes), cs.length));
      q = q.previous;
    }
    if (prev.length >= 2) {
      d.baselineMin = median([for (final x in prev) x.$1]);
      d.baselineN = median([for (final x in prev) x.$2]).round();
    }
  }

  // ---- saves
  d.saves = [for (final r in rec.values) if (p.contains(r.saved)) r]..sort((a, b) => a.saved.compareTo(b.saved));
  d.savesCooked = d.saves.where((r) => firstCook[r.id] != null && firstCook[r.id]!.isBefore(end)).length;
  for (final r in d.saves) {
    d.bySource.update(platformOf(r), (v) => v + 1, ifAbsent: () => 1);
  }
  for (final c in d.cooks.where((c) => c.firstTime && c.r != null)) {
    final days = c.c.at.difference(c.r!.saved).inDays;
    if (days >= 3 && (d.longestWait == null || days > d.longestWait!.$2)) d.longestWait = (c.r!, days);
  }
  d.waiting = ([for (final r in rec.values) if (firstCook[r.id] == null && r.saved.isBefore(end)) r]
        ..sort((a, b) => a.saved.compareTo(b.saved)))
      .take(3)
      .toList();
  final cr = <String, int>{};
  for (final c in d.cooks) {
    final who = c.r?.creator;
    if (who != null && who.trim().isNotEmpty) cr.update(who, (v) => v + 1, ifAbsent: () => 1);
    if (c.r != null) d.platforms.update(platformOf(c.r!), (v) => v + 1, ifAbsent: () => 1);
  }
  d.creators = (cr.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(5).map((e) => (e.key, e.value)).toList();
  final svc = <String, int>{};
  for (final r in d.saves) {
    if (r.creator != null) svc.update(r.creator!, (v) => v + 1, ifAbsent: () => 1);
  }
  if (svc.isNotEmpty) d.topCreator = (svc.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;

  // ---- shops & pantry rescues
  for (final e in s.events.where((e) => p.contains(e.at))) {
    if (e.type == 'bought') d.bought.update('${e.data['shop'] ?? 'Supermarket'}', (v) => v + 1, ifAbsent: () => 1);
    // a tick that was undone doesn't count as shopping
    if (e.type == 'unbought') d.bought.update('${e.data['shop'] ?? 'Supermarket'}', (v) => v - 1, ifAbsent: () => 0);
    if (e.type == 'pantry_out' && e.data['soon'] == true && e.data['why'] == 'used') d.rescued.add('${e.data['key']}');
  }

  d.bought.removeWhere((_, v) => v <= 0);

  // ---- year
  if (p.yearly) {
    for (final c in d.cooks) {
      d.months[c.c.at.month == 12 ? 0 : c.c.at.month]++;
    }
    // months[0] = December (start of the Wrapped year), 1..11 = Jan..Nov
    for (var m = 0; m < 12; m++) {
      final cs = d.cooks.where((c) => (c.c.at.month == 12 ? 0 : c.c.at.month) == m && c.r != null).toList();
      final t = <String, int>{};
      for (final c in cs) {
        t.update(c.c.recipeId, (v) => v + 1, ifAbsent: () => 1);
      }
      if (t.isNotEmpty) d.monthTop[m] = rec[(t.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key];
    }
    final days = p.to.difference(p.from).inDays;
    d.yearGrid = List.filled(days, 0);
    for (final c in d.cooks) {
      final i = dayStart(c.c.at).difference(p.from).inDays;
      if (i >= 0 && i < days) d.yearGrid[i]++;
    }
    d.activeWeeks = {for (final c in d.cooks) Period.week(c.c.at).key}.length;
    d.firstTimers = d.cooks.where((c) => c.firstTime).length;
    d.cuisines = {for (final c in d.cooks) if (c.r?.cuisine != null) c.r!.cuisine!.toLowerCase()}.length;
    final last = p.previous;
    if (s.sorted.any((c) => last.contains(c.at))) {
      final lc = [for (final c in s.sorted) if (last.contains(c.at)) wrap(c)];
      d.lastYearN = lc.length;
      d.lastYearFirstTimers = lc.where((c) => c.firstTime).length;
    } else if (d.n >= 4) {
      // first year: the first half of your time with Mise vs the second
      final from = s.start.isAfter(p.from) ? s.start : p.from;
      final cut = from.add(Duration(milliseconds: (end.difference(from).inMilliseconds / 2).round()));
      d.halves = (d.cooks.where((c) => c.c.at.isBefore(cut)).length, d.cooks.where((c) => !c.c.at.isBefore(cut)).length);
    }

    // remarkable days
    final rm = <Remarkable>[];
    if (d.busiest != null) {
      final day = d.busiest!.$1;
      final ph = d.cooks.where((c) => dayStart(c.c.at) == day && c.c.photo != null).firstOrNull?.c.photo;
      rm.add(Remarkable(day, '${d.busiest!.$2} dishes in one day', 'The kitchen was on fire.', photo: ph));
    }
    if (d.top.isNotEmpty && d.top.first.count >= 3) {
      final one = d.top.first.recipe;
      final first = d.cooks.firstWhere((c) => c.c.recipeId == one.id);
      rm.add(Remarkable(dayStart(first.c.at), 'The first ${shortDish(one.title)}', "You didn't know yet.",
          photo: first.c.photo, recipe: one));
    }
    var run = 0, best = 0;
    DateTime? runStart, bestStart;
    for (final c in d.cooks) {
      if (c.c.rating >= 4) {
        if (run == 0) runStart = c.c.at;
        run++;
        if (run > best) (best, bestStart) = (run, runStart);
      } else {
        run = 0;
      }
    }
    if (best >= 3) rm.add(Remarkable(dayStart(bestStart!), '$best great cooks in a row', 'Four stars or better, every time.'));
    final adv = <String, int>{};
    for (final c in d.cooks.where((c) => c.firstTime)) {
      adv.update(Period.week(c.c.at).key, (v) => v + 1, ifAbsent: () => 1);
    }
    if (adv.isNotEmpty) {
      final b = adv.entries.reduce((a, b) => b.value > a.value ? b : a);
      if (b.value >= 2) {
        final c = d.cooks.firstWhere((c) => c.firstTime && Period.week(c.c.at).key == b.key);
        rm.add(Remarkable(Period.week(c.c.at).from, '${b.value} new dishes in one week', 'Pure exploration.'));
      }
    }
    final late = d.cooks.where((c) => c.c.at.hour >= 21).toList()..sort((a, b) => b.c.at.hour.compareTo(a.c.at.hour));
    if (late.isNotEmpty) {
      final c = late.first;
      rm.add(Remarkable(dayStart(c.c.at), '${c.r?.title ?? 'Supper'} at ${c.c.at.hour}:${c.c.at.minute.toString().padLeft(2, '0')}',
          'The latest the stove was on.', photo: c.c.photo, recipe: c.r));
    }
    d.days = rm.take(3).toList();

    // plates: best-rated photos, spread across months
    final withPhoto = d.cooks.where((c) => c.c.photo != null).toList()..sort((a, b) => b.c.rating.compareTo(a.c.rating));
    final perMonth = <int, int>{};
    for (final c in withPhoto) {
      if (d.plates.length >= 9) break;
      if ((perMonth[c.c.at.month] ?? 0) >= 2 && withPhoto.length > 9) continue;
      perMonth.update(c.c.at.month, (v) => v + 1, ifAbsent: () => 1);
      d.plates.add(c.c.photo!);
    }
    if (d.plates.length < 4) d.plateCovers = [for (final t in d.top.take(9)) t.recipe];

    // intentions for next year, from real gaps
    final uncooked = rec.values.where((r) => firstCook[r.id] == null).length;
    if (uncooked >= 5) d.intentions.add(Intention('uncooked', 5, 'Cook 5 of your $uncooked waiting saves'));
    d.intentions.add(Intention('cuisines', math.max(3, d.cuisines + 2), 'Try ${math.max(3, d.cuisines + 2)} cuisines'));
    d.intentions.add(Intention('weeks', 40, 'Cook something 40 weeks of the year'));
  }

  // ---- the fan: snapped plates → cooked covers → saved covers
  final seenPic = <String>{};
  void fanAdd(String? photo, WRecipe? r) {
    final key = photo ?? r?.id;
    if (key == null || d.fan.length >= 7 || !seenPic.add(key)) return;
    d.fan.add((photo, r));
  }

  for (final c in d.cooks.reversed) {
    if (c.c.photo != null) fanAdd(c.c.photo, c.r);
  }
  for (final t in d.top) {
    fanAdd(null, t.recipe);
  }
  for (final r in [...d.saves.reversed, ...(rec.values.toList()..sort((a, b) => b.saved.compareTo(a.saved)))]) {
    fanAdd(null, r);
  }

  // ---- persona, suggestion, milestones
  d.persona = persona(s, d, rec);
  d.suggestion = suggest(s, firstCook, end);
  d.milestones = milestones(s, p, end);
  return d;
}

// ---------------------------------------------------------------- personas

/// Most distinctive trait wins: each rule is a plain ratio vs a threshold
/// (Spotify Listening Personality style); margin = (v − t) / (1 − t).
Persona? persona(Snapshot s, WrappedData d, Map<String, WRecipe> rec) {
  final y = d.p.yearly;
  if (d.n < (y ? 20 : 3)) return null; // one meal doesn't make a personality
  final n = d.n.toDouble();
  final cand = <(double margin, Persona)>[];
  void rule(double v, double t, bool extra, Persona Function() make) {
    if (v >= t && extra) cand.add(((v - t) / (1 - t + 1e-9), make()));
  }

  String pct(num a, num b) => '$a of $b';
  final top = d.top.firstOrNull;
  if (top != null) {
    rule(top.count / n, .30, top.count >= (y ? 6 : 2), () {
      final name = shortDish(top.recipe.title);
      return Persona('loyalist', 'The $name Loyalist', 'You know what you like. ${top.count} times, no apologies.',
          '${pct(top.count, d.n)} cooks were $name', [top.recipe.art ?? 'white_rice', 'red_onion', 'garlic']);
    });
  }
  final planned = d.cooks.where((c) => c.planned).length;
  final weeknight = d.cooks.where((c) => c.c.at.weekday <= 4 && c.slot == 'dinner').length;
  rule(planned / n, .60, weeknight / n >= .5, () => Persona('strategist', 'The Weeknight Strategist',
      'Planned it, cooked it. Week: handled.', '${pct(planned, d.n)} cooks were planned', ['carrot', 'red_onion', 'egg']));
  final quick = d.cooks.where((c) => c.minutes <= 30).length;
  rule(quick / n, .60, true, () => Persona('chapchap', 'The Speedrunner', 'In and out in thirty. No notes.',
      '${pct(quick, d.n)} cooks were under 30 min', ['egg', 'spring_onion', 'chilli']));
  final wkend = d.cooks.where((c) => c.c.at.weekday >= 6).toList();
  rule(wkend.length / n, .50, median([for (final c in wkend) c.minutes]) >= 60, () => Persona('slowburner', 'The Sunday Slow-Burner',
      'Weekends are for the long simmer. Low and slow.', '${pct(wkend.length, d.n)} cooks were on the weekend', ['beef_cubes', 'potato', 'rosemary']));
  final first = d.cooks.where((c) => c.firstTime).length;
  final cuis = {for (final c in d.cooks) if (c.r?.cuisine != null) c.r!.cuisine!.toLowerCase()}.length;
  rule(first / n, .60, cuis >= (y ? 6 : 3), () => Persona('explorer', 'The Explorer', 'New dish, new place, every time.',
      '${pct(first, d.n)} cooks were dishes you\'d never made', ['star_anise', 'lemongrass', 'chilli']));
  final saves = d.saves.length;
  if (saves > 0) {
    rule(1 - n / saves, .50, saves >= (y ? 40 : 4), () => Persona('collector', 'The Collector', 'Big saver energy. Now cook one.',
        'You saved $saves and cooked ${d.n}', ['tomato', 'basil', 'mushroom']));
  }
  final slots = s.plan.where((m) => d.p.contains(m.day)).toList();
  final lo = slots.where((m) => m.leftover).length;
  rule(slots.isEmpty ? 0 : lo / slots.length, .30, true, () => Persona('alchemist', 'The Leftover Alchemist',
      'Nothing wasted. Yesterday\'s pot, today\'s lunch.', '$lo of ${slots.length} planned meals were leftovers', ['white_rice', 'egg', 'spring_onion']));
  rule(d.rescued.length >= (y ? 25 : 3) ? 1 : 0, .5, true, () => Persona('alchemist', 'The Leftover Alchemist',
      'Nothing wasted. Clean work.', 'You used up ${d.rescued.length} things before they turned', ['tomato', 'spinach', 'carrot']));
  final allBought = d.bought.values.fold(0, (a, b) => a + b);
  final mm = d.bought['Mama mboga'] ?? 0;
  var produce = 0, allIng = 0;
  for (final c in d.cooks) {
    for (final (k, cat) in {...?c.r?.ings}) {
      if (staples.contains(k)) continue;
      allIng++;
      if (cat == 'veg' || cat == 'fruit' || cat == 'herb') produce++;
    }
  }
  rule(allBought == 0 ? 0 : mm / allBought, .60, allBought >= 3 && allIng > 0 && produce / allIng >= .40, () => Persona('mboga',
      'The Market Regular', 'Market fresh, straight to the pan.', '${pct(mm, allBought)} things came from mama mboga',
      ['sukuma_wiki', 'tomato', 'dhania']));
  final night = d.cooks.where((c) => c.c.at.hour >= 21).length;
  rule(night / n, .40, true, () => Persona('night', 'The Night-Shift Cook', 'The stove runs late. Supper on your own clock.',
      '${pct(night, d.n)} cooks finished after 9pm', ['garlic', 'chilli', 'egg_noodles']));
  final ke = d.cooks.where((c) => isNyumbani(c.r?.cuisine)).length;
  rule(ke / n, .60, true, () => Persona('nyumbani', 'The Home Classic', 'Home food, done right. Nothing beats it.',
      '${pct(ke, d.n)} cooks were Kenyan or East African', ['sukuma_wiki', 'maize_flour', 'tomato']));

  if (cand.isEmpty) {
    return Persona('steady', 'The Steady Hand', 'Something good, most days. That\'s the whole trick.',
        '${d.n} cooks across ${d.daysCooked} days', ['red_onion', 'tomato', 'garlic']);
  }
  cand.sort((a, b) => b.$1.compareTo(a.$1)); // stable: ties keep table order
  return cand.first.$2;
}

/// One thing to cook next: an uncooked save that uses what you already have
/// (use-soon first), oldest save breaking ties.
(WRecipe, String?)? suggest(Snapshot s, Map<String, DateTime> firstCook, DateTime end) {
  final pool = s.recipes.values.where((r) => firstCook[r.id] == null && r.saved.isBefore(end)).toList();
  if (pool.isEmpty) return null;
  final soon = s.useSoon.toSet(), have = s.pantry.toSet();
  double score(WRecipe r) {
    var v = 0.0;
    for (final (k, _) in r.ings) {
      if (soon.contains(k)) v += 3;
      if (have.contains(k)) v += 1;
    }
    return v;
  }

  pool.sort((a, b) {
    final x = score(b).compareTo(score(a));
    return x != 0 ? x : a.saved.compareTo(b.saved);
  });
  final r = pool.first;
  String? item;
  for (final (k, _) in r.ings) {
    if (soon.contains(k)) {
      item = k;
      break;
    }
  }
  item ??= r.ings.map((e) => e.$1).where((k) => have.contains(k) && !staples.contains(k)).firstOrNull;
  return (r, item);
}

/// Permanent firsts and milestones crossed in this period (Apple Replay style; no daily streaks).
List<Milestone> milestones(Snapshot s, Period p, DateTime end) {
  final out = <Milestone>[];
  final before = s.sorted.where((c) => c.at.isBefore(p.from)).length;
  final upto = s.sorted.where((c) => c.at.isBefore(end)).length;
  for (final m in const [1, 10, 25, 50, 100, 250, 500]) {
    if (before < m && upto >= m) out.add(Milestone(m == 1 ? 'Your first cook' : 'Your ${m}th cook'));
  }
  final five = s.sorted.where((c) => c.rating == 5).toList();
  if (five.isNotEmpty && p.contains(five.first.at)) out.add(Milestone('First 5-star dish'));
  final cuis = <String>{};
  for (final c in s.sorted.where((c) => c.at.isBefore(end))) {
    final cu = s.recipes[c.recipeId]?.cuisine?.toLowerCase();
    if (cu == null || !cuis.add(cu)) continue;
    if (cuis.length == 5 && p.contains(c.at)) out.add(Milestone('5 cuisines cooked'));
  }
  final rescue = s.events.where((e) => e.type == 'pantry_out' && e.data['soon'] == true && e.data['why'] == 'used').toList();
  if (rescue.isNotEmpty && p.contains(rescue.first.at)) out.add(Milestone('First rescue before it turned'));
  return out;
}
