import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'grocery.dart' show kes, priceSheet;

/// Shopping mode: the list for one hand in a busy market. One shop at a time,
/// big rows you can hit with a thumb, the screen stays on, and the running
/// total sits at the bottom next to the shop switcher.
class ShopMode extends StatefulWidget {
  const ShopMode({super.key});
  @override
  State<ShopMode> createState() => _ShopModeState();
}

class _ShopModeState extends State<ShopMode> {
  late String shop = shopOrder.firstWhere((s) => app.grocery.any((g) => !g.done && g.shop == s), orElse: () => shopOrder.first);

  @override
  void initState() {
    super.initState();
    Native.cookMode(true); // keep the screen awake
  }

  @override
  void dispose() {
    Native.cookMode(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: barStyle(true),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: const Color(0xFF0E0E0E),
          body: ListenableBuilder(
            listenable: app,
            builder: (context, _) {
              final here = app.grocery.where((g) => g.shop == shop).toList()
                ..sort((a, b) => a.done == b.done ? 0 : (a.done ? 1 : -1)); // bought sink to the bottom
              final left = here.where((g) => !g.done).length;
              final basket = app.grocery.where((g) => g.done).fold<double>(0, (a, g) => a + (app.priceOf(g) ?? 0));
              const fg = Color(0xFFF6F5F1);
              return PhoneCanvas(
                child: Stack(children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(18, 110, 18, 210),
                    children: [
                      Text(shop, style: ts(40, w: FontWeight.w300, c: fg, ls: -.02)),
                      Text(left == 0 ? 'All done here' : '$left to get', style: ts(16, c: fg.withValues(alpha: .55))),
                      const SizedBox(height: 14),
                      for (final g in here)
                        Pressable(
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            app.toggleBought(g);
                          },
                          onLongPress: () => priceSheet(context, g),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
                            decoration: ShapeDecoration(color: g.done ? Colors.white.withValues(alpha: .04) : Colors.white.withValues(alpha: .09), shape: squircle(24)),
                            child: Opacity(
                              opacity: g.done ? .4 : 1,
                              child: Row(children: [
                                Image.asset(g.art, width: 58, height: 58),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(g.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: ts(22, w: FontWeight.w400, c: fg, h: 1.15).copyWith(decoration: g.done ? TextDecoration.lineThrough : null)),
                                    if (g.qty.isNotEmpty || app.priceOf(g) != null)
                                      Text(
                                        [if (g.qty.isNotEmpty) g.qty, if (app.priceOf(g) != null) '${app.priceIsGuess(g) ? '≈ ' : ''}KES ${kes(app.priceOf(g)!)}'].join('  ·  '),
                                        style: ts(15, c: fg.withValues(alpha: .6), tab: true),
                                      ),
                                  ]),
                                ),
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: g.done ? C.saffron : Colors.transparent,
                                    border: Border.all(color: g.done ? C.saffron : fg.withValues(alpha: .3), width: 1.8),
                                  ),
                                  child: g.done ? const Icon(Icons.check_rounded, size: 22, color: Color(0xFF141414)) : null,
                                ),
                              ]),
                            ),
                          ),
                        ),
                      if (here.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 60),
                          child: Center(child: Text('Nothing from here', style: ts(18, c: fg.withValues(alpha: .5)))),
                        ),
                      const SizedBox(height: 10),
                      Text('Tap to tick. Hold to set the price.', style: ts(13, c: fg.withValues(alpha: .4))),
                    ],
                  ),
                  const StatusScrim(color: Color(0xFF0E0E0E)),
                  Positioned(
                    left: 6,
                    top: 50,
                    child: IconBtn(icon: Icons.close_rounded, color: fg, onTap: () => Navigator.of(context).pop()),
                  ),
                  // thumb zone: basket total + shop switcher
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 24,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
                      decoration: ShapeDecoration(color: const Color(0xFF1E1D1B), shape: squircle(30)),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(children: [
                          Text('In the basket', style: ts(14, c: fg.withValues(alpha: .55))),
                          const Spacer(),
                          Text('KES ${kes(basket)}', style: ts(22, w: FontWeight.w300, c: fg, tab: true)),
                          if (app.budget != null) Text('  of ${kes(app.budget!)}', style: ts(13, c: fg.withValues(alpha: .5))),
                          const SizedBox(width: 6),
                        ]),
                        const SizedBox(height: 10),
                        Row(children: [
                          for (final s in shopOrder)
                            Expanded(
                              child: Pressable(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => shop = s);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  height: 52,
                                  margin: const EdgeInsets.only(right: 6),
                                  alignment: Alignment.center,
                                  decoration: ShapeDecoration(color: s == shop ? C.saffron : Colors.white.withValues(alpha: .08), shape: squircle(18)),
                                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Text(s, maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: ts(13.5, w: FontWeight.w500, c: s == shop ? const Color(0xFF141414) : fg)),
                                    Text('${app.grocery.where((g) => !g.done && g.shop == s).length} left',
                                        style: ts(11.5, c: (s == shop ? const Color(0xFF141414) : fg).withValues(alpha: .6))),
                                  ]),
                                ),
                              ),
                            ),
                        ]),
                      ]),
                    ),
                  ),
                ]),
              );
            },
          ),
        ),
      );
}
