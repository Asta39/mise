import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/oops.dart';
import '../data/app_state.dart';
import '../data/backup.dart';
import '../data/settings.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import '../extract/pipeline.dart' show SavedRecipe;
import 'grocery.dart' show toast;
import '../data/updater.dart';
import 'money.dart';
import 'wellness.dart';
import '../data/money.dart' show PeriodX, kesStr;
import '../wrapped/wrapped_data.dart';
import '../wrapped/wrapped_player.dart';

/// Groq key · backup & restore · storage · kitchen.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? keyStatus;
  bool testing = false, working = false;
  (int, int)? usage, cooked;
  String? folder;
  bool auto = false;
  int widgets = 0; // placed on the home screen
  int last = 0;

  @override
  void initState() {
    super.initState();
    _measure();
    _status();
    Native.widgetPlaced().then((n) => mounted ? setState(() => widgets = n) : null);
  }

  Future<void> _addWidget() async {
    app.pushWidget();
    final ok = await Native.widgetPin();
    if (!mounted) return;
    if (!ok) {
      toast(context, 'Your launcher can\'t add it from here. Long-press the home screen → Widgets → Mise.');
      return;
    }
    HapticFeedback.mediumImpact();
    // the launcher asks you to confirm; check again shortly after
    Future.delayed(const Duration(seconds: 4), () => Native.widgetPlaced().then((n) => mounted ? setState(() => widgets = n) : null));
  }

  Future<void> _status() async {
    final st = await Native.backupStatus();
    if (mounted) {
      setState(() {
        folder = st['folder'] as String?;
        auto = st['auto'] == true;
        last = (st['last'] as num?)?.toInt() ?? 0;
      });
    }
  }

  String get _lastLabel {
    if (last == 0) return 'No backup yet';
    final d = DateTime.fromMillisecondsSinceEpoch(last);
    final t = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final days = DateTime.now().difference(DateTime(d.year, d.month, d.day)).inDays;
    return 'Last backup ${days == 0 ? 'today' : days == 1 ? 'yesterday' : '${d.day}/${d.month}'} at $t';
  }

  Future<void> _pickFolder() async {
    final f = await Native.pickBackupFolder();
    if (f == null) return;
    await Native.setAutoBackup(true); // picking a folder turns daily backups on
    await _status();
    if (mounted) toast(context, 'Daily backups to $f');
  }

  Future<void> _measure() async {
    final u = await Backup.usage();
    final c = await Backup.cookedVideos();
    if (mounted) {
      setState(() {
        usage = u;
        cooked = c;
      });
    }
  }

  String get _masked {
    final k = Settings.key;
    if (k.isEmpty) return 'Not set';
    return '${k.substring(0, k.length.clamp(0, 4))}••••••${k.length > 4 ? k.substring(k.length - 4) : ''}';
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData('text/plain');
    final k = (d?.text ?? '').trim();
    if (!k.startsWith('gsk_')) {
      setState(() => keyStatus = 'Copy your key from console.groq.com first (it starts with gsk_).');
      return;
    }
    Settings.key = k;
    app.changed(); // home drops its 'paste your key' card
    await Clipboard.setData(const ClipboardData(text: '')); // don't leave it lying on the clipboard
    _test();
  }

  Future<void> _test() async {
    setState(() {
      testing = true;
      keyStatus = null;
    });
    try {
      final c = HttpClient();
      final req = await c.getUrl(Uri.parse('https://api.groq.com/openai/v1/models'));
      req.headers.set('Authorization', 'Bearer ${Settings.key}');
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      c.close();
      keyStatus = res.statusCode == 200 ? 'Working' : 'Groq said ${res.statusCode}: ${body.length > 80 ? body.substring(0, 80) : body}';
    } catch (e) {
      keyStatus = friendly(e).title;
    }
    if (mounted) setState(() => testing = false);
  }

  Future<void> _backup() async {
    setState(() => working = true);
    try {
      if (folder != null) {
        final name = await Native.backupToFolder();
        await _status();
        if (mounted) toast(context, 'Saved $name');
      } else {
        final f = await Backup.create(withVideos: Settings.backupVideos);
        await Native.shareFile(f.path, title: 'Save your Mise backup');
      }
    } on PlatformException catch (e) {
      if (mounted) toast(context, friendly(e.message ?? 'permission denied').line);
    } catch (e) {
      if (mounted) toast(context, 'Backup failed. ${friendly(e).body}');
    }
    if (mounted) setState(() => working = false);
  }

  Future<void> _restore() async {
    final ok = await _confirm('Restore a backup?',
        'Recipes you don\'t have are added. Your kitchen, plan, grocery list, cook log and collections are replaced by the backup\'s.');
    if (ok != true) return;
    final path = await Native.pickFile();
    if (path == null) return;
    setState(() => working = true);
    try {
      final n = await Backup.restore(path);
      if (mounted) toast(context, 'Restored · $n recipe${n == 1 ? '' : 's'} added');
    } on FormatException catch (e) {
      if (mounted) toast(context, e.message); // our own plain words ("That isn't a Mise backup")
    } catch (e) {
      if (mounted) toast(context, friendly(e).line);
    }
    if (mounted) setState(() => working = false);
    _measure();
  }

  Future<bool?> _confirm(String title, String body) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
          ],
        ),
      );

  Widget _section(String title, List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 26),
        Eyebrow(title),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      ]);

  SavedRecipe? _tonight() {
    for (var k = 0; k < 4; k++) {
      for (final s in slots) {
        final m = app.meal(today().add(Duration(days: k)), s);
        if (m != null && app.recipe(m.recipeId) != null) return app.recipe(m.recipeId);
      }
    }
    return app.recipes.isEmpty ? null : app.deck('Tonight').firstOrNull;
  }

  /// Version, status, the one button that fits the moment, and the auto switch.
  Widget _updates(UpState u) {
    final r = u.release;
    final mb = r == null ? '' : ' · ${(r.size / 1e6).round()} MB';
    final (String line, String? btn, VoidCallback? go) = switch (u.stage) {
      UpStage.checking => ('Checking GitHub…', null, null),
      UpStage.latest => ('You have the latest version.', 'Check again', () => Updater.check()),
      UpStage.available => ('Mise ${r!.version} is out$mb.', 'Download', Updater.download),
      UpStage.downloading => ('Downloading ${r!.version}… ${(u.progress * 100).round()}%', null, null),
      UpStage.ready => (u.message ?? 'Mise ${r!.version} is downloaded and checked.', 'Install now', Updater.install),
      UpStage.installing => (Updater.silent ? 'Installing… Mise will restart.' : 'Installing… confirm on the next screen.', null, null),
      UpStage.failed => (u.message ?? 'Something went wrong.', 'Try again', r != null && u.message != null && u.message!.contains('download') ? Updater.download : () => Updater.check()),
      UpStage.idle => ('', 'Check for updates', () => Updater.check()),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Mise ${Updater.current.isEmpty ? '' : Updater.current}', style: ts(15.5, w: FontWeight.w500)),
            if (line.isNotEmpty) Text(line, style: ts(13, c: C.ink2, h: 1.35)),
          ]),
        ),
        const SizedBox(width: 10),
        if (btn != null) _btn(btn, go, dark: u.stage == UpStage.available || u.stage == UpStage.ready),
        if (u.stage == UpStage.checking || u.stage == UpStage.installing)
          SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: C.ink2)),
      ]),
      if (u.stage == UpStage.downloading) ...[
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: u.progress, minHeight: 7, backgroundColor: C.sunken, color: C.ink),
        ),
      ],
      if (r != null && r.notes.trim().isNotEmpty && (u.stage == UpStage.available || u.stage == UpStage.ready)) ...[
        const SizedBox(height: 10),
        Text(r.notes.trim().split('\n').where((l) => l.trim().startsWith('-')).take(4).map((l) => l.trim()).join('\n'),
            style: ts(13, c: C.ink2, h: 1.45)),
      ],
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Update automatically', style: ts(15, w: FontWeight.w500)),
            Text(
              Updater.silent
                  ? 'Downloads on Wi-Fi and installs when you leave the app.'
                  : 'Downloads on Wi-Fi. Android asks you to confirm the first install; after that, updates install by themselves.',
              style: ts(12.5, c: C.ink2, h: 1.35),
            ),
          ]),
        ),
        Switch(
          value: Settings.autoUpdate,
          activeThumbColor: C.onInk,
          activeTrackColor: C.ink,
          onChanged: (v) {
            HapticFeedback.selectionClick();
            setState(() => Settings.autoUpdate = v);
            if (v) Updater.auto();
          },
        ),
      ]),
    ]);
  }

  static const _cam = DecoratedBox(
    decoration: BoxDecoration(color: Color(0xF2FFFFFF), shape: BoxShape.circle),
    child: SizedBox.square(dimension: 34, child: Icon(Icons.photo_camera_rounded, size: 18, color: Color(0xFF141414))),
  );

  Widget _widgetMeal() {
    final now = DateTime.now();
    final slot = now.hour * 60 + now.minute < 630 ? 'breakfast' : now.hour * 60 + now.minute < 870 ? 'lunch' : 'dinner';
    final m = app.meal(today(), slot);
    final r = (m == null ? null : app.recipe(m.recipeId)) ?? _tonight();
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(26),
      child: Stack(fit: StackFit.expand, children: [
        RecipeCover(r, radius: 0, cache: 400),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x14000000), Color(0xC0000000)]),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 10,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${slot.toUpperCase()} · ${m?.eatAt ?? defaultEat[slot]}', style: ts(9.5, w: FontWeight.w700, c: const Color(0xCCFFFFFF), ls: .1)),
            Text(r?.title ?? 'Open Mise', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13.5, w: FontWeight.w500, c: Colors.white, h: 1.15)),
          ]),
        ),
        const Positioned(right: 8, top: 8, child: _cam),
      ]),
    );
  }

  Widget _widgetIdeas() {
    final ideas = app.deck('Tonight').where((r) => r.thumb != null).take(4).toList();
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: ShapeDecoration(
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xFFFAEDB4), Color(0xFFF6E7A1), Color(0xFFEBD98A)]),
        shape: squircle(26),
      ),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text('IDEAS FOR DINNER', style: ts(9, w: FontWeight.w700, c: const Color(0xB3141414), ls: .1))),
          Transform.scale(scale: .85, child: _cam),
        ]),
        const SizedBox(height: 6),
        Expanded(
          child: GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [for (var k = 0; k < 4; k++) RecipeCover(k < ideas.length ? ideas[k] : null, radius: 12, cache: 200)],
          ),
        ),
      ]),
    );
  }

  Widget _btn(String t, VoidCallback? onTap, {bool dark = false}) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: ShapeDecoration(color: dark ? C.ink : C.sunken, shape: const StadiumBorder()),
          child: Text(t, style: ts(14, w: FontWeight.w500, c: dark ? C.onInk : C.ink)),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: C.canvas,
        body: PhoneCanvas(
          child: Stack(children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 52, 20, 60),
              children: [
                Align(alignment: Alignment.centerLeft, child: IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop())),
                Text('Settings', style: ts(36, w: FontWeight.w300, ls: -.015)),
                _section('Appearance', [
                  Seg(
                    items: const ['Phone', 'Light', 'Dark'],
                    index: const ['system', 'light', 'dark'].indexOf(MiseTheme.mode.value).clamp(0, 2),
                    onChanged: (k) {
                      HapticFeedback.selectionClick();
                      setState(() => MiseTheme.mode.value = const ['system', 'light', 'dark'][k]);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text('Phone follows your phone\'s dark mode.', style: ts(13, c: C.ink2)),
                  const SizedBox(height: 16),
                  Text('Tab bar', style: ts(14, w: FontWeight.w500)),
                  const SizedBox(height: 8),
                  Seg(
                    items: const ['Enamel', 'Liquid glass'],
                    index: Settings.glass.value ? 1 : 0,
                    onChanged: (k) {
                      HapticFeedback.selectionClick();
                      setState(() => Settings.setGlass(k == 1));
                    },
                  ),
                  const SizedBox(height: 8),
                  Text('Enamel scrolls smoothest. Liquid glass bends the page behind it, but uses more power and can stutter on fast scrolls.',
                      style: ts(13, c: C.ink2, h: 1.4)),
                ]),
                _section('Home-screen widget', [
                  // live previews: the meal of the moment, and ideas when nothing's planned
                  Row(children: [
                    Expanded(child: AspectRatio(aspectRatio: 1, child: _widgetMeal())),
                    const SizedBox(width: 12),
                    Expanded(child: AspectRatio(aspectRatio: 1, child: _widgetIdeas())),
                  ]),
                  const SizedBox(height: 10),
                  Text(widgets > 0
                          ? 'On your home screen. Breakfast in the morning, lunch at midday, dinner after that. The camera snaps what you ate.'
                          : 'Your next meal on your home screen: breakfast in the morning, lunch at midday, dinner after that. Tap it for the recipe, or the camera to snap what you ate.',
                      style: ts(13, c: C.ink2, h: 1.4)),
                  const SizedBox(height: 12),
                  _btn(widgets > 0 ? 'Add another' : 'Add to home screen', _addWidget, dark: widgets == 0),
                ]),
                _section('Morning nudge', [
                  Text('At 8am, if something in your kitchen is about to turn, Mise tells you and suggests a recipe that uses it.',
                      style: ts(13, c: C.ink2, h: 1.4)),
                  const SizedBox(height: 12),
                  _btn(Settings.nudge ? 'On · tap to turn off' : 'Off · tap to turn on', () {
                    setState(() => Settings.nudge = !Settings.nudge);
                    app.scheduleNudge();
                  }, dark: Settings.nudge),
                ]),
                _section('Wrapped', [
                  Text('Your week drops Sunday 18:00, your year on 1 December. Play the full thing on a made-up kitchen (nothing is saved):',
                      style: ts(13, c: C.ink2, h: 1.4)),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _btn('Sample week', () => openWrapped(context, Period.week(DateTime.now()), sample: true), dark: true),
                    _btn('Sample year', () => openWrapped(context, Period.year(DateTime.now().year), sample: true)),
                  ]),
                ]),
                _section('Groq key', [
                  Text(_masked, style: ts(18, w: FontWeight.w500, tab: true)),
                  const SizedBox(height: 4),
                  Text(
                    'Mise uses your free Groq key to read videos and answer Ask Mise. It stays in Mise\'s private storage on this phone.',
                    style: ts(13, c: C.ink2, h: 1.4),
                  ),
                  if (keyStatus != null || testing) ...[
                    const SizedBox(height: 8),
                    Text(testing ? 'Testing…' : keyStatus!, style: ts(13, w: FontWeight.w500, c: keyStatus == 'Working' ? C.success : C.ink)),
                  ],
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _btn('Paste key', _paste, dark: true),
                    if (Settings.key.isNotEmpty) _btn('Test', _test),
                    if (Settings.key.isNotEmpty)
                      _btn('Remove', () async {
                        if (await _confirm('Remove the key?', 'Imports and Ask Mise stop working until you paste one again.') == true) {
                          setState(() {
                            Settings.key = '';
                            app.changed();
                            keyStatus = null;
                          });
                        }
                      }),
                  ]),
                ]),
                _section('Backup', [
                  Text('Everything in one file: recipes, your photos, kitchen, plans, grocery, cook log.', style: ts(14, c: C.ink2, h: 1.4)),
                  const SizedBox(height: 14),
                  Pressable(
                    onTap: _pickFolder,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                      decoration: ShapeDecoration(color: C.sunken, shape: squircle(16)),
                      child: Row(children: [
                        const Ico(Icons.folder_outlined, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(folder ?? 'Choose a backup folder', style: ts(15, w: FontWeight.w500)),
                            Text(folder == null ? 'Downloads, an SD card or a Google Drive folder' : 'Tap to change', style: ts(12.5, c: C.ink2)),
                          ]),
                        ),
                        Ico(Icons.chevron_right_rounded, color: C.ink3),
                      ]),
                    ),
                  ),
                  if (folder != null) ...[
                    const SizedBox(height: 10),
                    Pressable(
                      onTap: () async {
                        await Native.setAutoBackup(!auto);
                        await _status();
                      },
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Back up every day', style: ts(15, w: FontWeight.w500)),
                            Text('${_lastLabel} · keeps the last 7', style: ts(12.5, c: C.ink2)),
                          ]),
                        ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 50,
                          height: 30,
                          padding: const EdgeInsets.all(3),
                          alignment: auto ? Alignment.centerRight : Alignment.centerLeft,
                          decoration: ShapeDecoration(color: auto ? C.ink : C.line, shape: const StadiumBorder()),
                          child: Container(width: 24, height: 24, decoration: BoxDecoration(color: C.surface, shape: BoxShape.circle)),
                        ),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Pressable(
                    onTap: () => setState(() => Settings.backupVideos = !Settings.backupVideos),
                    child: Row(children: [
                      Ico(Settings.backupVideos ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                          color: Settings.backupVideos ? C.ink : C.ink3),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Include videos${usage == null ? '' : ' (+${mb(usage!.$1)})'}', style: ts(14)),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _btn(working ? 'Working…' : 'Back up now', working ? null : _backup, dark: true),
                    _btn('Restore', working ? null : _restore),
                  ]),
                  if (folder == null) ...[
                    const SizedBox(height: 8),
                    Text('No folder yet: Back up now opens the share sheet instead.', style: ts(12.5, c: C.ink3)),
                  ],
                ]),
                _section('Updates', [ValueListenableBuilder<UpState>(valueListenable: Updater.state, builder: (_, u, _) => _updates(u))]),
                _section('Storage', [
                  Text(usage == null ? 'Measuring…' : '${mb(usage!.$1 + usage!.$2)} used', style: ts(18, w: FontWeight.w500)),
                  if (usage != null) Text('${mb(usage!.$1)} of it is saved videos', style: ts(13, c: C.ink2)),
                  if (cooked != null && cooked!.$1 > 0) ...[
                    const SizedBox(height: 12),
                    _btn('Remove videos of ${cooked!.$1} cooked recipe${cooked!.$1 == 1 ? '' : 's'} (${mb(cooked!.$2)})', () async {
                      if (await _confirm('Remove those videos?',
                              'The recipe cards, photos and notes stay. Step clips in cook mode go with the videos. This can\'t be undone.') ==
                          true) {
                        await Backup.deleteCookedVideos();
                        _measure();
                      }
                    }),
                  ],
                ]),
                _section('Money and wellness', [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Food budget', style: ts(15.5, w: FontWeight.w500)),
                        Text(app.budgetKes == null ? 'Not set' : 'KES ${kesStr(app.budgetKes!)} ${app.budgetPeriod.per}', style: ts(13, c: C.ink2)),
                      ]),
                    ),
                    _btn(app.budgetKes == null ? 'Set' : 'Change', () async {
                      await budgetSheet(context);
                      if (mounted) setState(() {});
                    }),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('About you', style: ts(15.5, w: FontWeight.w500)),
                        Text(app.body == null ? 'Sets your daily targets' : '${app.body!.age} yrs · ${app.body!.heightCm.round()} cm · ${app.body!.weightKg} kg',
                            style: ts(13, c: C.ink2)),
                      ]),
                    ),
                    _btn(app.body == null ? 'Set up' : 'Edit', () async {
                      await bodySheet(context);
                      if (mounted) setState(() {});
                    }),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: _btn('Open Money', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MoneyScreen())))),
                    const SizedBox(width: 8),
                    Expanded(child: _btn('Open Wellness', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WellnessScreen())))),
                  ]),
                ]),
                _section('Kitchen', [
                  Text('Start the shelf again from the 16 basics.', style: ts(14, c: C.ink2)),
                  const SizedBox(height: 12),
                  _btn('Reset kitchen', () async {
                    if (await _confirm('Reset your kitchen?', 'Everything on the shelf goes back to the starter basics.') == true) {
                      app.resetKitchen();
                      if (mounted) toast(context, 'Kitchen reset');
                    }
                  }),
                ]),
                const SizedBox(height: 26),
                Pressable(
                  onTap: () => Navigator.of(context).pushNamed('/moments'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(children: [
                      Expanded(child: Text('Signature moments (prototype)', style: ts(15, w: FontWeight.w500, c: C.ink2))),
                      Ico(Icons.arrow_forward_rounded, size: 20, color: C.ink2),
                    ]),
                  ),
                ),
              ],
            ),
            const StatusScrim(),
          ]),
        ),
      );
}
