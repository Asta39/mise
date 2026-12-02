import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:forge2d/forge2d.dart' as f2;

import '../data.dart';
import '../physics.dart';
import '../theme.dart';
import '../widgets.dart';

/// Moment 2 — ingredient burst. On first open the ingredient bubbles burst
/// out of the thumbnail, bounce around, then each settles into its row.
class BurstMoment extends StatefulWidget {
  const BurstMoment({super.key});
  @override
  State<BurstMoment> createState() => _BurstMomentState();
}

class _BurstMomentState extends State<BurstMoment> with SingleTickerProviderStateMixin {
  static const heroTop = 124.0, heroH = 210.0, listTop = 488.0, rowH = 52.0, r = 23.0;
  static const burstAt = .6, physicsFor = 1.5, stagger = .06, settleDur = .62;
  static const heroCenter = Offset(220, heroTop + heroH / 2);

  late final Ticker ticker = createTicker(_tick);
  final rnd = Random(3);
  f2.World? world;
  List<f2.Body> bodies = [];
  List<Offset> from = [];
  List<double> fromAngle = [];
  double t = 0;
  Duration? last;

  Offset slot(int i) => Offset(20 + Sz.ingRow / 2, listTop + i * rowH + rowH / 2);

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    world?.destroy();
    world = null;
    bodies = [];
    from = [];
    t = 0;
    last = null;
    ticker
      ..stop()
      ..start();
    setState(() {});
  }

  void _spawn() {
    final w = newWorld(40);
    world = w;
    addPolyline(w, const [Offset(0, 112), Offset(0, 952), Offset(440, 952), Offset(440, 112), Offset(0, 112)], restitution: .6);
    HapticFeedback.mediumImpact();
    for (var i = 0; i < ingredients.length; i++) {
      final a = -pi / 2 + (rnd.nextDouble() - .5) * pi * 1.3;
      final speed = 520 + rnd.nextDouble() * 420;
      bodies.add(addBall(
        w,
        heroCenter + Offset(rnd.nextDouble() * 30 - 15, rnd.nextDouble() * 20 - 10),
        r,
        restitution: .62,
        velocity: Offset(cos(a) * speed, sin(a) * speed),
      ));
    }
  }

  void _tick(Duration el) {
    final dt = last == null ? 1 / 60 : ((el - last!).inMicroseconds / 1e6).clamp(0.0, 1 / 30);
    last = el;
    t += dt;
    if (world == null && t >= burstAt) _spawn();
    if (world != null && t < burstAt + physicsFor) {
      world!.step(dt);
    } else if (world != null && from.isEmpty) {
      from = [for (final b in bodies) px(b)];
      fromAngle = [for (final b in bodies) b.angle];
    }
    if (t > burstAt + physicsFor + settleDur + stagger * 8 + .2) ticker.stop();
    setState(() {});
  }

  /// 0..1 settle progress of bubble i.
  double settle(int i) {
    final s = t - burstAt - physicsFor - i * stagger;
    return (s / settleDur).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    ticker.dispose();
    world?.destroy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final burstPop = t < burstAt ? 1.0 : 1 + .14 * exp(-(t - burstAt) * 7) * sin((t - burstAt) * 22).abs();
    final heroEmpty = t >= burstAt;
    return MomentFrame(
      number: '02',
      title: 'Ingredient burst',
      onReplay: _reset,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 20,
          right: 20,
          top: heroTop,
          height: heroH,
          child: Container(
            decoration: ShapeDecoration(
              shape: squircle(40),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF7D9C4), Color(0xFFF6E7A1)],
              ),
            ),
            child: Stack(children: [
              Center(
                child: Transform.scale(
                  scale: burstPop,
                  child: AnimatedOpacity(
                    opacity: heroEmpty ? .35 : 1,
                    duration: const Duration(milliseconds: 240),
                    child: Image.asset(ingredients[0].art, width: 104, height: 104, filterQuality: FilterQuality.medium),
                  ),
                ),
              ),
              Positioned(
                left: 14,
                top: 14,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(children: [
                    const Ico(Icons.play_arrow_rounded, size: Sz.hint),
                    const SizedBox(width: 5),
                    Text('0:48', style: ts(12, w: FontWeight.w500)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          top: 356,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Garlic butter pasta', style: ts(32, w: FontWeight.w300, ls: -.015)),
            const SizedBox(height: 6),
            Text('25 MIN · 4 SERVINGS · EASY', style: ts(11, w: FontWeight.w500, c: C.ink3, ls: .04)),
            const SizedBox(height: 22),
            Text('Ingredients', style: ts(22, w: FontWeight.w400, ls: -.005)),
          ]),
        ),
        for (var i = 0; i < ingredients.length; i++)
          Positioned(
            left: 20,
            right: 20,
            top: listTop + i * rowH + 6,
            height: 40,
            child: Opacity(
              opacity: Curves.easeOut.transform(((settle(i) - .45) / .55).clamp(0.0, 1.0)),
              child: IngRow(ingredients[i], showArt: false),
            ),
          ),
        if (world != null)
          for (var i = 0; i < bodies.length; i++)
            Builder(builder: (_) {
              Offset p;
              double a;
              if (from.isEmpty) {
                p = px(bodies[i]);
                a = bodies[i].angle;
              } else {
                final k = Curves.easeOutBack.transform(settle(i));
                p = Offset.lerp(from[i], slot(i), k)!;
                a = fromAngle[i] * (1 - settle(i));
              }
              return Positioned(
                left: p.dx - r,
                top: p.dy - r,
                child: Transform.rotate(angle: a, child: Image.asset(ingredients[i].art, width: r * 2, height: r * 2)),
              );
            }),
      ]),
    );
  }
}
