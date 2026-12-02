import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../extract/pipeline.dart';
import '../native.dart';
import 'wrapped_data.dart';
import 'wrapped_source.dart';

/// Small local state for Wrapped: which recaps you've opened, the intention
/// you set for next year, and the Sunday / 1 December notifications.
class WrappedStore {
  static File? _f;
  static Map<String, dynamic> _v = {};
  static const weeklyId = 9100, yearlyId = 9101;

  static Future<void> load() async {
    _f = File('${(await Store.root()).parent.path}/wrapped.json');
    if (_f!.existsSync()) {
      try {
        _v = jsonDecode(_f!.readAsStringSync()) as Map<String, dynamic>;
      } catch (_) {}
    }
  }

  static void _save() => _f?.writeAsStringSync(jsonEncode(_v));

  static Set<String> get seen => {...List<String>.from(_v['seen'] ?? const [])};
  static bool isSeen(String key) => seen.contains(key);
  static void markSeen(String key) {
    _v['seen'] = {...seen, key}.toList();
    _save();
  }

  /// Intention picked at the end of a yearly, reported on in the next one.
  static Map<String, dynamic>? intentionFor(int year) => (_v['intentions'] as Map?)?['$year'] as Map<String, dynamic>?;
  static void setIntention(int year, Intention i) {
    _v['intentions'] = {...?(_v['intentions'] as Map?), '$year': {'kind': i.kind, 'target': i.target, 'label': i.label}};
    _save();
  }

  static Timer? _debounce;

  /// (Re)schedule the next Sunday 18:30 weekly and the 1 Dec yearly, with copy
  /// built from what's actually in them. Debounced: call it on every change.
  static void schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), _schedule);
  }

  static Future<void> _schedule() async {
    try {
      final now = DateTime.now();
      var w = Period.week(now);
      var at = w.to.subtract(const Duration(hours: 5, minutes: 30)); // Sunday 18:30
      if (!now.isBefore(at)) {
        w = Period.week(w.to);
        at = w.to.subtract(const Duration(hours: 5, minutes: 30));
      }
      final s = snapshotFromApp();
      final d = buildWrapped(s, w, now: now);
      final waiting = s.recipes.length - {for (final c in s.cooks) c.recipeId}.length;
      final body = d.n > 0
          ? 'Your week is served. ${d.n} meal${d.n == 1 ? '' : 's'}${d.n >= 3 ? ', one clear favourite' : ''}.'
          : (waiting > 0 ? 'Quiet week in the kitchen. $waiting saved recipe${waiting == 1 ? ' is' : 's are'} waiting.' : 'Your week in the kitchen is ready.');
      // two weeklies in a row unopened → deliver quietly (no sound, no pop-up)
      final prev = w.previous, prev2 = prev.previous;
      final quiet = !isSeen(prev.key) && !isSeen(prev2.key) && (_v['notified'] as List? ?? const []).contains(prev2.key);
      await Native.schedule(weeklyId, at, 'Mise · ${w.label}', body, quiet: quiet);
      _v['notified'] = {...List<String>.from(_v['notified'] ?? const []), w.key}.toList();
      final drop = DateTime(now.year, 12, 1, 18);
      if (now.isBefore(drop)) {
        await Native.schedule(yearlyId, drop, 'Mise · ${now.year}', 'Your year in the kitchen is ready. Let\'s go.');
      }
      _save();
    } catch (_) {}
  }
}
