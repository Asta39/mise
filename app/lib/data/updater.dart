import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../native.dart';
import 'events.dart';
import 'settings.dart';

/// A published Mise release.
class Release {
  Release(this.version, this.notes, this.url, this.size, this.sha256);
  final String version, notes, url;
  final int size;
  final String? sha256;
}

enum UpStage { idle, checking, latest, available, downloading, ready, installing, failed }

class UpState {
  const UpState(this.stage, {this.release, this.progress = 0, this.message});
  final UpStage stage;
  final Release? release;
  final double progress;
  final String? message;
}

/// Android's install errors, in plain words.
String friendlyInstallError(String raw) {
  if (raw.contains('UPDATE_INCOMPATIBLE') || raw.contains('signatures do not match') || raw.contains('CONFLICTING')) {
    return 'This copy of Mise was installed a different way, so it can\'t update itself. Back up in Settings, uninstall, then install from the website once.';
  }
  if (raw.contains('VERSION_DOWNGRADE')) return 'This phone already has a newer build than the release.';
  if (raw.contains('INSUFFICIENT_STORAGE')) return 'Not enough space on the phone for the update.';
  if (raw.contains('ABORTED') || raw.isEmpty) return 'The install was cancelled. Tap Install to try again.';
  return 'The install didn\'t finish. Tap Try again.';
}

/// "1.10.0" > "1.9.2". Leading "v" ignored; missing parts count as 0.
int compareVersions(String a, String b) {
  List<int> p(String v) => [for (final x in v.replaceFirst(RegExp(r'^v'), '').split('+').first.split('.')) int.tryParse(x) ?? 0];
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// Updates from Mise's GitHub releases: check, download (verified against the
/// release's SHA-256), install. With [Settings.autoUpdate] on it checks every
/// 12 hours, downloads on Wi-Fi, and installs the next time you leave the app,
/// so it never restarts while you're using it.
class Updater {
  static const repo = 'Asta39/mise';
  static final state = ValueNotifier<UpState>(const UpState(UpStage.idle));
  static Map<String, dynamic> info = {};
  static String get current => '${info['version'] ?? ''}';
  static bool get silent => info['silent'] == true;
  static String? _dir;
  static AppLifecycleListener? _life;

  /// Called after an automatic download when Android will ask before installing
  /// (main shows a small "Update ready" sheet).
  static void Function(Release r)? onReady;
  static StreamSubscription? _sub;

  static Future<void> init() async {
    try {
      info = await Native.appInfo();
      _dir = '${(await Native.ch.invokeMethod<String>('filesDir'))!}/updates';
    } catch (_) {
      return; // not on Android (tests, web)
    }
    _cleanOld();
    _sub ??= Native.installResults.listen((r) {
      final s = '${r['status']}';
      if (s == 'failed') {
        state.value = UpState(UpStage.failed, release: state.value.release, message: friendlyInstallError('${r['message'] ?? ''}'));
      } else if (s == 'confirm') {
        state.value = UpState(UpStage.ready, release: state.value.release, message: 'Waiting for you to tap Install');
      }
    });
    _life ??= AppLifecycleListener(onHide: _onLeave);
    if (Settings.autoUpdate) unawaited(auto());
  }

  /// Old downloads (this version or older) are no longer needed.
  static void _cleanOld() {
    final d = Directory(_dir!);
    if (!d.existsSync()) return;
    for (final f in d.listSync().whereType<File>()) {
      final m = RegExp(r'mise-(.+)\.apk').firstMatch(f.path.split('/').last);
      if (m == null || compareVersions(m.group(1)!, current) <= 0) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// The automatic path: at most every 12 hours, quietly.
  static Future<void> auto() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - Settings.lastUpdateCheck < const Duration(hours: 12).inMilliseconds && state.value.stage != UpStage.available) return;
    final r = await check(quiet: true);
    if (r == null) return;
    final fresh = await Native.appInfo().catchError((_) => info);
    if (fresh['unmetered'] == true) await download();
    final s = state.value;
    if (s.stage == UpStage.ready && !silent && s.release != null) onReady?.call(s.release!);
  }

  static Future<Release?> check({bool quiet = false}) async {
    if (state.value.stage == UpStage.downloading || state.value.stage == UpStage.installing) return state.value.release;
    state.value = const UpState(UpStage.checking);
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
      final req = await c.getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'));
      req.headers
        ..set('Accept', 'application/vnd.github+json')
        ..set('User-Agent', 'Mise-app');
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      c.close();
      if (res.statusCode != 200) throw HttpException('GitHub said ${res.statusCode}');
      final j = jsonDecode(body) as Map<String, dynamic>;
      Settings.lastUpdateCheck = DateTime.now().millisecondsSinceEpoch;
      final asset = (j['assets'] as List).cast<Map>().where((a) => '${a['name']}'.endsWith('.apk')).firstOrNull;
      final v = '${j['tag_name']}'.replaceFirst(RegExp(r'^v'), '');
      if (asset == null || compareVersions(v, current) <= 0) {
        state.value = const UpState(UpStage.latest);
        return null;
      }
      final r = Release(v, '${j['body'] ?? ''}', '${asset['browser_download_url']}', (asset['size'] as num?)?.toInt() ?? 0,
          '${asset['digest'] ?? ''}'.startsWith('sha256:') ? '${asset['digest']}'.substring(7) : null);
      // already downloaded and verified?
      final f = File(_path(r));
      state.value = f.existsSync() && f.lengthSync() == r.size ? UpState(UpStage.ready, release: r) : UpState(UpStage.available, release: r);
      Events.log('update_found', {'v': v});
      return r;
    } catch (e) {
      state.value = quiet ? const UpState(UpStage.idle) : UpState(UpStage.failed, message: 'Couldn\'t reach GitHub. Check your connection.');
      return null;
    }
  }

  static String _path(Release r) => '$_dir/mise-${r.version}.apk';

  static Future<void> download() async {
    final r = state.value.release;
    if (r == null || state.value.stage == UpStage.downloading) return;
    final out = File(_path(r)), part = File('${out.path}.part');
    if (out.existsSync() && out.lengthSync() == r.size) {
      state.value = UpState(UpStage.ready, release: r);
      return;
    }
    state.value = UpState(UpStage.downloading, release: r);
    try {
      Directory(_dir!).createSync(recursive: true);
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final req = await c.getUrl(Uri.parse(r.url));
      req.headers.set('User-Agent', 'Mise-app');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('Download failed (${res.statusCode})');
      final total = res.contentLength > 0 ? res.contentLength : r.size;
      final sink = part.openWrite();
      var got = 0, shown = 0.0;
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        final p = total > 0 ? got / total : 0.0;
        if (p - shown >= .01) {
          shown = p;
          state.value = UpState(UpStage.downloading, release: r, progress: p);
        }
      }
      await sink.close();
      c.close();
      if (r.sha256 != null) {
        final sum = await Native.sha256(part.path);
        if (sum != r.sha256) {
          part.deleteSync();
          throw const FormatException('The download didn\'t match the release. Try again.');
        }
      }
      part.renameSync(out.path);
      state.value = UpState(UpStage.ready, release: r);
      Events.log('update_downloaded', {'v': r.version});
    } catch (e) {
      try {
        if (part.existsSync()) part.deleteSync();
      } catch (_) {}
      state.value = UpState(UpStage.failed, release: r, message: e is FormatException ? e.message : 'The download stopped. Try again.');
    }
  }

  static Future<void> install() async {
    final r = state.value.release;
    if (r == null) return;
    final fresh = await Native.appInfo().catchError((_) => info);
    if (fresh['canInstall'] != true) {
      state.value = UpState(UpStage.ready, release: r, message: 'Allow Mise to install updates, then tap Install again.');
      await Native.installSettings();
      return;
    }
    state.value = UpState(UpStage.installing, release: r);
    Events.log('update_install', {'v': r.version, 'silent': silent});
    try {
      await Native.installApk(_path(r));
    } catch (e) {
      state.value = UpState(UpStage.failed, release: r, message: '$e');
    }
  }

  /// Auto-install when you leave the app, so it never restarts under you. Only
  /// where Android lets Mise update itself without asking (otherwise the
  /// "Install?" screen would pop up after you'd left).
  static void _onLeave() {
    if (Settings.autoUpdate && silent && state.value.stage == UpStage.ready && state.value.message == null) install();
  }
}
