import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import '../extract/pipeline.dart';
import '../native.dart';
import '../data/settings.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import '../ui/mascot.dart';
import 'log_photo.dart';
import 'barcode.dart';
import 'profile_import.dart';
import 'grocery.dart';
import 'home.dart';
import 'import_screen.dart';
import 'recipe_screen.dart';
import 'grocery.dart' show toast;
import '../data/app_state.dart';
import 'library.dart';
import 'week.dart';

/// Five-slot floating tab bar: Home · Library · + · Grocery · Plan.
class Shell extends StatelessWidget {
  const Shell({super.key});
  static final tab = ValueNotifier<int>(0);

  @override
  Widget build(BuildContext context) => Scaffold(resizeToAvoidBottomInset: false, 
        backgroundColor: C.canvas,
        body: ValueListenableBuilder<int>(
          valueListenable: tab,
          builder: (context, i, _) => Stack(children: [
            IndexedStack(index: i, children: const [
              Home(),
              LibraryScreen(inTab: true),
              SizedBox(),
              GroceryScreen(inTab: true),
              WeekScreen(inTab: true),
            ]),
            PhoneCanvas(
              child: Stack(children: [
                Positioned(left: 24, right: 24, bottom: 26, child: ValueListenableBuilder<bool>(valueListenable: Settings.glass, builder: (_, _, _) => _Bar(i))),
              ]),
            ),
          ]),
        ),
      );
}

Future<void> pasteAndImport(BuildContext context) async {
  final d = await Clipboard.getData('text/plain');
  var url = firstUrl(d?.text);
  if (!context.mounted) return;
  // a link already picked up from the clipboard (or already saved): + is just +
  if (url != null && (url == Settings.lastPasted || app.byUrl(url) != null)) url = null;
  if (url != null) {
    Settings.lastPasted = url;
    await openImport(context, url);
    return;
  }
  await showMiseSheet(context, top: 540, (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 30),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Pressable(
            onTap: () {
              Navigator.of(ctx).pop();
              logDishPhoto(context);
            },
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
              decoration: ShapeDecoration(color: C.peach, shape: squircle(26)),
              child: Row(children: [
                const Mascot(size: 76, mood: Mood.happy, tappable: false),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Log what you cooked', style: ts(19, w: FontWeight.w500)),
                    Text('Snap the plate. Mise works out the dish.', style: ts(13.5, c: C.ink2)),
                  ]),
                ),
                const Ico(Icons.photo_camera_outlined),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _scanBtn(ctx, context, true)),
            const SizedBox(width: 10),
            Expanded(child: _scanBtn(ctx, context, false)),
          ]),
          const SizedBox(height: 10),
          Pressable(
            onTap: () {
              Navigator.of(ctx).pop();
              scanProduct(context);
            },
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              decoration: ShapeDecoration(color: C.sunken, shape: squircle(20)),
              child: Row(children: [
                const Ico(Icons.qr_code_scanner_rounded, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Scan a barcode', style: ts(14.5, w: FontWeight.w500)),
                    Text('A snack you ate, or something to keep', style: ts(12, c: C.ink3)),
                  ]),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 22),
          Text('Save a recipe', style: ts(18, w: FontWeight.w500)),
          const SizedBox(height: 6),
          Text('Share a video from TikTok, Instagram or YouTube to Mise, or copy its link and tap + again. Copy a creator\'s profile link to pick several at once.',
              style: ts(14.5, c: C.ink2, h: 1.45)),
          const Spacer(),
          SizedBox(width: double.infinity, child: BlackPill('Got it', onTap: () => Navigator.of(ctx).pop())),
        ]),
      ));
}

/// Import a link — or, if it's already in your library, just open that recipe.
Future<void> openImport(BuildContext context, String url) {
  // a creator's page, not one post: pick several of their recipes
  if (isProfileUrl(url)) return openProfileImport(context, url);
  final have = app.byUrl(url);
  if (have != null) {
    toast(context, 'Already saved');
    return Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(have)));
  }
  // something already saving: line it up and stay where you are (share five in a row)
  if (app.importsLeft > 0 && app.active?.url != url) {
    app.startImport(url);
    toast(context, 'Lined up · ${app.importsLeft} saving');
    return Future.value();
  }
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => ImportScreen(url: url)));
}

/// Scan a recipe from a cookbook page or a screenshot (camera or gallery):
/// it goes through the same photo import as images shared to Mise.
Widget _scanBtn(BuildContext sheet, BuildContext context, bool camera) => Pressable(
      onTap: () async {
        Navigator.of(sheet).pop();
        final out = await app.newPhotoPath();
        String? p;
        if (camera) {
          final raw = '$out.raw.jpg';
          if (await Native.takePhoto(raw)) {
            p = await Native.shrink(raw, out);
            try {
              File(raw).deleteSync();
            } catch (_) {}
          }
        } else {
          p = await Native.pickImage(out);
        }
        if (p == null || !context.mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ImportScreen(url: 'photo:${DateTime.now().millisecondsSinceEpoch}', images: [p!])));
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: ShapeDecoration(color: C.sunken, shape: squircle(20)),
        child: Row(children: [
          Ico(camera ? Icons.document_scanner_outlined : Icons.image_search_rounded, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(camera ? 'Scan a recipe' : 'Recipe from photo', style: ts(14.5, w: FontWeight.w500)),
              Text(camera ? 'Cookbook page, card' : 'Screenshot, gallery', style: ts(12, c: C.ink3)),
            ]),
          ),
        ]),
      ),
    );

class _Bar extends StatelessWidget {
  const _Bar(this.i);
  final int i;
  @override
  Widget build(BuildContext context) {
    Widget item(int k, IconData off, IconData on) => Expanded(
          child: Pressable(
            onTap: () {
              HapticFeedback.selectionClick();
              Shell.tab.value = k;
            },
            child: SizedBox(
              height: 68,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Ico(i == k ? on : off, size: Sz.nav, color: i == k ? C.ink : C.ink2),
                const SizedBox(height: 4),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: i == k ? 16 : 0,
                  height: 4,
                  decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(2)),
                ),
              ]),
            ),
          ),
        );
    final row = SizedBox(
      height: 68,
      child: Row(children: [
        item(0, Icons.home_outlined, Icons.home_rounded),
        item(1, Icons.menu_book_outlined, Icons.menu_book_rounded),
        Expanded(
          child: Center(
            child: Pressable(
              onTap: () => pasteAndImport(context),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: C.ink, shape: BoxShape.circle),
                child: Ico(Icons.add_rounded, size: 28, color: C.onInk),
              ),
            ),
          ),
        ),
        item(3, Icons.shopping_basket_outlined, Icons.shopping_basket_rounded),
        item(4, Icons.calendar_month_outlined, Icons.calendar_month_rounded),
      ]),
    );
    // Enamel by default: it costs nothing while the page scrolls behind it. Real
    // liquid glass re-reads the whole screen every frame (about 6.5 ms of the
    // 8.3 ms a 120 Hz frame has), so it's an option in Settings.
    if (!Settings.glass.value) return Enamel(radius: 34, child: row);
    return LiquidGlassLayer(
      // glass follows Mise's own theme (not the phone's), clear end of the slider
      settings: LiquidGlassSettings.ios27Regular(brightness: C.dark ? Brightness.dark : Brightness.light, tintAmount: 0)
          .copyWith(frost: 1.6, refractionHeight: 24, refractionAmount: 64, dispersion: -0.05),
      defaultAppearance: LiquidGlassAppearance.ios27Regular(brightness: C.dark ? Brightness.dark : Brightness.light),
      child: LiquidGlass(
        shape: const LiquidRoundedSuperellipse(borderRadius: 34),
        shadows: [BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 30, offset: const Offset(0, 12))],
        child: row,
      ),
    );
  }
}
