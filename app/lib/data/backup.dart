import 'dart:io';

import 'package:archive/archive_io.dart';

import '../extract/pipeline.dart';
import 'app_state.dart';

/// One .zip with everything Mise keeps: recipe folders, your photos, kitchen,
/// plan, grocery, cook log, collections. Videos are optional (they're big).
class Backup {
  static Future<Directory> _files() async => (await Store.root()).parent;

  /// Bytes used: (videos, everything else).
  static Future<(int, int)> usage() async {
    var videos = 0, other = 0;
    final root = await _files();
    for (final e in root.listSync(recursive: true).whereType<File>()) {
      final p = e.path;
      if (p.contains('/no_backup/') || p.contains('/youtubedl-android') || p.contains('/exports/')) continue;
      final n = e.lengthSync();
      p.endsWith('/video.mp4') ? videos += n : other += n;
    }
    return (videos, other);
  }

  static Future<File> create({required bool withVideos}) async {
    final root = await _files();
    // files/exports is the folder the share sheet is allowed to hand out (see file_paths.xml)
    final outDir = Directory('${root.path}/exports');
    if (outDir.existsSync()) outDir.deleteSync(recursive: true); // only ever keep the latest
    outDir.createSync(recursive: true);
    final d = DateTime.now();
    final out = File('${outDir.path}/mise-backup-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.zip');
    if (out.existsSync()) out.deleteSync();
    final z = ZipFileEncoder()..create(out.path);
    for (final name in ['mise_state.json']) {
      final f = File('${root.path}/$name');
      if (f.existsSync()) await z.addFile(f, name);
    }
    for (final sub in ['recipes', 'photos']) {
      final dir = Directory('${root.path}/$sub');
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        final rel = f.path.substring(root.path.length + 1);
        if (!withVideos && rel.endsWith('/video.mp4')) continue;
        if (rel.contains('/grid') && rel.endsWith('.jpg')) continue; // frame grids are throwaway
        await z.addFile(f, rel);
      }
    }
    await z.close();
    return out;
  }

  /// Adds recipes you don't have and replaces kitchen / plan / grocery / log / collections.
  static Future<int> restore(String zipPath) async {
    final root = await _files();
    final tmp = await Directory.systemTemp.createTemp('mise-restore');
    await extractFileToDisk(zipPath, tmp.path);
    if (!File('${tmp.path}/mise_state.json').existsSync() && !Directory('${tmp.path}/recipes').existsSync()) {
      tmp.deleteSync(recursive: true);
      throw const FormatException("That file isn't a Mise backup");
    }
    var added = 0;
    final rec = Directory('${tmp.path}/recipes');
    if (rec.existsSync()) {
      for (final d in rec.listSync().whereType<Directory>()) {
        final target = Directory('${root.path}/recipes/${d.path.split('/').last}');
        if (target.existsSync()) continue;
        _copy(d, target);
        added++;
      }
    }
    final ph = Directory('${tmp.path}/photos');
    if (ph.existsSync()) _copy(ph, Directory('${root.path}/photos'));
    final st = File('${tmp.path}/mise_state.json');
    if (st.existsSync()) st.copySync('${root.path}/mise_state.json');
    tmp.deleteSync(recursive: true);
    await app.reloadAll();
    return added;
  }

  static void _copy(Directory from, Directory to) {
    to.createSync(recursive: true);
    for (final e in from.listSync()) {
      final name = e.path.split('/').last;
      if (e is Directory) {
        _copy(e, Directory('${to.path}/$name'));
      } else if (e is File && !File('${to.path}/$name').existsSync()) {
        e.copySync('${to.path}/$name');
      }
    }
  }

  /// Free space: remove saved videos of recipes you've already cooked.
  static Future<(int, int)> cookedVideos() async {
    var n = 0, bytes = 0;
    for (final r in app.recipes) {
      if (app.cooked(r.id) && r.video != null) {
        n++;
        bytes += r.video!.lengthSync();
      }
    }
    return (n, bytes);
  }

  static Future<void> deleteCookedVideos() async {
    for (final r in app.recipes) {
      if (app.cooked(r.id)) r.video?.deleteSync();
    }
    await app.reloadRecipes();
  }
}

String mb(int bytes) => bytes < 1 << 20 ? '${(bytes / 1024).round()} KB' : '${(bytes / (1 << 20)).toStringAsFixed(bytes < 100 << 20 ? 1 : 0)} MB';
