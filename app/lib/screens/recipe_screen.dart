import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../data/settings.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../data/app_state.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../extract/nutrition.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import '../ui/kit.dart';
import '../ui/share_card.dart';
import 'remix.dart';
import '../ui/liquid_glass_loupe.dart';
import '../ui/video_box.dart';
import '../widgets.dart';
import '../native.dart';
import '../data/recipe_file.dart';
import 'cook_mode.dart';
import 'edit_recipe.dart';
import 'library.dart' show collectionsSheet;
import 'grocery.dart';
import 'shell.dart' show Shell;
import '../ui/ate_sheet.dart';
import '../ui/burst_overlay.dart';
import 'package:flutter/physics.dart' show SpringSimulation;

/// Recipe: video player hero with step markers, Ingredients / Method tabs,
/// then Start cooking · plan it.
class RecipeScreen extends StatefulWidget {
  const RecipeScreen(this.r, {super.key});
  final SavedRecipe r;
  @override
  State<RecipeScreen> createState() => _RecipeScreenState();
}

class _RecipeScreenState extends State<RecipeScreen> with TickerProviderStateMixin {
  int tab = 0;
  bool original = false;
  double factor = 1; // servings scaler
  double? portions; // how many portions the nutrition is split into (null = as estimated)
  bool writing = false; // Mise is writing a missing method
  final artKeys = <int, GlobalKey>{}; // ingredient art, for the fly-to-grocery moment
  final rowKeys = <int, GlobalKey>{}; // ingredient rows, for the unit lens
  final chipKey = GlobalKey();
  final lensLink = LiquidGlassLoupeLink();
  final ingKey = GlobalKey();
  int? lensRow; // ingredient under the lens
  Offset lensAt = Offset.zero; // finger, in the ingredient column's coordinates
  bool sources = false;
  final ticked = <int>{}; // rows picked to add to grocery
  final away = <int>{}; // rows whose picture is flying to the basket
  final scroll = ScrollController();
  final heroKey = GlobalKey();
  final basketKey = GlobalKey();
  int pending = 0; // items on their way to the basket (the badge counts them in as they land)
  late final AnimationController squish = AnimationController.unbounded(vsync: this, value: 1);

  VideoPlayerController? v;
  Rect content = const Rect.fromLTRB(0, 0, 1, 1);
  List<double?> times = [];
  int stills = 0; // step photos ready (bumps a rebuild when they land)
  int? loopStep;
  bool controls = true;
  Timer? hide;
  double speed = 1;
  bool sound = false;
  String? skipFlash;
  Timer? flashT;

  SavedRecipe get r => widget.r;
  Map<String, dynamic> get c => r.card;

  @override
  void initState() {
    super.initState();
    _loadNutrition();
    // the video and step stills start once the page has finished sliding in,
    // so the transition isn't competing with a decoder starting up
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final anim = ModalRoute.of(context)?.animation;
      if (anim == null || anim.isCompleted) return _afterIn();
      void done(AnimationStatus st) {
        if (st != AnimationStatus.completed) return;
        anim.removeStatusListener(done);
        if (mounted) _afterIn();
      }
      anim.addStatusListener(done);
    });
  }

  void _afterIn() {
    _loadTimes();
    if (app.firstOpen(r.id)) WidgetsBinding.instance.addPostFrameCallback((_) => _burst());
    final f = r.video;
    if (f != null) {
      Store.videoContent(r).then((x) => mounted ? setState(() => content = x) : null);
      v = VideoPlayerController.file(f)
        ..setLooping(true)
        ..setVolume(0)
        ..initialize().then((_) {
          if (!mounted) return;
          v!.addListener(_onTick);
          v!.play();
          _autoHide();
          setState(() {});
        });
    }
  }

  Map<String, dynamic>? nutri;
  bool nutriBusy = false;

  Future<void> _loadNutrition() async {
    nutri = Nutrition.cached(r);
    if (nutri != null || groqKey.isEmpty) return;
    setState(() => nutriBusy = true);
    try {
      final n = await Nutrition.estimate(r);
      if (mounted) setState(() => nutri = n);
    } catch (_) {}
    if (mounted) setState(() => nutriBusy = false);
  }

  /// Per serving, estimated: kcal big, then protein / carbs / fat as dot-matrix bars
  /// against a day's reference (50 g / 260 g / 70 g), fibre · sugar · salt underneath.
  Widget _nutrition() {
    final n = nutri;
    if (n == null) {
      if (!nutriBusy) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(children: [
          SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.saffron)),
          const SizedBox(width: 10),
          Text('Estimating nutrition…', style: ts(13, c: C.ink3)),
        ]),
      );
    }
    // the estimate assumed a number of servings; splitting the dish differently is plain arithmetic
    final assumed = ((n['servings_assumed'] as num?)?.toDouble() ?? 1).clamp(1, 99).toDouble();
    final split = portions ?? assumed;
    final sc = assumed / split;
    String g(String k) {
      final v = ((n[k] as num?)?.toDouble() ?? 0) * sc;
      return v < 10 ? v.toStringAsFixed(1) : '${v.round()}';
    }

    Widget bar(String label, String key, double ref, Color on) {
      final v = ((n[key] as num?)?.toDouble() ?? 0) * sc;
      final filled = (v / ref * 10).clamp(0, 10).round();
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Row(children: [
          SizedBox(width: 64, child: Text(label, style: ts(13, c: C.onPanel.withValues(alpha: .7)))),
          for (var k = 0; k < 10; k++)
            Container(
              margin: const EdgeInsets.only(right: 5),
              width: 9,
              height: 9,
              decoration: BoxDecoration(shape: BoxShape.circle, color: k < filled ? on : C.onPanel.withValues(alpha: .14)),
            ),
          const Spacer(),
          Text('${g(key)} g', style: ts(14, w: FontWeight.w500, c: C.onPanel, tab: true)),
        ]),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      decoration: ShapeDecoration(color: C.panel, shape: squircle(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${((((n['kcal'] as num?) ?? 0) * sc) / 10).round() * 10}', style: ts(40, w: FontWeight.w200, c: C.onPanel, h: 1)),
          const SizedBox(width: 6),
          Padding(padding: const EdgeInsets.only(bottom: 5), child: Text('kcal per serving', style: ts(14, c: C.onPanel.withValues(alpha: .6)))),
          const Spacer(),
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('ESTIMATED', style: ts(10.5, w: FontWeight.w600, c: C.saffron, ls: .08))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Text(
              ((n['kcal'] as num?) ?? 0) * sc > 1200 ? 'A big plate. Split it into more portions?' : 'Split into ${split.round()} portion${split.round() == 1 ? '' : 's'}',
              style: ts(13, c: C.onPanel.withValues(alpha: .6)),
            ),
          ),
          for (final (icon, by) in [(Icons.remove_rounded, -1), (Icons.add_rounded, 1)])
            Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => portions = (split + by).clamp(1, 24).toDouble());
              },
              child: Container(
                width: 34,
                height: 34,
                margin: const EdgeInsets.only(left: 8),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.onPanel.withValues(alpha: .28), width: 1.2)),
                child: Icon(icon, size: 17, color: C.onPanel),
              ),
            ),
          const SizedBox(width: 2),
          SizedBox(width: 26, child: Text('${split.round()}', textAlign: TextAlign.right, style: ts(15, w: FontWeight.w500, c: C.onPanel, tab: true))),
        ]),
        const SizedBox(height: 12),
        bar('Protein', 'protein_g', 50, C.dhania),
        bar('Carbs', 'carbs_g', 260, C.butter),
        bar('Fat', 'fat_g', 70, C.peach),
        const SizedBox(height: 2),
        Text('Fibre ${g('fibre_g')} g  ·  Sugar ${g('sugar_g')} g  ·  Salt ${g('salt_g')} g',
            style: ts(12.5, c: C.onPanel.withValues(alpha: .6))),
        if ('${n['note'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('${n['note']}', style: ts(12, c: C.onPanel.withValues(alpha: .45), h: 1.35)),
        ],
        const SizedBox(height: 6),
      ]),
    );
  }

  Future<void> _loadTimes() async {
    var segs = r.segments;
    // older imports: get timed speech once, so steps can point into the video
    if (segs == null && r.audio != null && groqKey.isNotEmpty) {
      try {
        segs = await Groq.segments(r.audio!);
        File('${r.dir}/segments.json').writeAsStringSync(jsonEncode(segs));
      } catch (_) {}
    }
    if (segs != null && mounted) {
      setState(() => times = stepTimes(r.steps, segs!));
      // a still for each step, cut from the video once and kept beside it
      final video = r.video;
      if (video != null && times.any((t) => t != null)) {
        Native.stepFrames(video.path, '${r.dir}/steps', times).then((n) {
          if (n > 0 && mounted) setState(() => stills = n);
        }).catchError((_) {});
      }
    }
  }

  @override
  void dispose() {
    squish.dispose();
    hide?.cancel();
    flashT?.cancel();
    v?.dispose();
    super.dispose();
  }

  void _onTick() {
    if (!mounted) return;
    final ls = loopStep;
    if (ls != null) {
      final rg = _range(ls);
      final pos = v!.value.position.inMilliseconds / 1000;
      if (rg != null && (pos >= rg.$2 || pos < rg.$1 - .5)) v!.seekTo(Duration(milliseconds: (rg.$1 * 1000).round()));
    }
    setState(() {});
  }

  (double, double)? _range(int k) {
    if (k >= times.length || times[k] == null) return null;
    final s = times[k]!;
    double? e;
    for (var j = k + 1; j < times.length; j++) {
      if (times[j] != null) {
        e = times[j];
        break;
      }
    }
    final dur = (v?.value.duration.inMilliseconds ?? 0) / 1000;
    e ??= dur;
    if (e - s < 3) e = s + 6;
    return (s, e);
  }

  int? get currentStep {
    if (v == null || !v!.value.isInitialized) return null;
    final pos = v!.value.position.inMilliseconds / 1000;
    int? cur;
    for (var k = 0; k < times.length; k++) {
      if (times[k] != null && times[k]! <= pos + .2) cur = k;
    }
    return cur;
  }

  void _autoHide() {
    hide?.cancel();
    hide = Timer(const Duration(milliseconds: 2800), () {
      if (mounted && (v?.value.isPlaying ?? false)) setState(() => controls = false);
    });
  }

  void _show() {
    setState(() => controls = true);
    _autoHide();
  }

  void _seekBy(int s) {
    if (v == null) return;
    final p = v!.value.position + Duration(seconds: s);
    v!.seekTo(p < Duration.zero ? Duration.zero : p);
    HapticFeedback.selectionClick();
    flashT?.cancel();
    setState(() => skipFlash = s > 0 ? '+${s}s' : '${s}s');
    flashT = Timer(const Duration(milliseconds: 600), () => mounted ? setState(() => skipFlash = null) : null);
    _show();
  }

  void _playStep(int k) {
    final rg = _range(k);
    if (rg == null || v == null) return;
    v!.seekTo(Duration(milliseconds: (rg.$1 * 1000).round()));
    v!.play();
    setState(() => loopStep = k);
    _show();
    scroll.animateTo(0, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  String _num(num? q) {
    if (q == null) return '';
    if (q == q.roundToDouble()) return q.round().toString();
    return q.toStringAsFixed(q < 1 ? 2 : 1).replaceAll(RegExp(r'0+$'), '');
  }

  String _qty(Map i) {
    if (original) {
      final s = [i['original_qty'], i['original_unit']].where((e) => e != null && '$e'.isNotEmpty).join(' ');
      if (s.isNotEmpty) return factor == 1 ? s : '$s ×${_num(factor)}';
    }
    final raw = (i['metric_qty'] as num?)?.toDouble();
    final scaled = raw == null ? null : raw * factor;
    // tidy numbers: 113 g, 7.5 g, 2 pcs — never 113.333
    final q = _num(scaled == null ? null : (scaled >= 20 ? scaled.round() : (scaled * 2).round() / 2));
    if (q.isEmpty) return i['to_taste'] == true ? 'to taste' : '';
    final u = i['metric_unit'] as String?;
    return u == null || u == 'pcs' ? q : '$q $u';
  }

  @override
  Widget build(BuildContext context) => Scaffold(resizeToAvoidBottomInset: false, 
        backgroundColor: C.canvas,
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            final ings = r.ingredients;
            final steps = r.steps;
            final meta = r.meta;
            final creator = meta?['uploader'] ?? meta?['channel'];
            return PhoneCanvas(
              child: Stack(children: [
                ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(16, 52, 16, 130),
                  children: [
                    _hero(),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const SizedBox(height: 22),
                        Row(children: [
                          Expanded(
                            child: Eyebrow([meta?['extractor_key'], if (creator != null) '$creator'].where((e) => e != null).join('  ·  ')),
                          ),
                          IconBtn(icon: Icons.bookmark_border_rounded, size: 21, color: C.ink2, onTap: () => collectionsSheet(context, r)),
                          IconBtn(icon: Icons.auto_awesome_outlined, size: 20, color: C.ink2, onTap: () => remixRecipe(context, r)),
                          IconBtn(icon: Icons.edit_outlined, size: 20, color: C.ink2, onTap: _edit),
                          IconBtn(
                            icon: Icons.ios_share_rounded,
                            size: 20,
                            color: C.ink2,
                            onTap: () => showCardSheet(
                              context,
                              title: 'Share',
                              fileName: 'mise-${r.id}',
                              builder: (f, _) => RecipeShareCard(r, format: f, factor: factor),
                              secondary: ('Send as text instead', _share),
                              tertiary: ('Send to another Mise', () => RecipeFile.share(r)),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        Text(r.title, style: ts(32, w: FontWeight.w300, ls: -.01, h: 1.1)),
                        const SizedBox(height: 10),
                        Text('${c['summary']}', style: ts(16, c: C.ink2, h: 1.4)),
                        const SizedBox(height: 16),
                        _facts(),
                        const SizedBox(height: 12),
                        _ate(),
                        Builder(builder: (_) {
                          final (cost, priced, miss) = app.costToShop(r);
                          if (miss == 0 || priced == 0) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              '≈ KES ${kes(cost)} to buy what\'s missing${priced < miss ? ' · $priced of $miss priced' : ''}',
                              style: ts(13.5, c: C.ink2),
                            ),
                          );
                        }),
                        _nutrition(),
                        const SizedBox(height: 26),
                        Seg(
                          items: const ['Ingredients', 'Method'],
                          counts: [ings.length, steps.length],
                          index: tab,
                          onChanged: (k) {
                            HapticFeedback.selectionClick();
                            setState(() => tab = k);
                          },
                        ),
                        const SizedBox(height: 10),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOut,
                          transitionBuilder: (w, a) => FadeTransition(
                            opacity: a,
                            child: SlideTransition(
                              position: Tween(begin: const Offset(0, .02), end: Offset.zero).animate(a),
                              child: w,
                            ),
                          ),
                          child: tab == 0 ? _ingredients(ings) : _method(steps),
                        ),
                        const SizedBox(height: 26),
                        _sources(meta),
                      ]),
                    ),
                  ],
                ),
                Positioned(left: 16, right: 16, bottom: 24, child: _bottomBar()),
                const StatusScrim(),
              ]),
            );
          },
        ),
      );

  Future<void> _edit() async {
    v?.pause();
    final ok = await Navigator.of(context).push<Object?>(MaterialPageRoute(builder: (_) => EditRecipe(r)));
    if (ok == 'deleted' && mounted) {
      Navigator.of(context).pop(); // the recipe is gone: leave its page
      return;
    }
    if (ok == true && mounted) {
      final fresh = app.recipe(r.id);
      if (fresh != null) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RecipeScreen(fresh)));
    }
  }

  /// Plain-text card for WhatsApp etc., with the current servings scaling.
  void _share() {
    final b = StringBuffer('${r.title}\n');
    final serves = c['servings'] as num?;
    if (serves != null) b.writeln('Serves ${_num((serves * factor).round())}');
    if (r.minutes != null) b.writeln('${r.minutes!.round()} min');
    b.writeln('\nIngredients');
    final keep = original;
    original = false;
    for (final i in r.ingredients) {
      final q = _qty(i);
      b.writeln('- ${q.isEmpty ? '' : '$q '}${i['name']}${i['prep'] != null ? ', ${i['prep']}' : ''}');
    }
    original = keep;
    b.writeln('\nMethod');
    for (var k = 0; k < r.steps.length; k++) {
      b.writeln('${k + 1}. ${r.steps[k]['text']}');
    }
    final link = r.meta?['webpage_url'];
    if (link != null) b.writeln('\nFrom: $link');
    b.write('\nSaved with Mise');
    Native.shareText(b.toString(), title: 'Share recipe');
  }

  // ---------------- hero player ----------------

  Widget _hero() {
    final ready = v?.value.isInitialized ?? false;
    final playing = v?.value.isPlaying ?? false;
    final cur = currentStep;
    return AspectRatio(
      key: heroKey,
      aspectRatio: 4 / 5,
      child: ClipRSuperellipse(borderRadius: BorderRadius.circular(40),
        child: Stack(fit: StackFit.expand, children: [
          if (r.thumb != null) Image.file(r.thumb!, fit: BoxFit.cover, cacheWidth: 1080) else RecipeCover(r, radius: 0),
          if (ready) VideoBox(v!, content: content),
          if (ready)
            Row(children: [
              for (final dir in [-1, 1])
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => controls ? setState(() => controls = false) : _show(),
                    onDoubleTap: () => _seekBy(10 * dir),
                  ),
                ),
            ]),
          if (ready)
            IgnorePointer(
              ignoring: !controls,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: controls ? 1 : 0,
                child: Stack(fit: StackFit.expand, children: [
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, .22, .6, 1],
                          colors: [Color(0x44000000), Colors.transparent, Colors.transparent, Color(0x99000000)],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 14,
                    top: 18,
                    child: Pressable(
                      onTap: () {
                        const steps = [1.0, 1.5, 2.0, .5];
                        speed = steps[(steps.indexOf(speed) + 1) % steps.length];
                        v!.setPlaybackSpeed(speed);
                        _show();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: ShapeDecoration(color: Colors.black.withValues(alpha: .35), shape: const StadiumBorder()),
                        child: Text('${speed == speed.roundToDouble() ? speed.round() : speed}×',
                            style: ts(13, w: FontWeight.w600, c: Colors.white)),
                      ),
                    ),
                  ),
                  Center(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      GlassBtn(icon: Icons.replay_10_rounded, dark: true, size: 50, onTap: () => _seekBy(-10)),
                      const SizedBox(width: 26),
                      GlassBtn(
                        icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        dark: true,
                        size: 74,
                        iconSize: 36,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          playing ? v!.pause() : v!.play();
                          _show();
                        },
                      ),
                      const SizedBox(width: 26),
                      GlassBtn(icon: Icons.forward_10_rounded, dark: true, size: 50, onTap: () => _seekBy(10)),
                    ]),
                  ),
                  Positioned(left: 18, right: 18, bottom: 18, child: _scrubber(cur)),
                ]),
              ),
            ),
          if (skipFlash != null)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: ShapeDecoration(color: Colors.black.withValues(alpha: .45), shape: const StadiumBorder()),
                child: Text(skipFlash!, style: ts(16, w: FontWeight.w600, c: Colors.white)),
              ),
            ),
          Positioned(left: 14, top: 14, child: GlassBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop())),
        ]),
      ),
    );
  }

  Widget _scrubber(int? cur) {
    final dur = v!.value.duration.inMilliseconds.toDouble();
    final pos = v!.value.position.inMilliseconds.toDouble();
    final f = dur == 0 ? 0.0 : (pos / dur).clamp(0.0, 1.0);
    final label = cur != null ? 'Step ${cur + 1} · ${_short('${r.steps[cur]['text']}')}' : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (label != null)
          Flexible(
            child: Pressable(
              onTap: () => setState(() => loopStep = loopStep == cur ? null : cur),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: ShapeDecoration(
                  color: loopStep == cur ? Colors.white : Colors.black.withValues(alpha: .38),
                  shape: const StadiumBorder(),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Ico(Icons.repeat_rounded, size: 15, color: loopStep == cur ? const Color(0xFF141414) : Colors.white),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(12.5, w: FontWeight.w500, c: loopStep == cur ? const Color(0xFF141414) : Colors.white)),
                  ),
                ]),
              ),
            ),
          ),
        const Spacer(),
        GlassBtn(
          icon: sound ? Icons.volume_up_rounded : Icons.volume_off_rounded,
          dark: true,
          size: 38,
          iconSize: 18,
          onTap: () {
            sound = !sound;
            v!.setVolume(sound ? 1 : 0);
            _show();
          },
        ),
      ]),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, k) {
        final w = k.maxWidth;
        void seek(double x) {
          v!.seekTo(Duration(milliseconds: ((x / w).clamp(0.0, 1.0) * dur).round()));
          loopStep = null;
          _show();
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => seek(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => seek(d.localPosition.dx),
          child: SizedBox(
            height: 22,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(left: 0, right: 0, top: 9, child: _track(w, Colors.white.withValues(alpha: .3))),
              Positioned(left: 0, top: 9, child: _track(w * f, Colors.white)),
              for (var s = 0; s < times.length; s++)
                if (times[s] != null && dur > 0)
                  Positioned(
                    left: (times[s]! * 1000 / dur).clamp(0.0, 1.0) * w - 4,
                    top: 7,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: times[s]! * 1000 <= pos ? Colors.white : Colors.white.withValues(alpha: .55),
                      ),
                    ),
                  ),
              Positioned(
                left: w * f - 9,
                top: 2,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 8, offset: const Offset(0, 2))],
                  ),
                ),
              ),
            ]),
          ),
        );
      }),
      const SizedBox(height: 4),
      Row(children: [
        Text(hhmm(v!.value.position), style: ts(12, c: Colors.white.withValues(alpha: .85), tab: true)),
        const Spacer(),
        Text(hhmm(v!.value.duration), style: ts(12, c: Colors.white.withValues(alpha: .85), tab: true)),
      ]),
    ]);
  }

  Widget _track(double w, Color c) =>
      Container(width: w, height: 4, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)));

  String _short(String t) {
    final words = t.split(' ');
    return words.length <= 5 ? t : '${words.take(5).join(' ')}…';
  }

  // ---------------- facts ----------------

  Widget _facts() {
    final mins = c['total_minutes'] as num?;
    final (h, n) = app.haveCount(r);
    String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
    final pills = <(String, Color)>[
      if (c['servings'] != null) ('Serves ${_num(c['servings'] as num)}', C.butter),
      if (mins != null) ('${mins.round()} min', C.powder),
      (cap('${c['difficulty']}'), C.dhania),
      ('$h of $n at home', C.surface),
      if (c['cuisine'] != null) ('${c['cuisine']}', C.peach),
      for (final d in (c['dietary'] as List? ?? const []).take(2)) (cap('$d'.replaceAll('_', ' ')), C.lilac),
    ];
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final p in pills)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(color: p.$2, shape: const StadiumBorder()),
          child: Text(p.$1, style: ts(14, w: FontWeight.w500)),
        ),
    ]);
  }

  // ---------------- ingredients ----------------

  Widget _ingredients(List<Map> ings) {
    final groups = <String?, List<int>>{};
    for (var k = 0; k < ings.length; k++) {
      groups.putIfAbsent(ings[k]['group'] as String?, () => []).add(k);
    }
    final miss = app.missing(r).length;
    // rows only, in a given unit mode — the lens reads an "other units" copy of this
    Widget rows({required bool alt}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final g in groups.entries) ...[
            if (g.key != null) ...[
              const SizedBox(height: 16),
              Eyebrow(g.key!),
              const SizedBox(height: 2),
            ],
            for (final k in g.value) _ingRow(k, ings[k], alt: alt),
          ],
        ]);
    final column = Column(key: ingKey, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 6),
      _scaler(),
      const SizedBox(height: 10),
      Row(children: [
        Seg2(original: original, onChanged: (v) => setState(() => original = v)),
        const Spacer(),
        if (miss > 0 && app.missing(r).every((i) => app.grocery.any((g) => !g.done && (g.key == Art.keyFor(i) && g.key != null || g.name.toLowerCase() == '${i['name']}'.toLowerCase()))))
          Chip2('On your list', icon: Icons.check_rounded, color: C.sunken, onTap: () {})
        else if (miss > 0)
          KeyedSubtree(
            key: chipKey,
            child: Chip2('Add $miss to grocery', icon: Icons.shopping_basket_outlined, color: C.dhania, onTap: () => _gather()),
          ),
      ]),
      // the rows: a hidden copy in the other units underneath (only while the lens is out), the real ones on top
      Stack(children: [
        if (lensRow != null)
          Positioned.fill(
            child: LiquidGlassLoupeSource(link: lensLink, child: ColoredBox(color: C.canvas, child: rows(alt: true))),
          ),
        ColoredBox(color: C.canvas, child: rows(alt: false)),
      ]),
      const SizedBox(height: 6),
      Text('Tick what you need to add it to your grocery list. Hold an ingredient to see it in ${original ? 'metric' : 'the original units'}.',
          style: ts(12.5, c: C.ink3, h: 1.35)),
    ]);
    // unit lens: hold anywhere on the list, slide between rows
    return GestureDetector(
      key: const ValueKey('ing'),
      onLongPressStart: (d) => _lens(d.localPosition),
      onLongPressMoveUpdate: (d) => _lens(d.localPosition),
      onLongPressEnd: (_) => setState(() => lensRow = null),
      child: Stack(clipBehavior: Clip.none, children: [
        column,
        if (lensRow != null) _lensView(ings[lensRow!]),
      ]),
    );
  }

  void _lens(Offset p) {
    final colBox = ingKey.currentContext?.findRenderObject() as RenderBox?;
    if (colBox == null) return;
    int? hit;
    for (final e in rowKeys.entries) {
      final b = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (b == null) continue;
      final top = colBox.globalToLocal(b.localToGlobal(Offset.zero)).dy;
      if (p.dy >= top && p.dy <= top + b.size.height) hit = e.key;
    }
    if (hit != null && hit != lensRow) HapticFeedback.selectionClick();
    setState(() {
      lensRow = hit;
      lensAt = p;
    });
  }

  /// The unit lens: real liquid glass (liquid_glass_renderer) floating above the
  /// finger. Through it you see the row you're touching in the other units,
  /// magnified, with the rim bending the light around it.
  Widget _lensView(Map i) {
    const d = 156.0;
    return Positioned(
      left: (lensAt.dx - d / 2).clamp(-10, 410 - d),
      top: lensAt.dy - d - 34,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .55, end: 1),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutBack,
          builder: (_, v, child) => Transform.scale(scale: v, alignment: Alignment.bottomCenter, child: child),
          child: LiquidGlassLoupe(
            link: lensLink,
            size: const Size(d, d),
            shape: const LiquidOval(),
            magnification: 1.45,
            // the lens floats above the finger but shows what's under the finger
            focalPointOffset: const Offset(0, d / 2 + 34),
            settings: const LiquidGlassSettings(
              refractionHeight: 22,
              refractionAmount: 48,
              dispersion: -0.08,
              frost: 0,
              contourStrength: 0.12,
              highlight: 1,
            ),
            shadows: [BoxShadow(color: Colors.black.withValues(alpha: .16), blurRadius: 28, offset: const Offset(0, 12))],
          ),
        ),
      ),
    );
  }

  /// Gather to grocery (signature moment 04): the chosen ingredients lift off their
  /// rows and arc into the basket, which squishes and counts up as each lands.
  Future<void> _gather([List<int>? only]) async {
    final pick = only ?? [for (var k = 0; k < r.ingredients.length; k++) if (!app.have(r.ingredients[k])) k];
    if (pick.isEmpty) return;
    final basket = basketKey.currentContext?.findRenderObject() as RenderBox?;
    final flights = <(int, Offset, double, String)>[];
    if (basket != null && basket.attached) {
      for (final k in pick.take(12)) {
        final b = artKeys[k]?.currentContext?.findRenderObject() as RenderBox?;
        if (b == null || !b.attached) continue;
        final at = b.localToGlobal(b.size.center(Offset.zero));
        final size = b.localToGlobal(Offset(b.size.width, 0)).dx - b.localToGlobal(Offset.zero).dx;
        if (at.dy < 0 || at.dy > MediaQuery.sizeOf(context).height * 3) continue;
        flights.add((k, at, size, Art.forIngredient(r.ingredients[k])));
      }
    }
    // on the list straight away; the badge holds back the ones still in the air
    final n = app.addMissing(r, only: [for (final k in pick) r.ingredients[k]], factor: factor);
    HapticFeedback.mediumImpact();
    setState(() {
      ticked.clear();
      pending = flights.length;
      away.addAll(flights.map((f) => f.$1));
    });
    if (flights.isNotEmpty && basket != null) {
      final target = basket.localToGlobal(basket.size.center(Offset.zero));
      final scale = basket.localToGlobal(const Offset(1, 0)).dx - basket.localToGlobal(Offset.zero).dx;
      const flightMs = 720, staggerMs = 70;
      final ctl = AnimationController(vsync: this, duration: Duration(milliseconds: flightMs + staggerMs * (flights.length - 1)));
      final landed = <int>{};
      ctl.addListener(() {
        final ms = ctl.value * ctl.duration!.inMilliseconds;
        for (var i = 0; i < flights.length; i++) {
          if (landed.contains(i) || ms < i * staggerMs + flightMs) continue;
          landed.add(i);
          HapticFeedback.lightImpact();
          squish.value = 1.32;
          squish.animateWith(SpringSimulation(springBouncy, 1.32, 1, 0));
          if (mounted) {
            setState(() {
              pending = (pending - 1).clamp(0, 99);
              away.remove(flights[i].$1);
            });
          }
        }
      });
      final entry = OverlayEntry(
        builder: (_) => IgnorePointer(
          child: AnimatedBuilder(
            animation: ctl,
            builder: (_, __) => Stack(children: [
              for (var i = 0; i < flights.length; i++)
                Builder(builder: (_) {
                  final (_, a, size, art) = flights[i];
                  final ms = ctl.value * ctl.duration!.inMilliseconds - i * staggerMs;
                  final raw = (ms / flightMs).clamp(0.0, 1.0);
                  if (raw >= 1 || ms < 0) return const SizedBox.shrink();
                  final p = Curves.easeInOutCubic.transform(raw);
                  final c = Offset((a.dx + target.dx) / 2 + 110 * scale, math.min(a.dy, target.dy) - 140 * scale);
                  final u = 1 - p;
                  final pos = a * (u * u) + c * (2 * u * p) + target * (p * p);
                  final sz = size * (1.15 + (.42 - 1.15) * Curves.easeIn.transform(raw));
                  return Positioned(left: pos.dx - sz / 2, top: pos.dy - sz / 2, child: Image.asset(art, width: sz, height: sz));
                }),
            ]),
          ),
        ),
      );
      Overlay.of(context).insert(entry);
      await ctl.forward();
      entry.remove();
      ctl.dispose();
      if (mounted) setState(() => pending = 0);
    }
    if (mounted && flights.isEmpty) toast(context, n == 0 ? 'Already on your list' : 'Added $n to grocery');
  }

  /// The ingredient burst (signature moment 02), once, the first time a newly
  /// saved recipe is opened.
  Future<void> _burst() async {
    if (!mounted) return;
    final hero = heroKey.currentContext?.findRenderObject() as RenderBox?;
    if (hero == null || !hero.attached || r.ingredients.isEmpty) return;
    Rect global(RenderBox b) => Rect.fromPoints(b.localToGlobal(Offset.zero), b.localToGlobal(b.size.bottomRight(Offset.zero)));
    final from = global(hero);
    final scale = hero.localToGlobal(const Offset(1, 0)).dx - hero.localToGlobal(Offset.zero).dx;
    final idx = [for (var k = 0; k < r.ingredients.length && k < 14; k++) k];
    final to = <Rect?>[
      for (final k in idx)
        () {
          final b = artKeys[k]?.currentContext?.findRenderObject() as RenderBox?;
          if (b == null || !b.attached) return null;
          return global(b);
        }()
    ];
    await playBurst(context, from: from, arts: [for (final k in idx) Art.forIngredient(r.ingredients[k])], to: to, size: Sz.ingRow * scale);
  }

  /// "I ate this", and when you last did.
  Widget _ate() {
    final last = app.lastAte(r.id);
    return Row(children: [
      Chip2('I ate this', icon: Icons.restaurant_rounded, color: C.peach, onTap: () async {
        final e = await ateSheet(context, r);
        if (e != null && mounted) toast(context, 'Logged ${e.slot} · ${hm(e.date)}');
      }),
      const SizedBox(width: 10),
      if (last != null) Expanded(child: Text('Last: ${whenLabel(last)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, c: C.ink3))),
    ]);
  }

  /// Serves [−] 4 [+] (or ×1 when the video never said how many it feeds).
  Widget _scaler() {
    final base = (c['servings'] as num?)?.toDouble();
    const steps = [.5, 1.0, 1.5, 2.0, 3.0, 4.0];
    void bump(int dir) {
      HapticFeedback.selectionClick();
      setState(() {
        if (base != null && base > 0) {
          final n = (base * factor + dir).clamp(1, 24);
          factor = n / base;
        } else {
          final i = steps.indexOf(factor);
          factor = steps[(i < 0 ? 1 : i + dir).clamp(0, steps.length - 1)];
        }
      });
    }

    final label = base != null && base > 0 ? 'Serves ${_num((base * factor).roundToDouble())}' : 'Amount ×${_num(factor)}';
    Widget btn(IconData i, int dir) => Pressable(
          onTap: () => bump(dir),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: C.surface, shape: BoxShape.circle),
            child: Ico(i, size: 20),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: ShapeDecoration(color: C.butter, shape: squircle(22)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: ts(17, w: FontWeight.w500)),
            Text(factor == 1 ? (r.video == null ? 'as written' : 'as in the video') : 'amounts scaled ×${_num(double.parse(factor.toStringAsFixed(2)))}', style: ts(12.5, c: C.ink2)),
          ]),
        ),
        btn(Icons.remove_rounded, -1),
        const SizedBox(width: 8),
        btn(Icons.add_rounded, 1),
      ]),
    );
  }

  Widget _ingRow(int k, Map i, {bool alt = false}) {
    if (alt) {
      final was = original;
      original = !was;
      final q = _qty(i);
      original = was;
      return SizedBox(
        height: (rowKeys[k]?.currentContext?.size?.height) ?? 58,
        child: Row(children: [
          Image.asset(Art.forIngredient(i), width: Sz.ingRow, height: Sz.ingRow),
          const SizedBox(width: 14),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: q.isEmpty ? '' : '$q  ', style: ts(16, w: FontWeight.w700, tab: true, c: C.ink)),
              TextSpan(text: '${i['name']}', style: ts(16)),
            ])),
          ),
          Text(original ? 'metric' : 'as said', style: ts(11, w: FontWeight.w600, c: C.saffron)),
          const SizedBox(width: 12),
        ]),
      );
    }
    final rowKey = rowKeys[k] ??= GlobalKey();
    final artKey = artKeys[k] ??= GlobalKey();
    final done = ticked.contains(k);
    final have = app.have(i);
    final renamed = '${i['name']}'.toLowerCase() != '${i['original_name']}'.toLowerCase();
    final sub = [
      if (i['prep'] != null) '${i['prep']}',
      if (renamed) '"${i['original_name']}"',
      if (i['optional'] == true) 'optional',
      if (i['estimated'] == true) 'estimated',
    ];
    return Pressable(
      key: rowKey,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => done ? ticked.remove(k) : ticked.add(k));
      },
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: done ? 1 : 0),
        duration: const Duration(milliseconds: 180),
        curve: const Cubic(.2, 0, 0, 1),
        builder: (context, v, _) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            AnimatedOpacity(
              opacity: away.contains(k) ? 0 : 1,
              duration: const Duration(milliseconds: 90),
              child: Transform.scale(
                scale: 1 - v * .1,
                child: Opacity(
                  opacity: 1 - v * .5,
                  child: ColorFiltered(
                    colorFilter: ColorFilter.matrix(_saturation(1 - v)),
                    child: Image.asset(Art.forIngredient(i), key: artKey, width: Sz.ingRow, height: Sz.ingRow),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text.rich(TextSpan(children: [
                  if (_qty(i).isNotEmpty) TextSpan(text: '${_qty(i)}  ', style: ts(16, w: FontWeight.w600, tab: true, c: Color.lerp(C.ink, C.ink3, v))),
                  TextSpan(
                    text: '${i['name']}',
                    style: ts(16, c: Color.lerp(C.ink, C.ink3, v)).copyWith(decoration: v > .5 ? TextDecoration.lineThrough : null, decorationColor: C.ink2),
                  ),
                ])),
                if (sub.isNotEmpty) Text(sub.join(' · '), style: ts(13, c: C.ink3, h: 1.3)),
              ]),
            ),
            const SizedBox(width: 8),
            if (have && !done)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(app.runningLow(i) ? 'running low' : 'at home',
                    style: ts(11.5, w: FontWeight.w500, c: app.runningLow(i) ? C.saffron : C.ink3)),
              ),
            Transform.scale(
              scale: 1 + .25 * math.sin(math.pi * v),
              child: Ico(done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 22, color: Color.lerp(C.line, C.ink, v)!),
            ),
          ]),
        ),
      ),
    );
  }

  static List<double> _saturation(double s) {
    const r = .2126, g = .7152, b = .0722;
    final ir = (1 - s) * r, ig = (1 - s) * g, ib = (1 - s) * b;
    return [ir + s, ig, ib, 0, 0, ir, ig + s, ib, 0, 0, ir, ig, ib + s, 0, 0, 0, 0, 0, 1, 0];
  }

  // ---------------- method ----------------

  /// The import found ingredients but no steps: have Mise write a method from
  /// the ingredient list and whatever the video said. Marked as AI-written.
  Future<void> _writeMethod() async {
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    setState(() => writing = true);
    try {
      String read(String n) {
        final f = File('${r.dir}/$n');
        return f.existsSync() ? f.readAsStringSync() : '';
      }

      final said = read('transcript.txt'), seen = read('on_screen.txt');
      final j = await Groq.json(
        system: 'You write the method for a home recipe from its ingredient list, for a cook in Nairobi. '
            'Use the transcript and on-screen text when they describe what the creator did; otherwise write the standard way to make this dish with these ingredients. '
            'Short imperative steps, one action each, in order. Use every ingredient. Give minutes when a step has a time. English only, no emojis.',
        user: 'RECIPE: ${r.title}\nINGREDIENTS:\n${r.ingredients.map((i) => '- ${i['group'] != null ? '[${i['group']}] ' : ''}${i['metric_qty'] ?? ''} ${i['metric_unit'] ?? ''} ${i['name']}').join('\n')}'
            '\n\nTRANSCRIPT:\n${said.length > 3000 ? said.substring(0, 3000) : said}\n\nON SCREEN:\n${seen.length > 1500 ? seen.substring(0, 1500) : seen}',
        schema: const {
          'type': 'object',
          'additionalProperties': false,
          'required': ['steps'],
          'properties': {
            'steps': {
              'type': 'array',
              'items': {
                'type': 'object',
                'additionalProperties': false,
                'required': ['text', 'minutes'],
                'properties': {'text': {'type': 'string'}, 'minutes': {'type': ['number', 'null']}},
              },
            },
          },
        },
        name: 'method',
      );
      final f = File('${r.dir}/recipe.json');
      final card = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      card['steps'] = [
        for (final s in (j['steps'] as List).cast<Map>())
          {'text': s['text'], 'minutes': s['minutes'], 'temp_c': null, 'temp_original': null, 'ingredients_used': []}
      ];
      card['method_ai'] = true;
      f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(card));
      await app.reloadRecipes();
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      final fresh = app.recipe(r.id);
      if (fresh != null) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RecipeScreen(fresh)));
    } catch (_) {
      if (mounted) {
        toast(context, 'Couldn\'t write it. Try again?');
        setState(() => writing = false);
      }
    }
  }

  Widget _method(List<Map> steps) {
    final cur = (v?.value.isPlaying ?? false) ? currentStep : loopStep;
    return Column(key: const ValueKey('method'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      if (steps.isEmpty)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: ShapeDecoration(color: C.sunken, shape: squircle(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('No method came with this one', style: ts(17, w: FontWeight.w500)),
            const SizedBox(height: 4),
            Text('The video didn\'t spell out the steps. Mise can write them from the ingredients and what was said.',
                style: ts(14, c: C.ink2, h: 1.4)),
            const SizedBox(height: 12),
            BlackPill(writing ? 'Writing…' : 'Write the method', icon: Icons.auto_awesome_rounded, onTap: writing ? null : _writeMethod),
          ]),
        ),
      if (c['method_ai'] == true)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Ico(Icons.auto_awesome_rounded, size: 15, color: C.saffron),
            const SizedBox(width: 6),
            Text('Method written by Mise, not the creator', style: ts(12.5, c: C.ink3)),
          ]),
        ),
      for (var k = 0; k < steps.length; k++) _stepRow(k, steps[k], k == cur),
      for (final sec in [('From the creator', c['tips']), ('In Kenya', c['kenya_notes']), ('Not in the video', c['missing'])])
        if ((sec.$2 as List? ?? const []).isNotEmpty) ...[
          const SizedBox(height: 14),
          _Note(title: sec.$1, lines: (sec.$2 as List).map((e) => '$e').toList()),
        ],
    ]);
  }

  Widget _stepRow(int k, Map s, bool on) {
    final t = k < times.length ? times[k] : null;
    final used = <String>[];
    for (final n in (s['ingredients_used'] as List? ?? const [])) {
      for (final ing in r.ingredients) {
        if ('${ing['name']}'.toLowerCase() == '$n'.toLowerCase()) used.add(Art.forIngredient(ing));
      }
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: ShapeDecoration(color: on ? C.surface : Colors.transparent, shape: squircle(22)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 32,
          child: Text((k + 1).toString().padLeft(2, '0'),
              style: ts(15, w: on ? FontWeight.w600 : FontWeight.w500, c: on ? C.ink : C.ink3, tab: true, h: 1.55)),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s['text']}', style: ts(16, h: 1.5)),
            if (File('${r.dir}/steps/$k.jpg').existsSync()) ...[
              const SizedBox(height: 10),
              // the moment in the video: tap to play this step
              Pressable(
                onTap: t != null && v != null ? () => _playStep(k) : null,
                child: SizedBox(
                  height: 132,
                  width: double.infinity,
                  child: Stack(children: [
                    Positioned.fill(
                      child: ClipRSuperellipse(borderRadius: BorderRadius.circular(18),
                        child: Image.file(File('${r.dir}/steps/$k.jpg'), fit: BoxFit.cover, cacheWidth: 600, alignment: const Alignment(0, -.2)),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), shape: BoxShape.circle),
                        child: const Icon(Icons.play_arrow_rounded, size: 19, color: Colors.white),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (t != null && v != null)
                Pressable(
                  onTap: () => _playStep(k),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: ShapeDecoration(color: on ? C.ink : C.sunken, shape: squircle(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Ico(Icons.play_arrow_rounded, size: 16, color: on ? C.onInk : C.ink),
                      const SizedBox(width: 3),
                      Text(hhmm(Duration(seconds: t.round())), style: ts(13, w: FontWeight.w500, c: on ? C.onInk : C.ink, tab: true)),
                    ]),
                  ),
                ),
              if (s['minutes'] != null) _chip(Icons.timer_outlined, '${_num(s['minutes'] as num)} min'),
              if (s['temp_c'] != null) _chip(Icons.local_fire_department_outlined, '${_num(s['temp_c'] as num)}°C'),
              if (used.isNotEmpty)
                Row(mainAxisSize: MainAxisSize.min, children: [for (final a in used.take(4)) Image.asset(a, width: 28, height: 28)]),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _chip(IconData i, String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: ShapeDecoration(color: C.sunken, shape: squircle(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Ico(i, size: 15, color: C.ink2),
          const SizedBox(width: 5),
          Text(t, style: ts(13, w: FontWeight.w500, c: C.ink2, tab: true)),
        ]),
      );

  // ---------------- bottom bar ----------------

  Widget _bottomBar() {
    final onList = app.grocery.where((g) => !g.done && g.recipes.contains(r.id)).length;
    final shown = (onList - pending).clamp(0, 999);
    final n = ticked.length;
    Widget circle(Widget child, VoidCallback onTap, {Key? key}) => Pressable(
          key: key,
          onTap: onTap,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: C.surface,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 20, offset: const Offset(0, 6))],
            ),
            child: child,
          ),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      // "Add N to grocery" slides up while rows are picked
      AnimatedSlide(
        offset: n > 0 ? Offset.zero : const Offset(0, .5),
        duration: const Duration(milliseconds: 240),
        curve: const Cubic(.2, 0, 0, 1),
        child: AnimatedOpacity(
          opacity: n > 0 ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: IgnorePointer(
            ignoring: n == 0,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Pressable(
                onTap: () => _gather(ticked.toList()..sort()),
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  decoration: ShapeDecoration(color: C.dhania, shape: const StadiumBorder()),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Ico(Icons.shopping_basket_outlined, size: 19, color: C.onCream),
                    const SizedBox(width: 8),
                    Text('Add $n to grocery', style: ts(15, w: FontWeight.w500, c: C.onCream, tab: true)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
      Row(children: [
        Expanded(
          child: BlackPill('Start cooking', icon: Icons.play_arrow_rounded, onTap: () {
            v?.pause();
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => CookMode(r, start: loopStep ?? 0)));
          }),
        ),
        const SizedBox(width: 10),
        // the basket: where gathered ingredients land; opens the grocery list
        circle(
          AnimatedBuilder(
            animation: squish,
            builder: (_, child) => Transform.scale(scaleX: squish.value, scaleY: 2 - squish.value, child: child),
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              const Ico(Icons.shopping_basket_outlined),
              if (shown > 0)
                Positioned(
                  right: -9,
                  top: -9,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (c, a) => SlideTransition(
                      position: Tween(begin: const Offset(0, .6), end: Offset.zero).animate(a),
                      child: FadeTransition(opacity: a, child: c),
                    ),
                    child: Container(
                      key: ValueKey(shown),
                      constraints: const BoxConstraints(minWidth: 20),
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(color: C.ink, shape: const StadiumBorder()),
                      child: Text('$shown', style: ts(11.5, w: FontWeight.w700, c: C.onInk, tab: true)),
                    ),
                  ),
                ),
            ]),
          ),
          () {
            v?.pause();
            Navigator.of(context).popUntil((route) => route.isFirst);
            Shell.tab.value = 3;
          },
          key: basketKey,
        ),
        const SizedBox(width: 10),
        circle(const Ico(Icons.calendar_month_outlined), _planSheet),
      ]),
    ]);
  }

  Future<void> _planSheet() => showMiseSheet(context, top: 360, (ctx) {
        final t = today();
        final days = [for (var k = 0; k < 7; k++) t.add(Duration(days: k))];
        return ListView(padding: const EdgeInsets.fromLTRB(22, 18, 22, 30), children: [
          Text('Plan it', style: ts(22, w: FontWeight.w500)),
          const SizedBox(height: 4),
          Text('Pick a dinner this week', style: ts(14, c: C.ink2)),
          const SizedBox(height: 12),
          for (final d in days)
            Pressable(
              onTap: () {
                app.setMeal(d, 'dinner', r.id);
                HapticFeedback.lightImpact();
                Navigator.of(ctx).pop();
                toast(context, 'Planned for ${d == t ? 'tonight' : weekdays[d.weekday - 1]}');
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(children: [
                  SizedBox(width: 90, child: Text(d == t ? 'Tonight' : '${weekdays[d.weekday - 1]} ${d.day}', style: ts(16, w: FontWeight.w500))),
                  Expanded(
                    child: Text(
                      app.recipe(app.meal(d, 'dinner')?.recipeId ?? '')?.title ?? 'free',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(14, c: app.meal(d, 'dinner') == null ? C.ink3 : C.ink2),
                    ),
                  ),
                  Ico(Icons.chevron_right_rounded, size: 20, color: C.ink3),
                ]),
              ),
            ),
        ]);
      });

  // ---------------- sources ----------------

  Widget _sources(Map<String, dynamic>? meta) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Pressable(
          onTap: () => setState(() => sources = !sources),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              Text('Source & transcript', style: ts(16, w: FontWeight.w500, c: C.ink2)),
              const Spacer(),
              Ico(sources ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: C.ink2),
            ]),
          ),
        ),
        if (sources) ...[
          for (final s in [
            ('Link', meta?['webpage_url'] ?? ''),
            ('Caption', meta?['description'] ?? ''),
            ('Speech', r.text('transcript.txt')),
            ('On screen', cleanScreenText(r.text('on_screen.txt'))),
          ]) ...[
            const SizedBox(height: 10),
            Eyebrow(s.$1),
            const SizedBox(height: 4),
            SelectableText('${s.$2}'.isEmpty ? '—' : '${s.$2}', style: ts(13, c: C.ink2, h: 1.45)),
          ],
          const SizedBox(height: 24),
          Center(
            child: Pressable(
              onTap: _delete,
              child: Padding(padding: const EdgeInsets.all(12), child: Text('Delete recipe', style: ts(14, w: FontWeight.w500, c: C.ink3))),
            ),
          ),
        ],
      ]);

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this recipe?'),
        content: const Text('Removes the card and the saved video from this phone. This can\'t be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      Directory(r.dir).deleteSync(recursive: true);
      await app.reloadRecipes();
      if (mounted) Navigator.of(context).pop();
    }
  }
}

/// Metric | Original toggle.
class Seg2 extends StatelessWidget {
  const Seg2({super.key, required this.original, required this.onChanged});
  final bool original;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: ShapeDecoration(color: C.sunken, shape: squircle(14)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final o in [false, true])
            Pressable(
              onTap: () => onChanged(o),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: ShapeDecoration(color: original == o ? C.surface : Colors.transparent, shape: squircle(11)),
                child: Text(o ? 'Original' : 'Metric', style: ts(13, w: FontWeight.w500, c: original == o ? C.ink : C.ink3)),
              ),
            ),
        ]),
      );
}

class _Note extends StatelessWidget {
  const _Note({required this.title, required this.lines});
  final String title;
  final List<String> lines;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
        decoration: ShapeDecoration(color: C.sunken, shape: squircle(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(15, w: FontWeight.w500)),
          const SizedBox(height: 8),
          for (final t in lines) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: ts(14, c: C.ink2, h: 1.45))),
        ]),
      );
}
