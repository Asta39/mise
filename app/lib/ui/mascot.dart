import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Mise's mascot: a little glazed butter-yellow bowl with a steam tuft and a
/// dhania sprig. Art generated for Mise with Flux.2 Klein (open weights,
/// Apache-2.0) in the same glossy 3D style as the ingredient cut-outs
/// (projects/mise/assets/brand/mascot, 2K originals).
///
/// The stills come alive in code: idle breathing bob, a thinking rock, a
/// listening lean, a happy hop, an oops wobble; tap for a squash-and-stretch.
enum Mood { idle, think, happy, listen, oops }

class Mascot extends StatefulWidget {
  const Mascot({super.key, this.size = 56, this.mood = Mood.idle, this.tappable = true});
  final double size;
  final Mood mood;
  final bool tappable;
  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with TickerProviderStateMixin {
  late final AnimationController life = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();
  late final AnimationController hop = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

  @override
  void didUpdateWidget(Mascot old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood && widget.mood == Mood.happy) hop.forward(from: 0);
  }

  @override
  void dispose() {
    life.dispose();
    hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final img = Image.asset('assets/mascot/${widget.mood.name}.png', width: s, height: s, cacheWidth: (s * 3).round(), gaplessPlayback: true);
    return GestureDetector(
      onTap: widget.tappable
          ? () {
              HapticFeedback.lightImpact();
              hop.forward(from: 0);
            }
          : null,
      child: AnimatedBuilder(
        animation: Listenable.merge([life, hop]),
        builder: (_, child) {
          final p = life.value * 2 * math.pi;
          var dy = 0.0, rot = 0.0, sx = 1.0, sy = 1.0;
          switch (widget.mood) {
            case Mood.idle:
              dy = math.sin(p) * s * .025;
              sy = 1 + math.sin(p) * .012;
            case Mood.think:
              rot = math.sin(p * 1.5) * .09;
              dy = math.sin(p * 3).abs() * -s * .015;
            case Mood.listen:
              rot = .06;
              sx = sy = 1 + (math.sin(p * 2) + 1) * .025;
            case Mood.happy:
              dy = -math.sin(p * 2).abs() * s * .07;
              sy = 1 + math.sin(p * 2).abs() * .04;
              sx = 1 - math.sin(p * 2).abs() * .02;
            case Mood.oops:
              rot = math.sin(p * 4) * .04;
          }
          // tap / mood hop: squash, jump, land
          if (hop.isAnimating || hop.value > 0 && hop.value < 1) {
            final h = hop.value;
            final up = math.sin(h * math.pi);
            dy -= up * s * .18;
            final squash = h < .15 ? (h / .15) : (h > .85 ? (1 - h) / .15 : 0.0);
            sx *= 1 + squash * .12 - up * .05;
            sy *= 1 - squash * .12 + up * .07;
          }
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(
              angle: rot,
              alignment: Alignment.bottomCenter,
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.diagonal3Values(sx, sy, 1),
                child: child,
              ),
            ),
          );
        },
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutBack,
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .85, end: 1.0).animate(a), child: c)),
          child: KeyedSubtree(key: ValueKey(widget.mood), child: img),
        ),
      ),
    );
  }
}
