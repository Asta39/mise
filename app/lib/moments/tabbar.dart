import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

/// Moment 5 — floating glass tab bar with a gooey blob indicator.
class TabBarMoment extends StatefulWidget {
  const TabBarMoment({super.key});
  @override
  State<TabBarMoment> createState() => _TabBarMomentState();
}

class _TabBarMomentState extends State<TabBarMoment> with TickerProviderStateMixin {
  int tab = 0; // 0 library, 2 grocery, 3 settings (1 is the + button)
  bool plusOpen = false;
  late final AnimationController lead = AnimationController.unbounded(vsync: this, value: _slotX(0));
  late final AnimationController trail = AnimationController.unbounded(vsync: this, value: _slotX(0));
  late final AnimationController plus = AnimationController.unbounded(vsync: this, value: 1);

  static const barW = 340.0;
  static double _slotX(int i) => barW / 4 * (i + .5);

  void _go(int i) {
    if (i == tab) return;
    HapticFeedback.selectionClick();
    final x = _slotX(i);
    lead.animateWith(SpringSimulation(springSnappy, lead.value, x, lead.velocity));
    trail.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 150, damping: 17), trail.value, x, trail.velocity));
    setState(() => tab = i);
  }

  void _plus() {
    HapticFeedback.lightImpact();
    plus.value = .82;
    plus.animateWith(SpringSimulation(springBouncy, .82, 1, 0));
    setState(() => plusOpen = !plusOpen);
  }

  @override
  void dispose() {
    lead.dispose();
    trail.dispose();
    plus.dispose();
    super.dispose();
  }

  void _replay() {
    lead.value = _slotX(3);
    trail.value = _slotX(3);
    setState(() => tab = 3);
    Future.delayed(const Duration(milliseconds: 250), () => _go(0));
    Future.delayed(const Duration(milliseconds: 1000), () => _go(2));
    Future.delayed(const Duration(milliseconds: 1750), () => _go(3));
    Future.delayed(const Duration(milliseconds: 2500), () => _go(0));
  }

  @override
  Widget build(BuildContext context) {
    return MomentFrame(
      number: '05',
      title: 'Liquid tab bar',
      onReplay: _replay,
      child: Stack(children: [
        Positioned.fill(
          top: 130,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: const Cubic(.2, 0, 0, 1),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, .02), end: Offset.zero).animate(a), child: c),
            ),
            child: KeyedSubtree(key: ValueKey(tab), child: _page(tab)),
          ),
        ),
        Positioned(
          left: (440 - barW) / 2,
          bottom: 34,
          width: barW,
          height: 68,
          child: _bar(),
        ),
      ]),
    );
  }

  Widget _bar() {
    return DecoratedBox(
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
              color: Colors.white.withValues(alpha: .58),
              shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: .9), width: .8)),
            ),
            child: AnimatedBuilder(
              animation: Listenable.merge([lead, trail, plus]),
              builder: (context, _) {
                final a = lead.value, b = trail.value;
                bool on(int i) => (_slotX(i) - a).abs() < 30;
                Widget slot(int i, IconData icon, IconData filled, String label) => Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _go(i),
                        child: Center(
                          child: Ico(on(i) ? filled : icon, size: Sz.nav, color: on(i) ? C.ink : C.ink3),
                        ),
                      ),
                    );
                return Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _Blob(a, b))),
                  Row(children: [
                    slot(0, Icons.soup_kitchen_outlined, Icons.soup_kitchen, 'Library'),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _plus,
                        child: Center(
                          child: Transform.scale(
                            scale: plus.value,
                            child: AnimatedRotation(
                              turns: plusOpen ? .125 : 0,
                              duration: const Duration(milliseconds: 240),
                              curve: const Cubic(.2, 0, 0, 1),
                              child: const Ico(Icons.add_rounded, size: 30),
                            ),
                          ),
                        ),
                      ),
                    ),
                    slot(2, Icons.shopping_basket_outlined, Icons.shopping_basket, 'Grocery'),
                    slot(3, Icons.settings_outlined, Icons.settings, 'Settings'),
                  ]),
                ]);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(int i) {
    switch (i) {
      case 2:
        return _list('Grocery', ['Produce', 'Dairy', 'Pantry', 'Spices'], [C.dhania, C.butter, C.peach, C.lilac]);
      case 3:
        return _list('Settings', ['Units & names', 'AI (Groq)', 'Backup & restore', 'Appearance & motion', 'Storage'],
            [C.sunken, C.sunken, C.sunken, C.sunken, C.sunken]);
      default:
        return _library();
    }
  }

  Widget _library() {
    final cards = [
      ('Garlic butter pasta', '25 MIN', C.peach, 0),
      ('Dhania lime rice', '20 MIN', C.dhania, 3),
      ('Lemon cream sauce', '15 MIN', C.butter, 6),
      ('Iced chilli chocolate', '10 MIN', C.powder, 5),
      ('Cheesy garlic bread', '30 MIN', C.lilac, 4),
      ('Butter beans', '40 MIN', C.peach, 1),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Library', style: ts(30, w: FontWeight.w300, ls: -.01)),
        const SizedBox(height: 20),
        Expanded(
          child: GridView.count(
            padding: const EdgeInsets.only(bottom: 120),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: .8,
            physics: const BouncingScrollPhysics(),
            children: [
              for (final c in cards)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: ShapeDecoration(color: c.$3, shape: squircle(22)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Center(child: IngArt(ingredients[c.$4], size: 96))),
                    Text(c.$1, style: ts(16, w: FontWeight.w500), maxLines: 2),
                    const SizedBox(height: 2),
                    Text(c.$2, style: ts(11, w: FontWeight.w500, c: C.ink2, ls: .04)),
                  ]),
                ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _list(String title, List<String> rows, List<Color> tints) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(30, w: FontWeight.w300, ls: -.01)),
          const SizedBox(height: 20),
          for (var i = 0; i < rows.length; i++)
            Container(
              height: 60,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: ShapeDecoration(color: tints[i], shape: squircle(22)),
              child: Row(children: [
                IngArt(ingredients[(i * 3) % ingredients.length], size: 34),
                const SizedBox(width: 14),
                Text(rows[i], style: ts(16)),
                const Spacer(),
                Ico(Icons.chevron_right_rounded, size: 20, color: C.ink3),
              ]),
            ),
        ]),
      );
}

/// Gooey indicator: a capsule whose ends follow two springs, so it
/// stretches toward the new tab and squashes thinner while moving.
class _Blob extends CustomPainter {
  _Blob(this.a, this.b);
  final double a, b;
  @override
  void paint(Canvas canvas, Size size) {
    // a small liquid drop under the active icon that stretches between tabs
    final stretch = (a - b).abs();
    final h = 5 - min(2.0, stretch * .02);
    final lo = min(a, b) - 9, hi = max(a, b) + 9;
    final cy = size.height - 12;
    final r = RRect.fromLTRBR(lo, cy - h / 2, hi, cy + h / 2, Radius.circular(h / 2));
    canvas.drawRRect(r, Paint()..color = C.ink);
  }

  @override
  bool shouldRepaint(_Blob old) => old.a != a || old.b != b;
}
