import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:forge2d/forge2d.dart' as f2;

import '../data/events.dart';
import '../physics.dart';
import '../ui/share_card.dart' show K;
import '../widgets.dart';
import 'wrapped_data.dart';
import 'wrapped_life.dart';
import 'wrapped_gloss.dart';
import 'wrapped_slides.dart';
import 'wrapped_source.dart';
import 'wrapped_store.dart';

/// One story page.
class WSlide {
  WSlide(this.name, {required this.bg, required this.build, this.dark = false, this.secs = 5, this.manual = false});
  final String name;
  final Color bg;
  final bool dark; // light text + light progress bars
  final double secs;
  final bool manual; // no auto-advance (quiz, finale, physics you want to watch)
  final Widget Function(Animation<double> t) build;
}

/// Open a Wrapped. [sample] plays the made-up kitchen (Settings → preview).
Future<void> openWrapped(BuildContext context, Period p, {bool sample = false}) async {
  final now = DateTime.now();
  final snap = sample ? sampleSnapshot(now) : snapshotFromApp();
  final d = buildWrapped(snap, p, now: now);
  if (!sample) attachLife(d); // what the period cost and what it added up to
  final ctx = WCtx(d, sample: sample, intention: p.yearly ? WrappedStore.intentionFor(p.year - 1) : null);
  final slides = p.yearly ? yearlySlides(ctx) : weeklySlides(ctx);
  if (!sample) {
    WrappedStore.markSeen(p.key);
    Events.log('wrapped_opened', {'key': p.key});
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(PageRouteBuilder(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (_, a, b) => WrappedPlayer(slides: slides, ctx: ctx),
    transitionsBuilder: (_, a, b, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ),
  ));
}

class WrappedPlayer extends StatefulWidget {
  const WrappedPlayer({super.key, required this.slides, required this.ctx});
  final List<WSlide> slides;
  final WCtx ctx;
  @override
  State<WrappedPlayer> createState() => _WrappedPlayerState();
}

class _WrappedPlayerState extends State<WrappedPlayer> with SingleTickerProviderStateMixin {
  late final AnimationController t = AnimationController(vsync: this)..addStatusListener(_done);
  int i = 0;
  bool held = false;
  double drag = 0;

  List<WSlide> get s => widget.slides;

  bool started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!started) {
      started = true; // MediaQuery isn't readable in initState
      _go(0);
    }
  }

  void _done(AnimationStatus st) {
    if (st == AnimationStatus.completed && !s[i].manual && !_noAuto) _next();
  }

  // screen readers: never auto-advance
  bool get _noAuto => MediaQuery.maybeAccessibleNavigationOf(context) ?? false;

  void _go(int k) {
    setState(() => i = k);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    t
      ..duration = Duration(milliseconds: (s[k].secs * 1000).round())
      ..value = reduce ? .999 : 0;
    if (!held) t.forward();
    // decode the next two slides' photos now so they never pop in
    for (final r in widget.ctx.imagesFor(k + 1, k + 2)) {
      precacheImage(r, context).catchError((_) {});
    }
  }

  void _next() {
    if (i < s.length - 1) {
      HapticFeedback.selectionClick();
      _go(i + 1);
    } else if (!s[i].manual) {
      Navigator.of(context).maybePop();
    }
  }

  void _prev() {
    if (i > 0) {
      HapticFeedback.selectionClick();
      _go(i - 1);
    } else {
      _go(0);
    }
  }

  void _hold(bool on) {
    setState(() => held = on);
    on ? t.stop() : t.forward();
  }

  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sl = s[i];
    final fg = sl.dark ? K.onPanel : K.ink;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: sl.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (e) {
            final w = MediaQuery.sizeOf(context).width;
            e.globalPosition.dx < w * .3 ? _prev() : _next();
          },
          onLongPressStart: (_) => _hold(true),
          onLongPressEnd: (_) => _hold(false),
          onVerticalDragUpdate: (e) => setState(() => drag = math.max(0, drag + e.delta.dy)),
          onVerticalDragEnd: (e) {
            if (drag > 140 || (e.primaryVelocity ?? 0) > 900) {
              Navigator.of(context).maybePop();
            } else {
              setState(() => drag = 0);
            }
          },
          child: Transform.translate(
            offset: Offset(0, drag),
            child: Transform.scale(
              scale: 1 - (drag / 2400).clamp(0, .12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(drag > 0 ? 32 : 0),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 450),
                  curve: Curves.easeOutCubic,
                  color: sl.bg,
                  child: Stack(children: [
                    // the glossy, lit surface (cross-fades between slides)
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 450),
                        child: RepaintBoundary(
                          key: ValueKey(i),
                          child: CustomPaint(painter: GlossPainter(sl.bg, seed: i), size: Size.infinite),
                        ),
                      ),
                    ),
                    PhoneCanvas(
                    child: Stack(children: [
                      Positioned.fill(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 380),
                          switchInCurve: Curves.easeOutCubic,
                          transitionBuilder: (c, a) => FadeTransition(
                            opacity: a,
                            child: SlideTransition(position: Tween(begin: const Offset(.04, 0), end: Offset.zero).animate(a), child: c),
                          ),
                          child: KeyedSubtree(key: ValueKey(i), child: RepaintBoundary(child: sl.build(t))),
                        ),
                      ),
                      // segmented progress
                      Positioned(
                        left: 14,
                        right: 14,
                        top: 44,
                        child: Row(children: [
                          for (var k = 0; k < s.length; k++)
                            Expanded(
                              child: Container(
                                height: 3,
                                margin: const EdgeInsets.symmetric(horizontal: 2),
                                decoration: BoxDecoration(color: fg.withValues(alpha: .18), borderRadius: BorderRadius.circular(2)),
                                alignment: Alignment.centerLeft,
                                child: k < i
                                    ? Container(color: fg)
                                    : (k == i
                                        ? AnimatedBuilder(
                                            animation: t,
                                            builder: (_, _) => FractionallySizedBox(
                                              widthFactor: t.value,
                                              child: Container(decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(2))),
                                            ),
                                          )
                                        : null),
                              ),
                            ),
                        ]),
                      ),
                      Positioned(
                        left: 20,
                        top: 58,
                        child: Text(widget.ctx.label, style: ts(12.5, w: FontWeight.w600, c: fg.withValues(alpha: .7), ls: .1)),
                      ),
                      Positioned(
                        right: 6,
                        top: 50,
                        child: IconBtn(icon: Icons.close_rounded, color: fg, onTap: () => Navigator.of(context).maybePop()),
                      ),
                      if (held)
                        Positioned(
                          bottom: 40,
                          left: 0,
                          right: 0,
                          child: Center(child: Text('Paused', style: ts(13, w: FontWeight.w500, c: fg.withValues(alpha: .6)))),
                        ),
                    ]),
                  ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- motion helpers

/// 0..1 progress of [t] inside the window [a, b] of the slide.
double iv(Animation<double> t, double a, double b, [Curve c = Curves.easeOutCubic]) =>
    c.transform(((t.value - a) / (b - a)).clamp(0.0, 1.0));

/// Fades + lifts its child in during the window [a, b].
class Rise extends StatelessWidget {
  const Rise(this.t, this.a, this.child, {super.key, this.b, this.dy = 18});
  final Animation<double> t;
  final double a;
  final double? b;
  final double dy;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: t,
        builder: (_, c) {
          final v = iv(t, a, b ?? a + .14);
          return Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * dy), child: c));
        },
        child: child,
      );
}

/// A number that counts up during [a, b].
class CountUp extends StatelessWidget {
  const CountUp(this.t, this.value, {super.key, required this.style, this.a = 0, this.b = .3, this.format});
  final Animation<double> t;
  final num value;
  final TextStyle style;
  final double a, b;
  final String Function(num v)? format;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: t,
        builder: (_, _) {
          final v = value * iv(t, a, b, Curves.easeOutQuart);
          return Text(format?.call(v) ?? '${v.round()}', style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
        },
      );
}

// ---------------------------------------------------------------- the pile

/// Ingredient cut-outs dropped one by one into the bottom of the slide, with
/// real physics (forge2d, circle colliders, ≤40 bodies). A light tick per drop.
class Pile extends StatefulWidget {
  const Pile({super.key, required this.arts, this.sizes, this.every = .26, this.delay = .5, this.height = 340});
  final List<String> arts; // asset paths
  final List<double>? sizes; // per item diameter, default 84
  final double every, delay; // seconds between drops, before the first
  final double height;
  @override
  State<Pile> createState() => _PileState();
}

class _PileState extends State<Pile> with SingleTickerProviderStateMixin {
  late final Ticker tick = createTicker(_step);
  final rnd = math.Random(7);
  f2.World? world;
  final bodies = <(f2.Body, String, double)>[];
  double t = 0, quiet = 0;
  Duration? last;
  int dropped = 0;
  static const w = 440.0;

  @override
  void initState() {
    super.initState();
    tick.start();
  }

  void _step(Duration el) {
    final dt = last == null ? 1 / 60 : ((el - last!).inMicroseconds / 1e6).clamp(0.0, 1 / 30);
    last = el;
    t += dt;
    final h = widget.height;
    if (world == null) {
      world = newWorld(46);
      addPolyline(world!, [const Offset(0, -400), Offset(0, h), Offset(w, h), Offset(w, -400)], restitution: .3);
    }
    final n = math.min(widget.arts.length, 40);
    while (dropped < n && t >= widget.delay + dropped * widget.every) {
      final size = widget.sizes?[dropped] ?? 84;
      final x = 60 + rnd.nextDouble() * (w - 120);
      final b = addBall(world!, Offset(x, -size), size / 2 * .82, restitution: .38, velocity: Offset((rnd.nextDouble() - .5) * 120, 80));
      b.angularVelocity = (rnd.nextDouble() - .5) * 6;
      bodies.add((b, widget.arts[dropped], size));
      dropped++;
      HapticFeedback.selectionClick();
    }
    world!.step(dt);
    // stop stepping once everything has landed and gone still
    final moving = bodies.any((e) => e.$1.linearVelocity.length > .25);
    quiet = dropped == n && !moving ? quiet + dt : 0;
    if (quiet > .6) tick.stop();
    setState(() {});
  }

  @override
  void dispose() {
    tick.dispose();
    world?.destroy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: w,
        height: widget.height,
        child: Stack(clipBehavior: Clip.none, children: [
          for (final (b, art, size) in bodies)
            Positioned(
              left: px(b).dx - size / 2,
              top: px(b).dy - size / 2,
              child: Transform.rotate(
                angle: b.angle,
                child: Image.asset(art, width: size, height: size, cacheWidth: (size * 3).round()),
              ),
            ),
        ]),
      );
}

/// Dim dot / hatched ring / filled dot for the dot-matrix grids.
class Dot extends StatelessWidget {
  const Dot(this.kind, {super.key, this.size = 30, this.dark = true, this.color});
  final Color? color; // override for 'cooked' (saffron vanishes on yellow)
  final String kind; // cooked | leftover | planned | empty | before
  final double size;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    return SizedBox.square(
      dimension: size,
      child: switch (kind) {
        'cooked' => DecoratedBox(decoration: BoxDecoration(color: color ?? K.saffron, shape: BoxShape.circle)),
        'leftover' => const DecoratedBox(decoration: BoxDecoration(color: K.dhania, shape: BoxShape.circle)),
        'planned' => CustomPaint(painter: _RingHatch(base.withValues(alpha: .55))),
        'before' => CustomPaint(painter: _RingHatch(base.withValues(alpha: .18))),
        _ => Center(
            child: Container(
              width: size * .42,
              height: size * .42,
              decoration: BoxDecoration(color: base.withValues(alpha: .14), shape: BoxShape.circle),
            ),
          ),
      },
    );
  }
}

class _RingHatch extends CustomPainter {
  _RingHatch(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size s) {
    final r = s.width / 2;
    final ctr = Offset(r, r);
    final p = Paint()
      ..color = c
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(ctr, r - 1, p);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: ctr, radius: r - 1)));
    for (var x = -s.width; x < s.width * 2; x += 6) {
      canvas.drawLine(Offset(x, s.height), Offset(x + s.height, 0), p..strokeWidth = 1);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RingHatch o) => o.c != c;
}
