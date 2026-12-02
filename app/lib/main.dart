import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';
import 'package:forge2d/forge2d.dart' show initializeForge2D;
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'data.dart';
import 'extract/pipeline.dart';
import 'moments/burst.dart';
import 'moments/gather.dart';
import 'moments/lens.dart';
import 'moments/loader.dart';
import 'moments/tabbar.dart';
import 'data/app_state.dart';
import 'data/settings.dart';
import 'data/updater.dart';
import 'ui/kit.dart' show showMiseSheet, BlackPill;
import 'native.dart';
import 'perf.dart';
import 'screens/import_screen.dart';
import 'screens/log_photo.dart';
import 'screens/recipe_screen.dart';
import 'screens/shell.dart';
import 'screens/grocery.dart' show toast;
import 'data/recipe_file.dart';
import 'screens/welcome.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wrapped/wrapped_data.dart';
import 'wrapped/wrapped_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeForge2D();
  // load the liquid glass shaders + GPU pipeline up front; on failure the glass falls back to FakeGlass
  try {
    await LiquidGlass.precache();
  } catch (_) {}
  Native.listen();
  await Settings.load(); // the theme is needed before the first frame
  MiseTheme.mode.value = Settings.theme;
  MiseTheme.apply(force: true);
  runApp(const MiseApp());
  Perf.start();
  app.load().then((_) {
    _warmCovers();
    Updater.onReady = _offerUpdate;
    Updater.init();
  });
}

final navKey = GlobalKey<NavigatorState>();

class MiseApp extends StatefulWidget {
  const MiseApp({super.key});
  @override
  State<MiseApp> createState() => _MiseAppState();
}

class _MiseAppState extends State<MiseApp> with WidgetsBindingObserver {
  @override
  void didChangePlatformBrightness() => setState(MiseTheme.apply);

  void _mode() => setState(() {
        Settings.theme = MiseTheme.mode.value;
        MiseTheme.apply();
      });

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MiseTheme.mode.removeListener(_mode);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // once the library has loaded: a one-time welcome on a fresh install
    void once() {
      if (!app.loaded) return;
      app.removeListener(once);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = navKey.currentContext;
        if (ctx != null) maybeWelcome(ctx);
      });
    }

    app.addListener(once);
    MiseTheme.mode.addListener(_mode);
    // links shared from TikTok / Instagram / YouTube
    Native.shared.listen(_openShared);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _openShared(await Native.takeShare());
      warmUp(); // unpack Python + update yt-dlp in the background
    });
  }

  void _openShared(dynamic v) {
    final ctx = navKey.currentContext;
    if (ctx == null || v == null) return;
    if (v is Map && '${v['route']}'.startsWith('snap:')) {
      // the widget's camera: straight to "snap what you ate", as that meal
      logDishPhoto(ctx, camera: true, slot: '${v['route']}'.substring(5));
      return;
    }
    if (v is Map && '${v['route']}'.startsWith('recipe:')) {
      final r = app.recipe('${v['route']}'.substring(7));
      if (r != null) Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => RecipeScreen(r)));
      return;
    }
    if (v is Map && v['route'] is String) {
      // tapped the Sunday / 1 December recap notification
      final now = DateTime.now();
      openWrapped(ctx, v['route'] == 'wrapped:year' ? (Period.homeYear(now) ?? Period.year(now.year)) : Period.homeWeek(now));
      return;
    }
    if (v is Map && v['recipeFile'] is String) {
      // a .mise file from another phone
      RecipeFile.open(v['recipeFile'] as String).then((id) {
        final c = navKey.currentContext;
        if (c == null) return;
        final r = id == null ? null : app.recipe(id);
        if (r == null) {
          toast(c, 'That file isn\'t a Mise recipe');
        } else {
          Navigator.of(c).push(MaterialPageRoute(builder: (_) => RecipeScreen(r)));
          toast(c, 'Added to your library');
        }
      });
      return;
    }
    if (v is Map && v['images'] is List) {
      final imgs = List<String>.from(v['images'] as List);
      if (imgs.isEmpty) return;
      Navigator.of(ctx).push(MaterialPageRoute(
          builder: (_) => ImportScreen(url: 'photo:${DateTime.now().millisecondsSinceEpoch}', images: imgs)));
      return;
    }
    final url = firstUrl('$v');
    if (url != null) openImport(ctx, url);
  }

  @override
  Widget build(BuildContext context) {
    MiseTheme.attach(context);
    return MaterialApp(
        title: 'Mise',
        navigatorKey: navKey,
        scrollBehavior: const _Smooth(),
        // the app's theme (not the phone's) decides the status bar icon colour
        builder: (_, child) => AnnotatedRegion<SystemUiOverlayStyle>(value: barStyle(C.dark), child: child!),
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          scaffoldBackgroundColor: C.canvas,
          splashFactory: NoSplash.splashFactory,
          pageTransitionsTheme: const PageTransitionsTheme(builders: {
            TargetPlatform.android: CupertinoPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          }),
          highlightColor: Colors.transparent,
          brightness: C.dark ? Brightness.dark : Brightness.light,
          colorScheme: ColorScheme.fromSeed(seedColor: C.saffron, surface: C.canvas, brightness: C.dark ? Brightness.dark : Brightness.light),
          textSelectionTheme: TextSelectionThemeData(cursorColor: C.ink, selectionHandleColor: C.ink),
        ),
        initialRoute: '/',
        routes: {
          '/': (_) => const Shell(),
          '/moments': (_) => const Gallery(),
          '/loader': (_) => const LoaderMoment(),
          '/burst': (_) => const BurstMoment(),
          '/lens': (_) => const LensMoment(),
          '/gather': (_) => const GatherMoment(),
          '/tabbar': (_) => const TabBarMoment(),
        },
      );
  }
}

/// One scroll feel everywhere: springy overscroll, no glow.
class _Smooth extends MaterialScrollBehavior {
  const _Smooth();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
}

/// An update downloaded by itself, but Android will ask before installing it:
/// offer it once, gently.
void _offerUpdate(Release r) {
  final c = navKey.currentContext;
  if (c == null || !c.mounted) return;
  showMiseSheet(c, top: 560, (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Mise ${r.version} is ready', style: ts(26, w: FontWeight.w300, ls: -.015)),
          const SizedBox(height: 6),
          Text('It\'s downloaded. Android will ask you to confirm the first time; after that, updates install by themselves.',
              style: ts(14.5, c: C.ink2, h: 1.4)),
          const Spacer(),
          Row(children: [
            Expanded(
              child: Pressable(
                onTap: () => Navigator.of(ctx).pop(),
                child: Container(
                  height: 56,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(color: C.sunken, shape: const StadiumBorder()),
                  child: Text('Later', style: ts(16, w: FontWeight.w500)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: BlackPill('Install', onTap: () {
              Navigator.of(ctx).pop();
              Updater.install();
            })),
          ]),
        ]),
      ));
}

/// Decode recipe photos in the background at the sizes the screens draw them,
/// so the first scroll through the library (and opening a recipe) doesn't stall
/// on decoding. One at a time, newest first, after the first frame.
Future<void> _warmCovers() async {
  await Future<void>.delayed(const Duration(milliseconds: 600));
  final recent = [...app.recipes]..sort((a, b) => b.saved.compareTo(a.saved));
  for (final (i, r) in recent.take(40).indexed) {
    final f = r.thumb;
    final c = navKey.currentContext;
    if (f == null || c == null || !c.mounted) continue;
    // must match Image.file(..., cacheWidth: n) so the cache is hit: 440 for the
    // library grid, 800 for the few that may come up in Home's tonight stack
    for (final w in [440, if (i < 6) 800]) {
      try {
        await precacheImage(ResizeImage(FileImage(f), width: w), c);
      } catch (_) {}
    }
  }
}

class Gallery extends StatelessWidget {
  const Gallery({super.key});

  static List<(String, String, String, String, Color, int)> get items => [
    ('01', 'Mise en place loader', 'Bowls fill as the import works', '/loader', C.butter, 4),
    ('02', 'Ingredient burst', 'Ingredients burst out, then settle in', '/burst', C.peach, 0),
    ('03', 'Unit lens', 'Liquid glass flips cups and grams', '/lens', C.powder, 7),
    ('04', 'Gather to grocery', 'Ticked items fly to the basket', '/gather', C.dhania, 3),
    ('05', 'Liquid tab bar', 'A gooey blob between tabs', '/tabbar', C.lilac, 5),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(resizeToAvoidBottomInset: false, 
        body: PhoneCanvas(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 84, 20, 34),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Mise', style: ts(44, w: FontWeight.w300, ls: -.015)),
                  const SizedBox(height: 4),
                  Text('Signature moments · Flutter prototype', style: ts(16, c: C.ink2)),
                  const SizedBox(height: 32),
                  for (final it in items) ...[
                    Pressable(
                      onTap: () => Navigator.of(context).pushNamed(it.$4),
                      child: Container(
                        height: 118,
                        padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
                        decoration: ShapeDecoration(color: it.$5, shape: squircle(22)),
                        child: Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(it.$1, style: ts(28, w: FontWeight.w200, tab: true)),
                                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(it.$2, style: ts(18, w: FontWeight.w500)),
                                  Text(it.$3, style: ts(14, c: C.ink2)),
                                ]),
                              ],
                            ),
                          ),
                          IngArt(ingredients[it.$6], size: 76),
                          const SizedBox(width: 12),
                          const Ico(Icons.arrow_forward_rounded, size: 20),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ]),
              ),
        ),
      );
}
