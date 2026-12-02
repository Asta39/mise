import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:forge2d/forge2d.dart' as f2;

import '../physics.dart';

/// The ingredient burst (signature moment 02) on a real recipe: the ingredient
/// bubbles burst out of the cover, bounce around the screen, then each flies to
/// its row (or, when the list is below the fold, down toward it and fades).
/// Plays in an overlay, so the page underneath stays live.
Future<void> playBurst(BuildContext context, {required Rect from, required List<String> arts, required List<Rect?> to, required double size}) {
  final overlay = Overlay.of(context);
  late OverlayEntry entry;
  final done = Completer<void>();
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: _Burst(from: from, arts: arts, to: to, size: size, onDone: () {
        entry.remove();
        if (!done.isCompleted) done.complete();
      }),
    ),
  );
  overlay.insert(entry);
  return done.future;
}

class _Burst extends StatefulWidget {
  const _Burst({required this.from, required this.arts, required this.to, required this.size, required this.onDone});
  final Rect from;
  final List<String> arts;
  final List<Rect?> to;
  final double size;
  final VoidCallback onDone;
  @override
  State<_Burst> createState() => _BurstState();
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  static const physicsFor = 1.35, stagger = .055, settleDur = .62;
  late final Ticker ticker = createTicker(_tick);
  final rnd = Random();
  f2.World? world;
  final bodies = <f2.Body>[];
  List<Offset> from = [];
  List<double> fromAngle = [];
  double t = 0;
  Duration? last;
  late Size screen;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      screen = MediaQuery.sizeOf(context);
      _spawn();
      ticker.start();
    });
  }

  void _spawn() {
    final w = newWorld(40);
    world = w;
    final W = screen.width, H = screen.height;
    addPolyline(w, [const Offset(0, 0), Offset(0, H), Offset(W, H), Offset(W, 0), const Offset(0, 0)], restitution: .6);
    HapticFeedback.mediumImpact();
    final c = widget.from.center;
    for (var i = 0; i < widget.arts.length; i++) {
      final a = -pi / 2 + (rnd.nextDouble() - .5) * pi * 1.3;
      final speed = 520 + rnd.nextDouble() * 420;
      bodies.add(addBall(
        w,
        c + Offset(rnd.nextDouble() * 30 - 15, rnd.nextDouble() * 20 - 10),
        widget.size / 2,
        restitution: .62,
        velocity: Offset(cos(a) * speed, sin(a) * speed),
      ));
    }
  }

  double settle(int i) => ((t - physicsFor - i * stagger) / settleDur).clamp(0.0, 1.0);

  /// Where bubble i lands: its row's picture, or straight down off the bottom.
  Offset target(int i) {
    final r = widget.to[i];
    if (r != null && r.top < screen.height - 20 && r.bottom > 0) return r.center;
    return Offset(from.isEmpty ? screen.width / 2 : from[i].dx * .6 + screen.width * .2, screen.height + widget.size);
  }

  void _tick(Duration el) {
    final dt = last == null ? 1 / 60 : ((el - last!).inMicroseconds / 1e6).clamp(0.0, 1 / 30);
    last = el;
    t += dt;
    if (t < physicsFor) {
      world!.step(dt);
    } else if (from.isEmpty) {
      from = [for (final b in bodies) px(b)];
      fromAngle = [for (final b in bodies) b.angle];
    }
    if (t > physicsFor + settleDur + stagger * bodies.length + .1) {
      ticker.stop();
      widget.onDone();
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    ticker.dispose();
    world?.destroy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (world == null) return const SizedBox.shrink();
    final s = widget.size;
    return Stack(children: [
      for (var i = 0; i < bodies.length; i++)
        Builder(builder: (_) {
          Offset p;
          double a, o = 1, k = 1;
          if (from.isEmpty) {
            p = px(bodies[i]);
            a = bodies[i].angle;
          } else {
            final e = settle(i);
            p = Offset.lerp(from[i], target(i), Curves.easeOutBack.transform(e))!;
            a = fromAngle[i] * (1 - e);
            // landing in a row: settle into it; heading off-screen: shrink and fade on the way
            final inRow = widget.to[i] != null && target(i).dy < screen.height;
            if (inRow) {
              o = e > .85 ? 1 - (e - .85) / .15 : 1;
            } else {
              o = 1 - Curves.easeIn.transform(e);
              k = 1 - .4 * e;
            }
          }
          return Positioned(
            left: p.dx - s * k / 2,
            top: p.dy - s * k / 2,
            child: Opacity(
              opacity: o.clamp(0.0, 1.0),
              child: Transform.rotate(angle: a, child: Image.asset(widget.arts[i], width: s * k, height: s * k)),
            ),
          );
        }),
    ]);
  }
}
