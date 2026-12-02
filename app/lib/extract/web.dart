import 'dart:convert';
import 'dart:io';

/// Recipe websites (no video): read the page's schema.org Recipe JSON-LD when it
/// has one (most recipe sites do), else the visible text. The card writer then
/// turns it into a Mise card like any video caption.
class WebRecipe {
  WebRecipe({required this.title, required this.site, required this.text, this.image, this.structured = false, this.minutes});
  final String title;
  final String site;
  final String text; // what the card writer reads
  final String? image;
  final bool structured;
  final int? minutes;
}

/// Video platforms go through yt-dlp; everything else is treated as a web page.
bool isVideoUrl(String url) {
  final h = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return const ['tiktok.com', 'instagram.com', 'youtube.com', 'youtu.be', 'facebook.com', 'fb.watch', 'x.com', 'twitter.com',
    'vimeo.com', 'pinterest.com', 'pin.it', 'snapchat.com', 'threads.net']
      .any((d) => h == d || h.endsWith('.$d'));
}

Future<String> _get(String url) async {
  final c = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130 Mobile Safari/537.36';
  try {
    final req = await c.getUrl(Uri.parse(url));
    req.followRedirects = true;
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode >= 400) throw HttpException('That page answered ${res.statusCode}');
    return await res.transform(const Utf8Decoder(allowMalformed: true)).join();
  } finally {
    c.close();
  }
}

Future<void> downloadTo(String url, File out) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final res = await (await c.getUrl(Uri.parse(url))).close().timeout(const Duration(seconds: 30));
    if (res.statusCode >= 400) return;
    final sink = out.openWrite();
    await res.pipe(sink);
  } catch (_) {
  } finally {
    c.close();
  }
}

int? _isoMinutes(dynamic v) {
  final m = RegExp(r'P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?').firstMatch('${v ?? ''}');
  if (m == null || m.group(0) == 'P' || m.group(0)!.isEmpty) return null;
  final d = int.tryParse(m.group(1) ?? '') ?? 0, h = int.tryParse(m.group(2) ?? '') ?? 0, mi = int.tryParse(m.group(3) ?? '') ?? 0;
  final t = d * 1440 + h * 60 + mi;
  return t == 0 ? null : t;
}

String _strip(String html) => html
    .replaceAll(RegExp(r'<(script|style|noscript|svg|nav|footer|header)[\s\S]*?</\1>', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'<br\s*/?>|</(p|li|h\d|div|tr)>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&#39;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll(RegExp(r'[ \t]+'), ' ')
    .replaceAll(RegExp(r'\n\s*\n+'), '\n')
    .trim();

/// Find a schema.org Recipe anywhere in the page's JSON-LD (plain, array or @graph).
Map? _findRecipe(dynamic j) {
  if (j is List) {
    for (final x in j) {
      final r = _findRecipe(x);
      if (r != null) return r;
    }
  } else if (j is Map) {
    final t = j['@type'];
    if (t == 'Recipe' || (t is List && t.contains('Recipe'))) return j;
    for (final k in ['@graph', 'mainEntity', 'itemListElement']) {
      final r = _findRecipe(j[k]);
      if (r != null) return r;
    }
  }
  return null;
}

List<String> _steps(dynamic v) {
  if (v == null) return [];
  if (v is String) return _strip(v).split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  if (v is List) return [for (final x in v) ..._steps(x)];
  if (v is Map) {
    if (v['@type'] == 'HowToSection') return ['## ${v['name'] ?? ''}', ..._steps(v['itemListElement'])];
    return _steps(v['text'] ?? v['name']);
  }
  return [];
}

String? _image(dynamic v) {
  if (v is String) return v;
  if (v is List && v.isNotEmpty) return _image(v.first);
  if (v is Map) return (v['url'] ?? v['contentUrl']) as String?;
  return null;
}

Future<WebRecipe> readRecipePage(String url) async {
  final html = await _get(url);
  final host = Uri.parse(url).host.replaceFirst('www.', '');
  for (final m in RegExp(r'<script[^>]+application/ld\+json[^>]*>([\s\S]*?)</script>', caseSensitive: false).allMatches(html)) {
    try {
      final r = _findRecipe(jsonDecode(m.group(1)!.trim()));
      if (r == null) continue;
      final ings = [for (final i in (r['recipeIngredient'] ?? r['ingredients'] ?? const []) as List) _strip('$i')];
      final steps = _steps(r['recipeInstructions']);
      final author = r['author'] is List ? (r['author'] as List).firstOrNull : r['author'];
      final b = StringBuffer()
        ..writeln(_strip('${r['name'] ?? ''}'))
        ..writeln(_strip('${r['description'] ?? ''}'))
        ..writeln('Yield: ${r['recipeYield'] is List ? (r['recipeYield'] as List).first : r['recipeYield'] ?? '?'}')
        ..writeln('Prep: ${r['prepTime'] ?? '?'} · Cook: ${r['cookTime'] ?? '?'} · Total: ${r['totalTime'] ?? '?'}')
        ..writeln('\nIngredients:');
      for (final i in ings) {
        b.writeln('- $i');
      }
      b.writeln('\nMethod:');
      for (var k = 0; k < steps.length; k++) {
        b.writeln(steps[k].startsWith('## ') ? steps[k] : '${k + 1}. ${steps[k]}');
      }
      return WebRecipe(
        title: _strip('${r['name'] ?? host}'),
        site: author is Map && author['name'] != null ? '${author['name']} · $host' : host,
        text: b.toString(),
        image: _image(r['image']),
        structured: true,
        minutes: _isoMinutes(r['totalTime']) ?? _isoMinutes(r['cookTime']),
      );
    } catch (_) {}
  }
  // no structured data: the page's visible text, trimmed to the useful part
  final title = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false).firstMatch(html)?.group(1);
  final og = RegExp(r'''<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)''', caseSensitive: false).firstMatch(html)?.group(1);
  var text = _strip(html);
  final at = text.toLowerCase().indexOf('ingredient');
  if (at > 400) text = text.substring(at - 300);
  return WebRecipe(
    title: _strip(title ?? host),
    site: host,
    text: text.length > 9000 ? text.substring(0, 9000) : text,
    image: og,
  );
}
