import 'dart:convert';

import 'package:flutter/services.dart';

/// Ingredient -> cut-out art (assets/ing/<key>.webp, 252 Magnific objects).
///
/// Order: the model's art_key, aliases, the ingredient's own words, then the
/// category's generic object. Never an empty slot (UI spec: fallback object).
class Art {
  static Map<String, String> _items = {}; // key -> category
  static Map<String, String> _fallback = {};
  static Map<String, String> _aliases = {};
  static bool _ready = false;

  static Future<void> load() async {
    if (_ready) return;
    final c = jsonDecode(await rootBundle.loadString('assets/ing/catalog.json')) as Map<String, dynamic>;
    _items = Map<String, String>.from(c['items'] as Map);
    _fallback = Map<String, String>.from(c['fallback'] as Map);
    _aliases = Map<String, String>.from(c['aliases'] as Map);
    _ready = true;
  }

  static String _path(String key) => 'assets/ing/$key.webp';

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static String? _singular(String k) {
    if (_items.containsKey(k)) return k;
    for (final cut in ['es', 's']) {
      if (k.endsWith(cut) && _items.containsKey(k.substring(0, k.length - cut.length))) {
        return k.substring(0, k.length - cut.length);
      }
    }
    return null;
  }

  /// Best key for a phrase: exact key, alias, then the longest key/alias found inside it.
  // every phrase is matched once: the scan below walks the whole catalogue,
  // and cards ask for the same ingredients on every repaint
  static final _memo = <String, String?>{};
  static String? _match(String phrase) => _memo.containsKey(phrase) ? _memo[phrase] : (_memo[phrase] = _scan(phrase));

  static String? _scan(String phrase) {
    final n = _norm(phrase);
    if (n.isEmpty) return null;
    final asKey = _singular(n.replaceAll(' ', '_'));
    if (asKey != null) return asKey;
    if (_aliases.containsKey(n)) return _aliases[n];
    String? best;
    var bestLen = 0;
    final padded = ' $n ';
    void consider(String words, String key) {
      if (words.length > bestLen && (padded.contains(' $words ') || padded.contains(' ${words}s '))) {
        best = key;
        bestLen = words.length;
      }
    }

    for (final k in _items.keys) {
      consider(k.replaceAll('_', ' '), k);
    }
    _aliases.forEach(consider);
    return best;
  }

  /// Catalog key for an ingredient map from a recipe card, or null.
  static String? keyFor(Map i) =>
      _match('${i['art_key'] ?? ''}') ?? _match('${i['name'] ?? ''}') ?? _match('${i['original_name'] ?? ''}');

  /// Catalog key for free text ("ndengu", "royco"), or null.
  static String? keyForText(String t) => _match(t);

  /// Category of a catalog key (veg, spice, meat…).
  static String catOf(String? key) => _items[key] ?? 'other';

  /// Asset path for a key, falling back to the category's generic object.
  static String pathFor(String? key, [String? cat]) {
    if (key != null && _items.containsKey(key)) return _path(key);
    return _path(_fallback[cat ?? 'other'] ?? 'prep_bowl');
  }

  /// "sukuma_wiki" -> "sukuma wiki"
  static String label(String key) => key.replaceAll('_', ' ');

  /// Catalog keys whose name or alias contains [q], best first.
  static List<String> search(String q, {int limit = 12}) {
    final n = _norm(q);
    if (n.isEmpty) return const [];
    final hits = <String, int>{};
    for (final k in _items.keys) {
      final w = k.replaceAll('_', ' ');
      if (w == n) hits[k] = 0;
      if (w.startsWith(n)) hits.putIfAbsent(k, () => 1);
      if (w.contains(n)) hits.putIfAbsent(k, () => 2);
    }
    _aliases.forEach((a, k) {
      if (a == n) hits[k] = 0;
      if (a.contains(n)) hits.putIfAbsent(k, () => 3);
    });
    final out = hits.keys.toList()..sort((a, b) => hits[a]!.compareTo(hits[b]!));
    return out.take(limit).toList();
  }

  /// Asset path for an ingredient map from a recipe card.
  static String forIngredient(Map i) => pathFor(keyFor(i), '${i['category'] ?? ''}');

  /// A recipe's signature object: its first ingredient that isn't a basic.
  static String forRecipe(List ingredients) {
    const basics = {'salt', 'black_pepper', 'water', 'vegetable_oil', 'olive_oil', 'sugar', 'ice'};
    for (final i in ingredients.cast<Map>()) {
      final p = forIngredient(i);
      final key = p.split('/').last.replaceAll('.webp', '');
      if (!basics.contains(key) && !(_fallback.containsValue(key))) return p;
    }
    return _path('prep_bowl');
  }
}
