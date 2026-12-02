import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data.dart';
import 'theme.dart';

/// Size tokens. Icons are never boxed or circled: they sit bare, and their
/// size follows the screen through [uiScale].
class Sz {
  static const ui = 24.0; // toolbar / inline UI icons
  static const nav = 26.0; // tab bar
  static const hint = 16.0; // icon inside a line of small text
  static const ingRow = 44.0; // ingredient art in lists
  static const ingDrop = 56.0; // falling ingredient in the loader
  static const ingHero = 120.0; // ingredient art as a hero object
}

/// 1.0 on a 440-wide phone; scales gently on smaller/larger screens.
double uiScale(BuildContext context) => (MediaQuery.sizeOf(context).shortestSide / 440).clamp(.85, 1.2);

/// A bare UI icon at a token size, scaled for the screen.
class Ico extends StatelessWidget {
  const Ico(this.icon, {super.key, this.size = Sz.ui, this.color});
  final IconData icon;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => Icon(icon, size: size * uiScale(context), color: color ?? C.ink);
}

/// The ingredient itself: a cut-out object, no circle, no fill.
class IngArt extends StatelessWidget {
  const IngArt(this.ing, {super.key, this.size = Sz.ingRow, this.dim = 0});
  final Ing ing;
  final double size;

  /// 0 = full colour, 1 = desaturated and faded (ticked).
  final double dim;

  @override
  Widget build(BuildContext context) {
    final s = size * uiScale(context);
    Widget w = Image.asset(ing.art, width: s, height: s, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
    if (dim > 0) {
      w = Opacity(
        opacity: 1 - dim * .5,
        child: ColorFiltered(colorFilter: ColorFilter.matrix(_saturation(1 - dim)), child: w),
      );
    }
    return w;
  }
}

List<double> _saturation(double s) {
  const r = .2126, g = .7152, b = .0722;
  final ir = (1 - s) * r, ig = (1 - s) * g, ib = (1 - s) * b;
  return [ir + s, ig, ib, 0, 0, ir, ig + s, ib, 0, 0, ir, ig, ib + s, 0, 0, 0, 0, 0, 1, 0];
}

/// Scales down while pressed. No ripples anywhere.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool down = false;
  void _set(bool v) => setState(() => down = v);
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: down ? .95 : 1,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// Bare icon button: just the icon, with a 48 dp invisible hit area.
class IconBtn extends StatelessWidget {
  const IconBtn({super.key, required this.icon, this.onTap, this.color, this.size = Sz.ui});
  final IconData icon;
  final VoidCallback? onTap;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: SizedBox.square(dimension: 48, child: Center(child: Ico(icon, size: size, color: color))),
      );
}

/// A 440-wide logical canvas whose height follows the real screen's
/// proportions (never shorter than 956), scaled to fill the screen. Layout
/// inside can use fixed coordinates; bottom-anchored things stay at the bottom.
class PhoneCanvas extends StatelessWidget {
  const PhoneCanvas({super.key, required this.child});
  final Widget child;
  static const w = 440.0, minH = 956.0;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        // the very first frame can arrive with no screen size yet
        if (k.maxWidth <= 0 || k.maxHeight <= 0 || !k.maxWidth.isFinite || !k.maxHeight.isFinite) return const SizedBox.expand();
        final h = math.max(minH, w * k.maxHeight / k.maxWidth);
        return SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: w,
              height: h,
              child: MediaQuery(data: MediaQuery.of(context).copyWith(size: Size(w, h)), child: child),
            ),
          ),
        );
      });
}

/// A phone-sized (440 x 956) stage for one moment, with back + replay.
class MomentFrame extends StatelessWidget {
  const MomentFrame({
    super.key,
    required this.child,
    required this.title,
    required this.number,
    this.onReplay,
    this.dark = false,
  });
  final Widget child;
  final String title;
  final String number;
  final VoidCallback? onReplay;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final bg = dark ? C.panel : C.canvas;
    final fg = dark ? C.onPanel : C.ink;
    final sub = dark ? C.onPanel.withValues(alpha: .5) : C.ink3;
    return Scaffold(resizeToAvoidBottomInset: false, 
      backgroundColor: bg,
      body: PhoneCanvas(
              child: Stack(children: [
                Positioned.fill(child: child),
                Positioned(
                  left: 8,
                  right: 8,
                  top: 56,
                  child: Row(children: [
                    IconBtn(
                      icon: Icons.arrow_back_rounded,
                      color: fg,
                      onTap: () {
                        final n = Navigator.of(context);
                        n.canPop() ? n.pop() : n.pushReplacementNamed('/');
                      },
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('MOMENT $number', style: ts(11, w: FontWeight.w500, c: sub, ls: .04)),
                          Text(title, style: ts(18, w: FontWeight.w500, c: fg)),
                        ],
                      ),
                    ),
                    if (onReplay != null)
                      Pressable(
                        onTap: onReplay,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Ico(Icons.replay_rounded, size: 20, color: fg),
                            const SizedBox(width: 6),
                            Text('Replay', style: ts(14, w: FontWeight.w500, c: fg)),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ]),
      ),
    );
  }
}

/// One ingredient row: art, quantity, name (+ original name).
class IngRow extends StatelessWidget {
  const IngRow(this.ing, {super.key, this.us = false, this.showArt = true, this.qtySize = 16});
  final Ing ing;
  final bool us;
  final bool showArt;
  final double qtySize;
  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox.square(dimension: Sz.ingRow, child: showArt ? IngArt(ing) : null),
        const SizedBox(width: 14),
        SizedBox(
          width: 92,
          child: Text(us ? ing.us : ing.metric, style: ts(qtySize, w: FontWeight.w600, tab: true)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(ing.name, style: ts(16, c: C.ink)),
              if (ing.alt != null) Text(ing.alt!, style: ts(12, c: C.ink3, h: 1.1)),
            ],
          ),
        ),
      ]);
}

/// Backdrop under the status bar so scrolled content never runs under the
/// clock: solid for the phone's real status-bar height (converted into canvas
/// units), then a short fade. Use the screen's own background colour.
class StatusScrim extends StatelessWidget {
  const StatusScrim({super.key, this.color});
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final color = this.color ?? C.canvas;
    final v = View.of(context);
    final realW = v.physicalSize.width / v.devicePixelRatio;
    final bar = realW <= 0 ? 32.0 : v.padding.top / v.devicePixelRatio * PhoneCanvas.w / realW;
    final h = bar + 22;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: h,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color, color, color.withValues(alpha: 0)],
              stops: [0, bar / h, 1],
            ),
          ),
        ),
      ),
    );
  }
}

/// Status bar icons readable on this screen: dark on light, light on dark.
SystemUiOverlayStyle barStyle(bool darkBackground) => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: darkBackground ? Brightness.light : Brightness.dark,
      statusBarBrightness: darkBackground ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: darkBackground ? Brightness.light : Brightness.dark,
    );
