import 'dart:async';

import 'package:flutter/services.dart';

/// Android side: share target, cook-mode volume keys, keep-awake, share sheet.
class Native {
  static const ch = MethodChannel('mise/native');
  static final _volume = StreamController<bool>.broadcast(); // true = next (volume down)
  static final _share = StreamController<dynamic>.broadcast(); // String link or {images: [...]}
  static Stream<bool> get volumeKeys => _volume.stream;
  static final _voice = StreamController<String>.broadcast();
  /// Phrases heard while hands-free is on.
  static Stream<String> get voice => _voice.stream;
  /// Hands-free listening on/off; false if the mic or recogniser isn't available yet.
  static Future<bool> handsFree(bool on) async => await ch.invokeMethod<bool>('handsFree', {'on': on}) ?? false;
  static Stream<dynamic> get shared => _share.stream;

  static void listen() {
    ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onShare':
          if (call.arguments != null) _share.add(call.arguments);
        case 'volumeKey':
          _volume.add(call.arguments == true);
        case 'onVoice':
          _voice.add('${call.arguments}');
        case 'onInstall':
          _install.add(Map<String, dynamic>.from(call.arguments as Map));
      }
    });
  }

  static Future<dynamic> takeShare() => ch.invokeMethod<dynamic>('takeShare');

  // ---- in-app updates ----
  static final _install = StreamController<Map<String, dynamic>>.broadcast();
  /// {status: confirm | done | failed, message?}
  static Stream<Map<String, dynamic>> get installResults => _install.stream;
  /// {version, code, sdk, canInstall, silent, unmetered}
  static Future<Map<String, dynamic>> appInfo() async => Map<String, dynamic>.from(await ch.invokeMethod<Map>('appInfo') ?? {});
  static Future<String?> sha256(String path) => ch.invokeMethod<String>('sha256', {'path': path});
  /// Ask for SMS access (for M-Pesa import); true if allowed.
  static Future<bool> smsAccess() async => await ch.invokeMethod<bool>('smsAccess') ?? false;
  /// MPESA messages after [since] (ms): [{t, body}], newest first.
  static Future<List<Map>> mpesaMessages(int since) async => ((await ch.invokeMethod<List>('mpesaMessages', {'since': since})) ?? const []).cast<Map>();
  /// A product barcode (EAN/UPC) from Google's scanner screen; null if cancelled.
  static Future<String?> scanBarcode() => ch.invokeMethod<String>('scanBarcode');
  static Future<void> installSettings() => ch.invokeMethod('installSettings');
  static Future<void> installApk(String path) => ch.invokeMethod('installApk', {'path': path});
  static Future<void> cookMode(bool on) => ch.invokeMethod('cookMode', {'on': on});
  /// Local notification at [at] (fires within about a minute of it).
  static Future<void> schedule(int id, DateTime at, String title, String body, {bool quiet = false, String? route}) =>
      ch.invokeMethod('schedule', {'id': id, 'at': at.millisecondsSinceEpoch, 'title': title, 'body': body, 'quiet': quiet, 'route': route});
  static Future<void> cancel(int id) => ch.invokeMethod('cancel', {'id': id});

  /// Voice notes for Ask Mise (m4a, sent to Groq whisper).
  static Future<String?> recStart() => ch.invokeMethod<String>('recStart');
  static Future<String?> recStop() => ch.invokeMethod<String>('recStop');

  /// Opens the camera app; true if a photo was saved to [path].
  static Future<bool> takePhoto(String path) async => await ch.invokeMethod<bool>('takePhoto', {'path': path}) ?? false;

  static Future<void> shareFile(String path, {String mime = 'application/zip', String title = 'Save backup'}) =>
      ch.invokeMethod('shareFile', {'path': path, 'mime': mime, 'title': title});
  /// Automatic backups into a folder you pick (works with the app closed).
  static Future<String?> pickBackupFolder() => ch.invokeMethod<String>('pickBackupFolder');
  static Future<Map> backupStatus() async => await ch.invokeMethod<Map>('backupStatus') ?? {};
  static Future<void> setAutoBackup(bool on) => ch.invokeMethod('setAutoBackup', {'on': on});
  static Future<String?> backupToFolder() => ch.invokeMethod<String>('backupToFolder');

  /// Foreground service + notification while recipes import (keeps going with the app closed).
  static Future<void> importService(bool on, String text) =>
      ch.invokeMethod('importService', {'on': on, 'text': text}).catchError((_) {});

  /// A photo from the gallery, saved (≤1600 px, upright) to [out]; null if cancelled.
  static Future<String?> pickImage(String out) => ch.invokeMethod<String>('pickImage', {'out': out});

  /// Shrink + straighten a photo (e.g. a full-size camera shot) into [out].
  static Future<String?> shrink(String path, String out) => ch.invokeMethod<String>('shrink', {'path': path, 'out': out});

  /// Home-screen widget: what to show, ask the launcher to place it, how many are placed.
  /// The home-screen widget's day: {date, breakfast|lunch|dinner: {title, photo, recipe, time}, ideas: [...]}.
  static Future<void> widgetData(String json) => ch.invokeMethod('widgetData', {'json': json}).catchError((_) {});
  static Future<bool> widgetPin() async => await ch.invokeMethod<bool>('widgetPin') ?? false;
  static Future<int> widgetPlaced() async => await ch.invokeMethod<int>('widgetPlaced') ?? 0;

  /// yt-dlp's flat listing (JSON) of a creator's latest posts.
  static Future<String?> profile(String url) => ch.invokeMethod<String>('profile', {'url': url});

  /// Small stills for each method step (null times are skipped); returns how many exist.
  static Future<int> stepFrames(String video, String dir, List<double?> times) async =>
      await ch.invokeMethod<int>('stepFrames', {'video': video, 'dir': dir, 'times': times}) ?? 0;

  static Future<String?> pickFile() => ch.invokeMethod<String>('pickFile');
  static Future<void> speak(String text) => ch.invokeMethod('speak', {'text': text});
  static Future<void> stopSpeak() => ch.invokeMethod('stopSpeak');

  static Future<void> shareText(String text, {String title = 'Share'}) =>
      ch.invokeMethod('shareText', {'text': text, 'title': title});
}
