import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

/// Moment 4 — gather to grocery. Ticked ingredient bubbles lift off their
/// rows and arc into the Grocery tab, which squishes and counts up.
class GatherMoment extends StatefulWidget {
  const GatherMoment({super.key});
  @override
  State<GatherMoment> createState() => _GatherMomentState();
}

class _Flight {
  _Flight(this.i, this.start);
  final int i;
  final double start;
}

class _GatherMomentState extends State<GatherMoment> with TickerProviderStateMixin {
  static const listTop = 228.0, rowH = 60.0, flightDur = .72;
  static const barLeft = 50.0, barW = 340.0, barTop = 956 - 34 - 68.0;
  static Offset get groceryAt => const Offset(barLeft + barW / 4 * 2.5, barTop + 34);

  final ticked = <int>{};
  final flying = <int>{};
  final flights = <_Flight>[];
  int count = 0;
  double now = 0;
  late final Ticker ticker = createTicker((d) {
    now = d.inMicroseconds / 1e6;
    _advance();
  });
  late final AnimationController squish = AnimationController.unbounded(vsync: this, value: 1);

  Offset rowBubble(int i) => Offset(20 + Sz.ingRow / 2, listTop + i * rowH + rowH / 2);

  @override
  void initState() {
    super.initState();
    ticker.start();
    Future.delayed(const Duration(milliseconds: 500), _replay);
  }

  void _toggle(int i) {
    if (flying.contains(i)) return;
    HapticFeedback.lightImpact();
    setState(() => ticked.contains(i) ? ticked.remove(i) : ticked.add(i));
  }

  void _add() {
    if (ticked.isEmpty) return;
    HapticFeedback.mediumImpact();
    final list = ticked.toList()..sort();
    for (var k = 0; k < list.length; k++) {
      flights.add(_Flight(list[k], now + k * .07));
      flying.add(list[k]);
    }
    ticked.clear();
    setState(() {});
  }

  void _advance() {
    if (flights.isEmpty) return;
    final done = flights.where((f) => now - f.start >= flightDur).toList();
    for (final f in done) {
      flights.remove(f);
      flying.remove(f.i);
      count++;
      HapticFeedback.lightImpact();
      squish.value = 1.32;
      squish.animateWith(SpringSimulation(springBouncy, 1.32, 1, 0));
    }
    setState(() {});
  }

  Future<void> _replay() async {
    if (!mounted) return;
    setState(() {
      ticked.clear();
      flights.clear();
      flying.clear();
      count = 0;
    });
    for (final i in [0, 1, 2, 3, 6]) {
      await Future.delayed(const Duration(milliseconds: 260));
      if (!mounted) return;
      _toggle(i);
    }
    await Future.delayed(const Duration(milliseconds: 600));
    if (mounted) _add();
  }

  @override
  void dispose() {
    ticker.dispose();
    squish.dispose();
    super.dispose();
  }

  Offset _bezier(Offset a, Offset c, Offset b, double t) {
    final u = 1 - t;
    return a * (u * u) + c * (2 * u * t) + b * (t * t);
  }

  @override
  Widget build(BuildContext context) {
    final n = ticked.length;
    return MomentFrame(
      number: '04',
      title: 'Gather to grocery',
      onReplay: _replay,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 20,
          top: 132,
          child: Text('Ingredients', style: ts(30, w: FontWeight.w300, ls: -.01)),
        ),
        Positioned(
          left: 20,
          top: 184,
          child: Text('Tick what you need, then add it to Grocery', style: ts(14, c: C.ink3)),
        ),
        for (var i = 0; i < ingredients.length; i++)
          Positioned(
            left: 20,
            right: 20,
            top: listTop + i * rowH,
            height: rowH,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggle(i),
              child: _TickRow(ing: ingredients[i], ticked: ticked.contains(i), away: flying.contains(i)),
            ),
          ),
        // add pill
        Positioned(
          left: 0,
          right: 0,
          top: barTop - 76,
          child: Center(
            child: AnimatedSlide(
              offset: n > 0 ? Offset.zero : const Offset(0, .4),
              duration: const Duration(milliseconds: 240),
              curve: const Cubic(.2, 0, 0, 1),
              child: AnimatedOpacity(
                opacity: n > 0 ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: Pressable(
                  onTap: _add,
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    decoration: ShapeDecoration(color: C.ink, shape: StadiumBorder()),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('Add $n to grocery', style: ts(15, w: FontWeight.w500, c: C.onInk, tab: true)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(left: barLeft, top: barTop, width: barW, height: 68, child: _bar()),
        // flying bubbles
        for (final f in flights)
          Builder(builder: (_) {
            final raw = ((now - f.start) / flightDur).clamp(0.0, 1.0);
            final p = Curves.easeInOutCubic.transform(raw);
            final a = rowBubble(f.i), b = groceryAt;
            final c = Offset((a.dx + b.dx) / 2 + 110, min(a.dy, b.dy) - 140);
            final pos = _bezier(a, c, b, p);
            final s = lerpDouble(1.15, .42, Curves.easeIn.transform(raw))!;
            final size = Sz.ingRow * s;
            return Positioned(
              left: pos.dx - size / 2,
              top: pos.dy - size / 2,
              child: IgnorePointer(child: Image.asset(ingredients[f.i].art, width: size, height: size)),
            );
          }),
      ]),
    );
  }

  Widget _bar() => DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          shadows: [BoxShadow(color: C.ink.withValues(alpha: .08), blurRadius: 32, offset: const Offset(0, 12))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              decoration: ShapeDecoration(
                color: Colors.white.withValues(alpha: .62),
                shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: .9), width: .8)),
              ),
              child: Row(children: [
                Expanded(child: Ico(Icons.soup_kitchen_outlined, size: Sz.nav, color: C.ink3)),
                Expanded(
                  child: const Center(child: Ico(Icons.add_rounded, size: 30)),
                ),
                Expanded(
                  child: AnimatedBuilder(
                    animation: squish,
                    builder: (context, child) => Transform.scale(
                      scaleX: squish.value,
                      scaleY: 2 - squish.value,
                      child: child,
                    ),
                    child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                      const Ico(Icons.shopping_basket_outlined, size: Sz.nav),
                      Positioned(
                        right: 12,
                        top: 8,
                        child: AnimatedOpacity(
                          opacity: count > 0 ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: SizedBox(
                            height: 18,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              transitionBuilder: (c, a) => SlideTransition(
                                position: Tween(begin: const Offset(0, .8), end: Offset.zero).animate(a),
                                child: FadeTransition(opacity: a, child: c),
                              ),
                              child: Text('$count', key: ValueKey(count), style: ts(13, w: FontWeight.w700, c: C.ink, tab: true)),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
                Expanded(child: Ico(Icons.settings_outlined, size: Sz.nav, color: C.ink3)),
              ]),
            ),
          ),
        ),
      );
}

class _TickRow extends StatelessWidget {
  const _TickRow({required this.ing, required this.ticked, required this.away});
  final Ing ing;
  final bool ticked;
  final bool away;

  @override
  Widget build(BuildContext context) {
    final nameStyle = ts(16);
    final tp = TextPainter(text: TextSpan(text: ing.name, style: nameStyle), textDirection: TextDirection.ltr)..layout();
    return TweenAnimationBuilder<double>(
      tween: Tween(end: ticked ? 1 : 0),
      duration: const Duration(milliseconds: 180),
      curve: const Cubic(.2, 0, 0, 1),
      builder: (context, v, _) => Row(children: [
        SizedBox(
          width: Sz.ingRow,
          height: Sz.ingRow,
          child: AnimatedOpacity(
            opacity: away ? 0 : 1,
            duration: const Duration(milliseconds: 90),
            child: Transform.scale(scale: 1 - v * .1, child: IngArt(ing, dim: v)),
          ),
        ),
        const SizedBox(width: 14),
        SizedBox(width: 92, child: Text(ing.metric, style: ts(16, w: FontWeight.w600, tab: true, c: Color.lerp(C.ink, C.ink3, v)!))),
        Expanded(
          child: Stack(alignment: Alignment.centerLeft, children: [
            Text(ing.name, style: nameStyle.copyWith(color: Color.lerp(C.ink, C.ink3, v))),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Center(child: Container(width: tp.width * v, height: 1.4, color: C.ink2)),
            ),
          ]),
        ),
        Transform.scale(
          scale: 1 + .25 * sin(pi * v),
          child: Ico(Icons.check_rounded, size: Sz.ui, color: Color.lerp(C.line, C.ink, v)!),
        ),
      ]),
    );
  }
}
