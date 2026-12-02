import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../widgets.dart';

/// Bottom sheet drawn inside the same 440-wide canvas as the screens, so sizes match.
Future<T?> showMiseSheet<T>(BuildContext context, Widget Function(BuildContext) builder, {double top = 120}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (ctx, a, b) => const SizedBox.shrink(),
    transitionBuilder: (ctx, a, b, _) {
      final t = Curves.easeOutCubic.transform(a.value);
      return PhoneCanvas(
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(ctx).pop(),
              child: ColoredBox(color: Colors.black.withValues(alpha: .35 * t)),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: top,
            bottom: 0,
            child: FractionalTranslation(
              translation: Offset(0, 1 - t),
              child: _DragToClose(
                onClose: () => Navigator.of(ctx).maybePop(),
                child: Material(
                  color: C.canvas,
                  shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(34))),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    // a taller grab zone around the handle
                    const SizedBox(height: 26, width: double.infinity, child: Center(child: _Handle())),
                    Expanded(child: builder(ctx)),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      );
    },
  );
}

class _Handle extends StatelessWidget {
  const _Handle();
  @override
  Widget build(BuildContext context) =>
      Container(width: 36, height: 4, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(2)));
}

/// Swipe a sheet down to close it: drag the handle or any part that doesn't
/// scroll and it follows the finger; let go far enough (or flick) and it closes,
/// otherwise it springs back. Pulling a list down past its top closes it too.
class _DragToClose extends StatefulWidget {
  const _DragToClose({required this.child, required this.onClose});
  final Widget child;
  final VoidCallback onClose;
  @override
  State<_DragToClose> createState() => _DragToCloseState();
}

class _DragToCloseState extends State<_DragToClose> with SingleTickerProviderStateMixin {
  double dy = 0, _pull = 0;
  bool closing = false;
  late final AnimationController back = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
    ..addListener(() => setState(() => dy = _from * (1 - Curves.easeOutCubic.transform(back.value))));
  double _from = 0;

  void _end(double velocity, double height) {
    if (closing) return;
    if (dy > height * .28 || velocity > 700) {
      closing = true;
      widget.onClose();
    } else {
      _from = dy;
      back.forward(from: 0);
    }
  }

  @override
  void dispose() {
    back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, k) => NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (closing || n.metrics.axis != Axis.vertical) return false;
            // a list inside, pulled down past its top: bouncing lists go below zero,
            // clamping ones report overscroll instead
            if (n is ScrollUpdateNotification && n.dragDetails != null && n.metrics.pixels < -70) {
              closing = true;
              widget.onClose();
            } else if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0) {
              _pull -= n.overscroll;
              if (_pull > 90) {
                closing = true;
                widget.onClose();
              }
            } else if (n is ScrollEndNotification || (n is ScrollUpdateNotification && n.metrics.pixels > 0)) {
              _pull = 0;
            }
            return false;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragUpdate: (d) {
              back.stop();
              setState(() => dy = (dy + d.delta.dy).clamp(0.0, k.maxHeight));
            },
            onVerticalDragEnd: (d) => _end(d.velocity.pixelsPerSecond.dy, k.maxHeight),
            onVerticalDragCancel: () => _end(0, k.maxHeight),
            child: Transform.translate(offset: Offset(0, dy), child: widget.child),
          ),
        ),
      );
}

/// Segmented control: "Ingredients 15 | Method 11", "Metric | Original"…
class Seg extends StatelessWidget {
  const Seg({super.key, required this.items, required this.index, required this.onChanged, this.counts});
  final List<String> items;
  final List<int>? counts;
  final int index;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: ShapeDecoration(color: C.sunken, shape: squircle(16)),
        child: Row(children: [
          for (var k = 0; k < items.length; k++)
            Expanded(
              child: Pressable(
                onTap: () => onChanged(k),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: ShapeDecoration(color: index == k ? C.surface : Colors.transparent, shape: squircle(12)),
                  alignment: Alignment.center,
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: items[k], style: ts(15, w: FontWeight.w500, c: index == k ? C.ink : C.ink3)),
                    if (counts != null) TextSpan(text: '  ${counts![k]}', style: ts(14, c: C.ink3)),
                  ])),
                ),
              ),
            ),
        ]),
      );
}

/// Pill chip; [on] = black.
class Chip2 extends StatelessWidget {
  const Chip2(this.label, {super.key, this.on = false, this.onTap, this.color, this.icon});
  final String label;
  final bool on;
  final VoidCallback? onTap;
  final Color? color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(color: on ? C.ink : (color ?? C.sunken), shape: const StadiumBorder()),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Ico(icon!, size: 16, color: on ? C.onInk : C.ink), const SizedBox(width: 6)],
            Text(label, style: ts(13.5, w: FontWeight.w500, c: on ? C.onInk : C.ink)),
          ]),
        ),
      );
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: ts(11, w: FontWeight.w500, c: color ?? C.ink3, ls: .08));
}

/// Big black pill button.
class BlackPill extends StatelessWidget {
  const BlackPill(this.label, {super.key, this.icon, this.onTap, this.height = 56});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final double height;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          height: height,
          decoration: ShapeDecoration(color: C.ink, shape: StadiumBorder()),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Ico(icon!, size: 20, color: C.onInk), const SizedBox(width: 8)],
            Text(label, style: ts(16, w: FontWeight.w500, c: C.onInk)),
          ]),
        ),
      );
}

/// Frosted glass circle button (over video / photos).
class GlassBtn extends StatelessWidget {
  const GlassBtn({super.key, required this.icon, this.onTap, this.size = 46, this.dark = false, this.iconSize = 22});
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final bool dark;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: ClipOval(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark ? Colors.black.withValues(alpha: .35) : C.surface.withValues(alpha: .55),
                border: Border.all(color: Colors.white.withValues(alpha: dark || C.dark ? .18 : .6), width: .5),
              ),
              child: Ico(icon, size: iconSize, color: dark ? Colors.white : C.ink),
            ),
          ),
        ),
      );
}

/// Diagonal hatch for empty / unknown values (UI spec).
class Hatch extends StatelessWidget {
  const Hatch({super.key, this.child, this.radius = 16});
  final Widget? child;
  final double radius;
  @override
  Widget build(BuildContext context) => sqClip(radius, CustomPaint(painter: _HatchPainter(), child: child),
      );
}

class _HatchPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = C.line
      ..strokeWidth = 1;
    for (double x = -s.height; x < s.width; x += 7) {
      c.drawLine(Offset(x, s.height), Offset(x + s.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Recipe cover (post thumbnail) or a pastel tile.
class Cover extends StatelessWidget {
  const Cover(this.file, {super.key, this.radius = 22, this.tint, this.cache = 500});
  final dynamic file; // File?
  final double radius;
  final Color? tint;
  final int cache;
  @override
  Widget build(BuildContext context) => sqClip(radius, file != null
            ? Image.file(file, fit: BoxFit.cover, cacheWidth: cache, width: double.infinity, height: double.infinity)
            : ColoredBox(color: tint ?? C.sunken, child: const SizedBox.expand()),
      );
}

String hhmm(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];

List<Color> get _tints => [C.butter, C.peach, C.powder, C.dhania, C.lilac];

/// A recipe's cover: the post thumbnail, or (no video, e.g. a Mise idea) a pastel
/// tile with its signature ingredient object.
class RecipeCover extends StatelessWidget {
  const RecipeCover(this.r, {super.key, this.radius = 22, this.cache = 500});
  final SavedRecipe? r;
  final double radius;
  final int cache;
  @override
  Widget build(BuildContext context) {
    final rec = r;
    if (rec?.thumb != null) return Cover(rec!.thumb, radius: radius, cache: cache);
    final tint = _tints[(rec?.id.hashCode ?? 0).abs() % _tints.length];
    return sqClip(radius, ColoredBox(
        color: tint,
        child: rec == null
            ? const SizedBox.expand()
            : LayoutBuilder(
                builder: (_, k) => Center(
                  child: Image.asset(Art.forRecipe(rec.ingredients), width: k.maxWidth * .62, height: k.maxHeight * .62),
                ),
              ),
      ),
    );
  }
}

/// Keyboard height in canvas units (the canvas is 440 wide; the screen isn't).
double keyboardInset(BuildContext context) {
  // viewInsetsOf registers a dependency, so callers rebuild when the keyboard moves
  final kb = MediaQuery.viewInsetsOf(context).bottom;
  final view = View.of(context);
  final realW = view.physicalSize.width / view.devicePixelRatio;
  if (realW <= 0 || kb <= 0) return 0;
  return kb * (440 / realW);
}

/// Vision models sometimes loop ("(seen) parsley" ×200): keep each line once, cap the length.
String cleanScreenText(String t) {
  final seen = <String>{};
  final out = <String>[];
  for (final l in t.split('\n')) {
    final k = l.trim().toLowerCase();
    if (k.isEmpty || !seen.add(k)) continue;
    out.add(l.trim());
    if (out.length >= 80) break;
  }
  return out.join('\n');
}


/// The enamel finish: a solid colour, soft light from the top and a glazed rim.
/// Used for floating bars instead of glass; it draws in a fraction of a
/// millisecond however busy the page scrolling behind it is.
class Enamel extends StatelessWidget {
  const Enamel({super.key, required this.radius, required this.child, this.color});
  final double radius;
  final Widget child;
  final Color? color;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: SqDeco(
          color: color ?? C.surface,
          radius: radius,
          side: BorderSide(color: C.ink.withValues(alpha: C.dark ? .12 : .07)),
          shadows: [BoxShadow(color: Colors.black.withValues(alpha: C.dark ? .35 : .10), blurRadius: 30, offset: const Offset(0, 12))],
        ),
        child: Stack(children: [
          // the glaze: light pooled along the top edge
          Positioned.fill(
            child: IgnorePointer(
              child: sqClip(
                radius,
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, .45],
                      colors: [Colors.white.withValues(alpha: C.dark ? .07 : .7), Colors.white.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
          ),
          child,
        ]),
      );
}
