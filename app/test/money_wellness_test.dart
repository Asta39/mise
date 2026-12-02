import 'package:flutter_test/flutter_test.dart';
import 'package:mise/data/money.dart';
import 'package:mise/data/wellness.dart';

Spend s(DateTime at, num kes, String name, {String? key, String cat = 'veg', String src = 'tick', String? kind}) =>
    Spend(t: at.millisecondsSinceEpoch, kes: kes, key: key, name: name, cat: cat, src: src, kind: kind);

void main() {
  // Thursday 26 Nov 2026, mid-afternoon
  final now = DateTime(2026, 11, 26, 15);

  group('periods', () {
    test('week runs Monday to Sunday', () {
      final (a, b) = periodRange(Period.week, now);
      expect(a, DateTime(2026, 11, 23));
      expect(b, DateTime(2026, 11, 30));
    });
    test('days in each period', () {
      expect(daysIn(Period.day, now), 1);
      expect(daysIn(Period.week, now), 7);
      expect(daysIn(Period.month, now), 30);
      expect(daysIn(Period.year, now), 365);
    });
    test('a monthly budget converts by its daily rate', () {
      expect(convertBudget(15000, Period.month, Period.day, now), 500);
      expect(convertBudget(15000, Period.month, Period.week, now), 3500);
      expect(convertBudget(500, Period.day, Period.month, now), 15000);
    });
    test('buckets: week has 7 with today marked, year has 12', () {
      final w = bucketsFor(Period.week, now);
      expect(w.length, 7);
      expect(w.indexWhere((b) => b.isNow), 3);
      expect(bucketsFor(Period.year, now).length, 12);
      expect(bucketsFor(Period.month, now).length, 30);
    });
  });

  group('money report', () {
    test('left, per day and pace', () {
      final all = [
        s(DateTime(2026, 11, 23, 10), 600, 'tomatoes', key: 'tomato'),
        s(DateTime(2026, 11, 25, 10), 900, 'beef', key: 'beef_cubes', cat: 'meat'),
        s(DateTime(2026, 11, 10, 10), 5000, 'old', key: 'rice', cat: 'grain'), // last month: not this week
      ];
      final r = buildMoney(all: all, period: Period.week, now: now, budgetKes: 3500, budgetPeriod: Period.week);
      expect(r.spent, 1500);
      expect(r.left, 2000);
      expect(r.daysLeft, 4); // Thu, Fri, Sat, Sun
      expect(r.perDayLeft, 500);
      // 1500 over 4 days -> 2625 for the week, 875 under
      final pace = r.insights.firstWhere((i) => i.id == 'pace');
      expect(pace.tone, 'good');
      expect(pace.kes!.round(), 875);
    });

    test('10,000 a week, set on Sunday 29 Nov: every view adds up', () {
      final sun = DateTime(2026, 11, 29, 16);
      MoneyReport view(Period p) =>
          buildMoney(all: const [], period: p, now: sun, budgetKes: 10000, budgetPeriod: Period.week, budgetSince: sun);
      final day = view(Period.day), week = view(Period.week), month = view(Period.month), year = view(Period.year);
      expect(day.budget!.round(), 1429); // 10,000 / 7
      expect(week.budget, 10000);
      expect(week.daysLeft, 1); // Sunday is the last day
      expect(week.partial, isFalse);
      // month and year count from Mon 23 Nov (the week you set it in), at 1,429 a day
      expect(month.budgetFrom, DateTime(2026, 11, 23));
      expect(month.budget!.round(), 11429); // 8 days: 23-30 Nov
      expect(month.perDayLeft!.round(), 1429);
      expect(month.daysLeft, 2); // 29 and 30 Nov
      expect(year.budget!.round(), 55714); // 39 days: 23 Nov - 31 Dec
      expect(year.perDayLeft!.round(), 1429);
      // no streak: the budget is a day old
      expect(week.insights.any((i) => i.id == 'streak'), isFalse);
    });

    test('a budget set at the start of the month counts the whole month', () {
      final r = buildMoney(all: const [], period: Period.month, now: now, budgetKes: 15000, budgetPeriod: Period.month, budgetSince: DateTime(2026, 11, 1));
      expect(r.partial, isFalse);
      expect(r.budget, 15000);
      expect(r.perDayLeft, 15000 / 5); // 26-30 Nov
    });

    test('streak only counts days since the budget began', () {
      final all = [s(DateTime(2026, 11, 24, 9), 300, 'tomatoes', key: 'tomato')];
      final r = buildMoney(all: all, period: Period.week, now: now, budgetKes: 3500, budgetPeriod: Period.week, budgetSince: DateTime(2026, 11, 23));
      // 23-26 Nov all under 500 a day
      expect(r.insights.firstWhere((i) => i.id == 'streak').title, '4 days on budget');
    });

    test('groups spend by kind', () {
      final all = [
        s(DateTime(2026, 11, 24), 200, 'sukuma wiki', key: 'sukuma_wiki'),
        s(DateTime(2026, 11, 24), 150, 'Coke', key: 'x_coke', cat: 'other'),
        s(DateTime(2026, 11, 24), 800, 'Lunch at Java', src: 'manual', cat: 'other', kind: 'Eating out'),
      ];
      final r = buildMoney(all: all, period: Period.week, now: now);
      expect(r.byKind['Fresh produce'], 200);
      expect(r.byKind['Drinks & snacks'], 150);
      expect(r.byKind['Eating out'], 800);
    });

    test('never made it into a meal: skips used, fresh, long-life and treats', () {
      final all = [
        s(DateTime(2026, 11, 10), 120, 'dhania', key: 'dhania', cat: 'herb'), // never used -> counted
        s(DateTime(2026, 11, 12), 300, 'tomatoes', key: 'tomato'), // used on the 14th -> fine
        s(DateTime(2026, 11, 25), 90, 'spinach', key: 'spinach'), // bought yesterday -> too soon to judge
        s(DateTime(2026, 11, 10), 250, 'rice', key: 'white_rice', cat: 'grain'), // keeps for weeks
        s(DateTime(2026, 11, 10), 100, 'soda', key: 'x_soda', cat: 'other'), // a treat, judged elsewhere
      ];
      final cooked = <CookedKeys>[(DateTime(2026, 11, 14), {'tomato', 'red_onion'})];
      final r = buildMoney(all: all, period: Period.month, now: now, cooked: cooked);
      final u = r.insights.firstWhere((i) => i.id == 'unused');
      expect(u.items.map((i) => i.key), ['dhania']);
      expect(u.kes, 120);
    });

    test('treats are counted in home meals', () {
      final all = [
        s(DateTime(2026, 11, 20), 1000, 'beef', key: 'beef_cubes', cat: 'meat'),
        s(DateTime(2026, 11, 20), 600, 'Pizza', src: 'manual', cat: 'other', kind: 'Eating out'),
      ];
      final cooked = <CookedKeys>[(DateTime(2026, 11, 21), {'beef_cubes'}), (DateTime(2026, 11, 22), {'beef_cubes'})];
      final r = buildMoney(all: all, period: Period.month, now: now, cooked: cooked);
      final t = r.insights.firstWhere((i) => i.id == 'treats');
      expect(t.kes, 600);
      expect(t.body, contains('1 home meals')); // 600 ÷ (1000 / 2 meals)
    });

    test('price creep and bought often', () {
      final all = [
        s(DateTime(2026, 11, 1), 100, 'tomatoes', key: 'tomato'),
        s(DateTime(2026, 11, 8), 110, 'tomatoes', key: 'tomato'),
        s(DateTime(2026, 11, 15), 130, 'tomatoes', key: 'tomato'),
      ];
      final r = buildMoney(all: all, period: Period.month, now: now);
      expect(r.insights.firstWhere((i) => i.id == 'creep').items.single.extra, 'was 100');
      final often = r.insights.firstWhere((i) => i.id == 'often').items.single;
      expect(often.n, 3);
      expect(often.kes, 340);
    });

    test('treat words', () {
      expect(isTreat('Coca Cola 500ml'), isTrue);
      expect(isTreat('Tusker lager'), isTrue);
      expect(isTreat('sukuma wiki'), isFalse);
      expect(isTreat('maize flour'), isFalse);
    });

    test('kes formatting', () {
      expect(kesStr(1250), '1,250');
      expect(kesStr(180000), '180,000');
      expect(kesStr(-420), '-420');
    });
  });

  group('wellness targets', () {
    test('Mifflin–St Jeor with activity', () {
      final b = Body(sex: 'male', age: 30, heightCm: 175, weightKg: 75, activity: 'low', goal: 'keep');
      // 10*75 + 6.25*175 - 5*30 + 5 = 1698.75; x1.2 = 2038.5 -> 2040
      expect(targetsFor(b).kcal, 2040);
      expect(targetsFor(b).protein, 60); // 0.8 g/kg
    });
    test('losing weight lowers energy, raises protein, never below 1400', () {
      final b = Body(sex: 'female', age: 60, heightCm: 150, weightKg: 50, activity: 'low', goal: 'lose');
      final t = targetsFor(b);
      expect(t.kcal, 1400);
      expect(t.protein, 60); // 1.2 g/kg
    });
    test('micronutrients by age and sex', () {
      final young = targetsFor(Body(sex: 'female', age: 28));
      final older = targetsFor(Body(sex: 'female', age: 55));
      expect(young.micros['iron_mg'], 18);
      expect(older.micros['iron_mg'], 8);
      expect(older.micros['calcium_mg'], 1200);
      expect(targetsFor(Body(sex: 'male', age: 28)).micros['vit_c_mg'], 90);
      // not saying takes the higher value
      expect(targetsFor(Body(sex: 'unsaid', age: 28)).micros['iron_mg'], 18);
    });
    test('BMI band', () {
      expect(bmi(Body(heightCm: 180, weightKg: 81)).toStringAsFixed(1), '25.0');
      expect(bmiBand(22), 'In the healthy range');
    });
  });

  group('wellness intake', () {
    final t = targetsFor(Body(sex: 'male', age: 30, heightCm: 175, weightKg: 75, activity: 'low')); // 2040 kcal, 60 g protein
    MealIn meal(Map<String, dynamic>? n, {double servings = 1}) => MealIn('r', 'Dish', DateTime(2026, 11, 26), servings, n);

    test('servings scale the meal, unknown meals are skipped', () {
      final sum = sumOf([
        meal({'kcal': 600, 'protein_g': 30}, servings: 1.5),
        meal(null),
      ]);
      expect(sum['kcal'], 900);
      expect(sum['protein_g'], 45);
    });

    test('lacking and too much, per meal', () {
      final avg = perMeal([
        meal({'kcal': 1100, 'protein_g': 8, 'fibre_g': 2, 'salt_g': 3.5, 'sugar_g': 10, 'fat_g': 20, 'iron_mg': 1, 'vit_c_mg': 30}),
        meal({'kcal': 1000, 'protein_g': 12, 'fibre_g': 4, 'salt_g': 2.5, 'sugar_g': 10, 'fat_g': 20, 'iron_mg': 1, 'vit_c_mg': 30}),
      ]);
      final low = lacking(avg, t);
      expect(low.map((g) => g.key), containsAll(['iron_mg', 'fibre_g', 'protein_g']));
      expect(low.length, 3);
      final high = tooMuch(avg, t);
      expect(high.map((g) => g.key), containsAll(['kcal', 'salt_g']));
      expect(high.map((g) => g.key), isNot(contains('sugar_g')));
    });

    test('micros averaged only over meals that have them', () {
      final avg = perMeal([meal({'kcal': 500, 'iron_mg': 6}), meal({'kcal': 500})]);
      expect(avg['iron_mg'], 6);
      expect(perMeal([meal({'kcal': 500})])['iron_mg']!.isNaN, isTrue);
    });

    test('best recipes fill the gaps for their energy', () {
      final low = lacking(perMeal([meal({'kcal': 600, 'protein_g': 30, 'fibre_g': 1})]), t);
      final best = bestFor(low, {
        'beans': {'kcal': 450, 'fibre_g': 14},
        'cake': {'kcal': 900, 'fibre_g': 1},
      }, t);
      expect(best.first.$1, 'beans');
      expect(best.any((b) => b.$1 == 'cake'), isFalse);
    });
  });
}
