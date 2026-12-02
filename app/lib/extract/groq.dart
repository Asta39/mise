import 'dart:convert';
import 'dart:io';

import 'pipeline.dart' show groqKey;

/// Small Groq client for things outside the import pipeline (Ask Mise, backfills).
/// Waits out free-tier per-minute limits instead of failing.
class Groq {
  static const _api = 'https://api.groq.com/openai/v1';
  static const llm = 'openai/gpt-oss-120b';
  static const whisper = 'whisper-large-v3-turbo';
  static const visionModel = 'qwen/qwen3.8-27b';

  static Future<Map<String, dynamic>> _post(String path, List<int> body, String type,
      {void Function(String?)? onWait}) async {
    for (var i = 0;; i++) {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 30);
      try {
        final req = await c.postUrl(Uri.parse('$_api$path'));
        req.headers
          ..set('Authorization', 'Bearer $groqKey')
          ..set('Content-Type', type)
          ..set('User-Agent', 'mise/0.1');
        req.add(body);
        final res = await req.close().timeout(const Duration(seconds: 120));
        final text = await res.transform(utf8.decoder).join();
        if (res.statusCode == 200) {
          onWait?.call(null);
          return jsonDecode(text) as Map<String, dynamic>;
        }
        final limited = (res.statusCode == 429 || res.statusCode == 413) &&
            (text.contains('rate_limit') || text.contains('tokens per minute'));
        if (limited && i < 4) {
          final wait = double.tryParse(res.headers.value('retry-after') ?? '') ?? 20.0 * (i + 1);
          onWait?.call('Free-tier limit, waiting ${wait.round()}s');
          await Future.delayed(Duration(milliseconds: (wait * 1000).round()));
          continue;
        }
        throw HttpException('Groq ${res.statusCode}: ${text.length > 240 ? text.substring(0, 240) : text}');
      } finally {
        c.close();
      }
    }
  }

  /// Streamed chat completion (server-sent events): yields text as it arrives.
  /// Cancelling the subscription closes the connection (the stop button).
  static Stream<String> stream({
    required List<Map<String, String>> messages,
    int maxTokens = 1400,
    void Function(String?)? onWait,
  }) async* {
    final body = <String, dynamic>{
      'model': llm,
      'temperature': 0.6,
      'reasoning_effort': 'low',
      'include_reasoning': false, // only the answer, no thinking tokens
      'max_completion_tokens': maxTokens,
      'stream': true,
      'messages': messages,
    };
    for (var i = 0;; i++) {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 30);
      try {
        final req = await c.postUrl(Uri.parse('$_api/chat/completions'));
        req.headers
          ..set('Authorization', 'Bearer $groqKey')
          ..set('Content-Type', 'application/json')
          ..set('Accept', 'text/event-stream')
          ..set('User-Agent', 'mise/0.1');
        req.add(utf8.encode(jsonEncode(body)));
        final res = await req.close().timeout(const Duration(seconds: 60));
        if (res.statusCode != 200) {
          final text = await res.transform(utf8.decoder).join();
          final limited = res.statusCode == 429 && (text.contains('rate_limit') || text.contains('tokens per minute'));
          if (limited && i < 4) {
            final wait = double.tryParse(res.headers.value('retry-after') ?? '') ?? 20.0 * (i + 1);
            onWait?.call('Free-tier limit, back in ${wait.round()}s');
            await Future.delayed(Duration(milliseconds: (wait * 1000).round()));
            continue;
          }
          if (res.statusCode == 400 && text.contains('include_reasoning') && body.remove('include_reasoning') != null) {
            continue; // older API: retry without the flag
          }
          throw HttpException('Groq ${res.statusCode}: ${text.length > 240 ? text.substring(0, 240) : text}');
        }
        onWait?.call(null);
        await for (final line in res.transform(utf8.decoder).transform(const LineSplitter())) {
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data == '[DONE]') return;
          try {
            final j = jsonDecode(data) as Map<String, dynamic>;
            final d = (j['choices'] as List?)?.firstOrNull?['delta']?['content'];
            if (d is String && d.isNotEmpty) yield d;
          } catch (_) {}
        }
        return;
      } finally {
        c.close(force: true);
      }
    }
  }

  /// Look at one photo and answer with a JSON object (the vision model doesn't
  /// do strict schemas, so the object is pulled out of its reply).
  static Future<Map<String, dynamic>> visionJson(String prompt, File image, {void Function(String?)? onWait}) async {
    final body = {
      'model': visionModel,
      'temperature': 0.2,
      'max_completion_tokens': 900,
      'reasoning_effort': 'none',
      'messages': [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': prompt},
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/jpeg;base64,${base64Encode(image.readAsBytesSync())}'}
            },
          ],
        }
      ],
    };
    final r = await _post('/chat/completions', utf8.encode(jsonEncode(body)), 'application/json', onWait: onWait);
    var text = (r['choices'][0]['message']['content'] as String?) ?? '';
    text = text.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '');
    final a = text.indexOf('{'), b = text.lastIndexOf('}');
    if (a < 0 || b <= a) throw const FormatException("Couldn't read the photo. Try another?");
    return jsonDecode(text.substring(a, b + 1)) as Map<String, dynamic>;
  }

  /// Strict-JSON chat completion.
  static Future<Map<String, dynamic>> json({
    required String system,
    required String user,
    required Map<String, dynamic> schema,
    String name = 'answer',
    int maxTokens = 3000,
    void Function(String?)? onWait,
  }) async {
    final body = {
      'model': llm,
      'temperature': 0.4,
      'reasoning_effort': 'low',
      'max_completion_tokens': maxTokens,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
      'response_format': {
        'type': 'json_schema',
        'json_schema': {'name': name, 'strict': true, 'schema': schema}
      },
    };
    final r = await _post('/chat/completions', utf8.encode(jsonEncode(body)), 'application/json', onWait: onWait);
    return jsonDecode(r['choices'][0]['message']['content'] as String) as Map<String, dynamic>;
  }

  /// Plain transcription of a short voice note (m4a).
  static Future<String> voice(File audio) async {
    final b = 'mise${DateTime.now().microsecondsSinceEpoch}';
    final parts = <int>[];
    void field(String n, String v) =>
        parts.addAll(utf8.encode('--$b\r\nContent-Disposition: form-data; name="$n"\r\n\r\n$v\r\n'));
    field('model', whisper);
    field('response_format', 'json');
    field('temperature', '0');
    field('prompt', 'A question about cooking: recipes, ingredients, sukuma, ugali, pilau, chapati, githeri.');
    parts
      ..addAll(utf8.encode('--$b\r\nContent-Disposition: form-data; name="file"; filename="voice.m4a"\r\n'
          'Content-Type: audio/mp4\r\n\r\n'))
      ..addAll(audio.readAsBytesSync())
      ..addAll(utf8.encode('\r\n--$b--\r\n'));
    final r = await _post('/audio/transcriptions', parts, 'multipart/form-data; boundary=$b');
    return '${r['text'] ?? ''}'.trim();
  }

  /// Timed transcription: kept segments [{start, end, text}], speech-only.
  static Future<List<Map<String, dynamic>>> segments(File audio) async {
    final b = 'mise${DateTime.now().microsecondsSinceEpoch}';
    final parts = <int>[];
    void field(String n, String v) =>
        parts.addAll(utf8.encode('--$b\r\nContent-Disposition: form-data; name="$n"\r\n\r\n$v\r\n'));
    field('model', whisper);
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
    final words = RegExp(r'[a-zA-Z]{3,}').allMatches(segs.map((s) => s['text']).join(' ')).length;
    return words < 12 ? [] : segs;
  }
}

/// Where each method step happens in the video, from the timed transcript.
/// Steps are matched to speech segments in order by shared words; unmatched → null.
List<double?> stepTimes(List<Map> steps, List<Map> segments) {
  const stop = {
    'the', 'and', 'with', 'into', 'your', 'then', 'until', 'that', 'this', 'about', 'from', 'over', 'some',
    'just', 'them', 'they', 'will', 'add', 'minutes', 'minute', 'for', 'are', 'you', 'all', 'set', 'aside',
  };
  Set<String> words(String s) => RegExp(r'[a-z]{3,}')
      .allMatches(s.toLowerCase())
      .map((m) => m[0]!)
      .map((w) => w.endsWith('s') && w.length > 4 ? w.substring(0, w.length - 1) : w)
      .where((w) => !stop.contains(w))
      .toSet();
  final segWords = [for (final g in segments) words('${g['text']}')];
  final out = <double?>[];
  var from = 0;
  for (final s in steps) {
    final w = words('${s['text']}');
    var best = -1, bestScore = 0.0;
    for (var k = from; k < segments.length; k++) {
      final shared = w.intersection(segWords[k]).length;
      if (shared == 0) continue;
      // prefer earlier segments slightly so steps stay in order without skipping ahead
      final score = shared / (1 + (k - from) * .04);
      if (score > bestScore) {
        bestScore = score;
        best = k;
      }
    }
    if (best >= 0 && bestScore >= 1) {
      out.add((segments[best]['start'] as num).toDouble());
      from = best;
    } else {
      out.add(null);
    }
  }
  return out;
}
