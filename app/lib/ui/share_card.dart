import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../native.dart';
import '../theme.dart';
import 'kit.dart';
import '../widgets.dart';

/// Share cards are always drawn in the light brand palette (whatever the app's
/// theme), so a card posted to a story looks the same from every phone.
class K {
  static const canvas = Color(0xFFF6F5F1);
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF141414);
  static const ink2 = Color(0xFF5E5C57);
  static const ink3 = Color(0xFF9A978F);
  static const panel = Color(0xFF121212);
  static const onPanel = Color(0xFFF6F5F1);
  static const saffron = Color(0xFFF0A830);
  static const butter = Color(0xFFF6E7A1);
  static const powder = Color(0xFFCFE0F2);
  static const dhania = Color(0xFFD3E9CF);
  static const peach = Color(0xFFF7D9C4);
  static const lilac = Color(0xFFE2DAF2);
  static const pastels = [butter, peach, powder, dhania, lilac];
}

/// Card formats: a 9:16 story (1080×1920) and a 4:5 post (1080×1350), laid out
/// at 360 logical px wide and captured at 3×.
enum CardFormat { story, post }

extension CardSize on CardFormat {
  Size get size => this == CardFormat.story ? const Size(360, 640) : const Size(360, 450);
  String get label => this == CardFormat.story ? 'Story' : 'Post';
}

/// Render [boundary] to a PNG at 1080 wide and hand it to the share sheet.
Future<void> shareBoundary(GlobalKey boundary, String name) async {
  final ro = boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (ro == null) return;
  await WidgetsBinding.instance.endOfFrame; // images decoded + painted
  final img = await ro.toImage(pixelRatio: 1080 / ro.size.width);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  if (png == null) return;
  // files/exports is what the FileProvider may hand out (see file_paths.xml)
  final dir = Directory('${(await Store.root()).parent.path}/exports/cards')..createSync(recursive: true);
  for (final old in dir.listSync()) {
    try {
      old.deleteSync(); // keep only the card being shared
    } catch (_) {}
  }
  final f = File('${dir.path}/$name.png')..writeAsBytesSync(png.buffer.asUint8List());
  await Native.shareFile(f.path, mime: 'image/png', title: 'Share');
}

/// Preview sheet: pick Story / Post (and any [pages] the caller offers), see
/// the exact card, share it as an image.
Future<void> showCardSheet(
  BuildContext context, {
  required String title,
  required String fileName,
  required Widget Function(CardFormat f, int page) builder,
  List<String> pages = const [],
  (String, VoidCallback)? secondary,
  (String, VoidCallback)? tertiary,
}) =>
    showMiseSheet(context, top: 70,
        (ctx) => _CardSheet(title: title, fileName: fileName, builder: builder, pages: pages, secondary: secondary, tertiary: tertiary));

class _CardSheet extends StatefulWidget {
  const _CardSheet({required this.title, required this.fileName, required this.builder, required this.pages, this.secondary, this.tertiary});
  final (String, VoidCallback)? secondary, tertiary;
  final String title, fileName;
  final Widget Function(CardFormat f, int page) builder;
  final List<String> pages;
  @override
  State<_CardSheet> createState() => _CardSheetState();
}

class _CardSheetState extends State<_CardSheet> {
  final key = GlobalKey();
  var format = CardFormat.story;
  var page = 0;
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final sz = format.size;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(children: [
        Row(children: [
          Text(widget.title, style: ts(22, w: FontWeight.w500)),
          const Spacer(),
          SizedBox(
            width: 170,
            child: Seg(
              items: [for (final f in CardFormat.values) f.label],
              index: format.index,
              onChanged: (k) => setState(() => format = CardFormat.values[k]),
            ),
          ),
        ]),
        if (widget.pages.length > 1) ...[
          const SizedBox(height: 10),
          Seg(items: widget.pages, index: page, onChanged: (k) => setState(() => page = k)),
        ],
        const SizedBox(height: 16),
        Expanded(
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              child: FittedBox(
                key: ValueKey('${format.name}$page'),
                child: Container(
                  decoration: const SqDeco(
                    radius: 26,
                    shadows: [BoxShadow(color: Color(0x2E000000), blurRadius: 30, offset: Offset(0, 14))],
                  ),
                  child: ClipRSuperellipse(borderRadius: BorderRadius.circular(26),
                    // captured at its own 360-wide size: the preview's scaling doesn't matter
                    child: RepaintBoundary(
                      key: key,
                      child: SizedBox(width: sz.width, height: sz.height, child: widget.builder(format, page)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: BlackPill(
            busy ? 'Making the image…' : 'Share image',
            icon: Icons.ios_share_rounded,
            onTap: busy
                ? null
                : () async {
                    HapticFeedback.mediumImpact();
                    setState(() => busy = true);
                    try {
                      await shareBoundary(key, '${widget.fileName}-${format.name}');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
          ),
        ),
        if (widget.secondary != null || widget.tertiary != null)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final o in [widget.secondary, widget.tertiary].whereType<(String, VoidCallback)>())
              Pressable(
                onTap: () {
                  Navigator.of(context).pop();
                  o.$2();
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
                  child: Text(o.$1, style: ts(14, w: FontWeight.w500, c: C.ink2)),
                ),
              ),
          ]),
      ]),
    );
  }
}

TextStyle ks(double size, {FontWeight w = FontWeight.w400, Color c = K.ink, double h = 1.2, double ls = 0}) =>
    ts(size, w: w, c: c, h: h, ls: ls);

/// Recipe card you can actually cook from: a small cover, the title and facts,
/// every ingredient with its quantity as text, and the method when there is
/// one. The text steps down in size until it fits the card.
class RecipeShareCard extends StatelessWidget {
  const RecipeShareCard(this.r, {super.key, required this.format, this.factor = 1});
  final SavedRecipe r;
  final CardFormat format;
  final double factor;

  static String _num(num v) {
    if ((v - v.round()).abs() < .05) return '${v.round()}';
    final fr = {.25: '¼', .5: '½', .75: '¾', .33: '⅓', .67: '⅔'};
    final whole = v.floor(), rest = v - whole;
    for (final e in fr.entries) {
      if ((rest - e.key).abs() < .04) return '${whole == 0 ? '' : whole}${e.value}';
    }
    return v.toStringAsFixed(1);
  }

  static String _name(Map i) => '${i['name'] ?? ''}'.replaceAll('_', ' ');

  String _qty(Map i) {
    final q = i['metric_qty'] as num?;
    if (q == null) return i['to_taste'] == true ? 'to taste' : '';
    final u = '${i['metric_unit'] ?? ''}';
    return '${_num(q * factor)}${u.isEmpty || u == 'pcs' ? '' : ' $u'}';
  }

  @override
  Widget build(BuildContext context) {
    final story = format == CardFormat.story;
    final serves = r.card['servings'] as num?;
    // one line per ingredient on the card, whatever part of the dish it's in
    final ings = mergeRepeats([for (final i in r.ingredients) {...i, 'group': null}]);
    final steps = [for (final s in r.steps) '${s['text']}'.trim()].where((t) => t.isNotEmpty).toList();
    final thumb = r.thumb;
    final tint = K.pastels[r.id.hashCode.abs() % K.pastels.length];
    final facts = [
      if (r.minutes != null) '${r.minutes!.round()} min',
      if (serves != null) 'Serves ${_num(serves * factor)}',
      '${ings.length} ingredients',
    ];
    Widget cover(double w, double h) => SizedBox(
          width: w,
          height: h,
          child: ClipRSuperellipse(borderRadius: BorderRadius.circular(20),
            child: thumb != null
                ? Image.file(thumb, fit: BoxFit.cover, cacheWidth: 700)
                : ColoredBox(color: tint, child: Center(child: Image.asset(Art.forRecipe(ings), width: h * .6))),
          ),
        );
    final title = Text(r.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: ks(story ? 23 : 19, w: FontWeight.w400, h: 1.08, ls: -.01));
    final pills = Wrap(spacing: 5, runSpacing: 5, children: [
      for (var k = 0; k < facts.length; k++)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: ShapeDecoration(color: K.pastels[(k + 1) % 5], shape: const StadiumBorder()),
          child: Text(facts[k], style: ks(10.5, w: FontWeight.w500)),
        ),
    ]);

    // the text block, at font size f
    Widget body(double f) {
      final half = (ings.length / 2).ceil();
      Widget ing(Map i) => Padding(
            padding: EdgeInsets.only(bottom: f * .28),
            child: Text.rich(
              TextSpan(children: [
                if (_qty(i).isNotEmpty) TextSpan(text: '${_qty(i)}  ', style: ks(f, w: FontWeight.w600)),
                TextSpan(text: _name(i), style: ks(f, c: K.ink2)),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('INGREDIENTS', style: ks(8.5, w: FontWeight.w600, c: K.ink3, ls: .14)),
        SizedBox(height: f * .5),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final i in ings.take(half)) ing(i)])),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final i in ings.skip(half)) ing(i)])),
        ]),
        if (steps.isNotEmpty) ...[
          SizedBox(height: f * .9),
          Text('METHOD', style: ks(8.5, w: FontWeight.w600, c: K.ink3, ls: .14)),
          SizedBox(height: f * .5),
          for (var k = 0; k < steps.length; k++)
            Padding(
              padding: EdgeInsets.only(bottom: f * .4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: f * 1.7, child: Text('${k + 1}', style: ks(f, w: FontWeight.w600, c: K.saffron))),
                Expanded(child: Text(steps[k], style: ks(f, h: 1.3))),
              ]),
            ),
        ],
      ]);
    }

    return ColoredBox(
      color: K.canvas,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, story ? 22 : 16, 18, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (story) ...[
            cover(324, 150),
            const SizedBox(height: 12),
            title,
            const SizedBox(height: 8),
            pills,
          ] else
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              cover(104, 104),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, const SizedBox(height: 8), pills])),
            ]),
          const SizedBox(height: 12),
          // step the text down until everything fits; if even the smallest overflows, it's cut with a fade
          Expanded(
            child: LayoutBuilder(builder: (ctx, box) {
              for (final f in [15.0, 14.0, 13.0, 12.0, 11.0, 10.0, 9.2, 8.4, 7.6, 7.0]) {
                final tp = _height(f, box.maxWidth);
                if (tp <= box.maxHeight || f == 7.0) {
                  return ShaderMask(
                    shaderCallback: (r) => LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white, Colors.white, tp > box.maxHeight ? Colors.transparent : Colors.white],
                      stops: const [0, .9, 1],
                    ).createShader(r),
                    child: ClipRect(
                      child: OverflowBox(alignment: Alignment.topLeft, maxHeight: double.infinity, child: body(f)),
                    ),
                  );
                }
              }
              return const SizedBox.shrink();
            }),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Image.asset('assets/mascot/idle.png', width: 22, height: 22),
            const SizedBox(width: 5),
            Text('Saved with Mise', style: ks(11, w: FontWeight.w500)),
            const Spacer(),
            if (r.meta?['uploader'] != null)
              Flexible(child: Text('from ${r.meta!['uploader']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ks(10.5, c: K.ink2))),
          ]),
        ]),
      ),
    );
  }

  /// Laid-out height of the text block at font size [f] and a width.
  double _height(double f, double width) {
    // measured from the text itself, so long steps count for the lines they wrap to
    double lines(String t, double w, {double h = 1.2}) {
      final tp = TextPainter(text: TextSpan(text: t, style: ks(f, h: h)), textDirection: TextDirection.ltr, maxLines: 99)..layout(maxWidth: w);
      return tp.height;
    }

    final ings = mergeRepeats([for (final i in r.ingredients) {...i, 'group': null}]);
    final half = (ings.length / 2).ceil();
    final colW = (width - 12) / 2;
    double col(Iterable<Map> xs) => xs.fold(0.0, (a, i) {
          final t = '${_qty(i).isEmpty ? '' : '${_qty(i)}  '}${_name(i)}';
          return a + math.min(lines(t, colW), f * 1.2 * 2) + f * .28;
        });
    var h = 11 + f * .5 + math.max(col(ings.take(half)), col(ings.skip(half)));
    final steps = [for (final s in r.steps) '${s['text']}'.trim()].where((t) => t.isNotEmpty).toList();
    if (steps.isNotEmpty) {
      h += f * .9 + 11 + f * .5;
      for (final s in steps) {
        h += lines(s, width - f * 1.7, h: 1.3) + f * .4;
      }
    }
    return h;
  }
}
