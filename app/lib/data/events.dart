import 'dart:convert';
import 'dart:io';

import '../extract/pipeline.dart';

/// Append-only local event log (events.jsonl) — the raw material for Wrapped.
/// One JSON object per line: {"t": ms, "e": type, ...fields}. Never leaves the phone.
class Events {
  static File? _f;

  static Future<void> init() async {
    final root = await Store.root();
    _f = File('${root.parent.path}/events.jsonl');
  }

  static void log(String type, [Map<String, Object?> data = const {}]) {
    final f = _f;
    if (f == null) return;
    try {
      f.writeAsStringSync('${jsonEncode({'t': DateTime.now().millisecondsSinceEpoch, 'e': type, ...data})}\n',
          mode: FileMode.append, flush: false);
    } catch (_) {}
  }

  /// Every event between [from] and [to] (inclusive start, exclusive end).
  static List<Map<String, dynamic>> range(DateTime from, DateTime to) {
    final f = _f;
    if (f == null || !f.existsSync()) return [];
    final a = from.millisecondsSinceEpoch, b = to.millisecondsSinceEpoch;
    final out = <Map<String, dynamic>>[];
    for (final line in f.readAsLinesSync()) {
      if (line.isEmpty) continue;
      try {
        final m = jsonDecode(line) as Map<String, dynamic>;
        final t = m['t'] as int;
        if (t >= a && t < b) out.add(m);
      } catch (_) {}
    }
    return out;
  }
}
