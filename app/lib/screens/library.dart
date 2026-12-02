import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import 'recipe_screen.dart';
import 'shell.dart';
import 'grocery.dart' show toast;
import '../wrapped/wrapped_insights.dart' show TickGauge;

/// Every saved recipe as 4:5 covers with the signature ingredient on the corner.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.inTab = false, this.untriedOnly = false});
  final bool inTab;
  final bool untriedOnly;
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late String filter = widget.untriedOnly ? 'Untried' : 'All'; // a collection name, or All
  String q = '';
  int sort = 0; // 0 recent, 1 most cooked, 2 quickest
  static const _sorts = ['Recent', 'Most cooked', 'Quickest'];

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        var list = app.recipes;
        final smart = {for (final c in app.smartCollections) c.$1: c.$2};
        if (smart.containsKey(filter)) {
          list = smart[filter]!;
        } else if (app.collections.containsKey(filter)) {
          list = app.inCollection(filter);
        }
        if (q.trim().isNotEmpty) {
          final n = q.trim().toLowerCase();
          // title, creator, cuisine or any ingredient ("sukuma", "chicken")
          list = list.where((r) {
            final hay = [r.title, '${r.card['cuisine'] ?? ''}', '${r.meta?['uploader'] ?? ''}',
              ...r.ingredients.map((i) => '${i['name']} ${i['original_name']}')].join(' ').toLowerCase();
            return hay.contains(n);
          }).toList();
        }
        final cookedN = {for (final c in app.log) c.recipeId: 0};
        for (final c in app.log) {
          cookedN[c.recipeId] = cookedN[c.recipeId]! + 1;
        }
        list = [...list];
        switch (sort) {
          case 1:
            list.sort((a, b) => (cookedN[b.id] ?? 0).compareTo(cookedN[a.id] ?? 0));
          case 2:
            list.sort((a, b) => (a.minutes ?? 999).compareTo(b.minutes ?? 999));
          default:
            list.sort((a, b) => b.saved.compareTo(a.saved));
        }
        final glance = filter == 'All' && q.trim().isEmpty && app.recipes.length >= 2;
        return PhoneCanvas(
          child: Stack(children: [
            CustomScrollView(slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(20, widget.inTab ? 70 : 56, 20, 0),
                sliver: SliverList.list(children: [
                  if (!widget.inTab) Align(alignment: Alignment.centerLeft, child: IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop())),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${list.length} recipe${list.length == 1 ? '' : 's'}', style: ts(13, c: C.ink3)),
                        Text(filter == 'All' ? 'Library' : filter, style: ts(38, w: FontWeight.w300, ls: -.02, h: 1.05)),
                      ]),
                    ),
                    Pressable(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => sort = (sort + 1) % 3);
                      },
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
                        decoration: ShapeDecoration(shape: StadiumBorder(side: BorderSide(color: C.line, width: 1.2))),
                        child: Row(children: [
                          Text(_sorts[sort], style: ts(13.5, w: FontWeight.w500)),
                          const SizedBox(width: 6),
                          Ico(Icons.swap_vert_rounded, size: 18, color: C.ink2),
                          const SizedBox(width: 6),
                        ]),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  if (glance) ...[_Glance(cookedN), const SizedBox(height: 16)],
                  Container(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: ShapeDecoration(color: C.sunken, shape: squircle(15)),
                    child: Row(children: [
                      Ico(Icons.search_rounded, size: 18, color: C.ink3),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          style: ts(15),
                          onChanged: (v) => setState(() => q = v),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Search recipes or an ingredient',
                            hintStyle: ts(15, c: C.ink3),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 108,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      _Folder('All', app.recipes, on: filter == 'All', onTap: () => setState(() => filter = 'All')),
                      for (final c in app.collections.entries)
                        _Folder(c.key, app.inCollection(c.key), mine: true, on: filter == c.key,
                            onTap: () => setState(() => filter = c.key),
                            onLongPress: () => _folderMenu(c.key)),
                      for (final c in app.smartCollections)
                        _Folder(c.$1, c.$2, on: filter == c.$1, onTap: () => setState(() => filter = c.$1)),
                      _NewFolder(onTap: () => newCollectionSheet(context)),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Column(children: [
                        Image.asset('assets/ing/prep_bowl.webp', width: 140),
                        const SizedBox(height: 12),
                        Text('Nothing here yet', style: ts(18, w: FontWeight.w500)),
                        const SizedBox(height: 4),
                        Text('Tap + or share a video to Mise.', style: ts(14, c: C.ink2)),
                        const SizedBox(height: 18),
                        BlackPill('Paste a link', icon: Icons.content_paste_rounded, onTap: () => pasteAndImport(context)),
                      ]),
                    ),
                ]),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 150),
                // staggered masonry: tall and square covers alternate down each column
                sliver: SliverToBoxAdapter(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var col = 0; col < 2; col++) ...[
                      if (col == 1) const SizedBox(width: 12),
                      Expanded(
                        child: Column(children: [
                          for (var i = col; i < list.length; i += 2)
                            _Appear(
                              key: ValueKey('${list[i].id}$sort$filter'),
                              delay: i * 55,
                              child: RepaintBoundary(child: RecipeCard(list[i], tall: (i ~/ 2).isEven == (col == 0), cooked: cookedN[list[i].id] ?? 0)),
                            ),
                        ]),
                      ),
                    ],
                  ]),
                ),
              ),
            ]),
            const StatusScrim(),
          ]),
        );
      },
    );
    return widget.inTab ? body : Scaffold(resizeToAvoidBottomInset: false, backgroundColor: C.canvas, body: body);
  }
}

List<Color> get _pastels => [C.butter, C.peach, C.powder, C.dhania, C.lilac];

extension on _LibraryScreenState {
  /// Long-press a folder: rename, move it along the row, or delete it.
  Future<void> _folderMenu(String name) async {
    HapticFeedback.mediumImpact();
    final keys = app.collections.keys.toList();
    final i = keys.indexOf(name);
    final pick = await showMiseSheet<String>(context, top: 520, (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: ts(24, w: FontWeight.w400)),
            Text('${app.inCollection(name).length} recipes', style: ts(14, c: C.ink2)),
            const SizedBox(height: 14),
            for (final (k, label, icon, on) in [
              ('rename', 'Rename', Icons.edit_outlined, true),
              ('left', 'Move left', Icons.arrow_back_rounded, i > 0),
              ('right', 'Move right', Icons.arrow_forward_rounded, i < keys.length - 1),
              ('delete', 'Delete collection', Icons.delete_outline_rounded, true),
            ])
              if (on)
                Pressable(
                  onTap: () => Navigator.of(ctx).pop(k),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(children: [
                      Ico(icon, color: k == 'delete' ? C.ink2 : C.ink),
                      const SizedBox(width: 14),
                      Text(label, style: ts(16.5, c: k == 'delete' ? C.ink2 : C.ink)),
                    ]),
                  ),
                ),
          ]),
        ));
    if (!mounted) return;
    switch (pick) {
      case 'rename':
        final c = TextEditingController(text: name);
        final to = await showMiseSheet<String>(context, top: 520, (ctx) => Padding(
              padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Rename', style: ts(22, w: FontWeight.w500)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: ShapeDecoration(color: C.sunken, shape: squircle(16)),
                  child: TextField(
                    controller: c,
                    autofocus: true,
                    style: ts(16),
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(border: InputBorder.none),
                    onSubmitted: (v) => Navigator.of(ctx).pop(v),
                  ),
                ),
                const Spacer(),
                SizedBox(width: double.infinity, child: BlackPill('Save', onTap: () => Navigator.of(ctx).pop(c.text))),
              ]),
            ));
        if (to == null || !mounted) return;
        if (!app.renameCollection(name, to)) {
          toast(context, 'There\'s already a collection called "${to.trim()}"');
        } else if (filter == name) {
          // ignore: invalid_use_of_protected_member
          setState(() => filter = to.trim());
        }
      case 'left':
        app.moveCollection(name, -1);
      case 'right':
        app.moveCollection(name, 1);
      case 'delete':
        _deleteCollection(name);
    }
  }

  Future<void> _deleteCollection(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "$name"?'),
        content: const Text('Only the collection goes. The recipes stay in your library.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      app.deleteCollection(name);
      // ignore: invalid_use_of_protected_member
      setState(() => filter = 'All');
    }
  }
}

/// A pastel folder: up to three tiny covers fanned on top, name and count below.
class _Folder extends StatelessWidget {
  const _Folder(this.name, this.list, {required this.on, required this.onTap, this.mine = false, this.onLongPress});
  final String name;
  final List<SavedRecipe> list;
  final bool on, mine;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 124,
          margin: const EdgeInsets.only(right: 10),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: ShapeDecoration(color: on ? C.ink : _pastels[name.hashCode.abs() % _pastels.length], shape: squircle(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              height: 40,
              child: Stack(children: [
                for (var k = 0; k < list.length.clamp(0, 3); k++)
                  Positioned(
                    left: k * 20.0,
                    child: Container(
                      width: 36,
                      height: 40,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? C.ink : Colors.white, width: 2)),
                      child: RecipeCover(list[k], radius: 8, cache: 120),
                    ),
                  ),
                if (list.isEmpty) Ico(mine ? Icons.folder_outlined : Icons.auto_awesome_outlined, color: on ? C.onInk : C.ink2),
              ]),
            ),
            const Spacer(),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500, c: on ? C.onInk : C.ink)),
            Text('${list.length}', style: ts(12, c: on ? C.onInk.withValues(alpha: .6) : C.ink2)),
          ]),
        ),
      );
}

class _NewFolder extends StatelessWidget {
  const _NewFolder({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: SizedBox(
          width: 108,
          child: Hatch(
            radius: 22,
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Ico(Icons.add_rounded, color: C.ink2),
                const SizedBox(height: 4),
                Text('New\ncollection', textAlign: TextAlign.center, style: ts(12.5, c: C.ink2, h: 1.2)),
              ]),
            ),
          ),
        ),
      );
}

/// Name a new collection (optionally putting a recipe straight into it).
Future<void> newCollectionSheet(BuildContext context, {String? recipeId}) {
  final c = TextEditingController();
  return showMiseSheet(context, top: 520, (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('New collection', style: ts(22, w: FontWeight.w500)),
          const SizedBox(height: 4),
          Text('e.g. Weeknights, For guests, Ugali sides', style: ts(14, c: C.ink2)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: ShapeDecoration(color: C.sunken, shape: squircle(16)),
            child: TextField(
              controller: c,
              autofocus: true,
              style: ts(16),
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(border: InputBorder.none, hintText: 'Name', hintStyle: ts(16, c: C.ink3)),
              onSubmitted: (_) {
                app.createCollection(c.text, withRecipe: recipeId);
                Navigator.of(ctx).pop();
              },
            ),
          ),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            child: BlackPill('Create', onTap: () {
              app.createCollection(c.text, withRecipe: recipeId);
              Navigator.of(ctx).pop();
            }),
          ),
        ]),
      ));
}

/// Put a recipe in (or take it out of) your collections.
Future<void> collectionsSheet(BuildContext context, SavedRecipe r) => showMiseSheet(context, top: 380, (ctx) => ListenableBuilder(
      listenable: app,
      builder: (ctx, _) => ListView(padding: const EdgeInsets.fromLTRB(22, 18, 22, 30), children: [
        Text('Save to collection', style: ts(22, w: FontWeight.w500)),
        const SizedBox(height: 12),
        for (final name in app.collections.keys)
          Pressable(
            onTap: () {
              HapticFeedback.selectionClick();
              app.toggleInCollection(name, r.id);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(children: [
                Ico((app.collections[name] ?? const []).contains(r.id) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    color: (app.collections[name] ?? const []).contains(r.id) ? C.ink : C.line),
                const SizedBox(width: 12),
                Expanded(child: Text(name, style: ts(16))),
                Text('${app.inCollection(name).length}', style: ts(14, c: C.ink3)),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        Pressable(
          onTap: () {
            Navigator.of(ctx).pop();
            newCollectionSheet(context, recipeId: r.id);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              const Ico(Icons.add_rounded),
              const SizedBox(width: 12),
              Text('New collection', style: ts(16, w: FontWeight.w500)),
            ]),
          ),
        ),
      ]),
    ));

IconData _sourceIcon(String? key) => switch ((key ?? '').toLowerCase()) {
      final k when k.contains('tiktok') => Icons.music_note_rounded,
      final k when k.contains('insta') => Icons.camera_alt_outlined,
      final k when k.contains('youtube') => Icons.play_arrow_rounded,
      'photo' || 'cooked photo' => Icons.photo_outlined,
      'mise idea' => Icons.auto_awesome_outlined,
      _ => Icons.language_rounded,
    };

/// Ask, then delete a recipe everywhere. True if it was deleted.
Future<bool> confirmDeleteRecipe(BuildContext context, SavedRecipe r) async {
  HapticFeedback.mediumImpact();
  final cooked = app.log.where((c) => c.recipeId == r.id).length;
  final ok = await showMiseSheet<bool>(context, top: 520, (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(width: 64, height: 80, child: RecipeCover(r, radius: 16, cache: 200)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Delete this recipe?', style: ts(22, w: FontWeight.w500)),
                Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14, c: C.ink2)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Text(
            'It comes out of your library, plan, grocery list and collections, with its saved video.'
            '${cooked > 0 ? ' Its $cooked cook log entr${cooked == 1 ? 'y goes' : 'ies go'} too.' : ''} This can\'t be undone.',
            style: ts(14.5, c: C.ink2, h: 1.4),
          ),
          const Spacer(),
          Row(children: [
            Expanded(child: BlackPill('Delete', icon: Icons.delete_outline_rounded, onTap: () => Navigator.of(ctx).pop(true))),
            const SizedBox(width: 10),
            Pressable(
              onTap: () => Navigator.of(ctx).pop(false),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16), child: Text('Keep', style: ts(16, w: FontWeight.w500))),
            ),
          ]),
        ]),
      ));
  if (ok != true) return false;
  await app.deleteRecipe(r.id);
  if (context.mounted) toast(context, 'Deleted');
  return true;
}

class RecipeCard extends StatelessWidget {
  const RecipeCard(this.r, {super.key, this.tall = true, this.cooked = 0});
  final SavedRecipe r;
  final bool tall;
  final int cooked;
  @override
  Widget build(BuildContext context) {
    final (h, n) = app.haveCount(r);
    final src = r.meta?['extractor_key'] as String?;
    return Pressable(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(r))),
      onLongPress: () => confirmDeleteRecipe(context, r),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: tall ? 4 / 5.2 : 1,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(child: RecipeCover(r, radius: 26, cache: 440)),
              // source + time, frosted
              Positioned(
                left: 8,
                top: 8,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: SizedBox(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
                      color: Colors.white.withValues(alpha: .82), // solid: a live blur per card made scrolling stutter
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(_sourceIcon(src), size: 14, color: const Color(0xFF141414)),
                        if (r.minutes != null) ...[
                          const SizedBox(width: 5),
                          Text('${r.minutes!.round()} min', style: ts(12, w: FontWeight.w500, c: const Color(0xFF141414))),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: ShapeDecoration(color: cooked == 0 ? C.butter : const Color(0xFF141414), shape: const StadiumBorder()),
                  child: Text(cooked == 0 ? 'Untried' : 'Cooked $cooked×',
                      style: ts(11.5, w: FontWeight.w600, c: cooked == 0 ? C.ink : const Color(0xFFF6F5F1))),
                ),
              ),
              Positioned(
                right: -8,
                bottom: -16,
                child: Image.asset(Art.forRecipe(r.ingredients), width: tall ? 72 : 62, height: tall ? 72 : 62),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w500, h: 1.2)),
          const SizedBox(height: 4),
          Row(children: [
            for (var k = 0; k < n.clamp(0, 10); k++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 3),
                decoration: BoxDecoration(shape: BoxShape.circle, color: k < h ? C.ink : C.line),
              ),
            const SizedBox(width: 4),
            Text('$h/$n at home', style: ts(12, c: C.ink3)),
          ]),
        ]),
      ),
    );
  }
}

/// Cards rise in one after another the first time they show.
class _Appear extends StatelessWidget {
  const _Appear({super.key, required this.delay, required this.child});
  final int delay;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 380 + delay.clamp(0, 600)),
        curve: Interval((delay.clamp(0, 600)) / (380 + delay.clamp(0, 600)), 1, curve: Curves.easeOutCubic),
        builder: (_, v, ch) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 28), child: ch)),
        child: child,
      );
}

/// At a glance, in the concept-card language: a black tick-gauge card (how much
/// of the library you've cooked), a butter dot-matrix (saves per week, last 8
/// weeks) and a white "quickest" card with its ingredient peeking out.
class _Glance extends StatelessWidget {
  const _Glance(this.cookedN);
  final Map<String, int> cookedN;
  @override
  Widget build(BuildContext context) {
    final all = app.recipes;
    final tried = all.where((r) => (cookedN[r.id] ?? 0) > 0).length;
    final now = DateTime.now();
    final weeks = List<int>.filled(8, 0);
    for (final r in all) {
      final w = now.difference(r.saved).inDays ~/ 7;
      if (w >= 0 && w < 8) weeks[7 - w]++;
    }
    final mx = weeks.fold<int>(1, (a, b) => b > a ? b : a);
    final quick = ([...all.where((r) => r.minutes != null)]..sort((a, b) => a.minutes!.compareTo(b.minutes!))).firstOrNull;
    Widget card(Color bg, Widget child) => Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: SqDeco(color: bg, radius: 24, shadows: [BoxShadow(color: Colors.black.withValues(alpha: .07), blurRadius: 20, offset: const Offset(0, 10))]),
          child: child,
        );
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 10,
          child: card(
            const Color(0xFF121212),
            Stack(children: [
              Text('Cooked\nfrom here', style: ts(12.5, c: const Color(0x99F6F5F1), h: 1.15)),
              Positioned(
                left: -4,
                right: -4,
                bottom: 0,
                height: 70,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: all.isEmpty ? 0 : tried / all.length),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, ch) => CustomPaint(painter: TickGauge(v, C.saffron), child: ch),
                  child: Align(
                    alignment: const Alignment(0, 1.2),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '$tried', style: ts(28, w: FontWeight.w300, c: const Color(0xFFF6F5F1))),
                      TextSpan(text: '/${all.length}', style: ts(13, c: const Color(0x99F6F5F1))),
                    ])),
                  ),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 9,
          child: card(
            C.butter,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Saved lately', style: ts(12.5, c: C.ink2)),
              Text('${weeks.last} this week', style: ts(14, w: FontWeight.w500)),
              const Spacer(),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final w in weeks)
                  Column(children: [
                    for (var j = 3; j >= 0; j--)
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(top: 3),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: w > 0 && j < (w / mx * 4).ceil() ? C.ink : C.ink.withValues(alpha: .13)),
                      ),
                  ]),
              ]),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 9,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: card(
                C.surface,
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Quickest', style: ts(12.5, c: C.ink2)),
                  const Spacer(),
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${quick?.minutes?.round() ?? '–'}', style: ts(30, w: FontWeight.w300, h: 1)),
                    TextSpan(text: ' min', style: ts(13, c: C.ink2)),
                  ])),
                  Text(quick?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, c: C.ink3)),
                ]),
              ),
            ),
            if (quick != null)
              Positioned(right: -10, top: -18, child: Image.asset(Art.forRecipe(quick.ingredients), width: 62, height: 62)),
          ]),
        ),
      ]),
    );
  }
}
