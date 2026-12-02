import 'package:flutter_test/flutter_test.dart';
import 'package:mise/data/app_state.dart';
import 'package:mise/ui/ate_sheet.dart';

void main() {
  test('the hour suggests the meal', () {
    expect(slotFor(DateTime(2026, 11, 29, 7, 30)), 'breakfast');
    expect(slotFor(DateTime(2026, 11, 29, 13)), 'lunch');
    expect(slotFor(DateTime(2026, 11, 29, 19, 45)), 'dinner');
    expect(slotFor(DateTime(2026, 11, 29, 23)), 'snack');
  });

  test('a logged meal keeps its slot and how it was logged', () {
    final e = CookEntry('r1', DateTime(2026, 11, 28, 19, 5).millisecondsSinceEpoch, slot: 'dinner', how: 'ate', servings: 1.5);
    final back = CookEntry.from(e.toJson());
    expect(back.slot, 'dinner');
    expect(back.how, 'ate');
    expect(back.servings, 1.5);
    expect(whenLabel(back), contains('dinner · 19:05'));
  });

  test('older entries without a slot still read', () {
    final back = CookEntry.from({'r': 'r1', 'at': DateTime(2026, 11, 20, 12).millisecondsSinceEpoch});
    expect(back.slot, isNull);
    expect(whenLabel(back), endsWith('12:00'));
  });
}
