import 'package:flutter/material.dart';

import '../ui/oops.dart';
import 'settings_screen.dart';
import '../data/app_state.dart';
import '../extract/pipeline.dart';
import '../ui/kit.dart';
import '../theme.dart';
import '../ui/import_bowls.dart';
import '../widgets.dart';
import 'recipe_screen.dart';

/// Live import: four stages with what each one found and how long it took.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, required this.url, this.images});
  final String url;
  final List<String>? images;
  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  late Importer imp;
  final total = Stopwatch();

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start({bool fresh = false}) {
    imp = fresh ? app.retryImport(imp) : app.startImport(widget.url, images: widget.images); // keeps running if you leave
    imp.state.addListener(_onState);
    total
      ..reset()
      ..start();
    setState(() {});
  }

  void _onState() {
    final s = imp.state.value;
    if (s.stage == Stage.done && s.card != null && s.dir != null) {
      total.stop();
      Future.delayed(const Duration(milliseconds: 700), () async {
        if (!mounted) return;
        final saved = (await Store.all()).firstWhere((r) => r.dir == s.dir);
        if (!mounted) return;
        // looks like one you already have? ask before keeping two
        final twin = app.recipes.where((r) => r.id != saved.id && titleLikeness(r.title, saved.title) >= .75).firstOrNull;
        if (twin != null) {
          final pick = await _twinSheet(saved, twin);
          if (!mounted) return;
          if (pick == 'new') {
            await app.deleteRecipe(saved.id);
            if (!mounted) return;
            Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RecipeScreen(twin)));
            return;
          }
          if (pick == 'old') await app.deleteRecipe(twin.id);
          if (!mounted) return;
        }
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RecipeScreen(app.recipe(saved.id) ?? saved)));
      });
    }
    if (s.error != null) total.stop();
  }

  Future<String?> _twinSheet(SavedRecipe fresh, SavedRecipe old) => showMiseSheet<String>(context, top: 380, (ctx) {
        Widget side(String label, SavedRecipe r) => Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AspectRatio(aspectRatio: 1, child: RecipeCover(r, radius: 20, cache: 360)),
                const SizedBox(height: 8),
                Eyebrow(label),
                Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, w: FontWeight.w500, h: 1.2)),
                Text('${r.ingredients.length} ingredients · ${r.steps.length} steps', style: ts(12, c: C.ink3)),
              ]),
            );
        Widget btn(String t, String v, {bool dark = false}) => Pressable(
              onTap: () => Navigator.of(ctx).pop(v),
              child: Container(
                height: 50,
                margin: const EdgeInsets.only(top: 8),
                alignment: Alignment.center,
                decoration: ShapeDecoration(color: dark ? C.ink : C.sunken, shape: const StadiumBorder()),
                child: Text(t, style: ts(15, w: FontWeight.w500, c: dark ? C.onInk : C.ink)),
              ),
            );
        return Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Looks like one you have', style: ts(24, w: FontWeight.w400)),
            Text('Keep whichever is better, or both.', style: ts(14, c: C.ink2)),
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [side('Just saved', fresh), const SizedBox(width: 12), side('Already saved', old)]),
            const Spacer(),
            btn('Keep both', 'both', dark: true),
            btn('Keep only the new one', 'old'),
            btn('Keep only the one I had', 'new'),
          ]),
        );
      });

  @override
  void dispose() {
    imp.state.removeListener(_onState);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(resizeToAvoidBottomInset: false, 
        body: PhoneCanvas(
          child: ValueListenableBuilder<ImportState>(
            valueListenable: imp.state,
            builder: (context, s, _) {
              final stages = widget.images != null
                  ? const [Stage.look, Stage.write]
                  : s.web
                      ? const [Stage.fetch, Stage.write]
                      : Stage.values.where((v) => v != Stage.done).toList();
              final at = s.stage == Stage.done ? stages.length : stages.indexOf(s.stage).clamp(0, stages.length - 1);
              return Stack(children: [
                ListView(
              padding: const EdgeInsets.fromLTRB(20, 56, 20, 40),
              children: [
                Align(alignment: Alignment.centerLeft, child: IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop())),
                const SizedBox(height: 12),
                Text(s.error != null ? 'Not saved yet' : s.stage == Stage.done ? (s.already ? 'Already saved' : 'Got it') : 'Saving recipe…',
                    style: ts(34, w: FontWeight.w300, ls: -.01)),
                const SizedBox(height: 8),
                Text(widget.images != null ? '${widget.images!.length} image${widget.images!.length == 1 ? '' : 's'} shared' : widget.url, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13, c: C.ink3)),
                const SizedBox(height: 18),
                ImportBowls(count: stages.length, current: at, done: s.stage == Stage.done, failed: s.error != null),
                const SizedBox(height: 22),
                for (final st in stages) _row(s, st),
                if (s.waiting != null && s.error == null) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Ico(Icons.hourglass_top_rounded, size: Sz.hint, color: C.saffron),
                    const SizedBox(width: 8),
                    Text(s.waiting!, style: ts(13, c: C.ink2)),
                  ]),
                ],
                if (s.error != null) ...[
                  const SizedBox(height: 20),
                  OopsCard(
                    friendly(s.error),
                    onRetry: () => _start(fresh: true),
                    onSettings: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
                  ),
                ],
                const SizedBox(height: 16),
                Center(
                  child: StreamBuilder(
                    stream: Stream.periodic(const Duration(milliseconds: 200)),
                    builder: (_, __) => Text('${(total.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
                        style: ts(13, c: C.ink3, tab: true)),
                  ),
                ),
              ]),
                const StatusScrim(),
              ]);
            },
          ),
        ),
      );

  Widget _row(ImportState s, Stage st) {
    final idx = Stage.values.indexOf(st), cur = Stage.values.indexOf(s.stage);
    final done = idx < cur;
    final active = idx == cur && s.error == null;
    final failed = idx == cur && s.error != null;
    final secs = s.seconds[st];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 28,
          height: 24,
          child: Center(
            child: done
                ? const Ico(Icons.check_rounded, size: 22)
                : failed
                    ? const Ico(Icons.close_rounded, size: 22)
                    : active
                        ? SizedBox.square(
                            dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: C.saffron))
                        : Ico(Icons.circle_outlined, size: 14, color: C.line),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.images != null && st == Stage.look ? 'Reading your photos' : s.web && st == Stage.fetch ? 'Reading the page' : stageLabels[st]!, style: ts(17, w: active ? FontWeight.w500 : FontWeight.w400, c: done || active ? C.ink : C.ink3)),
            if (s.notes[st] != null) Text(s.notes[st]!, style: ts(13, c: C.ink2)),
          ]),
        ),
        if (secs != null) Text('${secs.toStringAsFixed(1)} s', style: ts(13, c: C.ink3, tab: true)),
      ]),
    );
  }
}
