import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart' hide ts;
import '../ui/share_card.dart' show K;
import 'wrapped_data.dart';
import 'wrapped_gloss.dart';
import 'wrapped_player.dart';
import 'wrapped_slides.dart';

/// The insight engine. From one person's Wrapped numbers it builds a pool of
/// candidate facts, scores each by how remarkable it is *for them* (a ratio's
/// distance from ordinary, never a comparison with other people), and hands
/// each slide the best ones for its topic, never repeating a fact. So a
/// night-owl who saves from TikTok gets moons and music notes; a planner who
/// shops at the market gets calendars and stalls.
enum TileKind { stat, gauge, dots, art }

class Insight {
  Insight(this.id, this.topics, this.score, this.kind, this.label,
      {this.value = 0, this.unit = '', this.sub = '', this.icon, this.art, this.series = const [], this.frac = 0, this.decimals = 0});
  final String id;
  final Set<String> topics;
  final double score;
  final TileKind kind;
  final String label, unit, sub;
  final num value;
  final int decimals;
  final IconData? icon;
  final String? art; // ingredient key
  final List<double> series; // dots
  final double frac; // gauge 0..1
}

IconData _sourceIcon(String s) => switch (s) {
      'TikTok' => Icons.music_note_rounded,
      'Instagram' => Icons.camera_alt_outlined,
      'YouTube' => Icons.play_arrow_rounded,
      'Photos' => Icons.photo_outlined,
      'Mise' => Icons.auto_awesome_outlined,
      _ => Icons.language_rounded,
    };

List<Insight> buildInsights(WrappedData d) {
  final out = <Insight>[];
  final n = d.n;
  if (n == 0) return out;
  final cs = d.cooks;
  double r(int k) => k / n;
  void add(Insight i) => out.add(i);

  // ---- time
  if (d.fastest != null) {
    final m = d.fastest!.minutes;
    add(Insight('fastest', {'time', 'dish'}, .45 + ((40 - m) / 60).clamp(0, .5), TileKind.stat, 'Fastest cook',
        value: m.round(), unit: 'min', sub: d.fastest!.r?.title ?? '', icon: Icons.bolt_rounded));
  }
  if (d.longest != null && n > 1) {
    final m = d.longest!.minutes;
    add(Insight('longest', {'time'}, .35 + (m / 240).clamp(0, .6), TileKind.stat, 'Longest simmer',
        value: m.round(), unit: 'min', sub: d.longest!.r?.title ?? '', icon: Icons.hourglass_top_rounded));
  }
  add(Insight('avg', {'time'}, .3, TileKind.stat, 'Per cook, on average', value: (d.totalMin / n).round(), unit: 'min', icon: Icons.timer_outlined));

  // ---- rhythm
  final night = cs.where((c) => c.c.at.hour >= 21).length;
  if (night > 0) {
    add(Insight('night', {'rhythm', 'time'}, .3 + r(night), TileKind.gauge, 'After 9pm',
        value: night, frac: r(night), sub: 'of $n cooks', icon: Icons.dark_mode_outlined));
  }
  final early = cs.where((c) => c.c.at.hour < 11).length;
  if (early > 0) {
    add(Insight('early', {'rhythm'}, .3 + r(early), TileKind.gauge, 'Before 11am',
        value: early, frac: r(early), sub: 'of $n cooks', icon: Icons.wb_sunny_outlined));
  }
  final wk = cs.where((c) => c.c.at.weekday >= 6).length;
  add(Insight('weekend', {'rhythm'}, .25 + (r(wk) - 2 / 7).abs(), TileKind.gauge, 'On weekends',
      value: wk, frac: r(wk), sub: 'of $n cooks', icon: Icons.weekend_outlined));
  final byDay = List<double>.filled(7, 0);
  for (final c in cs) {
    byDay[c.c.at.weekday - 1] += 1;
  }
  final top = byDay.indexOf(byDay.reduce(math.max));
  add(Insight('rhythm', {'rhythm', 'plan'}, .5, TileKind.dots, 'Your rhythm',
      series: byDay, sub: '${dayNames[top]}s lead'));
  final byHour = List<double>.filled(6, 0);
  for (final c in cs) {
    byHour[c.c.at.hour ~/ 4] += 1;
  }
  add(Insight('clock', {'rhythm', 'time'}, .42, TileKind.dots, 'Round the clock', series: byHour, sub: 'by time of day'));
  if (d.busiest != null) {
    add(Insight('busiest', {'plan', 'rhythm'}, .3 + (d.busiest!.$2 / 5).clamp(0, .6), TileKind.stat, 'Most in one day',
        value: d.busiest!.$2, unit: 'dishes', sub: dayNames[d.busiest!.$1.weekday - 1], icon: Icons.local_fire_department_outlined));
  }
  if (d.streak >= 2) {
    add(Insight('streak', {'plan', 'explore'}, .35 + (d.streak / 10).clamp(0, .6), TileKind.stat, 'Weeks in a row',
        value: d.streak, sub: 'and counting', icon: Icons.all_inclusive_rounded));
  }
  if (d.planned > 0) {
    add(Insight('plan', {'plan'}, .4 + d.plannedCooked / d.planned * .5, TileKind.gauge, 'Plan kept',
        value: d.plannedCooked, frac: d.plannedCooked / d.planned, sub: 'of ${d.planned} planned', icon: Icons.event_available_outlined));
  }

  // ---- taste
  final rated = cs.where((c) => c.c.rating > 0).toList();
  if (rated.isNotEmpty) {
    final avg = rated.fold<int>(0, (a, c) => a + c.c.rating) / rated.length;
    add(Insight('rating', {'dish', 'explore'}, .3 + ((avg - 3) / 2).clamp(0, .6), TileKind.stat, 'Average rating',
        value: avg, decimals: 1, unit: '/ 5', sub: '${rated.length} rated', icon: Icons.star_outline_rounded));
    final five = rated.where((c) => c.c.rating == 5).length;
    if (five > 0) {
      add(Insight('five', {'dish'}, .3 + r(five), TileKind.gauge, 'Five-star cooks', value: five, frac: r(five), sub: 'of $n', icon: Icons.star_rounded));
    }
  }
  final firsts = cs.where((c) => c.firstTime).length;
  if (firsts > 0) {
    add(Insight('firsts', {'explore', 'dish', 'saves'}, .3 + r(firsts) * .7, TileKind.stat, 'New to you',
        value: firsts, unit: firsts == 1 ? 'dish' : 'dishes', sub: 'never made before', icon: Icons.explore_outlined));
  }
  final cu = <String, int>{};
  for (final c in cs) {
    final k = c.r?.cuisine;
    if (k != null && k.isNotEmpty) cu.update(k, (v) => v + 1, ifAbsent: () => 1);
  }
  if (cu.isNotEmpty) {
    final e = cu.entries.reduce((a, b) => b.value > a.value ? b : a);
    add(Insight('cuisine', {'explore', 'dish'}, .3 + r(e.value) * .5, TileKind.gauge, e.key,
        value: e.value, frac: r(e.value), sub: 'your top cuisine', icon: Icons.public_rounded));
    if (cu.length >= 3) {
      add(Insight('cuisines', {'explore'}, .3 + (cu.length / 8).clamp(0, .6), TileKind.stat, 'Cuisines',
          value: cu.length, sub: 'around the world', icon: Icons.flight_takeoff_rounded));
    }
  }
  final photos = cs.where((c) => c.c.photo != null).length;
  if (photos > 0) {
    add(Insight('photos', {'dish', 'explore'}, .25 + r(photos) * .5, TileKind.stat, 'Plates photographed',
        value: photos, sub: 'for the diary', icon: Icons.photo_camera_outlined));
  }

  // ---- ingredients (their own art)
  if (d.hero != null) {
    add(Insight('hero', {'ingredient'}, .6, TileKind.art, ingName(d.hero!.$1), value: d.hero!.$2, unit: 'meals', art: d.hero!.$1));
  }
  for (var k = 0; k < d.runners.length && k < 2; k++) {
    final (key, m) = d.runners[k];
    add(Insight('ing$k', {'ingredient'}, .5 - k * .08, TileKind.art, ingName(key), value: m, unit: 'meals', art: key));
  }
  if (d.rescued.isNotEmpty) {
    add(Insight('rescue', {'market', 'ingredient', 'saves'}, .5 + (d.rescued.length / 6).clamp(0, .4), TileKind.art, 'Rescued in time',
        value: d.rescued.length, unit: d.rescued.length == 1 ? 'item' : 'items', art: d.rescued.first));
  }

  // ---- saving & sources
  if (d.bySource.isNotEmpty) {
    final e = d.bySource.entries.reduce((a, b) => b.value > a.value ? b : a);
    add(Insight('source', {'saves', 'source'}, .45, TileKind.stat, 'From ${e.key}',
        value: e.value, unit: 'saved', sub: 'your top source', icon: _sourceIcon(e.key)));
  }
  if (d.platforms.isNotEmpty) {
    final e = d.platforms.entries.reduce((a, b) => b.value > a.value ? b : a);
    add(Insight('cookedfrom', {'source', 'saves'}, .35 + r(e.value) * .4, TileKind.gauge, 'Cooked from ${e.key}',
        value: e.value, frac: r(e.value), sub: 'of $n cooks', icon: _sourceIcon(e.key)));
  }
  if (d.longestWait != null) {
    add(Insight('wait', {'saves'}, .4 + (d.longestWait!.$2 / 120).clamp(0, .5), TileKind.stat, 'Longest wait',
        value: d.longestWait!.$2, unit: 'days', sub: d.longestWait!.$1.title, icon: Icons.hourglass_bottom_rounded));
  }
  if (d.creators.isNotEmpty) {
    add(Insight('creator', {'source', 'saves'}, .4 + r(d.creators.first.$2) * .4, TileKind.stat, d.creators.first.$1,
        value: d.creators.first.$2, unit: 'cooks', sub: 'fed you most', icon: Icons.person_outline_rounded));
  }
  if (d.bought.isNotEmpty) {
    final e = d.bought.entries.reduce((a, b) => b.value > a.value ? b : a);
    add(Insight('shop', {'market', 'saves'}, .35, TileKind.stat, e.key, value: e.value, unit: 'bought', sub: 'your main stop', icon: Icons.storefront_outlined));
  }
  out.sort((a, b) => b.score.compareTo(a.score));
  return out;
}

// ---------------------------------------------------------------- tiles

/// A staggered row of two or three animated tiles for a slide.
class Bento extends StatelessWidget {
  const Bento(this.items, this.t, {super.key, this.accent = K.saffron, this.dark = false, this.at = .3});
  final List<Insight> items;
  final Animation<double> t;
  final Color accent;
  final bool dark; // sitting on a night slide
  final double at; // when in the slide the tiles pop in
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 158,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var k = 0; k < items.length; k++) ...[
          if (k > 0) const SizedBox(width: 8),
          Expanded(
            flex: items[k].kind == TileKind.stat || items.length == 2 ? 10 : 9,
            child: AnimatedBuilder(
              animation: t,
              builder: (_, ch) {
                final v = iv(t, at + k * .07, at + .16 + k * .07, Curves.easeOutBack);
                return Opacity(
                  opacity: v.clamp(0, 1),
                  child: Transform.translate(offset: Offset(0, (1 - v) * 40), child: Transform.scale(scale: .8 + .2 * v, alignment: Alignment.bottomCenter, child: ch)),
                );
              },
              // staggered heights, like cards dealt on a table
              child: SizedBox(height: k.isOdd ? 138 : 158, child: _Tile(items[k], t, k, accent: accent, dark: dark, at: at + k * .07)),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.i, this.t, this.index, {required this.accent, required this.dark, required this.at});
  final Insight i;
  final Animation<double> t;
  final int index;
  final Color accent;
  final bool dark;
  final double at;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (i.kind) {
      TileKind.gauge => (dark ? const Color(0xFF242321) : const Color(0xFF101010), K.onPanel),
      TileKind.dots => (K.butter, K.ink),
      TileKind.art => ([K.peach, K.dhania, K.powder][index % 3], K.ink),
      TileKind.stat => (Colors.white, K.ink),
    };
    final soft = fg.withValues(alpha: .6);
    final label = Text(i.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, c: soft, h: 1.15));
    Widget number({double size = 34}) => Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          CountUp(t, i.value, a: at, b: at + .25, style: ts(size, w: FontWeight.w300, c: fg, h: 1, ls: -.02),
              format: (v) => i.decimals > 0 ? v.toStringAsFixed(i.decimals) : '${v.round()}'),
          if (i.unit.isNotEmpty) Flexible(child: Text(' ${i.unit}', maxLines: 1, overflow: TextOverflow.clip, style: ts(13, c: soft))),
        ]);
    final sub = i.sub.isEmpty ? null : Text(i.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, c: soft));

    final Widget body = switch (i.kind) {
      TileKind.stat => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: label),
            if (i.icon != null) _IconChip(i.icon!, t, fg, at),
          ]),
          const Spacer(),
          number(),
          if (sub != null) sub,
        ]),
      TileKind.gauge => Stack(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: label),
            if (i.icon != null) _IconChip(i.icon!, t, fg, at),
          ]),
          Positioned(
            left: -6,
            right: -6,
            bottom: sub == null ? 0 : 16,
            height: 68,
            child: AnimatedBuilder(
              animation: t,
              builder: (_, ch) => CustomPaint(painter: TickGauge(i.frac * iv(t, at, at + .3), dark ? K.saffron : accent), child: ch),
              child: Align(alignment: const Alignment(0, 1.15), child: number(size: 28)),
            ),
          ),
          if (sub != null) Positioned(left: 0, right: 0, bottom: 0, child: Center(child: sub)),
        ]),
      TileKind.dots => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          label,
          if (sub != null) Text(i.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500, c: fg)),
          const Spacer(),
          AnimatedBuilder(
            animation: t,
            builder: (_, _) {
              final mx = i.series.fold<double>(1, (a, b) => b > a ? b : a);
              return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var k = 0; k < i.series.length; k++)
                  Column(children: [
                    for (var j = 4; j >= 0; j--)
                      Container(
                        width: 9,
                        height: 9,
                        margin: const EdgeInsets.only(top: 3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i.series[k] > 0 && j < (i.series[k] / mx * 5 * iv(t, at + k * .02, at + .22 + k * .02)).ceil()
                              ? K.ink
                              : K.ink.withValues(alpha: .13),
                        ),
                      ),
                  ]),
              ]);
            },
          ),
        ]),
      TileKind.art => Stack(clipBehavior: Clip.none, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Spacer(),
            number(size: 30),
            label,
          ]),
          // the ingredient itself, popping over the corner with a slow wobble
          Positioned(
            right: -22,
            top: -30,
            child: AnimatedBuilder(
              animation: t,
              builder: (_, ch) {
                final v = iv(t, at + .05, at + .25, Curves.easeOutBack);
                return Transform.rotate(angle: math.sin(t.value * math.pi * 4 + index) * .07, child: Transform.scale(scale: v, child: ch));
              },
              child: Image.asset(art(i.art ?? 'prep_bowl'), width: 84, height: 84),
            ),
          ),
        ]),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: SqDeco(color: bg, radius: 24, shadows: [BoxShadow(color: Colors.black.withValues(alpha: dark ? .4 : .16), blurRadius: 26, offset: const Offset(0, 14))]),
      child: body,
    );
  }
}

/// Outline circle with the insight's icon; it spins in, then keeps a tiny pulse.
class _IconChip extends StatelessWidget {
  const _IconChip(this.icon, this.t, this.fg, this.at);
  final IconData icon;
  final Animation<double> t;
  final Color fg;
  final double at;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: t,
        builder: (_, ch) {
          final v = iv(t, at + .04, at + .24, Curves.easeOutBack);
          final pulse = 1 + math.sin(t.value * math.pi * 6) * .04;
          return Transform.rotate(angle: (1 - v) * -1.6, child: Transform.scale(scale: v * pulse, child: ch));
        },
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: fg.withValues(alpha: .28), width: 1.2)),
          child: Icon(icon, size: 16, color: fg),
        ),
      );
}

/// Half ring of short strokes, lit up to [v] (the concept-project gauge).
class TickGauge extends CustomPainter {
  TickGauge(this.v, this.color);
  final double v;
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    const n = 25;
    final c = Offset(s.width / 2, s.height - 2);
    final r2 = math.min(s.width / 2 - 4, s.height - 4), r1 = r2 - 12;
    for (var i = 0; i < n; i++) {
      final a = math.pi * (1 + i / (n - 1));
      final on = v > 0 && i / (n - 1) <= v.clamp(0.0, 1.0);
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * r1,
        c + Offset(math.cos(a), math.sin(a)) * r2,
        Paint()
          ..color = on ? color : Colors.white.withValues(alpha: .16)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(TickGauge o) => o.v != v || o.color != color;
}

// keep the palette import used even if a tint is dropped later
// ignore: unused_element
const _v = V.sun;
