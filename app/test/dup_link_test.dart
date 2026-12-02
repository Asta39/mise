import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mise/data/app_state.dart';
import 'package:mise/extract/pipeline.dart';

void main() {
  test('a recipe saved from a short link is found by that link, its real URL and remembered links', () {
    final d = Directory.systemTemp.createTempSync('mise_dup');
    File('${d.path}/meta.json').writeAsStringSync(jsonEncode({
      'webpage_url': 'https://www.tiktok.com/@cook/video/7312345678901234567',
      'shared_url': 'https://vm.tiktok.com/ZMabc123/',
      'links': ['https://www.instagram.com/reel/XYZ/?igsh=abc'],
    }));
    final s = AppState()..recipes = [SavedRecipe(d.path, {'title': 'Pilau'}, DateTime.now())];
    expect(s.byUrl('https://vm.tiktok.com/ZMabc123/'), isNotNull);
    expect(s.byUrl('https://www.tiktok.com/@cook/video/7312345678901234567?is_from_webapp=1'), isNotNull);
    expect(s.byUrl('https://instagram.com/reel/XYZ'), isNotNull);
    expect(s.byUrl('https://vm.tiktok.com/ZMother/'), isNull);
    d.deleteSync(recursive: true);
  });
}
