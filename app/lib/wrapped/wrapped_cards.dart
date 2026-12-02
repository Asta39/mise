import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart' hide ts;
import '../ui/share_card.dart';
import 'wrapped_data.dart';
import 'wrapped_gloss.dart';
import 'wrapped_insights.dart';
import 'wrapped_slides.dart';

/// Share cards for a Wrapped. Enamel colour, one giant number, giant cut-outs,
/// and a small bento at the bottom in the concept-project language (Bandari):
/// a black tick-gauge card, a butter dot-matrix card and a white card that
/// overlap. No private detail (no notes, times or spend).
class WrappedCard extends StatelessWidget {
  const WrappedCard(this.c, this.format, this.kind, {super.key});
  final WCtx c;
  final CardFormat format;
  final String kind; // Persona | Dish | Top 5 | Summary
  bool get story => format == CardFormat.story;

  WrappedData get d => c.d;
  bool get y => d.p.yearly;
  String get tag => (y ? 'Mise · ${d.p.year}' : 'Mise · ${d.p.label}').toUpperCase();
  String get hours => d.totalMin < 60 ? '${d.totalMin.round()}' : (d.totalMin / 60).toStringAsFixed(d.totalMin < 600 ? 1 : 0);
  String get hoursUnit => d.totalMin < 60 ? 'min' : 'h';

  @override
  Widget build(BuildContext context) => switch (kind) {
        'Persona' => _poster(
            userColor(d),
            fan: true,
            hero: d.persona!.art[0],
            second: d.persona!.art[1],
            label: y ? 'This year I was' : 'This week I was',
            title: d.persona!.name,
          ),
        'Dish' => _dish(),
        'Top 5' => _top5(),
        _ => _poster(
            V.sky,
            fan: true,
            hero: d.hero?.$1 ?? 'garlic',
            second: d.runners.firstOrNull?.$1,
            label: d.hero != null ? 'Starring' : (y ? 'My year' : 'My week'),
            title: d.hero != null ? ingName(d.hero!.$1) : 'In the kitchen',
          ),
      };

  /// The poster: number + cut-outs up top, bento at the bottom.
  Widget _poster(Color col, {required String hero, String? second, required String label, required String title, bool fan = false}) {
    final useFan = fan && d.fan.length >= 3;
    final big = story ? 240.0 : 170.0;
    return Gloss(
      col,
      child: Stack(clipBehavior: Clip.hardEdge, children: [
        Positioned(left: 26, top: story ? 30 : 20, child: Text(tag, style: ts(11, w: FontWeight.w600, c: V.faint, ls: .14))),
        Positioned(left: 14, top: story ? 34 : 22, child: Text('${d.n}', style: ts(big, w: FontWeight.w200, h: 1, ls: -.05))),
        if (useFan)
          Positioned.fill(child: _Fan(d.fan, story: story))
        else
          Positioned(right: story ? -50 : -40, top: story ? 96 : 24, child: _cut(hero, story ? 300 : 220)),
        if (second != null && !useFan)
          Positioned(
            left: story ? 150 : 130,
            top: story ? 250 : 130,
            child: Transform.rotate(angle: -.2, child: _cut(second, story ? 120 : 88)),
          ),
        Positioned(
          left: 16,
          right: 16,
          bottom: story ? 22 : 14,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomCenter,
            child: SizedBox(width: 328, height: story ? 256 : 226, child: _bento(col, label, title)),
          ),
        ),
      ]),
    );
  }

  Widget _cut(String key, double w) => Container(
        decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .20), blurRadius: w * .16, spreadRadius: -w * .22, offset: Offset(0, w * .16))]),
        child: Image.asset(art(key), width: w),
      );

  Widget _k({required Color color, required Widget child, EdgeInsets pad = const EdgeInsets.fromLTRB(16, 14, 16, 14)}) => Container(
        padding: pad,
        decoration: SqDeco(color: color, radius: 26, shadows: [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 30, offset: const Offset(0, 16))]),
        child: child,
      );

  Widget _bento(Color accent, String label, String title) {
    final usual = d.baselineN;
    final gaugeMax = y ? math.max(d.n, 52 * 3).toDouble() : math.max(d.n + 2, (usual ?? 0) + 2).toDouble();
    // dot-matrix: minutes per weekday, or cooks per month
    final vals = y ? [for (final m in d.months) m.toDouble()] : List<double>.filled(7, 0);
    if (!y) {
      for (final x in d.cooks) {
        vals[x.c.at.weekday - 1] += x.minutes;
      }
    }
    final mx = vals.fold<double>(1, (a, b) => b > a ? b : a);
    final short = story ? 0.0 : 30.0; // the post card is shorter
    return Stack(clipBehavior: Clip.none, children: [
      // black gauge card
      Positioned(
        left: 0,
        bottom: 0,
        width: 172,
        height: 218 - short,
        child: _k(
          color: const Color(0xFF101010),
          pad: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Stack(children: [
            Text(y ? 'Cooks\nthis year' : 'Cooks\nthis week', style: ts(12.5, c: K.onPanel.withValues(alpha: .62), h: 1.2)),
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: .3), width: 1.3)),
                child: const Icon(Icons.north_east_rounded, size: 16, color: K.onPanel),
              ),
            ),
            Positioned(
              left: -4,
              right: 0,
              bottom: 26,
              height: 84,
              child: CustomPaint(
                painter: TickGauge(d.n / gaugeMax, accent),
                child: Align(alignment: const Alignment(0, 1.1), child: Text('${d.n}', style: ts(46, w: FontWeight.w200, c: K.onPanel, h: 1))),
              ),
            ),
            Positioned(
              left: 0,
              bottom: 0,
              child: Text(y ? '${d.activeWeeks} weeks cooking' : (usual != null ? 'your usual is $usual' : '${d.daysCooked} days at it'),
                  style: ts(12, c: K.onPanel.withValues(alpha: .55))),
            ),
          ]),
        ),
      ),
      // butter dot-matrix card
      Positioned(
        right: 0,
        bottom: 106,
        width: 164,
        height: 150 - short,
        child: _k(
          color: K.butter,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('At the stove', style: ts(12.5, c: V.soft)),
            Text.rich(TextSpan(children: [
              TextSpan(text: hours, style: ts(story ? 40 : 30, w: FontWeight.w300, h: 1.05, ls: -.02)),
              TextSpan(text: ' $hoursUnit', style: ts(17)),
            ])),
            const Spacer(),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final v in vals)
                Column(children: [
                  for (var k = (story ? 4 : 2); k >= 0; k--)
                    Container(
                      width: y ? 7.5 : 10,
                      height: y ? 7.5 : 10,
                      margin: const EdgeInsets.only(top: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: v > 0 && k < (v / mx * (story ? 5 : 3)).ceil() ? K.ink : K.ink.withValues(alpha: .13),
                      ),
                    ),
                ]),
            ]),
          ]),
        ),
      ),
      // white persona card, mascot peeking over the corner
      Positioned(
        right: 0,
        bottom: 0,
        width: 166,
        height: 96,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: _k(
              color: Colors.white,
              pad: const EdgeInsets.fromLTRB(14, 12, 56, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: ts(11.5, c: V.soft)),
                const SizedBox(height: 3),
                Expanded(
                  child: FittedBox(
                    alignment: Alignment.topLeft,
                    fit: BoxFit.scaleDown,
                    child: SizedBox(width: 98, child: Text(title, maxLines: 3, style: ts(19, w: FontWeight.w500, h: 1.05, ls: -.015))),
                  ),
                ),
              ]),
            ),
          ),
          Positioned(right: -14, bottom: -8, child: Image.asset('assets/mascot/happy.png', width: 84)),
        ]),
      ),
    ]);
  }

  Widget _dish() {
    final x = d.dish;
    final r = x?.r ?? d.top.firstOrNull?.recipe;
    return Gloss(
      V.tomato,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, story ? 30 : 18, 18, story ? 26 : 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$tag · DISH OF THE WEEK', style: ts(11, w: FontWeight.w600, c: V.faint, ls: .14)),
          const SizedBox(height: 14),
          Expanded(
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(child: cover(r, photo: x?.c.photo, radius: 28, cache: 1000)),
              Positioned(right: -10, bottom: -18, child: Image.asset('assets/mascot/happy.png', width: story ? 110 : 84)),
            ]),
          ),
          const SizedBox(height: 16),
          Text(r?.title ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(story ? 34 : 25, w: FontWeight.w300, h: 1.04, ls: -.02)),
          if ((x?.c.rating ?? 0) > 0) ...[
            const SizedBox(height: 8),
            Text('${'★' * x!.c.rating}${x.c.again ? '   Making it again.' : ''}', style: ts(15, w: FontWeight.w500)),
          ],
        ]),
      ),
    );
  }

  Widget _top5() {
    final top = d.top.take(5).toList();
    return Gloss(
      V.lime,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, story ? 30 : 18, 18, story ? 24 : 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tag, style: ts(11, w: FontWeight.w600, c: V.faint, ls: .14)),
          const SizedBox(height: 4),
          Text('My top ${top.length}', style: ts(story ? 54 : 34, w: FontWeight.w200, h: 1, ls: -.03)),
          const Spacer(),
          for (var k = 0; k < top.length; k++)
            Container(
              margin: EdgeInsets.only(bottom: story ? 8 : 5),
              padding: EdgeInsets.all(story ? 8 : 5),
              decoration: SqDeco(color: k == 0 ? const Color(0xFF101010) : Colors.white, radius: 22, shadows: [BoxShadow(color: Colors.black.withValues(alpha: .12), blurRadius: 18, offset: const Offset(0, 8))]),
              child: Row(children: [
                SizedBox.square(dimension: story ? 62 : 42, child: cover(top[k].recipe, radius: 15, cache: 240)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(top[k].recipe.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: ts(story ? 16 : 13.5, w: FontWeight.w500, h: 1.15, c: k == 0 ? K.onPanel : K.ink)),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text('${top[k].count}×', style: ts(story ? 20 : 15, w: FontWeight.w300, c: k == 0 ? V.lime : K.ink)),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Everyone gets their own finish colour: fixed by who they were this period
/// (their persona, else their hero ingredient), so it's theirs every time.
Color userColor(WrappedData d) {
  const colours = [V.sun, V.tomato, V.sky, V.lime, V.pink, V.mint];
  final key = d.persona?.id ?? d.hero?.$1 ?? d.p.key;
  return colours[key.codeUnits.fold<int>(0, (a, b) => a + b) % colours.length];
}

/// The fan from Ian's sketch: up to seven meal pictures dealt along an arc
/// under the big number. Deals itself out when the card appears.
class _Fan extends StatelessWidget {
  const _Fan(this.items, {required this.story});
  final List<(String?, WRecipe?)> items;
  final bool story;
  @override
  Widget build(BuildContext context) {
    final n = items.length;
    final w = story ? 80.0 : 62.0, h = story ? 104.0 : 80.0;
    final r = story ? 250.0 : 205.0;
    final c = Offset(180, story ? 428 : 318);
    const spread = 0.84; // radians either side of straight up
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutBack,
      builder: (_, v, _) => Stack(clipBehavior: Clip.none, children: [
        for (var k = 0; k < n; k++)
          () {
            final a = (n == 1 ? 0.0 : -spread + 2 * spread * k / (n - 1)) * v;
            final p = c + Offset(math.sin(a), -math.cos(a)) * r;
            return Positioned(
              left: p.dx - w / 2,
              top: p.dy - h / 2,
              width: w,
              height: h,
              child: Transform.rotate(
                angle: a,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: SqDeco(color: Colors.white, radius: 17, shadows: [BoxShadow(color: Colors.black.withValues(alpha: .22), blurRadius: 14, offset: const Offset(0, 8))]),
                  child: cover(items[k].$2, photo: items[k].$1, radius: 14, cache: 300),
                ),
              ),
            );
          }(),
      ]),
    );
  }
}
