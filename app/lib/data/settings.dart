import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../extract/pipeline.dart';

/// Small private preferences file in the app's own storage (no other app can read it).
class Settings {
  static File? _f;
  static Map<String, dynamic> _v = {};

  static Future<void> load() async {
    final root = await Store.root();
    _f = File('${root.parent.path}/settings.json');
    if (_f!.existsSync()) {
      try {
        _v = jsonDecode(_f!.readAsStringSync()) as Map<String, dynamic>;
      } catch (_) {}
    }
    groqKey = '${_v['groqKey'] ?? ''}';
    glass.value = _v['glass'] == true;
  }

  static void _save() => _f?.writeAsStringSync(jsonEncode(_v));

  static String get key => groqKey;
  static set key(String k) {
    groqKey = k.trim();
    _v['groqKey'] = groqKey;
    _save();
  }

  static bool get speakSteps => _v['speakSteps'] == true;
  static set speakSteps(bool b) {
    _v['speakSteps'] = b;
    _save();
  }

  /// 'system' (follow the phone), 'light' or 'dark'.
  static String get theme => '${_v['theme'] ?? 'system'}';
  static set theme(String t) {
    _v['theme'] = t;
    _save();
  }

  /// Morning nudge when something in the kitchen is about to turn (on by default).
  static bool get nudge => _v['nudge'] != false;
  static set nudge(bool b) {
    _v['nudge'] = b;
    _save();
  }

  /// Real liquid glass for the tab bar and the Ask box (off: the enamel finish,
  /// which scrolls smoother and uses less power).
  static final glass = ValueNotifier<bool>(false);
  static void setGlass(bool on) {
    glass.value = on;
    _v['glass'] = on;
    _save();
  }

  /// Check GitHub for a newer Mise, download it on Wi-Fi and install it when you
  /// leave the app (on by default).
  static bool get autoUpdate => _v['autoUpdate'] != false;
  static set autoUpdate(bool b) {
    _v['autoUpdate'] = b;
    _save();
  }

  static int get lastUpdateCheck => (_v['lastUpdateCheck'] as num?)?.toInt() ?? 0;
  static set lastUpdateCheck(int t) {
    _v['lastUpdateCheck'] = t;
    _save();
  }

  /// The copied link + last picked up, so the same clipboard isn't imported again on every tap.
  static String get lastPasted => '${_v['lastPasted'] ?? ''}';
  static set lastPasted(String u) {
    _v['lastPasted'] = u;
    _save();
  }

  static bool get welcomed => _v['welcomed'] == true;
  static set welcomed(bool b) {
    _v['welcomed'] = b;
    _save();
  }

  static bool get backupVideos => _v['backupVideos'] == true;
  static set backupVideos(bool b) {
    _v['backupVideos'] = b;
    _save();
  }
}
