import 'package:flutter_test/flutter_test.dart';
import 'package:mise/data/money.dart';
import 'package:mise/data/seasons.dart';
import 'package:mise/data/wellness.dart';
import 'package:mise/screens/barcode.dart';
import 'package:mise/wrapped/wrapped_life.dart';

Spend s(DateTime at, num kes, String name, {String? key, String cat = 'veg', String src = 'tick', String? kind}) =>
    Spend(t: at.millisecondsSinceEpoch, kes: kes, key: key, name: name, cat: cat, src: src, kind: kind);

void main() {
  group('seasons', () {
    test('mangoes late in the year, avocados mid-year, tomatoes dear in the rains', () {
      expect(inSeason('mango', 12), isTrue);
      expect(inSeason('mango', 6), isFalse);
      expect(inSeason('avocado', 6), isTrue);
      expect(dearNow('tomato', 5), isTrue);
      expect(cheapNow('tomato', 7), isTrue);
    });
    test('your own prices: cheaper when the latest is 10% under the first', () {
      final c = cheaperForYou({'tomato': [120, 110, 100], 'beef_cubes': [600, 620], 'egg': [20]});
      expect(c.keys, ['tomato']);
      expect(c['tomato'], (120, 100));
    });
    test('a recipe with in-season and cheaper ingredients scores higher', () {
      expect(seasonScore({'mango', 'egg'}, 12, {}), greaterThan(0));
      expect(seasonScore({'tomato'}, 5, {}), lessThan(0));
      expect(seasonScore({'egg'}, 6, {'egg'}), greaterThan(0));
    });
  });

  group('money', () {
    final now = DateTime(2026, 11, 26, 15);
    test('category over its monthly budget is flagged', () {
      final all = [
        s(DateTime(2026, 11, 3), 1500, 'Pizza', src: 'manual', cat: 'other', kind: 'Eating out'),
        s(DateTime(2026, 11, 20), 900, 'Java', src: 'manual', cat: 'other', kind: 'Eating out'),
      ];
      final r = buildMoney(all: all, period: Period.month, now: now, catBudgets: {'Eating out': 2000});
      final i = r.insights.firstWhere((i) => i.id == 'cat_over');
      expect(i.items.single.label, 'Eating out');
      expect(r.catBudget['Eating out'], 2000);
    });
    test('cheaper now shows up', () {
      final all = [s(DateTime(2026, 11, 1), 120, 'tomatoes', key: 'tomato'), s(DateTime(2026, 11, 20), 90, 'tomatoes', key: 'tomato')];
      expect(buildMoney(all: all, period: Period.month, now: now).insights.any((i) => i.id == 'cheaper'), isTrue);
    });
  });

  group('wellness', () {
    test('water target from weight', () {
      expect(waterGlasses(null), 8);
      expect(waterGlasses(Body(weightKg: 70)), 10); // 2.45 L
      expect(waterGlasses(Body(weightKg: 40)), 6);
    });
  });

  group('Open Food Facts', () {
    test('per serving when given, minerals into mg', () {
      final (n, basis) = offNutrition({'energy-kcal_serving': 140, 'proteins_serving': 2, 'sugars_serving': 12.4, 'salt_serving': .2, 'iron_100g': .002}, 30, '30 g');
      expect(n['kcal'], 140);
      expect(n['sugar_g'], 12);
      expect(basis, 'per serving (30 g)');
      expect(n.containsKey('iron_mg'), isFalse); // iron only per 100 g: not mixed into a per-serving read
    });
    test('scaled from 100 g by the serving size', () {
      final (n, basis) = offNutrition({'energy-kcal_100g': 500, 'proteins_100g': 6, 'calcium_100g': .12}, 40, null);
      expect(n['kcal'], 200);
      expect(n['protein_g'], 2.4);
      expect(n['calcium_mg'], 48);
      expect(basis, 'per serving (40 g)');
    });
    test('per 100 g when nothing says the serving', () {
      expect(offNutrition({'energy-kcal_100g': 42}, null, null).$2, 'per 100 g');
    });
  });

  group('Wrapped money and health', () {
    final from = DateTime(2026, 11, 23), to = DateTime(2026, 11, 30);
    test('the week in money', () {
      final all = [
        s(DateTime(2026, 11, 23, 10), 300, 'tomatoes', key: 'tomato'),
        s(DateTime(2026, 11, 24, 10), 900, 'beef', key: 'beef_cubes', cat: 'meat'),
        s(DateTime(2026, 11, 25, 13), 600, 'Lunch', src: 'manual', cat: 'other', kind: 'Eating out'),
      ];
      final m = moneyFor(all, from, to, dayAllow: 500, meals: 4, now: DateTime(2026, 11, 26, 9))!;
      expect(m.spent, 1800);
      expect(m.budget, 3500);
      expect(m.days, 4); // Mon-Thu so far
      expect(m.daysUnder, 2); // Mon 300 and Thu 0; Tue 900 and Wed 600 over
      expect(m.perMeal, 300); // 1200 of food over 4 meals
      expect(m.topKind, 'Meat & fish');
      expect(m.eatingOut, 600);
    });
    test('too little spending: no slide', () {
      expect(moneyFor([s(DateTime(2026, 11, 23), 100, 'x')], from, to), isNull);
    });
    test('the week in health', () {
      MealIn meal(double kcal, double protein) => MealIn('r', 'x', DateTime(2026, 11, 24), 1, {'kcal': kcal, 'protein_g': protein, 'fibre_g': 2.0});
      final h = healthFor([meal(800, 30), meal(1000, 20), meal(600, 10)], Body(sex: 'male', age: 30, heightCm: 175, weightKg: 75, activity: 'low'),
          (d) => d.day == 24 ? 12 : 3, from, to, now: DateTime(2026, 11, 26, 9))!;
      expect(h.meals, 3);
      expect(h.kcalPerMeal, 800);
      expect(h.proteinPerMeal, 20);
      expect(h.proteinLine, 20); // 60 g a day / 3
      expect(h.waterHit, 1);
      expect(h.waterDays, 4);
      expect(h.lacking, 'Fibre');
    });
  });
}
