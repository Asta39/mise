import 'package:flutter/material.dart';
import 'package:flutter/services.dart';


/// Colour tokens from the Mise UI spec. Light by default; [dark] flips every
/// token at once (pastels go deep and muted, ink goes warm white). Change it
/// through [MiseTheme] so the whole tree rebuilds.
class C {
  static bool dark = false;
  static Color get canvas => dark ? const Color(0xFF0E0E0D) : const Color(0xFFF6F5F1);
  static Color get surface => dark ? const Color(0xFF1A1A18) : const Color(0xFFFFFFFF);
  static Color get sunken => dark ? const Color(0xFF242421) : const Color(0xFFEFEDE7);
  static Color get ink => dark ? const Color(0xFFF2F0EA) : const Color(0xFF141414);
  static Color get ink2 => dark ? const Color(0xFFAEABA3) : const Color(0xFF5E5C57);
  static Color get ink3 => dark ? const Color(0xFF75726B) : const Color(0xFF9A978F);
  static Color get line => dark ? const Color(0xFF2D2C29) : const Color(0xFFE4E1DA);
  static Color get panel => dark ? const Color(0xFF1E1D1B) : const Color(0xFF121212);
  static Color get onPanel => dark ? const Color(0xFFF6F5F1) : const Color(0xFFF6F5F1);
  static Color get saffron => dark ? const Color(0xFFF2B04A) : const Color(0xFFF0A830);
  static Color get success => dark ? const Color(0xFF5BAE77) : const Color(0xFF3E8E5A);
  static Color get butter => dark ? const Color(0xFF3B3522) : const Color(0xFFF6E7A1);
  static Color get powder => dark ? const Color(0xFF1F2A36) : const Color(0xFFCFE0F2);
  static Color get dhania => dark ? const Color(0xFF213022) : const Color(0xFFD3E9CF);
  static Color get peach => dark ? const Color(0xFF3A2A21) : const Color(0xFFF7D9C4);
  static Color get lilac => dark ? const Color(0xFF2B2637) : const Color(0xFFE2DAF2);
  /// Text / icons on a cream (onPanel-filled) button — dark in both themes.
  static const onCream = Color(0xFF141414);
  /// Text / icons on an ink-filled pill (black pill in light, cream pill in dark).
  static Color get onInk => dark ? const Color(0xFF141414) : const Color(0xFFF6F5F1);
}

/// Outfit text style. [ls] is tracking as a fraction of the font size.
TextStyle ts(
  double size, {
  FontWeight w = FontWeight.w400,
  Color? c,
  double h = 1.25,
  double ls = 0,
  bool tab = false,
}) =>
    TextStyle(
      fontFamily: 'Outfit',
      fontSize: size,
      fontWeight: w,
      fontVariations: [FontVariation('wght', w.value.toDouble())],
      color: c ?? C.ink,
      height: h,
      letterSpacing: size * ls,
      fontFeatures: tab ? const [FontFeature.tabularFigures()] : null,
      fontFamilyFallback: const ['Roboto'],
    );

/// Spring presets from the motion system.
const springSnappy = SpringDescription(mass: 1, stiffness: 420, damping: 32);
const springSoft = SpringDescription(mass: 1, stiffness: 220, damping: 22);
const springBouncy = SpringDescription(mass: 1, stiffness: 180, damping: 11);

/// Continuous (squircle) corners.
ShapeBorder squircle(double r, {BorderSide side = BorderSide.none}) =>
    RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r), side: side);

/// Light / dark switch. Every colour token reads [C.dark] at build time, so a
/// change marks the whole tree dirty (const widgets included) and repaints it
/// in place — no restart, navigation stack kept.
class MiseTheme {
  static final mode = ValueNotifier<String>('system'); // system | light | dark
  static Element? _root;

  static void attach(BuildContext context) => _root = context as Element;

  static bool resolve() {
    final sys = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    return switch (mode.value) { 'dark' => true, 'light' => false, _ => sys };
  }

  /// Re-read the mode + phone setting; repaint everything if it flipped.
  static void apply({bool force = false}) {
    final d = resolve();
    if (d == C.dark && !force) return;
    C.dark = d;
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: d ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: C.canvas,
      systemNavigationBarIconBrightness: d ? Brightness.light : Brightness.dark,
    ));
    void dirty(Element e) {
      e.markNeedsBuild();
      e.visitChildren(dirty);
    }
    _root?.visitChildren(dirty);
  }
}

/// A squircle card with soft shadows, drawn the fast way: the fill is a native
/// superellipse and each shadow a blurred rounded rectangle (the GPU has a quick
/// path for those; a blurred squircle path is redrawn the slow way every frame
/// while it scrolls). Under the blur the two shapes look the same.
class SqDeco extends Decoration {
  const SqDeco({this.color, required this.radius, this.shadows = const [], this.side = BorderSide.none});
  final Color? color;
  final double radius;
  final List<BoxShadow> shadows;
  final BorderSide side;

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) => squircle(radius).getOuterPath(rect);

  @override
  EdgeInsetsGeometry get padding => EdgeInsets.all(side.width);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _SqPainter(this);
}

class _SqPainter extends BoxPainter {
  _SqPainter(this.d);
  final SqDeco d;
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration cfg) {
    final rect = offset & (cfg.size ?? Size.zero);
    final r = Radius.circular(d.radius);
    for (final s in d.shadows) {
      canvas.drawRRect(RRect.fromRectAndRadius(rect.shift(s.offset).inflate(s.spreadRadius), r), s.toPaint());
    }
    if (d.color != null) canvas.drawRSuperellipse(RSuperellipse.fromRectAndRadius(rect, r), Paint()..color = d.color!);
    if (d.side != BorderSide.none) squircle(d.radius, side: d.side).paint(canvas, rect);
  }
}

/// Squircle clip for photos (the engine's native superellipse clip).
Widget sqClip(double r, Widget child) => ClipRSuperellipse(borderRadius: BorderRadius.circular(r), child: child);
