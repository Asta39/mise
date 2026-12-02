import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'web.dart';

/// On-device import: link -> recipe card. Mirrors projects/mise/extract/extract.py
/// (prompts + schemas come from assets/extract/prompts.json, exported from there).
///
///   yt-dlp (native) -> Groq whisper -> frames (native) + Groq qwen vision -> Groq gpt-oss-120b strict JSON
const _native = MethodChannel('mise/native');
const _api = 'https://api.groq.com/openai/v1';
/// Your Groq key, pasted once in Settings and kept in the app's private files (never in the build).
String groqKey = '';

enum Stage { fetch, listen, look, write, done }

const stageLabels = {
  Stage.fetch: 'Fetching the video',
  Stage.listen: 'Listening to the speech',
  Stage.look: 'Reading the screen',
  Stage.write: 'Writing the recipe card',
};

class ImportState {
  Stage stage = Stage.fetch;
  final Map<Stage, String> notes = {};
  final Map<Stage, double> seconds = {};
  String? error;
  String? waiting; // rate-limit wait message
  Map<String, dynamic>? card;
  String? dir;
  bool web = false; // a recipe website, not a video
  bool already = false; // the same video was saved before under another link: nothing new saved
}

/// Saved recipes live in <filesDir>/recipes/<id>/ with recipe.json, meta.json,
/// transcript.txt, on_screen.txt, video.mp4, grid*.jpg.
class Store {
  static String? _root;
  static Future<Directory> root() async {
    _root ??= await _native.invokeMethod<String>('filesDir');
    final d = Directory('$_root/recipes');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// Older imports have no cover yet: cut one from the saved video.
  static Future<void> ensureCover(SavedRecipe r) async {
    final ok = File('${r.dir}/.cover_ok');
    if (ok.existsSync()) return;
    try {
      if (r.thumb == null && r.video != null) {
        await _native.invokeMethod('poster', {'video': r.video!.path, 'out': '${r.dir}/poster.jpg'});
      } else if (r.thumb != null) {
        await _native.invokeMethod('cropBars', {'path': r.thumb!.path});
      }
      ok.writeAsStringSync('1');
    } catch (_) {}
  }

  /// The picture area inside a saved video (black bars excluded), cached per recipe.
  static Future<Rect> videoContent(SavedRecipe r) async {
    final f = File('${r.dir}/.video_content.json');
    List l;
    if (f.existsSync()) {
      l = jsonDecode(f.readAsStringSync()) as List;
    } else {
      l = await _native.invokeMethod<List>('videoContent', {'video': r.video!.path}) ?? [0, 0, 1, 1];
      f.writeAsStringSync(jsonEncode(l));
    }
    return Rect.fromLTRB((l[0] as num).toDouble(), (l[1] as num).toDouble(), (l[2] as num).toDouble(), (l[3] as num).toDouble());
  }

  static Future<List<SavedRecipe>> all() async {
    final r = await root();
    final out = <SavedRecipe>[];
    for (final d in r.listSync().whereType<Directory>()) {
      final f = File('${d.path}/recipe.json');
      if (!f.existsSync()) continue;
      try {
        out.add(SavedRecipe(
            d.path,
            jsonDecode(f
                .readAsStringSync()
                .replaceAll(RegExp('[\u2010\u2011\u2012]'), '-')
                .replaceAll(RegExp('[\u202f\u00a0\u2009]'), ' ')) as Map<String, dynamic>,
            f.lastModifiedSync()));
      } catch (_) {}
    }
    out.sort((a, b) => b.saved.compareTo(a.saved));
    return out;
  }
}

class SavedRecipe {
  SavedRecipe(this.dir, this.card, this.saved);
  final String dir;
  final Map<String, dynamic> card;
  final DateTime saved;
  /// Read once per load (cards ask for it on every repaint).
  late final Map<String, dynamic>? meta = () {
    final f = File('$dir/meta.json');
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }();

  /// Cover image: the post's thumbnail, else a frame from the saved video.
  late final File? thumb = () {
    for (final n in ['thumb.jpg', 'poster.jpg']) {
      final f = File('$dir/$n');
      if (f.existsSync()) return f;
    }
    return null;
  }();

  File? get video {
    final f = File('$dir/video.mp4');
    return f.existsSync() ? f : null;
  }

  String get id => dir.split('/').last;
  String get title {
    final t = '${card['title'] ?? ''}'.trim();
    return t.isEmpty || t == 'null' ? 'Untitled recipe' : t;
  }
  /// Repeats in the same part of the dish are merged (older cards were saved before imports did this).
  late final List<Map> ingredients = mergeRepeats((card['ingredients'] as List? ?? const []).cast<Map>());
  List<Map> get steps => (card['steps'] as List? ?? const []).cast<Map>();
  num? get minutes => card['total_minutes'] as num?;

  /// Timed speech segments [{start, end, text}] or null if never transcribed with timings.
  List<Map>? get segments {
    final f = File('$dir/segments.json');
    if (!f.existsSync()) return null;
    try {
      return (jsonDecode(f.readAsStringSync()) as List).cast<Map>();
    } catch (_) {
      return null;
    }
  }

  File? get audio {
    final f = File('$dir/audio.mp3');
    return f.existsSync() ? f : null;
  }

  String text(String name) {
    final f = File('$dir/$name');
    return f.existsSync() ? f.readAsStringSync() : '';
  }
}

/// Warm up Python + yt-dlp once per launch and pull the latest yt-dlp (sites change often).
Future<String?> warmUp() async {
  try {
    return await _native.invokeMethod<String>('init', {'update': true});
  } catch (e) {
    debugPrint('yt-dlp init failed: $e');
    return null;
  }
}

/// First URL in a shared blob of text ("Check this out! https://vm.tiktok.com/xyz/").
String? firstUrl(String? text) {
  if (text == null) return null;
  final m = RegExp(r'https?://\S+').firstMatch(text);
  return m?.group(0)?.replaceAll(RegExp(r'[)\].,]+$'), '');
}

/// Merge the same ingredient listed twice in the same part of a dish: amounts
/// add up when the units match; "to taste" twice becomes once. Different parts
/// (steak / mash / carrots) keep their own lines.
List<Map> mergeRepeats(List<Map> ings) {
  final out = <Map>[];
  final at = <String, int>{};
  for (final raw in ings) {
    final i = Map<String, dynamic>.from(raw);
    final key = '${'${i['group'] ?? ''}'.toLowerCase().trim()}|${'${i['name'] ?? ''}'.toLowerCase().trim()}';
    final k = at[key];
    if (k == null) {
      at[key] = out.length;
      out.add(i);
      continue;
    }
    final have = out[k];
    final q1 = have['metric_qty'] as num?, q2 = i['metric_qty'] as num?;
    if (q1 != null && q2 != null && '${have['metric_unit']}' == '${i['metric_unit']}') {
      have['metric_qty'] = q1 + q2;
      have['original_qty'] = null; // the creator's own wording no longer matches the total
      have['original_unit'] = null;
    } else if (q1 == null && q2 != null) {
      out[k] = i;
    } // else: same thing "to taste" again, or units that don't add: keep the first
  }
  return out;
}

/// How alike two recipe titles are (0..1), ignoring filler words.
double titleLikeness(String a, String b) {
  Set<String> words(String t) => t
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.length > 2 && !const {'with', 'and', 'the', 'easy', 'best', 'quick', 'simple', 'recipe', 'homemade'}.contains(w))
      .toSet();
  final x = words(a), y = words(b);
  if (x.isEmpty || y.isEmpty) return 0;
  return x.intersection(y).length / x.union(y).length;
}

/// A creator's page rather than one post (TikTok @name, YouTube channel, Instagram profile).
bool isProfileUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  final h = u.host.toLowerCase().replaceFirst('www.', '').replaceFirst('m.', '');
  final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (h.endsWith('tiktok.com')) return seg.length == 1 && seg.first.startsWith('@');
  if (h.endsWith('youtube.com')) {
    return seg.isNotEmpty && (seg.first.startsWith('@') || seg.first == 'channel' || seg.first == 'c') && !seg.contains('watch');
  }
  if (h.endsWith('instagram.com')) {
    return seg.length == 1 && !const {'p', 'reel', 'reels', 'tv', 'explore', 'stories'}.contains(seg.first);
  }
  return false;
}

class Importer {
  Importer(this.url, {this.images});
  final String url;

  /// Shared screenshots / cookbook photos (already downscaled), instead of a link.
  final List<String>? images;

  /// Set once this import has failed and the queue moved past it.
  bool retired = false;

  /// Set by the app: the folder of a saved recipe with this canonical video link, if any.
  static String? Function(String webpageUrl)? alreadySaved;

  void markQueued(int place) => _set((s) => s.waiting = place == 1 ? 'Next in line' : 'In line · $place to go before it');
  final state = ValueNotifier<ImportState>(ImportState());
  Map<String, dynamic>? _p;

  void _set(void Function(ImportState s) f) {
    final s = state.value;
    f(s);
    state.value = ImportState()
      ..stage = s.stage
      ..notes.addAll(s.notes)
      ..seconds.addAll(s.seconds)
      ..error = s.error
      ..waiting = s.waiting
      ..card = s.card
      ..dir = s.dir
      ..web = s.web
      ..already = s.already;
  }

  Future<void> run() async {
    _set((s) => s.waiting = null);
    _p ??= jsonDecode(await rootBundle.loadString('assets/extract/prompts.json')) as Map<String, dynamic>;
    final root = await Store.root();
    final dir = Directory('${root.path}/${DateTime.now().millisecondsSinceEpoch}');
    dir.createSync(recursive: true);
    _set((s) => s.dir = dir.path);
    final sw = Stopwatch()..start();
    void lap(Stage st) {
      _set((s) => s.seconds[st] = sw.elapsedMilliseconds / 1000);
      sw.reset();
    }

    try {
      if (images != null) return await _runImages(dir, lap);
      if (!isVideoUrl(url)) return await _runWeb(dir, lap);
      // 1. fetch
      _set((s) => s.stage = Stage.fetch);
      final f = Map<String, dynamic>.from(
          await _native.invokeMethod('fetch', {'url': url, 'dir': dir.path}) as Map);
      final meta = jsonDecode(f['meta'] as String) as Map<String, dynamic>;
      File('${dir.path}/meta.json').writeAsStringSync(jsonEncode({
        for (final k in ['id', 'webpage_url', 'extractor_key', 'title', 'uploader', 'channel', 'duration',
          'description', 'thumbnail', 'upload_date'])
          k: meta[k],
        'shared_url': url, // the link as it was shared (short links resolve to a different webpage_url)
      }));
      // the same video already saved under another link (a short share link, a different post URL):
      // open that one instead of saving it twice, and remember this link on it
      final dupe = alreadySaved?.call('${meta['webpage_url'] ?? ''}');
      if (dupe != null) {
        try {
          dir.deleteSync(recursive: true);
          final mf = File('$dupe/meta.json');
          final m = jsonDecode(mf.readAsStringSync()) as Map<String, dynamic>;
          m['links'] = {...(m['links'] as List? ?? const []), url}.toList();
          mf.writeAsStringSync(jsonEncode(m));
        } catch (_) {}
        _set((s) {
          s.dir = dupe;
          s.card = jsonDecode(File('$dupe/recipe.json').readAsStringSync()) as Map<String, dynamic>;
          s.already = true;
          s.notes[Stage.fetch] = 'Already saved';
          s.stage = Stage.done;
        });
        return;
      }
      _set((s) => s.notes[Stage.fetch] =
          '${meta['extractor_key'] ?? ''} · ${(meta['duration'] as num?)?.round() ?? '?'}s${f['video'] == null ? ' · no video copy' : ''}');
      lap(Stage.fetch);

      // 2 + 3. speech and on-screen text at the same time (different models, separate limits)
      _set((s) => s.stage = Stage.listen);
      _needKey();
      Future<String> hear() async {
        final tr = f['audio'] != null ? await _transcribe(File(f['audio'] as String)) : '';
        File('${dir.path}/transcript.txt').writeAsStringSync(tr);
        // timed speech: lets each method step point at its moment in the video
        File('${dir.path}/segments.json').writeAsStringSync(jsonEncode(tr.isEmpty ? [] : _segments));
        _set((s) => s.notes[Stage.listen] = tr.isEmpty ? 'no speech (music only)' : '${_words(tr)} words');
        return tr;
      }

      Future<String> look() async {
        var sc = '';
        if (f['video'] != null) {
          final grids = List<String>.from(
              await _native.invokeMethod('grids', {'video': f['video'], 'dir': dir.path}) as List);
          if (grids.isNotEmpty) sc = await _readScreen(grids);
        }
        File('${dir.path}/on_screen.txt').writeAsStringSync(sc);
        _set((s) => s.notes[Stage.look] = sc.isEmpty ? 'no recipe text on screen' : '${sc.split('\n').length} lines');
        return sc;
      }

      final both = await Future.wait([hear(), look()]);
      final transcript = both[0], screen = both[1];
      lap(Stage.listen);
      _set((s) => s.stage = Stage.look);
      lap(Stage.look);

      // 4. card
      _set((s) => s.stage = Stage.write);
      final r = await _structure(meta, transcript, screen);
      _save(dir, r.$1);
      _set((s) {
        s.notes[Stage.write] = '${(r.$1['ingredients'] as List).length} ingredients · ${r.$2} pass${r.$2 > 1 ? 'es' : ''}';
        s.card = r.$1;
        s.stage = Stage.done;
      });
      lap(Stage.write);
    } catch (e) {
      _set((s) => s.error = e is PlatformException ? (e.message ?? e.code) : '$e'.replaceFirst('FormatException: ', ''));
    }
  }

  /// Last gate before a card is kept: it must be a real recipe (a title and at
  /// least two ingredients), and repeats of the same ingredient in the same
  /// part of the dish are merged. An empty card is thrown away with a clear reason.
  void _save(Directory dir, Map<String, dynamic> card) {
    final title = '${card['title'] ?? ''}'.trim();
    final ings = (card['ingredients'] as List? ?? const []).cast<Map>();
    if (card['is_recipe'] == false || title.isEmpty || title == 'null' || ings.length < 2) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
      throw const FormatException(
          "Mise couldn't find a recipe in that one. If the recipe is only shown in pictures, share a screenshot of it instead.");
    }
    card['ingredients'] = mergeRepeats(ings);
    File('${dir.path}/recipe.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(card));
  }

  void _needKey() {
    if (groqKey.isEmpty) throw const FormatException('Add your Groq key in Settings (the gear on Home), then tap Try again.');
  }

  /// Screenshots / cookbook pages / handwritten cards → vision transcription → card writer.
  Future<void> _runImages(Directory dir, void Function(Stage) lap) async {
    _set((s) {
      s.stage = Stage.look;
      s.web = true;
    });
    final kept = <String>[];
    for (var k = 0; k < images!.length; k++) {
      final f = File(images![k]);
      if (!f.existsSync()) continue;
      final to = '${dir.path}/photo$k.jpg';
      f.copySync(to);
      kept.add(to);
    }
    if (kept.isEmpty) throw const FileSystemException("Couldn't read those images");
    _needKey();
    File(kept.first).copySync('${dir.path}/thumb.jpg');
    final parts = <String>[];
    for (var k = 0; k < kept.length; k += 3) {
      parts.add(await _readScreen(kept.sublist(k, (k + 3).clamp(0, kept.length)), prompt: _photoPrompt));
    }
    final text = parts.where((t) => t.isNotEmpty).join('\n');
    if (text.isEmpty) throw const FormatException("Couldn't find a recipe in those images");
    final meta = {'webpage_url': null, 'extractor_key': 'Photo', 'title': 'Photo', 'uploader': null, 'description': text};
    File('${dir.path}/meta.json').writeAsStringSync(jsonEncode(meta));
    File('${dir.path}/transcript.txt').writeAsStringSync('');
    File('${dir.path}/on_screen.txt').writeAsStringSync(text);
    _set((s) => s.notes[Stage.look] = '${kept.length} image${kept.length == 1 ? '' : 's'} · ${text.split('\n').length} lines read');
    lap(Stage.look);
    _set((s) => s.stage = Stage.write);
    final r = await _structure(meta, '', '');
    _save(dir, r.$1);
    _set((s) {
      s.notes[Stage.write] = '${(r.$1['ingredients'] as List).length} ingredients';
      s.card = r.$1;
      s.stage = Stage.done;
    });
    lap(Stage.write);
  }

  static const _photoPrompt = """These are photos or screenshots of a recipe: a cookbook page, a social media post or carousel, or a handwritten card.
Transcribe all the recipe text exactly, in reading order: title, servings, times, every ingredient with its quantity, every method step, notes.
For handwriting, do your best and mark words you can't read as [?]. Plain lines only, no commentary. If there is no recipe at all, reply NONE.""";

  /// Recipe website: page → (JSON-LD or text) → the same card writer. No video stages.
  Future<void> _runWeb(Directory dir, void Function(Stage) lap) async {
    _set((s) {
      s.stage = Stage.fetch;
      s.web = true;
    });
    final page = await readRecipePage(url);
    if (page.image != null) await downloadTo(Uri.parse(url).resolve(page.image!).toString(), File('${dir.path}/thumb.jpg'));
    final meta = {
      'webpage_url': url,
      'extractor_key': 'Web',
      'title': page.title,
      'uploader': page.site,
      'description': page.text,
      'thumbnail': page.image,
    };
    File('${dir.path}/meta.json').writeAsStringSync(jsonEncode(meta));
    File('${dir.path}/transcript.txt').writeAsStringSync('');
    File('${dir.path}/on_screen.txt').writeAsStringSync('');
    _set((s) => s.notes[Stage.fetch] = '${page.site} · ${page.structured ? 'recipe data found' : 'read the page text'}');
    lap(Stage.fetch);
    _needKey();
    _set((s) {
      s.notes[Stage.listen] = 'a web page, no video';
      s.notes[Stage.look] = 'a web page, no video';
      s.stage = Stage.write;
    });
    final r = await _structure(meta, '', '');
    _save(dir, r.$1);
    _set((s) {
      s.notes[Stage.write] = '${(r.$1['ingredients'] as List).length} ingredients';
      s.card = r.$1;
      s.stage = Stage.done;
    });
    lap(Stage.write);
  }

  // ---------- Groq ----------

  Future<Map<String, dynamic>> _post(String path, List<int> body, String contentType) async {
    for (var i = 0;; i++) {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 30);
      try {
        final req = await c.postUrl(Uri.parse('$_api$path'));
        req.headers
          ..set('Authorization', 'Bearer $groqKey')
          ..set('Content-Type', contentType)
          ..set('User-Agent', 'mise/0.1');
        req.add(body);
        final res = await req.close().timeout(const Duration(seconds: 180));
        final text = await res.transform(utf8.decoder).join();
        if (res.statusCode == 200) {
          _set((s) => s.waiting = null);
          return jsonDecode(text) as Map<String, dynamic>;
        }
        final limited = (res.statusCode == 429 || res.statusCode == 413) &&
            (text.contains('rate_limit') || text.contains('tokens per minute'));
        if (limited && i < 4) {
          final wait = double.tryParse(res.headers.value('retry-after') ?? '') ?? 30.0 * (i + 1);
          _set((s) => s.waiting = 'Free-tier limit, waiting ${wait.round()}s');
          await Future.delayed(Duration(milliseconds: (wait * 1000).round()));
          continue;
        }
        throw HttpException('Groq ${res.statusCode}: ${text.length > 300 ? text.substring(0, 300) : text}');
      } finally {
        c.close();
      }
    }
  }

  Future<Map<String, dynamic>> _json(String path, Map<String, dynamic> body) =>
      _post(path, utf8.encode(jsonEncode(body)), 'application/json');

  List<Map<String, dynamic>> _segments = [];

  Future<String> _transcribe(File audio) async {
    final b = 'mise${DateTime.now().microsecondsSinceEpoch}';
    final parts = <int>[];
    void field(String n, String v) =>
        parts.addAll(utf8.encode('--$b\r\nContent-Disposition: form-data; name="$n"\r\n\r\n$v\r\n'));
    field('model', _p!['models']['whisper'] as String);
    field('response_format', 'verbose_json');
    field('temperature', '0');
    parts
      ..addAll(utf8.encode('--$b\r\nContent-Disposition: form-data; name="file"; filename="audio.mp3"\r\n'
          'Content-Type: audio/mpeg\r\n\r\n'))
      ..addAll(audio.readAsBytesSync())
      ..addAll(utf8.encode('\r\n--$b--\r\n'));
    final r = await _post('/audio/transcriptions', parts, 'multipart/form-data; boundary=$b');
    final segs = [
      for (final g in (r['segments'] as List? ?? const []))
        if ((g['no_speech_prob'] as num? ?? 0) < .5 &&
            (g['avg_logprob'] as num? ?? 0) > -1.0 &&
            (g['compression_ratio'] as num? ?? 1) < 2.4)
          {'start': g['start'], 'end': g['end'], 'text': (g['text'] as String).trim()},
    ];
    _segments = segs;
    final text = segs.map((g) => g['text']).join(' ').trim();
    // music-only videos make whisper "hear" filler; a handful of words = no speech
    return _words(text) < 12 ? '' : text;
  }

  int _words(String t) => RegExp(r'[a-zA-Z]{3,}').allMatches(t).length;

  Future<String> _readScreen(List<String> grids, {String? prompt}) async {
    final r = await _json('/chat/completions', {
      'model': _p!['models']['vision'],
      'temperature': 0.1,
      'max_completion_tokens': 1500,
      'reasoning_effort': 'none',
      'frequency_penalty': 0.5,
      'messages': [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': prompt ?? _p!['ocr']},
            for (final g in grids.take(3))
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/jpeg;base64,${base64Encode(File(g).readAsBytesSync())}'}
              },
          ],
        }
      ],
    });
    var text = (r['choices'][0]['message']['content'] as String?) ?? '';
    text = text.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').trim();
    return text.toUpperCase().startsWith('NONE') ? '' : _dedupe(text);
  }

  static String _dedupe(String t) {
    final seen = <String>{};
    final out = <String>[];
    for (final l in t.split('\n')) {
      final k = l.trim().toLowerCase();
      if (k.isEmpty || !seen.add(k)) continue;
      out.add(l.trim());
      if (out.length >= 80) break;
    }
    return out.join('\n');
  }

  static int _tok(String t) => t.length ~/ 3.2 + 1;

  static String _cleanCaption(String? c) {
    c = (c ?? '').replaceAll(RegExp(r'https?://\S+'), '');
    c = c.replaceAll(
        RegExp(r'^.*(subscribe|follow me|instagram|facebook|tiktok|twitter|patreon|business enquir|#\w+\s*$).*$',
            multiLine: true, caseSensitive: false),
        '');
    return c.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  (Map<String, dynamic>, int) _fit(Map<String, dynamic> src, int fixed, int limit, List<String> order) {
    src = Map.of(src);
    for (final f in order) {
      final over = fixed + _tok(jsonEncode(src)) - limit;
      final v = src[f] as String?;
      if (over > 0 && v != null && v.isNotEmpty) {
        src[f] = '${v.substring(0, math.max(0, v.length - (over * 3.2).round() - 20))} …[trimmed]';
      }
    }
    return (src, fixed + _tok(jsonEncode(src)));
  }

  Future<Map<String, dynamic>> _call(Map<String, dynamic> schema, Map<String, dynamic> src, int nIn, String task) async {
    final tpm = _p!['tpm'] as int;
    final body = {
      'model': _p!['models']['llm'],
      'temperature': 0.2,
      'reasoning_effort': 'low',
      'max_completion_tokens': math.max(2000, tpm - nIn - 150),
      'messages': [
        {'role': 'system', 'content': '${_p!['system']}$task'},
        {'role': 'user', 'content': jsonEncode(src)},
      ],
      'response_format': {
        'type': 'json_schema',
        'json_schema': {'name': 'recipe', 'strict': true, 'schema': schema}
      },
    };
    // strict mode can still emit a document that misses the schema: try again
    // with a different sample (not temperature 0, which repeats the same choice)
    Map<String, dynamic>? r;
    for (var attempt = 0;; attempt++) {
      try {
        r = await _json('/chat/completions', body);
        break;
      } on HttpException catch (e) {
        final schemaMiss = e.message.contains('json_validate_failed') || e.message.contains('does not match the expected schema');
        if (attempt >= 2 || !(schemaMiss || e.message.contains('max completion tokens'))) rethrow;
        body['temperature'] = attempt == 0 ? 0.5 : 0.8;
      }
    }
    return jsonDecode(r['choices'][0]['message']['content'] as String) as Map<String, dynamic>;
  }

  Future<(Map<String, dynamic>, int)> _structure(Map<String, dynamic> meta, String transcript, String screen) async {
    final src = <String, dynamic>{
      'url': meta['webpage_url'],
      'platform': meta['extractor_key'],
      'creator': meta['uploader'] ?? meta['channel'],
      'video_title': meta['title'],
      'duration_s': meta['duration'],
      'caption': _cleanCaption(meta['description'] as String?),
      'transcript': transcript,
      'on_screen': screen,
    };
    final sysT = _tok(_p!['system'] as String) + 60;
    final fixed = sysT + _tok(jsonEncode(_p!['recipe']));
    final nIn = fixed + _tok(jsonEncode(src));
    if (nIn <= (_p!['max_in'] as int)) {
      return (_expand(await _call(_p!['recipe'] as Map<String, dynamic>, src, nIn, '')), 1);
    }
    // long recipe: two passes, each inside one minute's free-tier budget
    final ingS = _p!['ingredients_only'] as Map<String, dynamic>;
    final (s1, n1) = _fit(src, sysT + _tok(jsonEncode(ingS)), 4200, ['transcript', 'on_screen', 'caption']);
    final ing = await _call(ingS, s1, n1,
        '\nTASK: return ONLY the full ingredient list. Include every ingredient in every section.');
    final names = {for (final i in ing['ingredients'] as List) i['n'] as String}.toList()..sort();
    final restS = _p!['rest'] as Map<String, dynamic>;
    final (s2, n2) = _fit({...src, 'ingredient_names': names}, sysT + _tok(jsonEncode(restS)), 5200,
        ['caption', 'on_screen', 'transcript']);
    final rest = await _call(restS, s2, n2,
        "\nTASK: the ingredient list is already done (ingredient_names); return everything else. Steps' `uses` must use those names.");
    return (_expand({...rest, ...ing}), 2);
  }

  static const _ing = {
    'g': 'group', 'n': 'name', 'on': 'original_name', 'p': 'prep', 'q': 'metric_qty', 'u': 'metric_unit',
    'oq': 'original_qty', 'ou': 'original_unit', 'tt': 'to_taste', 'opt': 'optional', 'est': 'estimated', 'src': 'source',
    'a': 'art_key', 'cat': 'category',
  };
  static const _step = {'t': 'text', 'min': 'minutes', 'c': 'temp_c', 'ot': 'temp_original', 'uses': 'ingredients_used'};

  /// The model likes typographic hyphens/spaces Outfit has no glyphs for.
  static Map<String, dynamic> _expand(Map<String, dynamic> c) => jsonDecode(jsonEncode(_expandRaw(c))
      .replaceAll(RegExp('[‐‑‒]'), '-')
      .replaceAll(RegExp('[   ]'), ' ')) as Map<String, dynamic>;

  static const _diet = {'vegetarian', 'vegan', 'pescatarian', 'gluten_free', 'dairy_free', 'halal', 'contains_pork', 'contains_alcohol'};

  static const _srcs = {'caption', 'speech', 'on_screen', 'inferred'};
  static const _cats = {'veg', 'fruit', 'herb', 'spice', 'meat', 'seafood', 'dairy', 'grain', 'legume', 'nut', 'baking', 'sauce', 'oil', 'drink', 'other'};
  static const _units = {'g', 'kg', 'ml', 'l', 'pcs', 'cloves', 'pods', 'leaves', 'sprigs', 'slices', 'pinch'};
  static const _unitAlias = {
    'gram': 'g', 'grams': 'g', 'gr': 'g', 'kilogram': 'kg', 'kilograms': 'kg', 'millilitre': 'ml', 'milliliter': 'ml', 'millilitres': 'ml',
    'milliliters': 'ml', 'litre': 'l', 'liter': 'l', 'litres': 'l', 'liters': 'l', 'piece': 'pcs', 'pieces': 'pcs', 'pc': 'pcs',
    'clove': 'cloves', 'pod': 'pods', 'leaf': 'leaves', 'sprig': 'sprigs', 'slice': 'slices', 'pinches': 'pinch',
  };

  /// The labels are free text now (a stray label used to fail the whole
  /// import): fold them back into the known sets.
  static Map tidyIngredient(Map i) {
    final out = Map.of(i);
    final src = '${i['src'] ?? ''}'.toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
    out['src'] = _srcs.contains(src) ? src : src.contains('screen') || src.contains('text') ? 'on_screen' : src.contains('speech') || src.contains('transcript') || src.contains('audio') || src.contains('said') || src.contains('voice') ? 'speech' : src.contains('caption') || src.contains('description') ? 'caption' : 'inferred';
    final cat = '${i['cat'] ?? ''}'.toLowerCase().trim();
    out['cat'] = _cats.contains(cat) ? cat : cat.startsWith('veg') ? 'veg' : cat.contains('bean') || cat.contains('pulse') ? 'legume' : cat.contains('condiment') ? 'sauce' : 'other';
    if (i['u'] != null) {
      final u = '${i['u']}'.toLowerCase().trim().replaceAll('.', '');
      out['u'] = _units.contains(u) ? u : _unitAlias[u];
    }
    return out;
  }

  static Map<String, dynamic> _expandRaw(Map<String, dynamic> c) => {
        ...c,
        'dietary': [for (final d in (c['dietary'] as List? ?? const [])) if (_diet.contains('$d')) d],
        'ingredients': [
          for (final i in (c['ingredients'] as List? ?? const []))
            {
              for (final e in tidyIngredient(i as Map).entries)
                _ing[e.key] ?? e.key:
                    // the model sometimes writes its snake_case art key into the name
                    (e.key == 'n' || e.key == 'on') && e.value is String ? (e.value as String).replaceAll('_', ' ') : e.value
            }
        ],
        'steps': [
          for (final s in (c['steps'] as List? ?? const []))
            {for (final e in (s as Map).entries) _step[e.key] ?? e.key: e.value}
        ],
      };
}
