import 'package:flutter_test/flutter_test.dart';
import 'package:mise/screens/ask.dart';

void main() {
  const full = '''Try the **pilau** tonight.
[[recipe:123|have|Everything is here]]
Or something new:
```idea
{"title":"Sukuma Egg Fry","why":"Uses the sukuma","minutes":15,"ingredients":[{"name":"egg","qty":3,"unit":"pcs"}],"steps":["Fry"]}
```
```next
["Make it spicier", "Plan tomorrow"]
```''';

  test('complete reply: text, card, idea, follow-ups', () {
    final (parts, next) = parseReply(full);
    expect(parts.whereType<TextPart>().length, 2);
    expect((parts.whereType<RecipePart>().single).id, '123');
    expect(parts.whereType<IdeaPart>().single.idea['title'], 'Sukuma Egg Fry');
    expect(next, ['Make it spicier', 'Plan tomorrow']);
  });

  test('half-streamed card shows a placeholder, never raw tokens', () {
    final (parts, _) = parseReply('Try this:\n[[recipe:12', streaming: true);
    expect(parts.last, isA<PendingPart>());
    expect(parts.whereType<TextPart>().single.md, 'Try this:');
  });

  test('half-streamed idea block', () {
    final (parts, _) = parseReply('Here:\n```idea\n{"title":"Su', streaming: true);
    expect((parts.last as PendingPart).kind, 'idea');
  });

  test('follow-ups block still arriving is hidden', () {
    final (parts, next) = parseReply('Done.\n```next\n["Make it', streaming: true);
    expect(parts.length, 1);
    expect(next, isEmpty);
  });

  test('stray backticks at the tail are trimmed while streaming', () {
    final (parts, _) = parseReply('Almost there ``', streaming: true);
    expect((parts.single as TextPart).md, 'Almost there');
  });

  test('non-breaking hyphens become plain hyphens', () {
    final (parts, _) = parseReply('one\u2011pot stew');
    expect((parts.single as TextPart).md, 'one-pot stew');
  });

  test('action buttons are parsed, capped at three', () {
    final (parts, _) = parseReply('Sure.\n```do\n[{"type":"grocery","items":["tomatoes"]},{"type":"cook","recipe":"1"}]\n```');
    expect(parts.whereType<ActionsPart>().single.actions.length, 2);
    final (half, _) = parseReply('Sure.\n```do\n[{"type":"gro', streaming: true);
    expect(half.whereType<ActionsPart>(), isEmpty); // hidden until complete
    expect((half.first as TextPart).md, 'Sure.');
  });
}
