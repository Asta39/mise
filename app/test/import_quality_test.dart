import 'package:flutter_test/flutter_test.dart';
import 'package:mise/extract/pipeline.dart';

void main() {
  test('repeats in the same part merge; different parts stay apart', () {
    final out = mergeRepeats([
      {'name': 'salt', 'group': 'steak', 'metric_qty': 3, 'metric_unit': 'g'},
      {'name': 'Salt', 'group': 'steak', 'metric_qty': 2, 'metric_unit': 'g'},
      {'name': 'salt', 'group': 'mash', 'metric_qty': null, 'to_taste': true},
      {'name': 'salt', 'group': 'mash', 'metric_qty': null, 'to_taste': true},
      {'name': 'butter', 'group': null, 'metric_qty': 70, 'metric_unit': 'g'},
      {'name': 'butter', 'group': null, 'metric_qty': 1, 'metric_unit': 'tbsp'},
    ]);
    expect(out.length, 3);
    expect(out[0]['metric_qty'], 5);
    expect(out[2]['metric_qty'], 70); // units differ: keep the first, don't add
  });

  test('look-alike titles', () {
    expect(titleLikeness('Garlic Butter Steak Bites with Air-Fried Potatoes', 'Garlic Butter Steak Bites with Air Fried Potatoes'), greaterThan(.9));
    expect(titleLikeness('Easy Pancakes', 'Best Pancakes Recipe'), greaterThan(.75));
    expect(titleLikeness('Garlic Butter Spaghetti', 'Garlic Butter Steak Bites'), lessThan(.75));
    expect(titleLikeness('Easy Pancakes', 'Banana Bread'), 0);
  });
}
