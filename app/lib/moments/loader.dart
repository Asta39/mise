import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:forge2d/forge2d.dart' as f2;

import '../data.dart';
import '../physics.dart';
import '../theme.dart';
import '../widgets.dart';

/// Moment 1 — mise en place loader.
///
/// One glazed prep bowl per import stage. The active bowl sits big in the
/// middle and real ingredients drop into it (Box2D). When the stage is done
/// the bowl hops down onto a shelf and the next empty bowl slides in. When
/// all four are lined up, the recipe card rises.
class LoaderMoment extends StatefulWidget {
  const LoaderMoment({super.key});
  @override
  State<LoaderMoment> createState() => _LoaderMomentState();
}

/// An ingredient resting in a bowl, in bowl-local coords (fraction of width).
class _Item {
  const _Item(this.ing, this.p, this.a);
  final Ing ing;
  final Offset p;
  final double a;
}

class _Live {
  _Live(this.body, this.ing);
  final f2.Body body;
  final Ing ing;
}

class _LoaderMomentState extends State<LoaderMoment> with TickerProviderStateMixin {
  static const stages = ['Fetching', 'Listening', 'Reading', 'Plating'];
  static const lines = [
    'Downloading the video and caption',
    'Transcribing 48 s of audio',
    'Finding 8 ingredients and 6 steps',
    'Turning cups into grams',
  ];
  static const picks = [
    [0, 7, 2, 8, 1, 5],
    [3, 6, 4, 2, 0, 8],
    [1, 5, 7, 3, 6, 4],
    [8, 0, 2, 3, 4, 6],
  ];

  // big (active) bowl
  static const bigW = 260.0, bigLeft = 90.0, bigTop = 316.0;
  // shelf
  static const shelfW = 84.0, shelfTop = 676.0;
  static double shelfCx(int i) => 70 + i * 100.0;
  // timing
  static const t0 = .4, cycle = 2.1, freezeAt = 1.8, exitDur = .65, dropR = 22.0;
  static double startOf(int i) => t0 + i * cycle;
  static double freezeOf(int i) => startOf(i) + freezeAt;
  static double get doneAt => freezeOf(3) + exitDur;

  late final Ticker ticker = createTicker(_tick);
  late final AnimationController card = AnimationController.unbounded(vsync: this);
  final rnd = Random(11);
  f2.World? world;
  final live = <_Live>[];
  final frozen = List.generate(4, (_) => <_Item>[]);
  final spawned = List.filled(4, 0);
  final isFrozen = List.filled(4, false);
  double t = 0;
  Duration? last;
  bool cardShown = false;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    world?.destroy();
    final w = newWorld(46);
    world = w;
    live.clear();
    for (final f in frozen) {
      f.clear();
    }
    spawned.fillRange(0, 4, 0);
    isFrozen.fillRange(0, 4, false);
    t = 0;
    last = null;
    cardShown = false;
    card.value = 0;
    // physics catch: a shallow elliptical scoop inside the big bowl's rim
    final cx = bigLeft + bigW / 2, cy = bigTop + bigW * .27;
    final pts = <Offset>[
      Offset(cx - bigW * .43, cy - 30),
      for (var k = 0; k <= 18; k++) Offset(cx + bigW * .43 * cos(pi - pi * k / 18), cy + 44 * sin(pi * k / 18)),
      Offset(cx + bigW * .43, cy - 30),
    ];
    addPolyline(w, pts, restitution: .15);
    ticker
      ..stop()
      ..start();
    setState(() {});
  }

  void _tick(Duration el) {
    final dt = last == null ? 1 / 60 : ((el - last!).inMicroseconds / 1e6).clamp(0.0, 1 / 30);
    last = el;
    t += dt;
    for (var i = 0; i < 4; i++) {
      while (spawned[i] < 6 && t >= startOf(i) + .45 + spawned[i] * .16) {
        final ing = pantry[picks[i][spawned[i]]];
        final b = addBall(
          world!,
          Offset(bigLeft + bigW / 2 + rnd.nextDouble() * 80 - 40, 280),
          dropR,
          restitution: .35,
          velocity: Offset(rnd.nextDouble() * 60 - 30, 40),
        );
        b.angularVelocity = rnd.nextDouble() * 6 - 3;
        live.add(_Live(b, ing));
        spawned[i]++;
        if (spawned[i] == 1) HapticFeedback.selectionClick();
      }
      if (!isFrozen[i] && t >= freezeOf(i)) {
        isFrozen[i] = true;
        for (final l in live) {
          final p = px(l.body);
          frozen[i].add(_Item(l.ing, Offset((p.dx - bigLeft) / bigW, (p.dy - bigTop) / bigW), l.body.angle));
          l.body.destroy();
        }
        live.clear();
        HapticFeedback.lightImpact();
      }
    }
    world!.step(dt);
    if (!cardShown && t > doneAt + .35) {
      cardShown = true;
      HapticFeedback.mediumImpact();
      card.animateWith(SpringSimulation(springSoft, 0, 1, 0));
    }
    if (t > doneAt + 4) ticker.stop();
    setState(() {});
  }

  /// Where bowl i is drawn right now: (left, top, width, opacity).
  (double, double, double, double)? bowlRect(int i) {
    final s = startOf(i);
    if (t < s) return null;
    final enter = Curves.easeOutCubic.transform(((t - s) / .5).clamp(0.0, 1.0));
    final exit = Curves.easeInOutCubic.transform(((t - freezeOf(i)) / exitDur).clamp(0.0, 1.0));
    final bigL = bigLeft + (1 - enter) * 380;
    final shelfL = shelfCx(i) - shelfW / 2;
    final left = bigL + (shelfL - bigL) * exit;
    final arc = -sin(pi * exit) * 70;
    final top = bigTop + (shelfTop - bigTop) * exit + arc;
    final w = bigW + (shelfW - bigW) * exit;
    // final little hop once the shelf is complete
    final hopT = t - doneAt - i * .09;
    final hop = hopT > 0 && hopT < .35 ? -sin(pi * hopT / .35) * 10 : 0.0;
    return (left, top + hop, w, enter);
  }

  int get stage {
    for (var i = 0; i < 4; i++) {
      if (t < freezeOf(i)) return i;
    }
    return 4;
  }

  @override
  void dispose() {
    ticker.dispose();
    card.dispose();
    world?.destroy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = ((t - t0) / (doneAt - t0)).clamp(0.0, 1.0);
    final s = stage;
    final activeIdx = s.clamp(0, 3);
    return MomentFrame(
      number: '01',
      title: 'Mise en place loader',
      dark: true,
      onReplay: _reset,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 20,
          right: 20,
          top: 128,
          height: 2,
          child: LayoutBuilder(
            builder: (c, k) => Stack(children: [
              Container(color: Colors.white12),
              Container(width: k.maxWidth * progress, color: C.saffron),
            ]),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          top: 156,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SAVING RECIPE', style: ts(11, w: FontWeight.w500, c: C.onPanel.withValues(alpha: .5), ls: .04)),
            const SizedBox(height: 8),
            Text('Garlic butter pasta', style: ts(34, w: FontWeight.w300, c: C.onPanel, ls: -.015)),
            const SizedBox(height: 4),
            Row(children: [
              Ico(Icons.music_note_rounded, size: Sz.hint, color: C.ink3),
              const SizedBox(width: 4),
              Text('@cheflulu · TikTok · 0:48', style: ts(14, c: C.ink3)),
            ]),
          ]),
        ),
        // warm light pool under the active bowl
        Positioned(
          left: 40,
          right: 40,
          top: bigTop + bigW * .7,
          height: 90,
          child: AnimatedOpacity(
            opacity: s < 4 ? 1 : 0,
            duration: const Duration(milliseconds: 400),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(colors: [C.saffron.withValues(alpha: .22), C.saffron.withValues(alpha: 0)]),
              ),
            ),
          ),
        ),
        // empty shelf slots
        for (var i = 0; i < 4; i++)
          Positioned(
            left: shelfCx(i) - 38,
            top: shelfTop + 54,
            width: 76,
            height: 16,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.all(Radius.elliptical(38, 8)),
                gradient: RadialGradient(colors: [Colors.white.withValues(alpha: .10), Colors.white.withValues(alpha: 0)]),
              ),
            ),
          ),
        // bowls (shelf ones first so the active one is on top)
        for (final i in [0, 1, 2, 3].where((i) => i != activeIdx || s == 4).followedBy(s < 4 ? [activeIdx] : []))
          Builder(builder: (_) {
            final r = bowlRect(i);
            if (r == null) return const SizedBox.shrink();
            final (left, top, w, op) = r;
            final items = isFrozen[i]
                ? frozen[i]
                : [
                    for (final l in live)
                      if (px(l.body).dy >= bigTop + bigW * .12)
                      _Item(l.ing, Offset((px(l.body).dx - bigLeft) / bigW, (px(l.body).dy - bigTop) / bigW), l.body.angle),
                  ];
            return Positioned(
              left: left,
              top: top,
              child: Opacity(opacity: op, child: _BowlView(asset: bowls[i], items: items, width: w)),
            );
          }),
        // drops still falling above the rim are drawn on top of everything
        for (final l in live)
          if (px(l.body).dy < bigTop + bigW * .12)
            Builder(builder: (_) {
              final p = px(l.body);
              const d = Sz.ingDrop;
              return Positioned(
                left: p.dx - d / 2,
                top: p.dy - d / 2,
                child: Transform.rotate(angle: l.body.angle, child: Image.asset(l.ing.art, width: d, height: d)),
              );
            }),
        // stage caption under the active bowl
        Positioned(
          left: 20,
          right: 20,
          top: bigTop + 252,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, .3), end: Offset.zero).animate(a), child: c),
            ),
            child: Column(
              key: ValueKey(s),
              children: [
                Text(
                  s < 4 ? 'STEP ${s + 1} OF 4 · ${stages[s].toUpperCase()}' : 'ALL PREPPED',
                  style: ts(11, w: FontWeight.w600, c: C.saffron, ls: .06),
                ),
                const SizedBox(height: 6),
                Text(s < 4 ? lines[s] : 'Everything in its place', style: ts(18, c: C.onPanel.withValues(alpha: .85))),
              ],
            ),
          ),
        ),
        // shelf labels
        for (var i = 0; i < 4; i++)
          Positioned(
            left: shelfCx(i) - 50,
            width: 100,
            top: shelfTop + 78,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: i < s
                    ? Padding(
                        padding: EdgeInsets.only(right: 3),
                        child: Ico(Icons.check_rounded, size: 14, color: C.success),
                      )
                    : const SizedBox.shrink(),
              ),
              Text(stages[i],
                  style: ts(12, w: FontWeight.w500, c: i < s ? C.onPanel : (i == s ? C.saffron : C.onPanel.withValues(alpha: .3)))),
            ]),
          ),
        AnimatedBuilder(
          animation: card,
          builder: (context, child) => Positioned(
            left: 20,
            right: 20,
            bottom: 34 - (1 - card.value) * 240,
            child: Opacity(opacity: card.value.clamp(0, 1), child: child),
          ),
          child: const _ReadyCard(),
        ),
      ]),
    );
  }
}

/// A prep bowl with ingredients inside it: bowl image, then the items, then
/// the bowl's front wall drawn again over them so they sit *inside*.
class _BowlView extends StatelessWidget {
  const _BowlView({required this.asset, required this.items, required this.width});
  final String asset;
  final List<_Item> items;
  final double width;

  @override
  Widget build(BuildContext context) {
    final s = Sz.ingDrop / _LoaderMomentState.bigW * width;
    final img = Image.asset(asset, width: width, fit: BoxFit.fitWidth, alignment: Alignment.topCenter);
    return SizedBox(
      width: width,
      height: width * .87,
      child: Stack(clipBehavior: Clip.none, children: [
        img,
        for (final it in items)
          Positioned(
            left: it.p.dx * width - s / 2,
            top: it.p.dy * width - s / 2,
            child: Transform.rotate(angle: it.a, child: Image.asset(it.ing.art, width: s, height: s)),
          ),
        ClipPath(clipper: _FrontWall(), child: img),
      ]),
    );
  }
}

class _FrontWall extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final w = size.width, cy = w * .27;
    final below = Path()..addRect(Rect.fromLTRB(-4, cy, w + 4, size.height + 40));
    final mouth = Path()..addOval(Rect.fromCenter(center: Offset(w / 2, cy), width: w * .965, height: w * .52));
    return Path.combine(PathOperation.difference, below, mouth);
  }

  @override
  bool shouldReclip(_FrontWall old) => false;
}

class _ReadyCard extends StatelessWidget {
  const _ReadyCard();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 16, 14),
        decoration: ShapeDecoration(color: C.surface, shape: squircle(30)),
        child: Row(children: [
          IngArt(ingredients[0], size: 76),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('RECIPE READY', style: ts(11, w: FontWeight.w500, c: C.success, ls: .04)),
              const SizedBox(height: 4),
              Text('Garlic butter pasta', style: ts(18, w: FontWeight.w500)),
              const SizedBox(height: 2),
              Text('8 ingredients · 6 steps · 25 min', style: ts(14, c: C.ink2)),
            ]),
          ),
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: C.ink, shape: StadiumBorder()),
            child: Text('Open', style: ts(13, w: FontWeight.w500, c: C.onInk)),
          ),
        ]),
      );
}
