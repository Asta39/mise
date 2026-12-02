import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

/// Moment 3 — the unit lens. Press and hold the list: a liquid-glass lens
/// follows the finger and shows the other unit system underneath it.
class LensMoment extends StatefulWidget {
  const LensMoment({super.key});
  @override
  State<LensMoment> createState() => _LensMomentState();
}

class _LensMomentState extends State<LensMoment> with SingleTickerProviderStateMixin {
  static const listTop = 236.0, rowH = 64.0, lensR = 78.0, lift = 72.0;
  late final AnimationController grow = AnimationController.unbounded(vsync: this);
  Offset finger = const Offset(220, 400);
  bool us = false; // base layer units
  int lastRow = -1;

  Offset get center => finger - const Offset(0, lift);

  void _open(Offset p) {
    finger = p;
    HapticFeedback.mediumImpact();
    grow.animateWith(SpringSimulation(springSoft, grow.value, 1, grow.velocity));
    setState(() {});
  }

  void _move(Offset p) {
    final row = ((p.dy - lift - listTop) / rowH).floor();
    if (row != lastRow && row >= 0 && row < ingredients.length) HapticFeedback.selectionClick();
    lastRow = row;
    setState(() => finger = p);
  }

  void _close() => grow.animateWith(SpringSimulation(springSnappy, grow.value, 0, grow.velocity));

  @override
  void dispose() {
    grow.dispose();
    super.dispose();
  }

  Widget _rows(bool useUs) => Stack(children: [
        for (var i = 0; i < ingredients.length; i++)
          Positioned(
            left: 20,
            right: 20,
            top: listTop + i * rowH + 12,
            height: 40,
            child: IngRow(ingredients[i], us: useUs, qtySize: 18),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    return MomentFrame(
      number: '03',
      title: 'Unit lens',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (d) => _open(d.localPosition),
        onLongPressMoveUpdate: (d) => _move(d.localPosition),
        onLongPressEnd: (_) => _close(),
        child: AnimatedBuilder(
          animation: grow,
          builder: (context, _) {
            final v = grow.value.clamp(0.0, 1.2);
            final r = lensR * v;
            return Stack(children: [
              Positioned(
                left: 20,
                right: 20,
                top: 132,
                child: Row(children: [
                  Text('Ingredients', style: ts(30, w: FontWeight.w300, ls: -.01)),
                  const Spacer(),
                  _Segment(us: us, onChanged: (x) => setState(() => us = x)),
                ]),
              ),
              Positioned(
                left: 20,
                top: 184,
                child: Row(children: [
                  Ico(Icons.touch_app_outlined, size: Sz.hint, color: C.ink3),
                  const SizedBox(width: 6),
                  Text('Press and hold the list, then slide', style: ts(14, c: C.ink3)),
                ]),
              ),
              Positioned.fill(child: _rows(us)),
              if (r > 1) ...[
                // soft shadow under the glass
                Positioned(
                  left: center.dx - r,
                  top: center.dy - r + 10,
                  width: r * 2,
                  height: r * 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: .10 * v.clamp(0, 1)), blurRadius: 30),
                    ]),
                  ),
                ),
                Positioned.fill(
                  child: ClipPath(
                    clipper: _CircleClip(center, r),
                    child: Stack(children: [
                      Positioned.fill(child: ColoredBox(color: C.canvas)),
                      Positioned.fill(
                        child: Transform(
                          transform: Matrix4.identity()
                            ..translateByDouble(center.dx, center.dy, 0, 1)
                            ..scaleByDouble(1.16, 1.16, 1, 1)
                            ..translateByDouble(-center.dx, -center.dy, 0, 1),
                          child: _rows(!us),
                        ),
                      ),
                    ]),
                  ),
                ),
                Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _GlassRim(center, r, v)))),
                Positioned(
                  left: center.dx - 44,
                  top: center.dy - r - 34,
                  width: 88,
                  child: Opacity(
                    opacity: v.clamp(0, 1),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: ShapeDecoration(color: C.panel, shape: StadiumBorder()),
                        child: Text(us ? 'METRIC' : 'ORIGINAL', style: ts(11, w: FontWeight.w500, c: C.onPanel, ls: .04)),
                      ),
                    ),
                  ),
                ),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.us, required this.onChanged});
  final bool us;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    Widget item(String label, bool on, bool val) => Pressable(
          onTap: () {
            HapticFeedback.lightImpact();
            onChanged(val);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: const Cubic(.2, 0, 0, 1),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: ShapeDecoration(color: on ? C.ink : Colors.transparent, shape: const StadiumBorder()),
            child: Text(label, style: ts(13, w: FontWeight.w500, c: on ? C.onInk : C.ink2)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(color: C.sunken, shape: StadiumBorder()),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        item('Metric', !us, false),
        item('Original', us, true),
      ]),
    );
  }
}

class _CircleClip extends CustomClipper<Path> {
  _CircleClip(this.c, this.r);
  final Offset c;
  final double r;
  @override
  Path getClip(Size size) => Path()..addOval(Rect.fromCircle(center: c, radius: r));
  @override
  bool shouldReclip(_CircleClip old) => old.c != c || old.r != r;
}

/// Glass rim: inner shade, bright top-left highlight, thin chromatic edges.
class _GlassRim extends CustomPainter {
  _GlassRim(this.c, this.r, this.v);
  final Offset c;
  final double r;
  final double v;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: c, radius: r);
    // faint tint + inner vignette
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0), const Color(0x22000000)],
          stops: const [0, .78, 1],
        ).createShader(rect),
    );
    // chromatic fringes
    canvas.drawCircle(c.translate(-1.2, 0), r - 1.5,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = const Color(0x55F0A830));
    canvas.drawCircle(c.translate(1.2, 0), r - 1.5,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = const Color(0x557FB2F0));
    // crisp rim
    canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = Colors.white.withValues(alpha: .95));
    // specular highlight arc
    canvas.drawArc(
      rect.deflate(5),
      pi * 1.05,
      pi * .42,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4
        ..color = Colors.white.withValues(alpha: .8),
    );
    canvas.drawArc(
      rect.deflate(6),
      pi * .15,
      pi * .25,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: .45),
    );
  }

  @override
  bool shouldRepaint(_GlassRim old) => old.c != c || old.r != r || old.v != v;
}
