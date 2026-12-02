import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Fixed category colours (deep enough to read on white and on black).
const kindColors = <String, Color>{
  'Fresh produce': Color(0xFF8CC084),
  'Meat & fish': Color(0xFFEE9F7E),
  'Dairy & eggs': Color(0xFF8FB8E2),
  'Cupboard': Color(0xFFE8C95A),
  'Groceries': Color(0xFF9ED0C4),
  'Drinks & snacks': Color(0xFFB49BE3),
  'Eating out': Color(0xFFF0A830),
  'Other': Color(0xFFB9B5AC),
};

/// Rounded vertical bars with an optional dashed allowance line.
/// [highlight] is drawn saffron; [selected] gets full ink.
class Bars extends StatelessWidget {
  const Bars({super.key, required this.values, this.line, this.highlight, this.selected, this.onTap, this.height = 130, this.color, this.dim});
  final List<double> values;
  final double? line;
  final int? highlight, selected;
  final ValueChanged<int>? onTap;
  final double height;
  final Color? color, dim;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, k) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: onTap == null || values.isEmpty
              ? null
              : (d) => onTap!((d.localPosition.dx / k.maxWidth * values.length).floor().clamp(0, values.length - 1)),
          child: CustomPaint(
            size: Size(k.maxWidth, height),
            painter: _BarsPainter(values, line, highlight, selected, color ?? C.ink, dim ?? C.ink.withValues(alpha: .14)),
          ),
        ),
      );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.v, this.line, this.hi, this.sel, this.ink, this.dim);
  final List<double> v;
  final double? line;
  final int? hi, sel;
  final Color ink, dim;

  @override
  void paint(Canvas c, Size s) {
    if (v.isEmpty) return;
    final top = math.max(v.fold(0.0, math.max), line ?? 0) * 1.12;
    final slot = s.width / v.length;
    final w = math.min(slot * .62, 26.0);
    for (var i = 0; i < v.length; i++) {
      final h = top <= 0 ? 0.0 : v[i] / top * s.height;
      final x = slot * i + (slot - w) / 2;
      final color = i == hi ? C.saffron : (sel == null || i == sel ? (v[i] > 0 ? ink : dim) : dim);
      // an empty bucket still shows a stub, so the rhythm of the days reads
      final hh = math.max(h, 4.0);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, s.height - hh, w, hh), Radius.circular(math.min(w / 2, 8))),
          Paint()..color = v[i] > 0 || i == hi ? color : dim);
    }
    if (line != null && line! > 0 && top > 0) {
      final y = s.height - line! / top * s.height;
      final p = Paint()
        ..color = C.saffron
        ..strokeWidth = 1.4;
      for (var x = 0.0; x < s.width; x += 9) {
        c.drawLine(Offset(x, y), Offset(math.min(x + 5, s.width), y), p);
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter o) => o.v != v || o.line != line || o.hi != hi || o.sel != sel || o.ink != ink;
}

/// "Protein ●●●●●●○○○○ 102 g" — the recipe page's dot style.
class DotRow extends StatelessWidget {
  const DotRow({super.key, required this.label, required this.ratio, required this.value, required this.color, this.fg, this.dots = 10});
  final String label, value;
  final double ratio;
  final Color color;
  final Color? fg;
  final int dots;
  @override
  Widget build(BuildContext context) {
    final f = fg ?? C.onPanel;
    final on = (ratio.isNaN ? 0 : ratio * dots).round().clamp(0, dots);
    final over = !ratio.isNaN && ratio > 1.05;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 72, child: Text(label, style: ts(13, c: f.withValues(alpha: .7)))),
        for (var i = 0; i < dots; i++)
          Container(
            width: 11,
            height: 11,
            margin: const EdgeInsets.only(right: 5),
            decoration: BoxDecoration(shape: BoxShape.circle, color: i < on ? (over && i == dots - 1 ? C.saffron : color) : f.withValues(alpha: .14)),
          ),
        const Spacer(),
        Text(value, style: ts(13.5, w: FontWeight.w500, c: f, tab: true)),
      ]),
    );
  }
}

/// A thin track with a fill and a tick at 100%: "per meal vs a third of the day".
class LineBar extends StatelessWidget {
  const LineBar({super.key, required this.ratio, this.color, this.max = 1.6});
  final double ratio, max;
  final Color? color;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        final r = ratio.isNaN ? 0.0 : ratio.clamp(0.0, max);
        return SizedBox(
          height: 14,
          child: Stack(children: [
            Positioned.fill(
              top: 4,
              bottom: 4,
              child: DecoratedBox(decoration: BoxDecoration(color: C.ink.withValues(alpha: .08), borderRadius: BorderRadius.circular(3))),
            ),
            Positioned(
              left: 0,
              top: 4,
              bottom: 4,
              width: k.maxWidth * r / max,
              child: DecoratedBox(decoration: BoxDecoration(color: color ?? C.ink, borderRadius: BorderRadius.circular(3))),
            ),
            Positioned(left: k.maxWidth / max - 1, top: 0, bottom: 0, width: 2, child: ColoredBox(color: C.ink.withValues(alpha: .55))),
          ]),
        );
      });
}

/// Small line of past weights.
class Sparkline extends StatelessWidget {
  const Sparkline(this.values, {super.key, this.height = 54, this.color});
  final List<double> values;
  final double height;
  final Color? color;
  @override
  Widget build(BuildContext context) => SizedBox(height: height, child: CustomPaint(painter: _Spark(values, color ?? C.ink), size: Size.infinite));
}

class _Spark extends CustomPainter {
  _Spark(this.v, this.c);
  final List<double> v;
  final Color c;
  @override
  void paint(Canvas canvas, Size s) {
    if (v.length < 2) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final span = math.max(hi - lo, 1.0);
    Offset at(int i) => Offset(s.width * i / (v.length - 1), 6 + (s.height - 12) * (1 - (v[i] - lo) / span));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < v.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(path, Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(at(v.length - 1), 4, Paint()..color = C.saffron);
  }

  @override
  bool shouldRepaint(_Spark o) => o.v != v;
}

/// Day grid for a period: one dot per day — under (ink), over (saffron), to come (faint).
class DayDots extends StatelessWidget {
  const DayDots({super.key, required this.states, this.fg});
  final List<int> states; // 0 to come, 1 under, 2 over, 3 nothing spent
  final Color? fg;
  @override
  Widget build(BuildContext context) {
    final f = fg ?? C.ink;
    // a week or a year fits in one row of big dots; a month wraps small ones
    final big = states.length <= 12;
    final d = big ? (states.length <= 7 ? 18.0 : 12.0) : 10.0;
    return Wrap(spacing: big ? 6 : 5, runSpacing: 5, children: [
      for (final s in states)
        Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: switch (s) { 1 => f, 2 => C.saffron, 3 => f.withValues(alpha: .35), _ => f.withValues(alpha: .12) },
          ),
        ),
    ]);
  }
}
