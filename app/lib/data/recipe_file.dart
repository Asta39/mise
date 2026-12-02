import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

import '../extract/pipeline.dart';
import '../native.dart';
import 'app_state.dart';

/// A recipe as one small file (.mise) another phone's Mise can open: the card,
/// its source info, the cover and the step photos. No video (too big to send);
/// the link to the original stays in the card.
class RecipeFile {
  static const _keep = ['recipe.json', 'meta.json', 'thumb.jpg', 'poster.jpg', 'segments.json'];

  static Future<void> share(SavedRecipe r) async {
    final root = (await Store.root()).parent;
    final dir = Directory('${root.path}/exports/recipes')..createSync(recursive: true);
    for (final f in dir.listSync()) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
    final safe = r.title.replaceAll(RegExp(r'[^A-Za-z0-9 ]'), '').trim().replaceAll(RegExp(r'\s+'), '-');
    final out = File('${dir.path}/${safe.isEmpty ? 'recipe' : safe}.mise');
    final z = ZipFileEncoder()..create(out.path);
    for (final n in _keep) {
      final f = File('${r.dir}/$n');
      if (f.existsSync()) await z.addFile(f, n);
    }
    final steps = Directory('${r.dir}/steps');
    if (steps.existsSync()) {
      for (final f in steps.listSync().whereType<File>()) {
        await z.addFile(f, 'steps/${f.uri.pathSegments.last}');
      }
    }
    await z.close();
    await Native.shareFile(out.path, mime: 'application/x-mise', title: 'Send recipe');
  }

  /// Unpack a received .mise into the library. Returns the new recipe's id, or
  /// null if the file isn't a Mise recipe.
  static Future<String?> open(String path) async {
    try {
      final input = InputFileStream(path);
      final zip = ZipDecoder().decodeStream(input);
      final card = zip.files.where((f) => f.name == 'recipe.json').firstOrNull;
      if (card == null) return null;
      final j = jsonDecode(utf8.decode(card.readBytes()!)) as Map<String, dynamic>;
      if ('${j['title'] ?? ''}'.trim().isEmpty || j['ingredients'] is! List) return null;
      final root = await Store.root();
      final dir = Directory('${root.path}/${DateTime.now().millisecondsSinceEpoch}')..createSync(recursive: true);
      for (final f in zip.files.where((f) => f.isFile)) {
        // only the files Mise writes itself, flat or under steps/
        final ok = _keep.contains(f.name) || RegExp(r'^steps/\d+\.jpg$').hasMatch(f.name);
        if (!ok) continue;
        final out = File('${dir.path}/${f.name}')..createSync(recursive: true);
        out.writeAsBytesSync(f.readBytes()!);
      }
      await input.close();
      j.remove('nutrition'); // re-estimated on this phone if wanted
      File('${dir.path}/recipe.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(j));
      await app.reloadRecipes();
      return dir.path.split('/').last;
    } catch (_) {
      return null;
    }
  }
}
