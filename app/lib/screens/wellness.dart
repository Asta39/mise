import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../data/events.dart';
import '../data/settings.dart';
import '../data/wellness.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../extract/nutrition.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../ui/charts.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import '../wrapped/wrapped_insights.dart' show TickGauge;
import 'grocery.dart' show toast;
import 'log_photo.dart';
import 'barcode.dart';
import 'money.dart' show numberField;
import 'recipe_screen.dart';
import '../ui/ate_sheet.dart' show cap, hm;

/// Wellness: what the meals you log in Mise add up to, against targets from
/// your body, and what to add or cut. Judged per meal, because Mise only sees
/// what you log.
class WellnessScreen extends StatefulWidget {
  const WellnessScreen({super.key});
  @override
  State<WellnessScreen> createState() => _WellnessScreenState();
}

class _WellnessScreenState extends State<WellnessScreen> {
  DateTime day = today();
  int estimating = 0, estimated = 0;
  bool asking = false;
  List<Map>? review;

  @override
  void initState() {
    super.initState();
    Events.log('wellness_open');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (app.body == null && mounted) bodySheet(context);
      _fill();
    });
  }

  /// Meals cooked in the last 14 days whose recipe has no nutrition, or no
  /// vitamins and minerals yet: estimate them once, one at a time.
  Future<void> _fill() async {
    if (Settings.key.isEmpty) return;
    final since = today().subtract(const Duration(days: 14));
    final need = <SavedRecipe>{
      for (final c in app.log)
        if (c.date.isAfter(since))
          if (app.recipe(c.recipeId) case final r? when !Nutrition.hasMicros(r) && r.ingredients.isNotEmpty) r
    }.toList();
    if (need.isEmpty) return;
    setState(() => estimating = need.length);
    for (final r in need) {
      try {
        await Nutrition.estimate(r);
      } catch (_) {}
      if (!mounted) return;
      setState(() => estimated++);
    }
    if (mounted) setState(() => estimating = 0);
    app.changed();
  }

  Future<void> _ask(Body b, Targets t, Map<String, double> avg, int n) async {
    if (asking) return;
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    setState(() => asking = true);
    final since = today().subtract(const Duration(days: 14));
    final titles = <String, int>{};
    for (final m in app.mealsBetween(since, today().add(const Duration(days: 1)))) {
      titles[m.title] = (titles[m.title] ?? 0) + 1;
    }
    try {
      final j = await Groq.json(
        system: 'You are a friendly, practical nutrition coach for a home cook in Kenya. You get their body profile, daily targets, '
            'the average nutrition PER LOGGED MEAL over 14 days (compare each to a third of the daily target), and the dishes they cooked. '
            'They only log some meals, so never say they ate too little in a day. Give at most 4 cards. kind: add (eat more of something), '
            'cut (eat less of something), swap (replace one thing with another). Use foods easy to get in Kenya. '
            'Title under 6 words, body under 30 words, specific to their dishes where you can. No diagnosis, no supplements, no medical claims.',
        user: jsonEncode({
          'profile': {'sex': b.sex, 'age': b.age, 'height_cm': b.heightCm, 'weight_kg': b.weightKg, 'activity': b.activity, 'goal': b.goal},
          'daily_targets': {for (final x in nutrients) x.key: t.of(x.key).round()},
          'per_meal_average': {for (final e in avg.entries) if (!e.value.isNaN) e.key: double.parse(e.value.toStringAsFixed(1))},
          'meals_logged': n,
          'dishes': titles,
        }),
        schema: {
          'type': 'object',
          'additionalProperties': false,
          'required': ['cards'],
          'properties': {
            'cards': {
              'type': 'array',
              'items': {
                'type': 'object',
                'additionalProperties': false,
                'required': ['kind', 'title', 'body'],
                'properties': {
                  'kind': {'type': 'string', 'enum': ['add', 'cut', 'swap']},
                  'title': {'type': 'string'},
                  'body': {'type': 'string'},
                },
              },
            },
          },
        },
        name: 'wellness_review',
      );
      Events.log('wellness_review');
      if (mounted) setState(() => review = (j['cards'] as List).cast<Map>().take(4).toList());
    } catch (_) {
      if (mounted) toast(context, 'Couldn\'t get a review. Try again?');
    } finally {
      if (mounted) setState(() => asking = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: barStyle(C.dark),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: C.canvas,
          body: ListenableBuilder(
            listenable: app,
            builder: (context, _) {
              final b = app.body;
              return PhoneCanvas(
                child: Stack(children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(20, 52, 20, 70),
                    children: [
                      Row(children: [
                        IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop()),
                        const Spacer(),
                        IconBtn(icon: Icons.qr_code_scanner_rounded, onTap: () => scanProduct(context)),
                        IconBtn(icon: Icons.add_a_photo_outlined, onTap: () => logDishPhoto(context)),
                        IconBtn(icon: Icons.person_outline_rounded, onTap: () => bodySheet(context)),
                      ]),
                      Text('Wellness', style: ts(40, w: FontWeight.w300, ls: -.02)),
                      if (b == null) ..._setup() else ..._page(b),
                      const SizedBox(height: 26),
                      Text('Estimates from your recipes and what you log. Not medical advice.',
                          textAlign: TextAlign.center, style: ts(12.5, c: C.ink3)),
                    ],
                  ),
                  const StatusScrim(),
                ]),
              );
            },
          ),
        ),
      );

  List<Widget> _setup() => [
        const SizedBox(height: 30),
        const Center(child: Mascot(size: 170, mood: Mood.happy)),
        const SizedBox(height: 8),
        Center(child: Text('Tell Mise about you', style: ts(24, w: FontWeight.w400))),
        const SizedBox(height: 6),
        Text('Your age, height, weight and how active you are set your daily targets. It all stays on this phone.',
            textAlign: TextAlign.center, style: ts(15, c: C.ink2, h: 1.4)),
        const SizedBox(height: 20),
        BlackPill('Set up', onTap: () => bodySheet(context)),
      ];

  List<Widget> _page(Body b) {
    final t = targetsFor(b);
    final now = DateTime.now();
    final since = today().subtract(const Duration(days: 13));
    final recent = app.mealsBetween(since, now.add(const Duration(minutes: 1)));
    final known = recent.where((m) => m.known).length;
    final avg = perMeal(recent);
    final low = lacking(avg, t);
    final high = tooMuch(avg, t);
    final dayMeals = app.mealsBetween(day, day.add(const Duration(days: 1)));
    final daySum = sumOf(dayMeals);
    final perServing = <String, Map<String, dynamic>>{
      for (final r in app.recipes)
        if (Nutrition.cached(r) case final n? when n['kcal'] is num) r.id: n
    };
    final best = bestFor(low, perServing, t);
    final unknown = recent.where((m) => !m.known).length;

    return [
      Text(
        recent.isEmpty
            ? 'Log a meal to start'
            : 'From $known logged meal${known == 1 ? '' : 's'} in the last 2 weeks${unknown > 0 ? ' · $unknown not estimated' : ''}',
        style: ts(15, c: C.ink2),
      ),
      if (estimating > 0) ...[
        const SizedBox(height: 10),
        Row(children: [
          SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.6, color: C.saffron)),
          const SizedBox(width: 10),
          Text('Working out vitamins and minerals · $estimated of $estimating', style: ts(13, c: C.ink2)),
        ]),
      ] else if (Settings.key.isEmpty && unknown > 0) ...[
        const SizedBox(height: 6),
        Text('Add your Groq key in Settings to estimate the rest.', style: ts(13, c: C.ink3)),
      ],
      const SizedBox(height: 16),
      _today(t, daySum, dayMeals.length),
      const SizedBox(height: 10),
      _week(t),
      const SizedBox(height: 10),
      _dayMeals(),
      const SizedBox(height: 10),
      _water(b),
      if (known > 0) ...[
        const SizedBox(height: 26),
        const Eyebrow('Your meals, on average'),
        const SizedBox(height: 10),
        _averages(avg, t),
        const SizedBox(height: 12),
        _micros(avg, t),
        const SizedBox(height: 12),
        if (low.isEmpty && high.isEmpty) _balanced() else ...[
          if (low.isNotEmpty) _low(low, perServing),
          if (low.isNotEmpty && high.isNotEmpty) const SizedBox(height: 12),
          if (high.isNotEmpty) _high(high),
        ],
        if (best.isNotEmpty) ...[
          const SizedBox(height: 26),
          const Eyebrow('Good for you next'),
          const SizedBox(height: 10),
          _best(best, low),
        ],
        const SizedBox(height: 26),
        const Eyebrow('Tips'),
        const SizedBox(height: 10),
        _tips(tipsFrom(low, high, b, known)),
        const SizedBox(height: 12),
        _review(b, t, avg, known),
      ],
      const SizedBox(height: 26),
      const Eyebrow('You'),
      const SizedBox(height: 10),
      _weight(b, t),
    ];
  }

  // ---------------- today: black tick-gauge card ----------------

  Widget _today(Targets t, Map<String, double> s, int n) {
    const fg = Color(0xFFF6F5F1);
    final kcal = s['kcal']!;
    final isToday = day == today();
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
      decoration: ShapeDecoration(color: const Color(0xFF121212), shape: squircle(30)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow(isToday ? 'Today' : '${weekdays[day.weekday - 1]} ${day.day} ${months[day.month - 1].substring(0, 3)}', color: fg.withValues(alpha: .5)),
              const SizedBox(height: 6),
              Text.rich(TextSpan(children: [
                TextSpan(text: '${(kcal / 10).round() * 10}', style: ts(46, w: FontWeight.w200, c: fg, h: 1, tab: true)),
                TextSpan(text: '  of ${t.kcal.round()} kcal', style: ts(15, c: fg.withValues(alpha: .6))),
              ])),
              const SizedBox(height: 6),
              Text(n == 0 ? 'Nothing logged yet' : 'from $n logged meal${n == 1 ? '' : 's'}', style: ts(13, c: fg.withValues(alpha: .6))),
            ]),
          ),
          SizedBox(width: 110, height: 66, child: CustomPaint(painter: TickGauge((kcal / t.kcal).clamp(0.0, 1.0), kcal > t.kcal ? C.saffron : fg))),
        ]),
        const SizedBox(height: 12),
        DotRow(label: 'Protein', ratio: s['protein_g']! / t.protein, value: '${s['protein_g']!.round()} / ${t.protein.round()} g', color: const Color(0xFFD3E9CF)),
        DotRow(label: 'Carbs', ratio: s['carbs_g']! / t.carbs, value: '${s['carbs_g']!.round()} / ${t.carbs.round()} g', color: const Color(0xFFF6E7A1)),
        DotRow(label: 'Fat', ratio: s['fat_g']! / t.fatMax, value: '${s['fat_g']!.round()} / ${t.fatMax.round()} g', color: const Color(0xFFF7D9C4)),
        const SizedBox(height: 4),
        Text(
          'Fibre ${s['fibre_g']!.round()} of ${t.fibre.round()} g  ·  Sugar ${s['sugar_g']!.round()} g  ·  Salt ${s['salt_g']!.toStringAsFixed(1)} of 5 g',
          style: ts(12.5, c: fg.withValues(alpha: .6)),
        ),
      ]),
    );
  }

  // ---------------- this week ----------------

  Widget _week(Targets t) {
    final mon = today().subtract(Duration(days: today().weekday - 1));
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(26)),
      child: Row(children: [
        for (var k = 0; k < 7; k++)
          Expanded(
            child: Builder(builder: (_) {
              final d = mon.add(Duration(days: k));
              final kcal = sumOf(app.mealsBetween(d, d.add(const Duration(days: 1))))['kcal']!;
              final r = (kcal / t.kcal).clamp(0.0, 1.25);
              final sel = d == day, future = d.isAfter(today());
              return Pressable(
                onTap: future
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() => day = d);
                      },
                child: Column(children: [
                  SizedBox(
                    height: 64,
                    width: 22,
                    child: Stack(alignment: Alignment.bottomCenter, children: [
                      Container(decoration: BoxDecoration(color: C.ink.withValues(alpha: .07), borderRadius: BorderRadius.circular(8))),
                      FractionallySizedBox(
                        heightFactor: r / 1.25,
                        child: Container(
                          decoration: BoxDecoration(color: kcal > t.kcal ? C.saffron : (sel ? C.ink : C.ink.withValues(alpha: .55)), borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: 28,
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    decoration: ShapeDecoration(color: sel ? C.ink : Colors.transparent, shape: const StadiumBorder()),
                    child: Text('MTWTFSS'[k], textAlign: TextAlign.center, style: ts(11.5, w: FontWeight.w500, c: sel ? C.onInk : (future ? C.ink3 : C.ink2))),
                  ),
                ]),
              );
            }),
          ),
      ]),
    );
  }

  // ---------------- meals on the chosen day ----------------

  Widget _dayMeals() {
    final entries = app.log.where((c) => !c.date.isBefore(day) && c.date.isBefore(day.add(const Duration(days: 1)))).toList();
    final snacks = app.snacks.where((s) {
      final t = DateTime.fromMillisecondsSinceEpoch(s['t'] as int);
      return !t.isBefore(day) && t.isBefore(day.add(const Duration(days: 1)));
    }).toList();
    if (entries.isEmpty && snacks.isEmpty) {
      return Pressable(
        onTap: () => logDishPhoto(context),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: ShapeDecoration(color: C.sunken, shape: squircle(22)),
          child: Row(children: [
            const Ico(Icons.add_a_photo_outlined, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Text('Nothing logged ${day == today() ? 'today' : 'that day'}. Snap your meal?', style: ts(14.5))),
            const Ico(Icons.arrow_forward_rounded, size: 20),
          ]),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
      child: Column(children: [
        for (final c in entries)
          Builder(builder: (_) {
            final r = app.recipe(c.recipeId);
            final n = r == null ? null : Nutrition.cached(r);
            final kcal = n?['kcal'] is num ? ((n!['kcal'] as num) * c.servings / 10).round() * 10 : null;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Pressable(
                  onTap: r == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(r))),
                  child: SizedBox(width: 48, height: 48, child: RecipeCover(r, radius: 14, cache: 160)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r?.title ?? 'A meal', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                    Text([if (c.slot != null) cap(c.slot!), hm(c.date), kcal == null ? 'not estimated yet' : '$kcal kcal'].join(' · '), style: ts(12.5, c: C.ink3)),
                  ]),
                ),
                for (final v in const [.5, 1.0, 1.5, 2.0])
                  Pressable(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      app.setServings(c, v);
                    },
                    child: Container(
                      width: 34,
                      height: 30,
                      margin: const EdgeInsets.only(left: 4),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(color: c.servings == v ? C.ink : C.sunken, shape: const StadiumBorder()),
                      child: Text(v == .5 ? '½' : v == 1.5 ? '1½' : '${v.round()}',
                          style: ts(12.5, w: FontWeight.w500, c: c.servings == v ? C.onInk : C.ink2)),
                    ),
                  ),
              ]),
            );
          }),
        for (final s in snacks)
          Pressable(
            onLongPress: () {
              HapticFeedback.mediumImpact();
              app.removeSnackAt(s['t'] as int);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: ShapeDecoration(color: C.sunken, shape: squircle(14)),
                  child: Center(child: Ico(Icons.qr_code_2_rounded, size: 22, color: C.ink2)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500)),
                    Text(
                      [
                        if (s['slot'] != null) cap('${s['slot']}'),
                        hm(DateTime.fromMillisecondsSinceEpoch(s['t'] as int)),
                        if ((s['n'] as Map?)?['kcal'] is num) '${(((s['n'] as Map)['kcal'] as num) * ((s['sv'] as num?) ?? 1)).round()} kcal' else 'no nutrition data',
                      ].join(' · '),
                      style: ts(12.5, c: C.ink3),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(snacks.isEmpty ? 'Tap how many portions you ate.' : 'Tap how many portions you ate. Hold a scanned item to remove it.', style: ts(12, c: C.ink3)),
        ),
      ]),
    );
  }

  // ---------------- water ----------------

  Widget _water(Body b) {
    final goal = waterGlasses(b), n = app.waterOn(day);
    final mon = today().subtract(Duration(days: today().weekday - 1));
    Widget btn(IconData i, int by) => Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            app.addWater(day, by);
          },
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(shape: BoxShape.circle, color: by > 0 ? C.onCream : Colors.transparent, border: Border.all(color: C.onCream.withValues(alpha: .25), width: 1.2)),
            child: Icon(i, size: 20, color: by > 0 ? const Color(0xFFF6F5F1) : C.onCream),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      decoration: ShapeDecoration(color: C.powder, shape: squircle(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Water${day == today() ? ' today' : ''}', style: ts(13, c: C.onCream.withValues(alpha: .65))),
              Text.rich(TextSpan(children: [
                TextSpan(text: '$n', style: ts(34, w: FontWeight.w300, h: 1.05, c: C.onCream, tab: true)),
                TextSpan(text: ' of $goal glasses · ${(n * .25).toStringAsFixed(n % 4 == 0 ? 0 : 2).replaceFirst(RegExp(r'0\$'), '')} L', style: ts(14, c: C.onCream.withValues(alpha: .7))),
              ])),
            ]),
          ),
          btn(Icons.remove_rounded, -1),
          const SizedBox(width: 8),
          btn(Icons.add_rounded, 1),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 5, runSpacing: 5, children: [
          for (var i = 0; i < (n > goal ? n : goal); i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 28,
              decoration: ShapeDecoration(
                color: i < n ? C.onCream : C.onCream.withValues(alpha: .10),
                shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(4), bottom: Radius.circular(8))),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          for (var k = 0; k < 7; k++)
            Expanded(
              child: Builder(builder: (_) {
                final d = mon.add(Duration(days: k));
                final r = (app.waterOn(d) / goal).clamp(0.0, 1.0);
                return Column(children: [
                  Icon(r >= 1 ? Icons.water_drop_rounded : Icons.water_drop_outlined, size: 16, color: C.onCream.withValues(alpha: d.isAfter(today()) ? .2 : .35 + r * .65)),
                  Text('MTWTFSS'[k], style: ts(10, c: C.onCream.withValues(alpha: .55))),
                ]);
              }),
            ),
        ]),
      ]),
    );
  }

  // ---------------- averages ----------------

  Widget _averages(Map<String, double> avg, Targets t) {
    Widget row(String k, {bool under = false}) {
      final a = avg[k]!;
      final line = t.of(k) / 3;
      final r = a / line;
      final n = nutrient(k);
      final hot = under ? r > 1.1 : r < .8;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          SizedBox(width: 74, child: Text(n.label, style: ts(14))),
          Expanded(child: LineBar(ratio: r, color: hot ? C.saffron : C.ink)),
          const SizedBox(width: 12),
          SizedBox(
            width: 92,
            child: Text('${_fmt(a)} / ${_fmt(line)} ${n.unit}', textAlign: TextAlign.right, style: ts(12.5, c: C.ink2, tab: true)),
          ),
        ]),
      );
    }

    final kcal = avg['kcal']!, share = kcal / t.kcal;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          'A meal is ${(kcal / 10).round() * 10} kcal on average, ${share > .45 ? 'about half' : share > .38 ? 'a bit over a third' : share > .28 ? 'about a third' : 'under a third'} of your day.',
          style: ts(16, w: FontWeight.w500, h: 1.3),
        ),
        const SizedBox(height: 4),
        Text('Each line marks a third of your daily target.', style: ts(12.5, c: C.ink3)),
        const SizedBox(height: 8),
        row('kcal', under: true),
        row('protein_g'),
        row('fibre_g'),
        row('fat_g', under: true),
        row('sugar_g', under: true),
        row('salt_g', under: true),
      ]),
    );
  }

  Widget _micros(Map<String, double> avg, Targets t) {
    final have = nutrients.where((n) => n.micro && !(avg[n.key]?.isNaN ?? true)).toList();
    if (have.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: ShapeDecoration(color: C.butter, shape: squircle(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Vitamins and minerals', style: ts(13, c: C.onCream.withValues(alpha: .7))),
        const SizedBox(height: 4),
        Text('Share of a meal\'s part of your day', style: ts(12, c: C.onCream.withValues(alpha: .5))),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 8,
          childAspectRatio: 1.3,
          children: [
            for (final n in have)
              Builder(builder: (_) {
                final pct = (avg[n.key]! / (t.of(n.key) / 3) * 100).round();
                final dots = (pct / 25).round().clamp(0, 4);
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$pct%', style: ts(22, w: FontWeight.w300, c: C.onCream, h: 1, tab: true)),
                  const SizedBox(height: 4),
                  Row(children: [
                    for (var i = 0; i < 4; i++)
                      Container(
                        width: 9,
                        height: 9,
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: i < dots ? C.onCream : C.onCream.withValues(alpha: .15)),
                      ),
                  ]),
                  const SizedBox(height: 4),
                  Text(n.label.replaceFirst('Vitamin ', 'Vit '), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, c: C.onCream.withValues(alpha: .75))),
                ]);
              }),
          ],
        ),
      ]),
    );
  }

  Widget _foodChip(String f, Color fg) {
    final k = Art.keyForText(f);
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
      decoration: ShapeDecoration(color: Colors.white.withValues(alpha: .55), shape: const StadiumBorder()),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (k != null) Image.asset(Art.pathFor(k, Art.catOf(k)), width: 24, height: 24) else const SizedBox(width: 6),
        const SizedBox(width: 6),
        Text(f, style: ts(13, c: fg)),
      ]),
    );
  }

  Widget _low(List<Gap> low, Map<String, Map<String, dynamic>> per) => Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: ShapeDecoration(color: C.lilac, shape: squircle(26)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Running low', style: ts(19, w: FontWeight.w500, c: C.onCream)),
          const SizedBox(height: 2),
          Text('What your meals are short of, and what fixes it.', style: ts(13, c: C.onCream.withValues(alpha: .65))),
          for (final g in low) ...[
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Text(g.n.label, style: ts(15.5, w: FontWeight.w500, c: C.onCream))),
              Text('${(g.ratio * 100).round()}% of a meal\'s share', style: ts(12.5, c: C.onCream.withValues(alpha: .65))),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final f in foodsFor[g.key]!.take(4)) _foodChip(f, C.onCream)]),
          ],
        ]),
      );

  Widget _high(List<Gap> high) => Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: ShapeDecoration(color: C.peach, shape: squircle(26)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Ease off', style: ts(19, w: FontWeight.w500, c: C.onCream)),
          const SizedBox(height: 2),
          Text('More per meal than your day can carry.', style: ts(13, c: C.onCream.withValues(alpha: .65))),
          for (final g in high) ...[
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Text(g.n.label, style: ts(15.5, w: FontWeight.w500, c: C.onCream))),
              Text('${_fmt(g.avg)} ${g.n.unit} a meal · aim ${_fmt(g.line)}', style: ts(12.5, c: C.onCream.withValues(alpha: .65))),
            ]),
            const SizedBox(height: 4),
            Text(swapFor[g.key]!, style: ts(13.5, c: C.onCream.withValues(alpha: .8), h: 1.4)),
          ],
        ]),
      );

  Widget _balanced() => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 18, 8),
        decoration: ShapeDecoration(color: C.dhania, shape: squircle(26)),
        child: Row(children: [
          const Mascot(size: 72, mood: Mood.happy, tappable: false),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Your meals are well balanced. Nothing running low, nothing over.', style: ts(15, w: FontWeight.w500, c: C.onCream, h: 1.35)),
          ),
        ]),
      );

  Widget _best(List<(String, double)> best, List<Gap> low) => SizedBox(
        height: 196,
        child: ListView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          children: [
            for (final (id, _) in best)
              if (app.recipe(id) case final r?)
                Pressable(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(r))),
                  child: Container(
                    width: 168,
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.all(8),
                    decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(height: 100, width: double.infinity, child: RecipeCover(r, radius: 16, cache: 400)),
                      const SizedBox(height: 8),
                      Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w500, h: 1.2)),
                      const Spacer(),
                      Text(
                        low.take(2).map((g) => '${_fmt(((Nutrition.cached(r)?[g.key] as num?) ?? 0).toDouble())} ${g.n.unit} ${inSentence(g.n).replaceFirst('vitamin ', 'vit ')}').join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(11.5, c: C.ink3),
                      ),
                    ]),
                  ),
                ),
          ],
        ),
      );

  Widget _tips(List<String> tips) => Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
        child: Column(children: [
          for (var i = 0; i < tips.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(color: C.sunken, shape: const CircleBorder()),
                  child: Text('${i + 1}', style: ts(12, w: FontWeight.w600)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(tips[i], style: ts(14.5, h: 1.4))),
              ]),
            ),
        ]),
      );

  Widget _review(Body b, Targets t, Map<String, double> avg, int n) {
    if (review != null) {
      return Column(children: [
        for (final c in review!)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: ShapeDecoration(color: switch ('${c['kind']}') { 'add' => C.dhania, 'cut' => C.peach, _ => C.butter }, shape: const StadiumBorder()),
                child: Text('${c['kind']}'.toUpperCase(), style: ts(10.5, w: FontWeight.w600, c: C.onCream, ls: .06)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${c['title']}', style: ts(16, w: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text('${c['body']}', style: ts(13.5, c: C.ink2, h: 1.4)),
                ]),
              ),
            ]),
          ),
      ]);
    }
    return Pressable(
      onTap: () => _ask(b, t, avg, n),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 18, 8),
        decoration: ShapeDecoration(color: C.powder, shape: squircle(26)),
        child: Row(children: [
          Mascot(size: 72, mood: asking ? Mood.think : Mood.happy, tappable: false),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asking ? 'Reading your two weeks…' : 'Ask Mise for a review', style: ts(16.5, w: FontWeight.w500, c: C.onCream)),
              Text('What to add, cut or swap, for you', style: ts(13, c: C.onCream.withValues(alpha: .65))),
            ]),
          ),
          if (asking) SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: C.onCream)) else Ico(Icons.arrow_forward_rounded, color: C.onCream),
        ]),
      ),
    );
  }

  // ---------------- weight ----------------

  Widget _weight(Body b, Targets t) {
    final v = bmi(b);
    final ws = [for (final w in app.weights) (w['kg'] as num).toDouble()];
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Pressable(
          onTap: () => _logWeight(b),
          child: Container(
            height: 170,
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            decoration: ShapeDecoration(color: C.surface, shape: squircle(26)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Weight', style: ts(13, c: C.ink2)),
              Text.rich(TextSpan(children: [
                TextSpan(text: _fmt(b.weightKg), style: ts(34, w: FontWeight.w200, h: 1.1, tab: true)),
                TextSpan(text: ' kg', style: ts(14, c: C.ink2)),
              ])),
              const Spacer(),
              if (ws.length >= 2) Sparkline(ws.length > 20 ? ws.sublist(ws.length - 20) : ws, height: 44) else Text('Tap to log a new weight', style: ts(12.5, c: C.ink3)),
            ]),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Pressable(
          onTap: () => bodySheet(context),
          child: Container(
            height: 170,
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            decoration: ShapeDecoration(color: const Color(0xFF121212), shape: squircle(26)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('BMI', style: ts(13, c: const Color(0x99F6F5F1))),
              Text(v.toStringAsFixed(1), style: ts(34, w: FontWeight.w200, c: const Color(0xFFF6F5F1), h: 1.1, tab: true)),
              Text(bmiBand(v), style: ts(12.5, c: const Color(0x99F6F5F1))),
              const Spacer(),
              Text('${t.kcal.round()} kcal · ${t.protein.round()} g protein a day', style: ts(12, c: const Color(0xFFF6F5F1))),
              Text('${const {'lose': 'to lose a little', 'gain': 'to gain a little'}[b.goal] ?? 'to stay as you are'}',
                  style: ts(12, c: const Color(0x99F6F5F1))),
            ]),
          ),
        ),
      ),
    ]);
  }

  Future<void> _logWeight(Body b) async {
    final c = TextEditingController(text: _fmt(b.weightKg));
    await showMiseSheet(context, top: 520, (ctx) => Padding(
          padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Today\'s weight', style: ts(28, w: FontWeight.w300, ls: -.015)),
            const SizedBox(height: 14),
            numberField(c, '70', prefix: ''),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: BlackPill('Save', onTap: () {
                final v = double.tryParse(c.text);
                if (v == null || v < 25 || v > 350) return;
                HapticFeedback.mediumImpact();
                app.logWeight(v);
                Navigator.of(ctx).pop();
              }),
            ),
          ]),
        ));
  }
}

String _fmt(double v) => v.isNaN ? '—' : v >= 100 ? '${v.round()}' : v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1).replaceFirst('.0', '');

/// Your body: sets the daily targets.
Future<void> bodySheet(BuildContext context) {
  final b = app.body ?? Body();
  final age = TextEditingController(text: app.body == null ? '' : '${b.age}');
  final h = TextEditingController(text: app.body == null ? '' : b.heightCm.round().toString());
  final w = TextEditingController(text: app.body == null ? '' : _fmt(b.weightKg));
  var sex = b.sex, act = b.activity, goal = b.goal;
  Widget field(String label, TextEditingController c, String hint, String unit) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: ts(13, c: C.ink2)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: ShapeDecoration(color: C.surface, shape: squircle(18)),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: c,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  style: ts(22, w: FontWeight.w300, tab: true),
                  cursorColor: C.ink,
                  decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: ts(22, w: FontWeight.w300, c: C.ink3)),
                ),
              ),
              Text(unit, style: ts(14, c: C.ink3)),
            ]),
          ),
        ]),
      );
  return showMiseSheet(context, top: 90, (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
          child: ListView(padding: EdgeInsets.zero, children: [
            Text('About you', style: ts(28, w: FontWeight.w300, ls: -.015)),
            Text('Sets your daily targets. Stays on this phone.', style: ts(14, c: C.ink2)),
            const SizedBox(height: 18),
            Row(children: [field('Age', age, '30', 'yrs'), const SizedBox(width: 10), field('Height', h, '170', 'cm'), const SizedBox(width: 10), field('Weight', w, '70', 'kg')]),
            const SizedBox(height: 18),
            Text('Body', style: ts(13, c: C.ink2)),
            const SizedBox(height: 6),
            Seg(
              items: const ['Female', 'Male', 'Rather not say'],
              index: const ['female', 'male', 'unsaid'].indexOf(sex),
              onChanged: (k) => set(() => sex = const ['female', 'male', 'unsaid'][k]),
            ),
            const SizedBox(height: 18),
            Text('How active', style: ts(13, c: C.ink2)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (k, l) in const [('low', 'Mostly sitting'), ('light', 'On my feet some'), ('active', 'Active most days'), ('very', 'Very active')])
                Chip2(l, on: act == k, onTap: () => set(() => act = k)),
            ]),
            const SizedBox(height: 18),
            Text('Goal', style: ts(13, c: C.ink2)),
            const SizedBox(height: 6),
            Seg(
              items: const ['Lose a little', 'Stay as I am', 'Gain a little'],
              index: const ['lose', 'keep', 'gain'].indexOf(goal),
              onChanged: (k) => set(() => goal = const ['lose', 'keep', 'gain'][k]),
            ),
            const SizedBox(height: 26),
            BlackPill('Save', onTap: () {
              final a = int.tryParse(age.text), hh = double.tryParse(h.text), ww = double.tryParse(w.text);
              if (a == null || a < 13 || a > 110 || hh == null || hh < 100 || hh > 250 || ww == null || ww < 25 || ww > 350) {
                toast(ctx, 'Check your age, height and weight');
                return;
              }
              HapticFeedback.mediumImpact();
              app.setBody(Body(sex: sex, age: a, heightCm: hh, weightKg: ww, activity: act, goal: goal));
              Navigator.of(ctx).pop();
            }),
          ]),
        ),
      ));
}
