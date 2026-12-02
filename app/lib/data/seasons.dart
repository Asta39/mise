// What's in season in Kenya, and what's cheaper for you right now.
//
// Kept deliberately small: only seasons with solid public reporting.
//  - Mango: mid-October to about January (grower and AFA reports).
//  - Avocado: roughly February/March to October (Fuerte from Feb/Mar, Hass mid-year).
//  - Tomatoes: cheap in the dry spells, dear in the rains (April-May, November),
//    when flooding and blight cut supply (KNBS / Star / FreshPlaza reporting).
// "Cheaper now" comes from your own prices, which is the most reliable signal of all.

const _inSeason = <String, List<int>>{
  'mango': [10, 11, 12, 1],
  'avocado': [3, 4, 5, 6, 7, 8, 9, 10],
};
const _cheap = <String, List<int>>{
  'tomato': [1, 2, 6, 7, 8, 9],
  'cherry_tomato': [1, 2, 6, 7, 8, 9],
};
const _dear = <String, List<int>>{
  'tomato': [4, 5, 11],
  'cherry_tomato': [4, 5, 11],
};

bool inSeason(String key, int month) => _inSeason[key]?.contains(month) ?? false;
bool cheapNow(String key, int month) => _cheap[key]?.contains(month) ?? false;
bool dearNow(String key, int month) => _dear[key]?.contains(month) ?? false;

/// Keys you've bought at least twice whose latest price is 10%+ below the first.
/// [history]: key -> prices in the order you paid them.
Map<String, (num, num)> cheaperForYou(Map<String, List<num>> history) => {
      for (final e in history.entries)
        if (e.value.length >= 2 && e.value.first > 0 && e.value.last <= e.value.first * .9) e.key: (e.value.first, e.value.last)
    };

/// How well a recipe fits the season and your prices right now (0 = no signal).
double seasonScore(Iterable<String> keys, int month, Set<String> cheaper) {
  var s = 0.0;
  for (final k in keys) {
    if (inSeason(k, month)) s += 1;
    if (cheapNow(k, month)) s += .6;
    if (cheaper.contains(k)) s += .6;
    if (dearNow(k, month)) s -= .6;
  }
  return s;
}

/// One short reason, for a tag: "Mangoes in season", "Tomatoes cheap now".
String? seasonReason(Iterable<String> keys, int month, Set<String> cheaper, String Function(String) label) {
  for (final k in keys) {
    if (inSeason(k, month)) return '${label(k)} in season';
  }
  for (final k in keys) {
    if (cheaper.contains(k) || cheapNow(k, month)) return '${label(k)} cheaper now';
  }
  return null;
}
