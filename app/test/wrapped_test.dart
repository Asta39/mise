import 'package:flutter_test/flutter_test.dart';
import 'package:mise/wrapped/wrapped_data.dart';
import 'package:mise/wrapped/wrapped_source.dart';
import 'package:mise/wrapped/wrapped_insights.dart';
import 'package:mise/wrapped/wrapped_slides.dart';

WRecipe r(String id, {int min = 30, String cuisine = 'Kenyan'}) =>
    WRecipe(id: id, title: 'Dish $id', saved: DateTime(2026, 11, 1), minutes: min, cuisine: cuisine, ings: const [('tomato', 'veg'), ('salt', 'spice')]);

void main() {
  final now = DateTime(2026, 11, 29, 20); // Sunday evening
  final week = Period.week(now);

  test('week runs Monday 00:00 to Monday 00:00', () {
    expect(week.from, DateTime(2026, 11, 23));
    expect(week.to, DateTime(2026, 11, 30));
    expect(week.key, '2026-W48');
    expect(Period.homeWeek(DateTime(2026, 11, 29, 17)).key, '2026-W47'); // before the Sunday drop
    expect(Period.homeWeek(DateTime(2026, 11, 29, 18)).key, '2026-W48');
  });

  test('Sunday 23:59 counts, Monday 00:01 does not', () {
    final s = Snapshot(recipes: {'a': r('a')}, cooks: [
      WCook(recipeId: 'a', at: DateTime(2026, 11, 29, 23, 59)),
      WCook(recipeId: 'a', at: DateTime(2026, 11, 30, 0, 1)),
    ]);
    final d = buildWrapped(s, week, now: DateTime(2026, 12, 1));
    expect(d.n, 1);
  });

  test('empty week: tier 0, no persona, no crash', () {
    final d = buildWrapped(Snapshot(recipes: {'a': r('a')}, cooks: []), week, now: now);
    expect(d.tier, 0);
    expect(d.persona, isNull);
    expect(d.suggestion?.$1.id, 'a');
  });

  test('one cook: dish of the week, no persona', () {
    final d = buildWrapped(Snapshot(recipes: {'a': r('a')}, cooks: [WCook(recipeId: 'a', at: DateTime(2026, 11, 25, 19))]), week, now: now);
    expect(d.tier, 1);
    expect(d.dish?.r?.id, 'a');
    expect(d.persona, isNull);
    expect(d.hero?.$1, 'tomato'); // salt is a staple
  });

  test('persona: chap-chap when most cooks are quick', () {
    final rs = {for (final k in ['a', 'b', 'c', 'd']) k: r(k, min: 20, cuisine: 'Italian')};
    final s = Snapshot(recipes: rs, cooks: [for (var k = 0; k < 4; k++) WCook(recipeId: 'abcd'[k], at: DateTime(2026, 11, 23 + k, 13))]);
    final d = buildWrapped(s, week, now: now);
    expect(d.persona?.id, 'chapchap');
  });

  test('sample year builds every slide', () {
    final y = Period.year(2026);
    final d = buildWrapped(sampleSnapshot(now), y, now: now);
    expect(d.mini, isFalse);
    expect(d.top.first.recipe.id, 's1');
    expect(d.persona, isNotNull);
    expect(d.days, isNotEmpty);
    // ignore: avoid_print
    print('year: n=${d.n} hours=${(d.totalMin / 60).round()} persona=${d.persona!.name} top=${d.top.take(3).map((t) => '${t.recipe.title} ${t.count}')} '
        'ings=${d.topIngs} months=${d.months} creators=${d.creators} days=${d.days.map((x) => x.title)} weeks=${d.activeWeeks} quiz=${d.quiz.length}');
    final w = buildWrapped(sampleSnapshot(now), week, now: now);
    // ignore: avoid_print
    print('week: n=${w.n} tier=${w.tier} dish=${w.dish?.r?.title} hero=${w.hero} persona=${w.persona?.name} streak=${w.streak} '
        'base=${w.baselineMin} saves=${w.saves.length} bought=${w.bought} rescued=${w.rescued} sugg=${w.suggestion?.$1.title}/${w.suggestion?.$2} miles=${w.milestones.map((m) => m.label)}');
  });

  test('insight engine: different kitchens get different tiles, no repeats', () {
    final c = WCtx(buildWrapped(sampleSnapshot(now), week, now: now));
    final a = c.pick('time', ['time', 'rhythm']), b = c.pick('saves', ['saves', 'source']), h = c.pick('hero', ['ingredient'], not: {'hero'});
    expect(a.length, greaterThanOrEqualTo(2));
    expect({...a, ...b, ...h}.length, a.length + b.length + h.length); // never the same fact twice
    expect(c.pick('time', ['x']), same(a)); // stable across rebuilds
    // a night owl gets the moon gauge near the top
    final owl = Snapshot(recipes: {'a': r('a')}, cooks: [for (var k = 0; k < 4; k++) WCook(recipeId: 'a', at: DateTime(2026, 11, 23 + k, 22))]);
    final ins = buildInsights(buildWrapped(owl, week, now: now));
    expect(ins.take(4).map((i) => i.id), contains('night'));
    // ignore: avoid_print
    print('sample tiles: time=${a.map((i) => i.id)} saves=${b.map((i) => i.id)} hero=${h.map((i) => i.id)} | pool=${c.insights.map((i) => i.id).toList()}');
  });
}
