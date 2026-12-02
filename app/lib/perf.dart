import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Frame-time logging for measuring jank on a real phone. Only on when built with
/// --dart-define=MISE_PERF=true; prints one line every 2 s while frames are drawn
/// (adb logcat | grep MISEPERF). With MISE_PERF_AB=true, [mode] cycles 0-4 every
/// 6 s so variants can be compared at the same heat.
class Perf {
  static const on = bool.fromEnvironment('MISE_PERF');
  static const ab = bool.fromEnvironment('MISE_PERF_AB');
  static final mode = ValueNotifier<int>(0);
  static int m(int v) => ab && mode.value == v ? 1 : 0;
  static final _b = <int>[], _r = <int>[];
  static int _last = 0;

  static void start() {
    if (!on) return;
    SchedulerBinding.instance.addTimingsCallback((ts) {
      for (final t in ts) {
        _b.add(t.buildDuration.inMicroseconds);
        _r.add(t.rasterDuration.inMicroseconds);
      }
      if (!ab) {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _last > 2000 && _b.length > 20) {
          _last = now;
          _flush('all');
        }
      }
    });
    if (ab) {
      Timer.periodic(const Duration(seconds: 6), (_) {
        _flush('mode${mode.value}');
        mode.value = (mode.value + 1) % 5;
      });
    }
  }

  static void _flush(String label) {
    if (_b.length < 20) {
      _b.clear();
      _r.clear();
      return;
    }
    String p(List<int> l, double q) => ((l..sort())[(l.length * q).floor().clamp(0, l.length - 1)] / 1000).toStringAsFixed(1);
    final slow = [for (var i = 0; i < _b.length; i++) if (_b[i] + _r[i] > 8300) 1].length;
    debugPrint('MISEPERF $label n=${_b.length} build p50=${p(_b, .5)} p90=${p(_b, .9)} '
        'raster p50=${p(_r, .5)} p90=${p(_r, .9)} p99=${p(_r, .99)} over8ms=$slow');
    _b.clear();
    _r.clear();
  }
}
