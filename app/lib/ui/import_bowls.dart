import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// The mise-en-place loader, live: one glazed bowl per import stage. The bowl
/// for the stage that's running sits big in the middle and ingredients drop
/// into it; finished stages move onto the shelf below with what they caught.
class ImportBowls extends StatefulWidget {
  const ImportBowls({super.key, required this.count, required this.current, this.done = false, this.failed = false, this.labels});
  final int count; // bowls (stages) for this import
  final int current; // index of the running stage
  final bool done, failed;
  final List<String>? labels;
  @override
  State<ImportBowls> createState() => _ImportBowlsState();
}

class _Drop {
  _Drop(this.art, this.x, this.y, this.a, this.born);
  final String art;
  final double x, y, a; // resting spot inside the bowl (fractions of bowl width), angle
  final DateTime born;
}

const _bowls = ['assets/art/bowl-butter.png', 'assets/art/bowl-powder.png', 'assets/art/bowl-dhania.png', 'assets/art/bowl-peach.png'];
const _pools = [
  ['tomato', 'red_onion', 'garlic', 'carrot', 'hoho', 'potato'],
  ['dhania', 'mint', 'basil', 'spring_onion', 'parsley', 'curry_leaves'],
  ['paprika', 'turmeric', 'cumin', 'black_pepper', 'cinnamon', 'star_anise'],
  ['egg', 'butter', 'lemon', 'chilli', 'ginger', 'mushroom'],
];

class _ImportBowlsState extends State<ImportBowls> with SingleTickerProviderStateMixin {
  final rnd = math.Random();
  late final List<List<_Drop>> drops = List.generate(4, (_) => []);
  Timer? feed;
  late final Ticker tick;

  @override
  void initState() {
    super.initState();
    tick = createTicker((_) => setState(() {}))..start(); // drives the falling/bouncing drops
    feed = Timer.periodic(const Duration(milliseconds: 650), (_) => _drop());
  }

  void _drop() {
    if (widget.failed || widget.done || !mounted) return;
    final k = widget.current.clamp(0, 3);
    final l = drops[k];
    if (l.length >= 7) return;
    final pool = _pools[k];
    final n = l.length;
    // settle in a loose ring inside the mouth, later ones a little higher (a pile)
    // spots across the bowl floor, left to right, then a second layer a little higher
    const xs = [.5, .3, .7, .4, .6, .22, .78];
    final x = xs[n] + (rnd.nextDouble() - .5) * .06;
    final floor = .47 - (n >= 3 ? .07 : 0) - (n >= 5 ? .05 : 0);
    final y = floor - (x - .5).abs() * .12 + (rnd.nextDouble() - .5) * .03;
    l.add(_Drop('assets/ing/${pool[rnd.nextInt(pool.length)]}.webp', x, y, (rnd.nextDouble() - .5) * 1.2, DateTime.now()));
    HapticFeedback.selectionClick();
  }

  @override
  void dispose() {
    feed?.cancel();
    tick.dispose();
    super.dispose();
  }

  Widget _bowl(int k, double w, {bool live = false}) {
    final img = Image.asset(_bowls[k % 4], width: w, fit: BoxFit.fitWidth, alignment: Alignment.topCenter);
    final s = w * .24;
    final now = DateTime.now();
    return SizedBox(
      width: w,
      height: w * .87,
      child: Stack(clipBehavior: Clip.none, children: [
        img,
        for (final d in drops[k % 4])
          Builder(builder: (_) {
            // fall from above the bowl, land with a small bounce
            final t = live ? (now.difference(d.born).inMilliseconds / 520).clamp(0.0, 1.0) : 1.0;
            final y = -0.9 + (d.y + 0.9) * Curves.bounceOut.transform(t);
            return Positioned(
              left: d.x * w - s / 2,
              top: y * w - s / 2,
              child: Transform.rotate(angle: d.a * t, child: Image.asset(d.art, width: s, height: s)),
            );
          }),
        ClipPath(clipper: _FrontWall(), child: img),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.current.clamp(0, widget.count - 1);
    return Column(children: [
      SizedBox(
        height: 250,
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: Tween(begin: .6, end: 1.0).animate(a), child: c),
            ),
            child: KeyedSubtree(
              key: ValueKey(widget.done ? 'done' : cur),
              child: widget.done
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var k = 0; k < widget.count; k++) Transform.translate(offset: Offset(0, k.isOdd ? 10 : 0), child: _bowl(k, 96)),
                    ])
                  : Opacity(opacity: widget.failed ? .45 : 1, child: _bowl(cur, 250, live: true)),
            ),
          ),
        ),
      ),
      if (!widget.done) ...[
        const SizedBox(height: 10),
        // the shelf: finished bowls with what they caught, waiting bowls empty and faded
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var k = 0; k < widget.count; k++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(children: [
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 300),
                  opacity: k < cur ? 1 : (k == cur ? .25 : .45),
                  child: _bowl(k, 64),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 18,
                  child: k < cur ? Icon(Icons.check_rounded, size: 16, color: C.ink) : null,
                ),
              ]),
            ),
        ]),
        Container(height: 1.5, margin: const EdgeInsets.symmetric(horizontal: 40), color: C.line),
      ],
    ]);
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
