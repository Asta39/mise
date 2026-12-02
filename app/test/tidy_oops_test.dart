import 'package:flutter_test/flutter_test.dart';
import 'package:mise/extract/pipeline.dart';
import 'package:mise/ui/oops.dart';

void main() {
  group('stray labels from the model are folded back', () {
    test('the real failure: "transcript" as a source', () {
      expect(Importer.tidyIngredient({'src': 'transcript'})['src'], 'speech');
    });
    test('other near misses', () {
      expect(Importer.tidyIngredient({'src': 'on screen'})['src'], 'on_screen');
      expect(Importer.tidyIngredient({'src': 'description'})['src'], 'caption');
      expect(Importer.tidyIngredient({'src': 'guess'})['src'], 'inferred');
      expect(Importer.tidyIngredient({'cat': 'vegetable'})['cat'], 'veg');
      expect(Importer.tidyIngredient({'cat': 'beans'})['cat'], 'legume');
      expect(Importer.tidyIngredient({'cat': 'mystery'})['cat'], 'other');
      expect(Importer.tidyIngredient({'u': 'grams'})['u'], 'g');
      expect(Importer.tidyIngredient({'u': 'tbsp'})['u'], isNull);
      expect(Importer.tidyIngredient({'u': null}).containsKey('u'), isTrue);
    });
  });

  group('errors, said plainly', () {
    test('the screenshot: a schema miss', () {
      final o = friendly('HttpException: Groq 400: {"error":{"message":"Generated JSON does not match the expected schema. Please adjust your prompt."}}');
      expect(o.kind, OopsKind.muddled);
      expect(o.raw, startsWith('Groq 400'));
    });
    test('the common ones', () {
      expect(friendly('SocketException: Failed host lookup: api.groq.com').kind, OopsKind.offline);
      expect(friendly('Groq 401: {"error":{"message":"Invalid API Key"}}').kind, OopsKind.key);
      expect(friendly('Add your Groq key in Settings (the gear on Home), then tap Try again.').kind, OopsKind.key);
      expect(friendly('Groq 429: rate limit reached').kind, OopsKind.busy);
      expect(friendly('Groq 503: service unavailable').kind, OopsKind.groqDown);
      expect(friendly('ERROR: [TikTok] 123: This video is private').kind, OopsKind.video);
      expect(friendly("Mise couldn't find a recipe in that one.").kind, OopsKind.notRecipe);
      expect(friendly('something odd').kind, OopsKind.other);
    });
  });
}
