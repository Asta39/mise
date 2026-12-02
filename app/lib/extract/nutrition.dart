import 'dart:convert';
import 'dart:io';

import 'groq.dart';
import 'pipeline.dart';

/// Per-serving nutrition, estimated once by Groq from the ingredient list and
/// cached in recipe.json under "nutrition". Always shown as an estimate.
class Nutrition {
  static final _schema = <String, dynamic>{
    'type': 'object',
    'additionalProperties': false,
    'required': ['servings_assumed', 'kcal', 'protein_g', 'carbs_g', 'fat_g', 'fibre_g', 'sugar_g', 'salt_g', ..._micros, 'confidence', 'note'],
    'properties': {
      'servings_assumed': {'type': 'number'},
      'kcal': {'type': 'number'},
      'protein_g': {'type': 'number'},
      'carbs_g': {'type': 'number'},
      'fat_g': {'type': 'number'},
      'fibre_g': {'type': 'number'},
      'sugar_g': {'type': 'number'},
      'salt_g': {'type': 'number'},
      for (final m in _micros) m: {'type': 'number'},
      'confidence': {'type': 'number', 'description': '0..1'},
      'note': {'type': 'string', 'description': 'one short line on the biggest assumption, or empty'},
    },
  };

  /// Vitamins and minerals (schema v2). Older estimates don't have them.
  static const _micros = ['iron_mg', 'calcium_mg', 'potassium_mg', 'vit_a_ug', 'vit_c_mg', 'folate_ug', 'b12_ug', 'zinc_mg'];

  static const _system = '''You estimate nutrition per serving for a home recipe from its ingredient list (metric amounts).
Use standard food composition values (USDA / McCance & Widdowson / Kenya food composition tables for local foods like sukuma wiki, ugali flour, ndengu).
Count oil and butter fully unless the method clearly discards it. "To taste" salt: assume 1 g per serving. If servings is unknown, infer a sensible number from the amounts and say so in note.
Also estimate per serving: iron (mg), calcium (mg), potassium (mg), vitamin A (µg RAE), vitamin C (mg, allow for losses in cooking), folate (µg DFE), vitamin B12 (µg), zinc (mg).
Round: kcal to 10, grams to 1 decimal under 10 else whole; micronutrients to 1 decimal under 10 else whole. Be realistic, not optimistic.''';

  /// True once the estimate includes vitamins and minerals.
  static bool hasMicros(SavedRecipe r) => cached(r)?['iron_mg'] is num;

  static Map<String, dynamic>? cached(SavedRecipe r) => r.card['nutrition'] as Map<String, dynamic>?;

  static Future<Map<String, dynamic>> estimate(SavedRecipe r) async {
    final lines = [
      for (final i in r.ingredients)
        '- ${i['metric_qty'] ?? ''} ${i['metric_unit'] ?? ''} ${i['name']}${i['prep'] != null ? ' (${i['prep']})' : ''}${i['to_taste'] == true ? ' (to taste)' : ''}'.trim(),
    ].join('\n');
    final n = await Groq.json(
      system: _system,
      user: 'Recipe: ${r.title}\nServings: ${r.card['servings'] ?? 'unknown'}\nIngredients:\n$lines',
      schema: _schema,
      name: 'nutrition',
      maxTokens: 1600,
    );
    // write it into the card so it's computed once
    final f = File('${r.dir}/recipe.json');
    final card = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    card['nutrition'] = n;
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(card));
    r.card['nutrition'] = n;
    return n;
  }
}
