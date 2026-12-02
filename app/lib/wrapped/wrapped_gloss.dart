import 'package:flutter/material.dart';

/// Wrapped's own palette: solid, saturated colours (dark ink text reads on all
/// of them) plus a deep night. Finished as enamel by [GlossPainter].
class V {
  static const sun = Color(0xFFF5A300);
  static const tomato = Color(0xFFF0442C);
  static const pink = Color(0xFFFF6F9C);
  static const lime = Color(0xFF3DB85A);
  static const sky = Color(0xFF35B6FF);
  static const violet = Color(0xFF19C2A0); // (teal: no purple in this palette)
  static const mint = Color(0xFF19C2A0);
  static const night = Color(0xFF0E0E0E);
  static const soft = Color(0xC2141414); // secondary text on a colour
  static const faint = Color(0x99141414); // small labels on a colour
}

/// Enamel: one solid colour lit softly from above, with a glazed rim (a thin
/// highlight on the top edge, a thin shade on the bottom). No shapes, no blobs:
/// the shine belongs to the ingredients.
class GlossPainter extends CustomPainter {
  GlossPainter(this.base, {this.seed = 0, this.radius = 0});
  final Color base;
  final int seed; // unused; kept so callers don't change
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final dark = base.computeLuminance() < .06;
    final top = dark ? const Color(0xFF1C1C1B) : Color.lerp(base, Colors.white, .13)!;
    final bottom = dark ? const Color(0xFF080808) : Color.lerp(base, Colors.black, .09)!;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, base, bottom],
          stops: const [0, .46, 1],
        ).createShader(rect),
    );
    // glazed rim
    canvas.drawRRect(rr.deflate(.75), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white.withValues(alpha: dark ? .14 : .55), Colors.white.withValues(alpha: 0), Colors.black.withValues(alpha: .12)],
        stops: const [0, .12, 1],
      ).createShader(rect));
    canvas.restore();
  }

  @override
  bool shouldRepaint(GlossPainter o) => o.base != base || o.radius != radius;
}

/// An enamel surface with content on top (share cards).
class Gloss extends StatelessWidget {
  const Gloss(this.color, {super.key, required this.child, this.seed = 0});
  final Color color;
  final int seed;
  final Widget child;
  @override
  Widget build(BuildContext context) => CustomPaint(painter: GlossPainter(color), child: child);
}
