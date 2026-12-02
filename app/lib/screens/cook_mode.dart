import 'dart:io';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../data/app_state.dart';
import '../data/settings.dart';
import '../data/events.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../extract/pipeline.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/video_box.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;

/// Full-screen, one step at a time. Volume keys move steps; the screen stays on.
class CookMode extends StatefulWidget {
  const CookMode(this.r, {super.key, this.start = 0});
  final SavedRecipe r;
  final int start;
  @override
  State<CookMode> createState() => _CookModeState();
}

class _CookModeState extends State<CookMode> {
  late final PageController pages = PageController(initialPage: widget.start);
  late int i = widget.start;
  late final List<Map> steps = widget.r.steps;
  late final List<double?> times = widget.r.segments == null ? List.filled(steps.length, null) : stepTimes(steps, widget.r.segments!);
  VideoPlayerController? v;
  Rect content = const Rect.fromLTRB(0, 0, 1, 1);
  StreamSubscription<bool>? keys;
  final timers = <int, DateTime>{}; // step -> end time
  final paused = <int, Duration>{}; // step -> remaining when paused
  Timer? tick;
  final rang = <int>{};
  bool speak = Settings.speakSteps;
  late DateTime started;
  final seen = <int>{};
  var timersUsed = 0;
  var finished = false;
  bool hands = false; // hands-free voice control
  StreamSubscription<String>? voice;
  String? heard;
  Timer? heardOff;

  /// Hands-free: "next", "back", "repeat", "start the timer", "stop the timer".
  Future<void> _hands() async {
    if (hands) {
      await Native.handsFree(false);
      voice?.cancel();
      setState(() => hands = false);
      return;
    }
    final ok = await Native.handsFree(true);
    if (!mounted) return;
    if (!ok) {
      toast(context, 'Allow the microphone, then tap again');
      return;
    }
    HapticFeedback.mediumImpact();
    voice = Native.voice.listen(_command);
    setState(() => hands = true);
  }

  void _command(String said) {
    final t = ' ${said.toLowerCase()} ';
    bool has(List<String> w) => w.any((x) => t.contains(' $x ') || t.contains(' $x'));
    String? did;
    if (has(['stop the timer', 'stop timer', 'pause timer', 'pause the timer', 'cancel timer'])) {
      if (timers.containsKey(i)) {
        setState(() {
          paused[i] = _left(i);
          Native.cancel(_alarm(i));
        });
        did = 'Timer paused';
      }
    } else if (has(['timer', 'start timer', 'set timer'])) {
      final m = steps[i]['minutes'] as num?;
      if (m != null && m > 0) {
        setState(() {
          timers[i] = DateTime.now().add(paused.remove(i) ?? Duration(seconds: (m * 60).round()));
          rang.remove(i);
          timersUsed++;
          _arm(i);
        });
        did = 'Timer started';
      } else {
        did = 'No timer on this step';
      }
    } else if (has(['next', 'done', 'forward', 'continue', 'go on'])) {
      _go(i + 1);
      did = 'Next step';
    } else if (has(['back', 'previous', 'go back', 'last step'])) {
      _go(i - 1);
      did = 'Back a step';
    } else if (has(['repeat', 'again', 'read', 'what was that', 'say that'])) {
      final s = steps[i];
      Native.speak('Step ${i + 1}. ${s['text']}');
      did = 'Reading it again';
    }
    if (did == null) return;
    // say it back, so you never have to look: moving steps reads the step when read-aloud is on
    final moved = did == 'Next step' || did == 'Back a step';
    if (did != 'Reading it again' && !(moved && speak)) Native.speak(did);
    HapticFeedback.selectionClick();
    heardOff?.cancel();
    setState(() => heard = did);
    heardOff = Timer(const Duration(milliseconds: 1600), () => mounted ? setState(() => heard = null) : null);
  }

  void _say(int k) {
    if (!speak) return;
    final s = steps[k];
    final mins = s['minutes'] as num?;
    Native.speak('Step ${k + 1}. ${s['text']}${mins != null ? ' About ${mins.round()} minutes.' : ''}');
  }

  @override
  void initState() {
    super.initState();
    Native.cookMode(true);
    started = DateTime.now();
    Events.log('cook_start', {'id': widget.r.id, 'step': widget.start});
    keys = Native.volumeKeys.listen((next) => _go(i + (next ? 1 : -1)));
    tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _say(i));
    final f = widget.r.video;
    if (f != null && times.any((t) => t != null)) {
      Store.videoContent(widget.r).then((c) => mounted ? setState(() => content = c) : null);
      v = VideoPlayerController.file(f)
        ..setVolume(0)
        ..initialize().then((_) {
          if (!mounted) return;
          v!.addListener(_loop);
          _seekStep();
          v!.play();
          setState(() {});
        });
    }
  }

  int _alarm(int k) => 900000 + k;
  void _arm(int k) => Native.schedule(_alarm(k), timers[k]!, 'Timer done', 'Step ${k + 1} · ${widget.r.title}');

  @override
  void dispose() {
    Events.log(finished ? 'cook_finish' : 'cook_quit', {
      'id': widget.r.id, 'secs': DateTime.now().difference(started).inSeconds,
      'steps': seen.length, 'of': steps.length, 'timers': timersUsed, 'speak': speak,
    });
    for (final k in timers.keys) {
      Native.cancel(_alarm(k));
    }
    Native.cookMode(false);
    Native.stopSpeak();
    keys?.cancel();
    if (hands) Native.handsFree(false);
    voice?.cancel();
    heardOff?.cancel();
    tick?.cancel();
    v?.dispose();
    super.dispose();
  }

  (double, double)? _range(int k) {
    final s = times[k];
    if (s == null) return null;
    double? e;
    for (var j = k + 1; j < times.length; j++) {
      if (times[j] != null) {
        e = times[j];
        break;
      }
    }
    final dur = v?.value.duration.inMilliseconds ?? 0;
    e ??= math.min(s + 30, dur / 1000);
    if (e - s < 3) e = s + 6;
    return (s, e);
  }

  void _seekStep() {
    final r = _range(i);
    if (r != null) v?.seekTo(Duration(milliseconds: (r.$1 * 1000).round()));
  }

  void _loop() {
    final r = _range(i);
    if (r == null || v == null) return;
    final pos = v!.value.position.inMilliseconds / 1000;
    if (pos >= r.$2 || pos < r.$1 - 1) _seekStep();
  }

  void _tick() {
    final now = DateTime.now();
    for (final e in timers.entries) {
      if (!rang.contains(e.key) && !now.isBefore(e.value)) {
        rang.add(e.key);
        HapticFeedback.heavyImpact();
        SystemSound.play(SystemSoundType.alert);
        Future.delayed(const Duration(milliseconds: 400), HapticFeedback.heavyImpact);
      }
    }
    if (timers.isNotEmpty && mounted) setState(() {});
  }

  void _go(int k) {
    if (k < 0) return;
    if (k >= steps.length) {
      _finish();
      return;
    }
    pages.animateToPage(k, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  Future<void> _finish() async {
    final done = await showLogSheet(context, widget.r);
    if (done == true && mounted) {
      finished = true;
      seen.addAll(List.generate(steps.length, (k) => k));
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: barStyle(true),
      child: Scaffold(resizeToAvoidBottomInset: false, 
        backgroundColor: C.panel,
        body: PhoneCanvas(
          child: Stack(children: [
            PageView.builder(
              controller: pages,
              itemCount: steps.length,
              onPageChanged: (k) {
                HapticFeedback.selectionClick();
                setState(() => i = k);
                seen.add(k);
                _seekStep();
                _say(k);
              },
              itemBuilder: (_, k) => _step(k),
            ),
            Positioned(
              left: 20,
              right: 10,
              top: 56,
              child: Row(children: [
                for (var k = 0; k < steps.length; k++)
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: k < i ? C.onPanel : (k == i ? C.saffron : C.onPanel.withValues(alpha: .18)),
                      ),
                    ),
                  ),
                IconBtn(
                  icon: hands ? Icons.mic_rounded : Icons.mic_none_rounded,
                  color: hands ? C.saffron : C.onPanel.withValues(alpha: .6),
                  onTap: _hands,
                ),
                IconBtn(
                  icon: speak ? Icons.volume_up_rounded : Icons.volume_off_outlined,
                  color: speak ? C.saffron : C.onPanel.withValues(alpha: .6),
                  onTap: () {
                    setState(() => speak = !speak);
                    Settings.speakSteps = speak;
                    speak ? _say(i) : Native.stopSpeak();
                  },
                ),
                IconBtn(icon: Icons.close_rounded, color: C.onPanel, onTap: () => Navigator.of(context).pop()),
              ]),
            ),
            // timers running on other steps
            if (timers.keys.any((k) => k != i))
              Positioned(
                left: 20,
                right: 20,
                top: 104,
                child: Wrap(spacing: 6, children: [
                  for (final k in timers.keys.where((k) => k != i))
                    Pressable(
                      onTap: () => _go(k),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: ShapeDecoration(color: _left(k) == Duration.zero ? C.saffron : C.onPanel.withValues(alpha: .12), shape: const StadiumBorder()),
                        child: Text('Step ${k + 1} · ${hhmm(_left(k))}',
                            style: ts(12.5, w: FontWeight.w600, tab: true, c: _left(k) == Duration.zero ? C.onCream : C.onPanel)),
                      ),
                    ),
                ]),
              ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 30,
              child: Row(children: [
                Pressable(
                  onTap: () => _go(i - 1),
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: C.onPanel.withValues(alpha: i == 0 ? .04 : .1)),
                    child: Ico(Icons.arrow_back_rounded, color: C.onPanel.withValues(alpha: i == 0 ? .3 : 1)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Pressable(
                    onTap: () => _go(i + 1),
                    child: Container(
                      height: 58,
                      decoration: ShapeDecoration(color: C.onPanel, shape: StadiumBorder()),
                      alignment: Alignment.center,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(i == steps.length - 1 ? 'Finish' : 'Next step', style: ts(16, w: FontWeight.w500, c: C.onCream)),
                        const SizedBox(width: 8),
                        Ico(i == steps.length - 1 ? Icons.check_rounded : Icons.arrow_forward_rounded, size: 20, color: C.onCream),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 100,
              child: Text('Volume keys move steps · screen stays on',
                  textAlign: TextAlign.center, style: ts(12, c: C.onPanel.withValues(alpha: .4))),
            ),
            if (hands)
              Positioned(
                left: 0,
                right: 0,
                top: 104,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Container(
                      key: ValueKey(heard),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: ShapeDecoration(color: heard != null ? C.saffron : C.onPanel.withValues(alpha: .1), shape: const StadiumBorder()),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(heard != null ? Icons.check_rounded : Icons.graphic_eq_rounded, size: 16, color: heard != null ? C.onCream : C.saffron),
                        const SizedBox(width: 8),
                        Text(heard ?? 'Listening · say next, back, repeat or timer',
                            style: ts(13, w: FontWeight.w500, c: heard != null ? C.onCream : C.onPanel.withValues(alpha: .8))),
                      ]),
                    ),
                  ),
                ),
              ),
            StatusScrim(color: C.panel),
          ]),
        ),
      ));

  Duration _left(int k) {
    if (paused.containsKey(k)) return paused[k]!;
    final end = timers[k];
    if (end == null) return Duration.zero;
    final d = end.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  Widget _step(int k) {
    final s = steps[k];
    final mins = (s['minutes'] as num?)?.toDouble();
    final used = <Map>[];
    for (final n in (s['ingredients_used'] as List? ?? const [])) {
      for (final ing in widget.r.ingredients) {
        if ('${ing['name']}'.toLowerCase() == '$n'.toLowerCase()) {
          used.add(ing);
          break;
        }
      }
    }
    // steps without a list (written by Mise, remixes, web pages): find the ingredients named in the text
    if (used.isEmpty) {
      final text = ' ${'${s['text']}'.toLowerCase()} ';
      for (final ing in widget.r.ingredients) {
        final name = '${ing['name']}'.toLowerCase().replaceAll('_', ' ').trim();
        if (name.length < 3) continue;
        final last = name.split(' ').last; // "red onion" also matches "the onion"
        if ((text.contains(name) || (last.length > 3 && RegExp('\\b${RegExp.escape(last)}').hasMatch(text))) && !used.contains(ing)) used.add(ing);
      }
    }
    final note = k == 0 ? app.lastNote(widget.r.id) : null;
    final hasClip = v != null && v!.value.isInitialized && times[k] != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 100, 20, 170),
      children: [
        if (timers.keys.any((t) => t != i)) const SizedBox(height: 34),
        Eyebrow('Step ${k + 1} of ${steps.length}', color: C.onPanel.withValues(alpha: .5)),
        const SizedBox(height: 12),
        if (hasClip || widget.r.thumb != null)
          SizedBox(
            height: 236,
            child: ClipRSuperellipse(borderRadius: BorderRadius.circular(30),
              child: Stack(fit: StackFit.expand, children: [
                if (hasClip && k == i) VideoBox(v!, content: content) else RecipeCover(widget.r, radius: 30),
                if (hasClip)
                  Positioned(
                    left: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      decoration: ShapeDecoration(color: Colors.black.withValues(alpha: .4), shape: const StadiumBorder()),
                      child: Row(children: [
                        const Ico(Icons.repeat_rounded, size: 14, color: Colors.white),
                        const SizedBox(width: 6),
                        Text('${hhmm(Duration(seconds: _range(k)!.$1.round()))} – ${hhmm(Duration(seconds: _range(k)!.$2.round()))}',
                            style: ts(12, w: FontWeight.w500, c: Colors.white, tab: true)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        if (note != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: ShapeDecoration(color: C.saffron.withValues(alpha: .16), shape: squircle(16)),
            child: Text('Last time you noted: "$note"', style: ts(14, c: C.onPanel)),
          ),
        ],
        if (used.isNotEmpty) ...[
          const SizedBox(height: 18),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final ing in used)
              Container(
                padding: const EdgeInsets.fromLTRB(4, 3, 12, 3),
                decoration: ShapeDecoration(color: C.onPanel.withValues(alpha: .08), shape: const StadiumBorder()),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Image.asset(Art.forIngredient(ing), width: 34, height: 34),
                  const SizedBox(width: 4),
                  Text(_qty(ing), style: ts(13, c: C.onPanel)),
                ]),
              ),
          ]),
        ],
        const SizedBox(height: 16),
        Text('${s['text']}', style: ts(28, c: C.onPanel, h: 1.25)),
        if (s['temp_c'] != null) ...[
          const SizedBox(height: 10),
          Text('${(s['temp_c'] as num).round()}°C${s['temp_original'] != null ? '  ·  ${s['temp_original']}' : ''}',
              style: ts(15, w: FontWeight.w500, c: C.saffron)),
        ],
        if (mins != null && mins > 0) ...[const SizedBox(height: 24), _timer(k, Duration(seconds: (mins * 60).round()))],
      ],
    );
  }

  String _qty(Map ing) {
    final q = ing['metric_qty'] as num?;
    final u = ing['metric_unit'] as String?;
    final n = q == null ? '' : (q == q.roundToDouble() ? '${q.round()}' : '$q');
    return [if (n.isNotEmpty) u == null || u == 'pcs' ? n : '$n $u', '${ing['name']}'].join(' ');
  }

  Widget _timer(int k, Duration full) {
    final running = timers.containsKey(k) && !paused.containsKey(k);
    final left = timers.containsKey(k) ? _left(k) : full;
    final prog = 1 - left.inMilliseconds / math.max(1, full.inMilliseconds);
    final done = timers.containsKey(k) && left == Duration.zero;
    return Row(children: [
      SizedBox(
        width: 112,
        height: 112,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: timers.containsKey(k) ? prog.clamp(0, 1) : 0,
              strokeWidth: 6,
              strokeCap: StrokeCap.round,
              color: C.saffron,
              backgroundColor: C.onPanel.withValues(alpha: .12),
            ),
          ),
          Text(hhmm(left), style: ts(26, w: FontWeight.w300, c: C.onPanel, tab: true)),
        ]),
      ),
      const SizedBox(width: 18),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(done ? 'Time!' : '${full.inMinutes} min timer', style: ts(15, w: FontWeight.w500, c: C.onPanel)),
          const SizedBox(height: 4),
          Text('Keeps running if you move on.', style: ts(13, c: C.onPanel.withValues(alpha: .55))),
          const SizedBox(height: 10),
          Row(children: [
            Pressable(
              onTap: () => setState(() {
                HapticFeedback.lightImpact();
                if (!timers.containsKey(k) || done) {
                  timers[k] = DateTime.now().add(full);
                  paused.remove(k);
                  rang.remove(k);
                  timersUsed++;
                  _arm(k);
                } else if (running) {
                  paused[k] = _left(k);
                  Native.cancel(_alarm(k));
                } else {
                  timers[k] = DateTime.now().add(paused.remove(k)!);
                  _arm(k);
                }
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: ShapeDecoration(color: C.onPanel, shape: StadiumBorder()),
                child: Text(!timers.containsKey(k) || done ? 'Start' : (running ? 'Pause' : 'Resume'), style: ts(14, w: FontWeight.w500, c: C.onCream)),
              ),
            ),
            if (timers.containsKey(k)) ...[
              const SizedBox(width: 8),
              Pressable(
                onTap: () => setState(() {
                  timers.remove(k);
                  paused.remove(k);
                  Native.cancel(_alarm(k));
                }),
                child: Text('Reset', style: ts(14, c: C.onPanel.withValues(alpha: .6))),
              ),
            ],
          ]),
        ]),
      ),
    ]);
  }
}

/// "How did it go?" — rating, make again, a note for next time, and use up the fresh stuff.
Future<bool?> showLogSheet(BuildContext context, SavedRecipe r, {CookEntry? entry}) =>
    showMiseSheet<bool>(context, top: 230, (ctx) => _LogSheet(r, entry));

class _LogSheet extends StatefulWidget {
  const _LogSheet(this.r, this.entry);
  final SavedRecipe r;
  final CookEntry? entry;
  @override
  State<_LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends State<_LogSheet> {
  late int rating = widget.entry?.rating ?? 0;
  late bool again = widget.entry?.again ?? false;
  late final note = TextEditingController(text: widget.entry?.note ?? '');
  bool useUp = true;
  bool leftovers = false;
  late String? photo = widget.entry?.photo;

  Future<void> _photo() async {
    final path = await app.newPhotoPath();
    try {
      if (await Native.takePhoto(path) && mounted) setState(() => photo = path);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final kb = keyboardInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 18, 22, 26 + kb),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.entry == null ? 'How did it go?' : 'Edit your note', style: ts(24, w: FontWeight.w500)),
        const SizedBox(height: 4),
        Text(widget.r.title, style: ts(14, c: C.ink2)),
        const SizedBox(height: 18),
        Row(children: [
          for (var k = 1; k <= 5; k++)
            Pressable(
              onTap: () => setState(() => rating = k),
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Ico(k <= rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 34, color: k <= rating ? C.saffron : C.line),
              ),
            ),
          const Spacer(),
          Chip2('Make again', on: again, onTap: () => setState(() => again = !again)),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Pressable(
            onTap: _photo,
            child: SizedBox(
              width: 64,
              height: 64,
              child: photo != null && File(photo!).existsSync()
                  ? ClipRSuperellipse(borderRadius: BorderRadius.circular(16),
                      child: Image.file(File(photo!), fit: BoxFit.cover, cacheWidth: 200),
                    )
                  : Hatch(radius: 16, child: Center(child: Ico(Icons.photo_camera_outlined, color: C.ink2))),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(photo == null ? 'Add a photo of how yours came out' : 'Tap to retake',
                style: ts(14, c: C.ink2)),
          ),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: ShapeDecoration(color: C.sunken, shape: squircle(16)),
          child: TextField(
            controller: note,
            style: ts(15),
            decoration: InputDecoration(border: InputBorder.none, hintText: 'A note for next time ("less salt")', hintStyle: ts(15, c: C.ink3)),
          ),
        ),
        if (widget.entry == null) ...[
          const SizedBox(height: 12),
          Pressable(
            onTap: () => setState(() => useUp = !useUp),
            child: Row(children: [
              Ico(useUp ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: useUp ? C.ink : C.ink3),
              const SizedBox(width: 10),
              Expanded(child: Text('Take the fresh things I used off my kitchen shelf', style: ts(14, c: C.ink2))),
            ]),
          ),
          const SizedBox(height: 10),
          Pressable(
            onTap: () => setState(() => leftovers = !leftovers),
            child: Row(children: [
              Ico(leftovers ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: leftovers ? C.ink : C.ink3),
              const SizedBox(width: 10),
              Expanded(child: Text('There\'s some left: put it on tomorrow\'s plan', style: ts(14, c: C.ink2))),
            ]),
          ),
        ],
        const Spacer(),
        SizedBox(
          width: double.infinity,
          child: BlackPill(widget.entry == null ? 'Save to my cook log' : 'Save', onTap: () {
            if (widget.entry != null) {
              widget.entry!
                ..rating = rating
                ..again = again
                ..note = note.text.trim()
                ..photo = photo;
              app.changed();
            } else {
              app.logCooked(widget.r.id, rating: rating, again: again, note: note.text.trim(), photo: photo);
              if (useUp) app.useUp(widget.r);
              if (leftovers) {
                final where = app.saveLeftovers(widget.r.id);
                toast(context, where == null ? 'Tomorrow is already full' : 'Leftovers set for tomorrow\'s ${where.$2}');
              }
            }
            HapticFeedback.mediumImpact();
            Navigator.of(context).pop(true);
          }),
        ),
      ]),
    );
  }
}
