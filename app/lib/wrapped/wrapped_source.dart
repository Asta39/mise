import 'dart:math' as math;

import '../data/app_state.dart';
import '../data/events.dart';
import '../extract/art.dart';
import 'wrapped_data.dart';

String _keyOf(String path) => path.split('/').last.replaceAll('.webp', '');

/// Your real kitchen as a Wrapped [Snapshot]: recipes, the cook log (with cook
/// mode's measured minutes), the plan, events, and what's on the shelf now.
Snapshot snapshotFromApp() {
  final recipes = <String, WRecipe>{};
  for (final r in app.recipes) {
    final meta = r.meta;
    recipes[r.id] = WRecipe(
      id: r.id,
      title: r.title,
      saved: r.saved,
      minutes: r.minutes,
      cuisine: r.card['cuisine'] as String?,
      course: r.card['course'] as String?,
      ings: [
        for (final i in r.ingredients)
          if (Art.keyFor(i) case final k?) (k, Art.catOf(k)),
      ],
      creator: (meta?['uploader'] ?? meta?['channel']) as String?,
      platform: meta?['extractor_key'] as String?,
      thumb: r.thumb?.path,
      art: _keyOf(Art.forRecipe(r.ingredients)),
    );
  }
  final events = [
    for (final e in Events.range(DateTime(2000), DateTime.now().add(const Duration(days: 1))))
      WEvent(DateTime.fromMillisecondsSinceEpoch(e['t'] as int), '${e['e']}', e),
  ];
  // cook mode sessions → measured minutes for the cook logged right after
  final sessions = events.where((e) => e.type == 'cook_finish' || e.type == 'cook_quit').toList();
  int? secsFor(CookEntry c) {
    for (final s in sessions.reversed) {
      if (s.data['id'] != c.recipeId) continue;
      final gap = c.date.difference(s.at);
      if (gap.inMinutes >= -10 && gap.inHours < 4) return (s.data['secs'] as num?)?.toInt();
    }
    return null;
  }

  return Snapshot(
    recipes: recipes,
    cooks: [
      for (final c in app.log)
        WCook(recipeId: c.recipeId, at: c.date, rating: c.rating, again: c.again, photo: c.photoFile?.path, secs: secsFor(c)),
    ],
    plan: [
      for (final d in app.plan.entries)
        for (final m in d.value.entries) WPlanned(dayOf(d.key), m.key, m.value.recipeId, leftover: m.value.leftover),
    ],
    events: events,
    useSoon: [for (final p in app.pantry.values) if (p.useSoon) p.key],
    pantry: app.pantry.keys.toList(),
    since: events.where((e) => e.type == 'open').map((e) => e.at).fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a),
  );
}

/// A made-up but believable year in a Nairobi kitchen, for previewing every
/// slide. Lives only in memory; never touches your recipes or log.
Snapshot sampleSnapshot(DateTime now) {
  final rnd = math.Random(48);
  final start = DateTime(now.year - 1, 12, 1);
  WRecipe r(String id, String title, int min, String cuisine, String creator, String plat, List<String> ings, int savedDaysAgo) =>
      WRecipe(
        id: id,
        title: title,
        saved: now.subtract(Duration(days: savedDaysAgo)),
        minutes: min,
        cuisine: cuisine,
        creator: creator,
        platform: plat,
        ings: [for (final k in ings) (k, Art.catOf(k))],
        art: ings.first,
      );
  final rs = [
    r('s1', 'Coconut Beef Pilau', 75, 'Kenyan', 'Kaluhi\'s Kitchen', 'Instagram', ['beef_cubes', 'white_rice', 'red_onion', 'garlic', 'ginger', 'cumin', 'cinnamon', 'coconut_milk'], 340),
    r('s2', 'Sukuma Wiki with Tomatoes', 20, 'Kenyan', 'Mama Mboga Diaries', 'TikTok', ['sukuma_wiki', 'tomato', 'red_onion', 'salt'], 330),
    r('s3', 'Garlic Butter Steak Bites', 25, 'American', 'Chef Gilly', 'TikTok', ['steak', 'butter', 'garlic', 'parsley'], 300),
    r('s4', 'Chicken Tikka Masala', 60, 'Indian', 'Chetna', 'YouTube', ['chicken_thigh', 'yoghurt', 'tomato', 'garlic', 'ginger', 'garam_masala', 'cream'], 280),
    r('s5', 'Ndengu Stew', 40, 'Kenyan', 'Kaluhi\'s Kitchen', 'Instagram', ['green_grams', 'tomato', 'red_onion', 'dhania', 'coconut_milk'], 250),
    r('s6', 'Spaghetti Aglio e Olio', 15, 'Italian', 'Chef Gilly', 'TikTok', ['spaghetti', 'garlic', 'chilli', 'parsley', 'olive_oil'], 200),
    r('s7', 'Thai Green Curry', 35, 'Thai', 'Pailin', 'YouTube', ['chicken_thigh', 'coconut_milk', 'lemongrass', 'basil', 'chilli'], 160),
    r('s8', 'Banana Bread', 70, 'American', 'BBC Good Food', 'Web', ['banana', 'butter', 'egg', 'wheat_flour', 'sugar'], 120),
    r('s9', 'Egg Fried Rice', 15, 'Chinese', 'Uncle Roger', 'YouTube', ['white_rice', 'egg', 'spring_onion', 'soy_sauce'], 90),
    r('s10', 'Mukimo', 50, 'Kenyan', 'Mama Mboga Diaries', 'TikTok', ['potato', 'maize', 'pumpkin', 'red_onion'], 60),
    r('s11', 'Shakshuka', 30, 'Middle Eastern', 'Ottolenghi', 'Instagram', ['egg', 'tomato', 'red_capsicum', 'cumin', 'paprika'], 25),
    r('s12', 'Birria Tacos', 180, 'Mexican', 'Chef Gilly', 'TikTok', ['beef_cubes', 'tortilla', 'chilli', 'cumin'], 6),
    r('s13', 'Miso Salmon', 25, 'Japanese', 'Pailin', 'YouTube', ['salmon', 'soy_sauce', 'ginger'], 3),
  ];
  final weights = [9, 7, 5, 4, 4, 3, 2, 2, 3, 2, 2, 0, 0]; // pilau is the loyal favourite
  final cooks = <WCook>[];
  for (var day = start; day.isBefore(now); day = day.add(const Duration(days: 1))) {
    final weekend = day.weekday >= 6;
    final chance = weekend ? .55 : .32;
    if (rnd.nextDouble() > chance) continue;
    final pick = () {
      var t = rnd.nextInt(weights.reduce((a, b) => a + b));
      for (var k = 0; k < weights.length; k++) {
        t -= weights[k];
        if (t < 0) return rs[k];
      }
      return rs.first;
    }();
    if (pick.saved.isAfter(day)) continue;
    final hour = rnd.nextDouble() < .12 ? 21 + rnd.nextInt(2) : (rnd.nextDouble() < .2 ? 13 : 19);
    cooks.add(WCook(
      recipeId: pick.id,
      at: day.add(Duration(hours: hour, minutes: rnd.nextInt(50))),
      rating: rnd.nextDouble() < .7 ? 3 + rnd.nextInt(3) : 0,
      again: rnd.nextDouble() < .5,
      secs: rnd.nextDouble() < .6 ? ((pick.minutes ?? 30) * 60 * (.8 + rnd.nextDouble() * .5)).round() : null,
    ));
  }
  // a busy Sunday this week so the weekly has a story
  final mon = Period.week(now).from;
  cooks.addAll([
    WCook(recipeId: 's1', at: mon.add(const Duration(days: 6, hours: 13)), rating: 5, again: true, secs: 4600),
    WCook(recipeId: 's2', at: mon.add(const Duration(days: 6, hours: 19)), rating: 4, secs: 1300),
    WCook(recipeId: 's9', at: mon.add(const Duration(days: 2, hours: 20)), rating: 4, secs: 900),
  ]);
  final plan = [
    for (var k = 0; k < 7; k++)
      if (k.isEven) WPlanned(mon.add(Duration(days: k)), 'dinner', rs[k % rs.length].id, leftover: k == 4),
  ];
  final events = [
    for (var k = 0; k < 60; k++)
      WEvent(start.add(Duration(days: k * 6)), 'bought', {'shop': k % 3 == 0 ? 'Supermarket' : 'Mama mboga'}),
    for (var k = 0; k < 6; k++) WEvent(mon.add(Duration(days: k)), 'bought', {'shop': k.isEven ? 'Mama mboga' : 'Butchery'}),
    WEvent(mon.add(const Duration(days: 3)), 'pantry_out', {'key': 'tomato', 'soon': true, 'why': 'used'}),
  ];
  return Snapshot(
    recipes: {for (final x in rs) x.id: x},
    cooks: cooks,
    plan: plan,
    events: events,
    useSoon: const ['salmon', 'ginger'],
    pantry: const ['salmon', 'ginger', 'white_rice', 'egg', 'garlic'],
    since: start,
  );
}
