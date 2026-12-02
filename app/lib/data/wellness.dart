// Wellness: daily targets from your body, what your logged meals add up to,
// what's running low, what's too much. Pure functions over plain data.
//
// Mise only knows the meals you log, so judgements are made per meal (against a
// third of the day) rather than "you didn't eat enough today".

import 'dart:math' as math;

class Body {
  Body({this.sex = 'unsaid', this.age = 30, this.heightCm = 170, this.weightKg = 70, this.activity = 'light', this.goal = 'keep'});
  String sex; // female | male | unsaid
  int age;
  double heightCm, weightKg;
  String activity; // low | light | active | very
  String goal; // lose | keep | gain

  Map<String, dynamic> toJson() => {'sex': sex, 'age': age, 'h': heightCm, 'w': weightKg, 'act': activity, 'goal': goal};
  static Body from(Map j) => Body(
        sex: '${j['sex'] ?? 'unsaid'}',
        age: (j['age'] as num?)?.round() ?? 30,
        heightCm: (j['h'] as num?)?.toDouble() ?? 170,
        weightKg: (j['w'] as num?)?.toDouble() ?? 70,
        activity: '${j['act'] ?? 'light'}',
        goal: '${j['goal'] ?? 'keep'}',
      );
}

/// Every nutrient Mise tracks: key in the nutrition estimate, label, unit.
class Nutrient {
  const Nutrient(this.key, this.label, this.unit, {this.micro = false});
  final String key, label, unit;
  final bool micro;
}

const nutrients = [
  Nutrient('kcal', 'Energy', 'kcal'),
  Nutrient('protein_g', 'Protein', 'g'),
  Nutrient('carbs_g', 'Carbs', 'g'),
  Nutrient('fat_g', 'Fat', 'g'),
  Nutrient('fibre_g', 'Fibre', 'g'),
  Nutrient('sugar_g', 'Sugar', 'g'),
  Nutrient('salt_g', 'Salt', 'g'),
  Nutrient('iron_mg', 'Iron', 'mg', micro: true),
  Nutrient('calcium_mg', 'Calcium', 'mg', micro: true),
  Nutrient('potassium_mg', 'Potassium', 'mg', micro: true),
  Nutrient('vit_a_ug', 'Vitamin A', 'µg', micro: true),
  Nutrient('vit_c_mg', 'Vitamin C', 'mg', micro: true),
  Nutrient('folate_ug', 'Folate', 'µg', micro: true),
  Nutrient('b12_ug', 'Vitamin B12', 'µg', micro: true),
  Nutrient('zinc_mg', 'Zinc', 'mg', micro: true),
];

Nutrient nutrient(String key) => nutrients.firstWhere((n) => n.key == key);

class Targets {
  Targets(this.kcal, this.protein, this.fatMax, this.carbs, this.fibre, this.sugarMax, this.saltMax, this.micros);
  final double kcal, protein, fatMax, carbs, fibre, sugarMax, saltMax;
  final Map<String, double> micros;

  /// The daily amount to aim for (or stay under) for a nutrient key.
  double of(String k) => switch (k) {
        'kcal' => kcal,
        'protein_g' => protein,
        'fat_g' => fatMax,
        'carbs_g' => carbs,
        'fibre_g' => fibre,
        'sugar_g' => sugarMax,
        'salt_g' => saltMax,
        _ => micros[k] ?? 0,
      };

  /// Nutrients you want enough of (as opposed to ones to keep under).
  static const wantMore = {'protein_g', 'fibre_g', 'iron_mg', 'calcium_mg', 'potassium_mg', 'vit_a_ug', 'vit_c_mg', 'folate_ug', 'b12_ug', 'zinc_mg'};
  static const keepUnder = {'salt_g', 'sugar_g', 'fat_g'};
}

const activityFactor = {'low': 1.2, 'light': 1.375, 'active': 1.55, 'very': 1.725};

double bmr(Body b) {
  final base = 10 * b.weightKg + 6.25 * b.heightCm - 5 * b.age;
  return base + switch (b.sex) { 'male' => 5, 'female' => -161, _ => -78 };
}

Targets targetsFor(Body b) {
  var kcal = bmr(b) * (activityFactor[b.activity] ?? 1.375);
  if (b.goal == 'lose') kcal = math.max(kcal - 400, 1400);
  if (b.goal == 'gain') kcal += 300;
  kcal = (kcal / 10).round() * 10;
  final perKg = (b.activity == 'active' || b.activity == 'very' || b.goal == 'lose') ? 1.2 : 0.8;
  final protein = (b.weightKg * perKg).roundToDouble();
  final fatMax = (kcal * .35 / 9).roundToDouble();
  final carbs = math.max(0.0, (kcal - protein * 4 - kcal * .30) / 4).roundToDouble();
  final fibre = (kcal / 1000 * 14).roundToDouble();
  final sugarMax = (kcal * .10 / 4).roundToDouble();

  final f = b.sex == 'female', m = b.sex == 'male';
  // "unsaid" takes the higher of the two, so nothing is under-counted
  double pick(double men, double women) => f ? women : m ? men : math.max(men, women);
  final micros = <String, double>{
    'iron_mg': f && b.age <= 50 ? 18 : (m || b.age > 50 ? 8 : 18),
    'calcium_mg': b.age > 70 || (b.sex != 'male' && b.age > 50) ? 1200 : 1000,
    'potassium_mg': pick(3400, 2600),
    'vit_a_ug': pick(900, 700),
    'vit_c_mg': pick(90, 75),
    'folate_ug': 400,
    'b12_ug': 2.4,
    'zinc_mg': pick(11, 8),
  };
  return Targets(kcal, protein, fatMax, carbs, fibre, sugarMax, 5, micros);
}

/// Glasses (250 ml) a day: 35 ml per kg of body weight, 8 without a profile.
int waterGlasses(Body? b) => b == null ? 8 : (b.weightKg * 35 / 250).round().clamp(6, 16);

double bmi(Body b) => b.weightKg / math.pow(b.heightCm / 100, 2);

String bmiBand(double v) => v < 18.5
    ? 'Under the healthy range'
    : v < 25
        ? 'In the healthy range'
        : v < 30
            ? 'Above the healthy range'
            : 'Well above the healthy range';

// ---------------- intake ----------------

/// One logged meal with its nutrition per serving (null = not estimated yet).
class MealIn {
  MealIn(this.recipeId, this.title, this.at, this.servings, this.per);
  final String recipeId, title;
  final DateTime at;
  final double servings;
  final Map<String, dynamic>? per;
  bool get known => per != null && per!['kcal'] is num;
  bool get hasMicros => per != null && per!['iron_mg'] is num;
  double v(String k) => ((per?[k] as num?) ?? 0).toDouble() * servings;
}

Map<String, double> sumOf(Iterable<MealIn> meals) {
  final s = <String, double>{for (final n in nutrients) n.key: 0};
  for (final m in meals.where((m) => m.known)) {
    for (final n in nutrients) {
      s[n.key] = s[n.key]! + m.v(n.key);
    }
  }
  return s;
}

/// Average per logged meal. A vitamin or mineral is averaged only over the
/// meals whose estimate has it (older estimates don't), never counted as zero.
Map<String, double> perMeal(Iterable<MealIn> meals) {
  final k = meals.where((m) => m.known).toList();
  final out = <String, double>{};
  for (final n in nutrients) {
    final from = n.micro ? k.where((m) => m.per![n.key] is num).toList() : k;
    out[n.key] = from.isEmpty ? double.nan : from.fold(0.0, (a, m) => a + m.v(n.key)) / from.length;
  }
  return out;
}

class Gap {
  Gap(this.key, this.ratio, this.avg, this.line);
  final String key;
  final double ratio; // avg per meal ÷ (daily ÷ 3)
  final double avg;
  final double line; // a third of the day
  Nutrient get n => nutrient(key);
}

/// Nutrients most under a third of the day, per meal (at most three).
List<Gap> lacking(Map<String, double> avg, Targets t) {
  final out = <Gap>[];
  for (final k in Targets.wantMore) {
    final a = avg[k];
    if (a == null || a.isNaN) continue;
    final line = t.of(k) / 3;
    if (line <= 0) continue;
    if (a / line < .8) out.add(Gap(k, a / line, a, line));
  }
  out.sort((a, b) => a.ratio.compareTo(b.ratio));
  return out.take(3).toList();
}

/// Too much per meal: energy, salt, sugar, fat.
List<Gap> tooMuch(Map<String, double> avg, Targets t) {
  final out = <Gap>[];
  void check(String k, double limit) {
    final a = avg[k];
    if (a == null || a.isNaN) return;
    final line = t.of(k) / 3;
    if (line > 0 && a / line > limit) out.add(Gap(k, a / line, a, line));
  }

  check('kcal', 1.25);
  check('salt_g', 1.1);
  check('sugar_g', 1.2);
  check('fat_g', 1.15);
  out.sort((a, b) => b.ratio.compareTo(a.ratio));
  return out;
}

/// Everyday foods in Kenya that fix a shortfall.
const foodsFor = <String, List<String>>{
  'protein_g': ['eggs', 'ndengu', 'beans', 'omena', 'chicken', 'maziwa lala'],
  'fibre_g': ['beans', 'ndengu', 'sukuma wiki', 'brown ugali', 'avocado', 'oats'],
  'iron_mg': ['beef liver', 'ndengu', 'managu', 'spinach', 'beans', 'omena'],
  'calcium_mg': ['milk', 'maziwa lala', 'omena', 'yoghurt', 'sukuma wiki', 'cheese'],
  'potassium_mg': ['bananas', 'potatoes', 'beans', 'avocado', 'sweet potato', 'tomatoes'],
  'vit_a_ug': ['carrots', 'pumpkin', 'sweet potato', 'sukuma wiki', 'mango', 'eggs'],
  'vit_c_mg': ['oranges', 'pawpaw', 'tomatoes', 'red capsicum', 'mango', 'lemon'],
  'folate_ug': ['ndengu', 'beans', 'spinach', 'sukuma wiki', 'avocado', 'eggs'],
  'b12_ug': ['eggs', 'milk', 'beef', 'omena', 'tilapia', 'liver'],
  'zinc_mg': ['beef', 'beans', 'pumpkin seeds', 'chicken', 'eggs', 'peanuts'],
};

/// One swap for each "too much".
const swapFor = <String, String>{
  'kcal': 'Smaller portions of the starch, more of the greens. Split big dishes into one more portion.',
  'salt_g': 'Use half the stock cube or Royco, and taste before salting. Lemon and dhania bring flavour back.',
  'sugar_g': 'Cut sugar in tea and sauces by half; swap juice and soda for water with lemon.',
  'fat_g': 'Measure oil with a spoon instead of pouring, and drain fried food. Grill or stew more often.',
};

/// "vitamin C", "iron": a label inside a sentence.
String inSentence(Nutrient n) => n.label.startsWith('Vitamin') ? 'v${n.label.substring(1)}' : n.label.toLowerCase();

/// A short plan for the week from the gaps (the cards above already list the swaps).
List<String> tipsFrom(List<Gap> low, List<Gap> high, Body? body, int mealsLogged) {
  final tips = <String>[];
  if (high.isNotEmpty) {
    final g = high.first;
    tips.add('Start with ${inSentence(g.n)}. At ${g.ratio.toStringAsFixed(1)}× a meal\'s share, it\'s the one change that does the most.');
  }
  if (low.isNotEmpty) {
    final g = low.first, f = foodsFor[g.key]!;
    tips.add('Easiest win for ${inSentence(g.n)}: ${f[0]}. Put it in two meals this week.');
  }
  if (high.any((g) => g.key == 'kcal')) {
    tips.add('Try the half-plate rule: half vegetables, a quarter protein, a quarter ugali, rice or chapati.');
  } else if (body?.goal == 'lose') {
    tips.add('Your portions already fit your goal. Keep the protein up so you stay full.');
  } else if (body?.goal == 'gain') {
    tips.add('To gain, add a snack with protein between meals: eggs, nuts or maziwa lala.');
  }
  if (low.length > 1) {
    final g = low[1], f = foodsFor[g.key]!;
    tips.add('For ${inSentence(g.n)}, ${f[0]} or ${f[1]} once or twice a week is enough.');
  }
  if (mealsLogged < 4) tips.add('Log a few more meals this week. The more Mise sees, the sharper this gets.');
  return tips.take(4).toList();
}

/// Recipes that best fill the gaps for the energy they cost.
List<(String id, double score)> bestFor(List<Gap> low, Map<String, Map<String, dynamic>> perServing, Targets t) {
  if (low.isEmpty) return const [];
  final out = <(String, double)>[];
  perServing.forEach((id, n) {
    final kcal = ((n['kcal'] as num?) ?? 0).toDouble();
    if (kcal <= 0) return;
    var fill = 0.0;
    for (final g in low) {
      final v = ((n[g.key] as num?) ?? 0).toDouble();
      fill += math.min(1.0, v / g.line);
    }
    final weight = math.max(kcal / (t.kcal / 3), .5);
    out.add((id, fill / low.length / weight));
  });
  out.sort((a, b) => b.$2.compareTo(a.$2));
  return out.where((e) => e.$2 > .25).take(3).toList();
}
