// Money and health for Wrapped: what the period cost and what it added up to.
// Pure builders (tested) plus attachLife(), which fills them from the app.

import '../data/app_state.dart';
import '../data/money.dart';
import '../data/wellness.dart';
import 'wrapped_data.dart' show WrappedData;

class WMoney {
  WMoney({required this.spent, this.budget, required this.daysUnder, required this.days, this.perMeal, this.topKind, this.topShare = 0, required this.eatingOut});
  final double spent;
  final double? budget; // for the period
  final int daysUnder, days; // days on budget, of the days counted
  final double? perMeal; // food spend / meals cooked
  final String? topKind;
  final double topShare;
  final double eatingOut; // eating out + snacks and drinks
}

class WHealth {
  WHealth({required this.meals, required this.kcalPerMeal, required this.proteinPerMeal, this.proteinLine, required this.waterHit, required this.waterDays, this.lacking, this.best});
  final int meals;
  final double kcalPerMeal, proteinPerMeal;
  final double? proteinLine; // a third of the day's protein
  final int waterHit, waterDays; // days the water goal was met
  final String? lacking; // most-short nutrient's label
  final String? best; // the nutrient you did best on
}

WMoney? moneyFor(List<Spend> all, DateTime from, DateTime to, {double? dayAllow, int meals = 0, DateTime? now}) {
  final end = now != null && now.isBefore(to) ? now : to;
  final rows = inRange(all, from, to);
  if (rows.length < 3) return null;
  final spent = total(rows);
  final byKind = <String, double>{};
  for (final s in rows) {
    byKind[s.group] = (byKind[s.group] ?? 0) + s.kes;
  }
  final top = (byKind.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first;
  var under = 0, days = 0;
  if (dayAllow != null) {
    for (var d = DateTime(from.year, from.month, from.day); d.isBefore(end); d = d.add(const Duration(days: 1))) {
      days++;
      if (total(inRange(all, d, d.add(const Duration(days: 1)))) <= dayAllow) under++;
    }
  }
  final food = total(rows.where((s) => s.group != 'Eating out' && s.group != 'Other'));
  return WMoney(
    spent: spent,
    budget: dayAllow == null ? null : dayAllow * (to.difference(from).inHours / 24).round(),
    daysUnder: under,
    days: days,
    perMeal: meals > 0 && food > 0 ? food / meals : null,
    topKind: top.key,
    topShare: top.value / spent,
    eatingOut: (byKind['Eating out'] ?? 0) + (byKind['Drinks & snacks'] ?? 0),
  );
}

WHealth? healthFor(List<MealIn> meals, Body? body, int Function(DateTime day) water, DateTime from, DateTime to, {DateTime? now}) {
  final known = meals.where((m) => m.known).toList();
  if (known.length < 3) return null;
  final avg = perMeal(known);
  final t = body == null ? null : targetsFor(body);
  final goal = waterGlasses(body);
  final end = now != null && now.isBefore(to) ? now : to;
  var hit = 0, days = 0;
  for (var d = DateTime(from.year, from.month, from.day); d.isBefore(end); d = d.add(const Duration(days: 1))) {
    days++;
    if (water(d) >= goal) hit++;
  }
  String? low, best;
  if (t != null) {
    final l = lacking(avg, t);
    if (l.isNotEmpty) low = l.first.n.label;
    double bestR = 0;
    for (final k in Targets.wantMore) {
      final a = avg[k];
      if (a == null || a.isNaN) continue;
      final r = a / (t.of(k) / 3);
      if (r > bestR) {
        bestR = r;
        best = nutrient(k).label;
      }
    }
  }
  return WHealth(
    meals: known.length,
    kcalPerMeal: avg['kcal']!,
    proteinPerMeal: avg['protein_g']!,
    proteinLine: t == null ? null : t.protein / 3,
    waterHit: hit,
    waterDays: days,
    lacking: low,
    best: best,
  );
}

/// Fill a real Wrapped's money and health from the app (not the sample).
void attachLife(WrappedData d) {
  final from = d.p.from, to = d.p.to, now = DateTime.now();
  final meals = app.log.where((c) => !c.date.isBefore(from) && c.date.isBefore(to)).length;
  final allow = app.budgetKes == null ? null : convertBudget(app.budgetKes!, app.budgetPeriod, Period.day, now);
  d.money = moneyFor(app.spends, from, to, dayAllow: allow, meals: meals, now: now);
  d.health = healthFor(app.mealsBetween(from, to), app.body, app.waterOn, from, to, now: now);
}
