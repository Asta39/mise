import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/oops.dart';
import '../data/app_state.dart';
import '../data/events.dart';
import '../data/settings.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../extract/pipeline.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;

/// "I cooked this": snap or pick a photo of the dish, Mise works out what it is,
/// matches it to a saved or planned recipe, and logs it in the diary. A dish you
/// never saved becomes a small card of its own (your photo as the cover), so it
/// still counts in the diary and in Wrapped.
/// [camera]: skip the choice and open the camera (the home-screen widget's button).
/// [slot]: which meal it was (breakfast, lunch, dinner, snack); guessed from the time if not given.
Future<void> logDishPhoto(BuildContext context, {bool camera = false, String? slot}) =>
    showMiseSheet(context, top: 90, (ctx) => _LogPhoto(camera: camera, slot: slot));

class _LogPhoto extends StatefulWidget {
  const _LogPhoto({this.camera = false, this.slot});
  final bool camera;
  final String? slot;
  @override
  State<_LogPhoto> createState() => _LogPhotoState();
}

enum _Step { choose, looking, result, notFood }

class _LogPhotoState extends State<_LogPhoto> {
  _Step step = _Step.choose;
  String? photo, waiting, error;
  Map<String, dynamic>? seen;
  SavedRecipe? match;
  bool useMatch = true;
  int rating = 0;
  bool busy = false;
  final name = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.camera) WidgetsBinding.instance.addPostFrameCallback((_) => _get(true));
  }

  Future<void> _get(bool camera) async {
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    final out = await app.newPhotoPath();
    String? p;
    try {
      if (camera) {
        final raw = '$out.raw.jpg';
        if (await Native.takePhoto(raw)) {
          p = await Native.shrink(raw, out); // upright, ≤1600 px
          try {
            File(raw).deleteSync();
          } catch (_) {}
        }
      } else {
        p = await Native.pickImage(out);
      }
    } on PlatformException catch (e) {
      if (mounted) toast(context, friendly(e.message ?? 'camera not available').line);
    }
    if (p == null || !mounted) return;
    setState(() {
      photo = p;
      step = _Step.looking;
      error = null;
    });
    _look();
  }

  String _prompt() {
    final now = DateTime.now();
    final plan = <String>[];
    for (var k = -2; k <= 0; k++) {
      final d = today().add(Duration(days: k));
      for (final s in slots) {
        final m = app.meal(d, s);
        final r = m == null ? null : app.recipe(m.recipeId);
        if (r != null) plan.add('- ${k == 0 ? 'today' : (k == -1 ? 'yesterday' : '2 days ago')} $s: id=${r.id} | ${r.title}');
      }
    }
    return '''This is a photo of a dish someone just cooked at home (Nairobi, Kenya). It is ${weekdays[now.weekday - 1]} ${now.hour}:${now.minute.toString().padLeft(2, '0')}.
1. Name the dish plainly, the way a cook would (e.g. "Sukuma wiki with eggs", "Beef pilau").
2. List the main ingredients you can see or would clearly be in it (max 10, short lowercase English names).
3. If it clearly is one of the user's saved recipes below, give that id in match_id; prefer a recipe planned for today or yesterday when it fits. Otherwise null. Never guess an id that doesn't fit.
4. One short, warm, slightly witty line about it (English, no emojis).
If the photo is not food, set dish to "".
Reply with ONLY this JSON: {"dish":"","cuisine":"","ingredients":[],"minutes":null,"match_id":null,"confidence":0.0,"line":""}

PLANNED:
${plan.isEmpty ? '(nothing planned)' : plan.join('\n')}

SAVED RECIPES:
${app.recipes.map((r) => '- id=${r.id} | ${r.title}').join('\n')}''';
  }

  Future<void> _look() async {
    try {
      final j = await Groq.visionJson(_prompt(), File(photo!), onWait: (w) => mounted ? setState(() => waiting = w) : null);
      if (!mounted) return;
      final dish = '${j['dish'] ?? ''}'.trim();
      if (dish.isEmpty) {
        setState(() => step = _Step.notFood);
        return;
      }
      final m = app.recipe('${j['match_id'] ?? ''}');
      HapticFeedback.mediumImpact();
      setState(() {
        seen = j;
        match = m;
        useMatch = m != null;
        name.text = dish;
        step = _Step.result;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is HttpException ? e.message : '$e'.replaceFirst('FormatException: ', '');
          step = _Step.notFood;
        });
      }
    }
  }

  /// A dish you never saved: a small card from what Mise saw, your photo as its cover.
  Future<String> _newCard() async {
    final root = await Store.root();
    final dir = Directory('${root.path}/${DateTime.now().millisecondsSinceEpoch}')..createSync(recursive: true);
    final j = seen!;
    final ings = [
      for (final n in (j['ingredients'] as List? ?? const []).map((e) => '$e'))
        {
          'group': null, 'name': n, 'original_name': n, 'prep': null, 'metric_qty': null, 'metric_unit': null,
          'original_qty': null, 'original_unit': null, 'to_taste': false, 'optional': false, 'estimated': true,
          'source': 'inferred', 'art_key': Art.keyForText(n), 'category': Art.catOf(Art.keyForText(n)),
        }
    ];
    final title = name.text.trim().isEmpty ? '${j['dish']}' : name.text.trim();
    final card = {
      'is_recipe': true,
      'title': title,
      'summary': j['line'] ?? 'Cooked at home.',
      'cuisine': (j['cuisine'] as String?)?.isEmpty == true ? null : j['cuisine'],
      'course': 'main',
      'servings': null,
      'prep_minutes': null,
      'cook_minutes': null,
      'total_minutes': j['minutes'] is num ? j['minutes'] : null,
      'difficulty': null,
      'ingredients': ings,
      'steps': [],
      'equipment': [], 'tips': [], 'tags': ['from photo'], 'dietary': [],
      'kenya_notes': [], 'confidence': (j['confidence'] as num?)?.toDouble() ?? .5, 'missing': [],
    };
    File(photo!).copySync('${dir.path}/thumb.jpg');
    File('${dir.path}/recipe.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(card));
    File('${dir.path}/meta.json').writeAsStringSync(jsonEncode({'extractor_key': 'Cooked photo', 'title': title}));
    await app.reloadRecipes();
    return dir.path.split('/').last;
  }

  Future<void> _log() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final id = useMatch && match != null ? match!.id : await _newCard();
      Events.log('photo_log', {'id': id, 'matched': useMatch && match != null, 'conf': seen?['confidence']});
      final now = DateTime.now();
      final slot = widget.slot ?? (now.hour < 11 ? 'breakfast' : now.hour < 16 ? 'lunch' : now.hour < 22 ? 'dinner' : 'snack');
      app.logCooked(id, rating: rating, photo: photo, slot: slot, how: 'photo');
      HapticFeedback.heavyImpact();
      if (!mounted) return;
      final title = app.recipe(id)?.title ?? 'it';
      Navigator.of(context).pop();
      toast(context, 'Logged $title. Nice work.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kb = keyboardInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + kb),
      child: switch (step) {
        _Step.choose => _choose(),
        _Step.looking => _looking(),
        _Step.result => _result(),
        _Step.notFood => _notFood(),
      },
    );
  }

  Widget _choose() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 30),
        const Center(child: Mascot(size: 210, mood: Mood.happy)),
        const SizedBox(height: 6),
        Center(child: Text('What did you cook?', style: ts(32, w: FontWeight.w300, ls: -.015))),
        const SizedBox(height: 4),
        Center(child: Text('Show me the plate. I\'ll work out the rest.', style: ts(16, c: C.ink2))),
        const SizedBox(height: 34),
        Row(children: [
          Expanded(child: _bigBtn(Icons.photo_camera_outlined, 'Take a photo', C.peach, () => _get(true))),
          const SizedBox(width: 10),
          Expanded(child: _bigBtn(Icons.photo_library_outlined, 'From gallery', C.powder, () => _get(false))),
        ]),
        const SizedBox(height: 18),
        Text('Mise matches it to your saved or planned recipes. Something new gets its own card, with your photo as the cover.',
            style: ts(13, c: C.ink3, h: 1.4)),
      ]);

  Widget _bigBtn(IconData i, String t, Color c, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          height: 150,
          padding: const EdgeInsets.all(16),
          decoration: ShapeDecoration(color: c, shape: squircle(26)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Icon(i, size: 30, color: C.ink),
            Text(t, style: ts(17, w: FontWeight.w500)),
          ]),
        ),
      );

  Widget _photo({double h = 260}) => SizedBox(
        height: h,
        width: double.infinity,
        child: ClipRSuperellipse(borderRadius: BorderRadius.circular(28),
          child: Image.file(File(photo!), fit: BoxFit.cover, cacheWidth: 1000),
        ),
      );

  Widget _looking() => Column(children: [
        _photo(),
        const SizedBox(height: 22),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Mascot(size: 62, mood: Mood.think, tappable: false),
          const SizedBox(width: 12),
          Text(waiting ?? 'Having a good look…', style: ts(16, c: C.ink2)),
        ]),
      ]);

  Widget _notFood() => error != null
      ? Column(children: [
          if (photo != null) _photo(h: 200),
          const SizedBox(height: 18),
          OopsCard(friendly(error), onRetry: () => setState(() {
                error = null;
                step = _Step.choose;
              })),
        ])
      : Column(children: [
        if (photo != null) _photo(h: 200),
        const SizedBox(height: 18),
        const Mascot(size: 90, mood: Mood.oops),
        const SizedBox(height: 8),
        Text("That doesn't look like food to me.", textAlign: TextAlign.center, style: ts(17, w: FontWeight.w500)),
        const SizedBox(height: 4),
        Text('Try another photo, a little closer to the plate.', style: ts(14, c: C.ink2)),
        const SizedBox(height: 18),
        BlackPill('Try again', onTap: () => setState(() => step = _Step.choose)),
      ]);

  Widget _result() {
    final j = seen!;
    final ings = (j['ingredients'] as List? ?? const []).map((e) => '$e').take(9).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Stack(children: [
        _photo(h: 220),
        Positioned(right: 10, bottom: -4, child: const Mascot(size: 70, mood: Mood.happy)),
      ]),
      const SizedBox(height: 16),
      const Eyebrow('Looks like'),
      TextField(
        controller: name,
        style: ts(26, w: FontWeight.w400, ls: -.01),
        decoration: const InputDecoration(border: InputBorder.none, isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 4)),
      ),
      if ('${j['line'] ?? ''}'.isNotEmpty) Text('${j['line']}', style: ts(14.5, c: C.ink2, h: 1.4)),
      const SizedBox(height: 10),
      Wrap(children: [for (final n in ings) Image.asset(Art.pathFor(Art.keyForText(n), 'other'), width: 40, height: 40)]),
      if (match != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: ShapeDecoration(color: C.sunken, shape: squircle(22)),
          child: Column(children: [
            _choice(true, Row(children: [
              SizedBox(width: 44, height: 52, child: RecipeCover(match, radius: 12, cache: 160)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Your saved recipe', style: ts(12, c: C.ink3)),
                  Text(match!.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, w: FontWeight.w500)),
                ]),
              ),
            ])),
            _choice(false, Row(children: [
              const SizedBox(width: 44, height: 40, child: Icon(Icons.add_photo_alternate_outlined, size: 22)),
              const SizedBox(width: 10),
              Expanded(child: Text('Something new: give it its own card', style: ts(15, w: FontWeight.w500))),
            ])),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      Row(children: [
        Text('How was it?', style: ts(15, c: C.ink2)),
        const Spacer(),
        for (var k = 1; k <= 5; k++)
          GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => rating = k);
            },
            child: Icon(k <= rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 32, color: k <= rating ? C.saffron : C.line),
          ),
      ]),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: BlackPill(busy ? 'Logging…' : 'Log it', icon: Icons.check_rounded, onTap: busy ? null : _log),
      ),
    ]);
  }

  Widget _choice(bool v, Widget child) => Pressable(
        onTap: () => setState(() => useMatch = v),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
          decoration: ShapeDecoration(color: useMatch == v ? C.surface : Colors.transparent, shape: squircle(16)),
          child: Row(children: [
            Expanded(child: child),
            Icon(useMatch == v ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 20, color: useMatch == v ? C.ink : C.ink3),
          ]),
        ),
      );
}
