import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../data/events.dart';
import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import '../ui/mascot.dart';
import '../wrapped/wrapped_home.dart';
import 'ask.dart';
import 'cooked.dart';
import 'import_screen.dart';
import 'kitchen.dart';
import 'grocery.dart' show kes;
import 'money.dart';
import 'wellness.dart';
import '../data/money.dart' hide kinds;
import '../data/wellness.dart';
import '../data/seasons.dart';
import 'kitchen_photo.dart';
import 'library.dart';
import 'recipe_screen.dart';
import 'settings_screen.dart';
import 'shell.dart';

/// Home: In your kitchen → Ask Mise → swipe deck → bento.
class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final now = DateTime.now();
          final hour = now.hour;
          final greet = hour < 12 ? 'Morning' : (hour < 17 ? 'Afternoon' : 'Evening');
          return PhoneCanvas(
            child: Stack(children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(20, 66, 20, 130),
                children: [
                  Row(children: [
                    Expanded(child: Eyebrow('${weekdays[now.weekday - 1]} ${now.day} ${months[now.month - 1].substring(0, 3)}')),
                    IconBtn(
                      icon: Icons.settings_outlined,
                      color: C.ink2,
                      size: 22,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text('$greet, Ian', style: ts(32, w: FontWeight.w300, ls: -.015, h: 1.1)),
                  const SizedBox(height: 22),
                  if (groqKey.isEmpty) ...[
                    Pressable(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: ShapeDecoration(color: C.butter, shape: squircle(22)),
                        child: Row(children: [
                          const Ico(Icons.key_rounded),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text('Paste your Groq key in Settings so Mise can read videos and answer questions.',
                                style: ts(14, h: 1.35)),
                          ),
                          const Ico(Icons.chevron_right_rounded),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  _KitchenShelf(),
                  const SizedBox(height: 18),
                  WrappedHome(fresh: true),
                  _AskCard(),
                  const SizedBox(height: 26),
                  _Deck(),
                  const SizedBox(height: 26),
                  _Bento(),
                  WrappedHome(fresh: false),
                  if (app.active != null) ...[const SizedBox(height: 12), _Importing(app.active!, more: app.queue.length)],
                  for (final u in app.failed.where((u) => u != app.active?.url).take(2)) ...[const SizedBox(height: 8), _Failed(u)],
                ],
              ),
              const StatusScrim(),
            ]),
          );
        },
      );
}

// ---------------- kitchen shelf ----------------

class _KitchenShelf extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _KitchenShelf();
  @override
  Widget build(BuildContext context) {
    final shelf = app.shelf;
    void edit() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const KitchenScreen()));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('In your kitchen', style: ts(16, w: FontWeight.w500)),
        Text('  ·  ${shelf.length}', style: ts(16, c: C.ink3)),
        const Spacer(),
        Pressable(
          onTap: () => fillKitchenFromPhoto(context),
          child: Padding(padding: const EdgeInsets.all(6), child: Ico(Icons.photo_camera_outlined, size: 20, color: C.ink2)),
        ),
        Pressable(onTap: edit, child: Padding(padding: const EdgeInsets.all(6), child: Text('Edit', style: ts(14, w: FontWeight.w500)))),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: shelf.length + 1,
          separatorBuilder: (_, __) => const SizedBox(width: 2),
          itemBuilder: (_, k) {
            if (k == shelf.length) {
              return Pressable(
                onTap: edit,
                child: SizedBox(
                  width: 66,
                  child: Column(children: [
                    const SizedBox(height: 8),
                    SizedBox.square(dimension: 50, child: Hatch(radius: 25, child: Center(child: Ico(Icons.add_rounded, color: C.ink3)))),
                    const SizedBox(height: 6),
                    Text('add', style: ts(11, c: C.ink3)),
                  ]),
                ),
              );
            }
            final p = shelf[k];
            return SizedBox(
              width: 66,
              child: Stack(children: [
                Column(children: [
                  Image.asset(p.art, width: 58, height: 58),
                  const SizedBox(height: 2),
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11, c: C.ink2)),
                ]),
                if (p.useSoon)
                  Positioned(
                    right: 2,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: ShapeDecoration(color: C.butter, shape: StadiumBorder()),
                      child: Text('${p.days}d', style: ts(10, w: FontWeight.w600)),
                    ),
                  ),
              ]),
            );
          },
        ),
      ),
      Container(height: 1.5, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(1))),
    ]);
  }
}

// ---------------- ask card ----------------

class _AskCard extends StatefulWidget {
  // ignore: prefer_const_constructors_in_immutables
  _AskCard();
  @override
  State<_AskCard> createState() => _AskCardState();
}

/// One clean row: Mise's glass orb, a question that changes every few seconds
/// (built from your kitchen), and the mic. Tapping anywhere opens the chat.
class _AskCardState extends State<_AskCard> {
  int k = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 3600), (_) => mounted ? setState(() => k++) : null);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  List<String> get ideas {
    final soon = app.shelf.where((p) => p.useSoon).map((p) => p.name.toLowerCase()).toList();
    final have = app.shelf.map((p) => p.name.toLowerCase()).where((n) => n.length < 16).toList();
    return [
      if (soon.isNotEmpty) 'What can I make with the ${soon.first}?',
      'Dinner in 30 minutes?',
      if (have.length > 2) 'Something with ${have[2]} and ${have[0]}?',
      'Plan my dinners this week',
      'What can I swap for cream?',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final q = ideas[k % ideas.length];
    return Pressable(
      onTap: () => openAsk(context),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        decoration: ShapeDecoration(color: C.panel, shape: squircle(30)),
        child: Row(children: [
          // the art has transparent margins: let him overflow the row a little
          const SizedBox(width: 62, height: 62, child: OverflowBox(maxWidth: 90, maxHeight: 90, child: Hero(tag: 'mise-mascot', child: Mascot(size: 90)))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Ask Mise', style: ts(16, w: FontWeight.w500, c: C.onPanel)),
              const SizedBox(height: 2),
              SizedBox(
                height: 20,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 420),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(position: Tween(begin: const Offset(0, .5), end: Offset.zero).animate(a), child: c),
                  ),
                  layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                  child: Text(q, key: ValueKey(q), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: ts(14, c: C.onPanel.withValues(alpha: .55))),
                ),
              ),
            ]),
          ),
          Pressable(
            onTap: () => openAsk(context, null, true),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: C.onPanel.withValues(alpha: .1), shape: BoxShape.circle),
              child: Ico(Icons.mic_none_rounded, size: 21, color: C.onPanel.withValues(alpha: .85)),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------- swipe deck ----------------

class _Deck extends StatefulWidget {
  // ignore: prefer_const_constructors_in_immutables
  _Deck();
  @override
  State<_Deck> createState() => _DeckState();
}

class _DeckState extends State<_Deck> with SingleTickerProviderStateMixin {
  // "Cheapest" appears once prices are known
  List<String> get filters => [
        'Tonight',
        if (app.recipes.any((r) => app.seasonOf(r) > 0)) 'In season',
        if (app.prices.isNotEmpty) 'Cheapest',
        'Under 30 min',
        'Untried',
        'Kenyan',
      ];
  String filter = 'Tonight';
  Offset drag = Offset.zero;
  late final AnimationController fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Offset flyFrom = Offset.zero, flyTo = Offset.zero;
  bool buzzed = false;
  String? lastSkipped;

  @override
  void dispose() {
    fly.dispose();
    super.dispose();
  }

  Future<void> _throw(SavedRecipe r, bool right) async {
    HapticFeedback.mediumImpact();
    flyFrom = drag;
    flyTo = Offset(right ? 620 : -620, drag.dy + 60);
    await fly.forward(from: 0);
    setState(() {
      drag = Offset.zero;
      buzzed = false;
    });
    fly.value = 0;
    if (right) {
      Events.log('swipe', {'id': r.id, 'dir': 'right'});
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(r)));
    } else {
      lastSkipped = r.id;
      app.skip(r.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deck = app.deck(filter);
    final skipped = app.skippedToday.map(app.recipe).whereType<SavedRecipe>().toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text("Pick tonight's dinner", style: ts(18, w: FontWeight.w500)),
        const Spacer(),
        Text(deck.isEmpty ? '' : '${deck.length} to go', style: ts(13, c: C.ink3)),
      ]),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final f in filters) ...[
            Chip2(f, on: f == filter, onTap: () => setState(() => filter = f)),
            const SizedBox(width: 6),
          ]
        ]),
      ),
      const SizedBox(height: 14),
      SizedBox(
        height: 470,
        child: deck.isEmpty
            ? Hatch(
                radius: 34,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Image.asset('assets/ing/prep_bowl.webp', width: 110),
                    const SizedBox(height: 10),
                    Text(app.recipes.isEmpty ? 'Save a recipe to start' : "That's everything for tonight",
                        style: ts(16, w: FontWeight.w500)),
                    if (skipped.isNotEmpty)
                      Pressable(
                        onTap: () {
                          for (final s in skipped) {
                            app.unskip(s.id);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text('Bring back ${skipped.length} skipped', style: ts(14, c: C.ink2)),
                        ),
                      ),
                  ]),
                ),
              )
            : AnimatedBuilder(
                animation: fly,
                builder: (context, _) {
                  final top = deck.first;
                  final pos = fly.isAnimating || fly.value > 0
                      ? Offset.lerp(flyFrom, flyTo, Curves.easeIn.transform(fly.value))!
                      : drag;
                  final prog = (pos.dx.abs() / 130).clamp(0.0, 1.0);
                  return Stack(clipBehavior: Clip.none, children: [
                    for (var k = math.min(2, deck.length - 1); k >= 1; k--)
                      Positioned.fill(
                        bottom: 30,
                        child: Transform.translate(
                          offset: Offset(0, (k - prog) * 11),
                          child: Transform.scale(
                            scale: 1 - (k - prog) * .05,
                            child: _CardFace(deck[k], showInfo: false, dim: k == 2),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      bottom: 30,
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(top))),
                        onPanUpdate: (d) {
                          setState(() => drag += d.delta);
                          final over = drag.dx.abs() > 110;
                          if (over && !buzzed) HapticFeedback.selectionClick();
                          buzzed = over;
                        },
                        onPanEnd: (d) {
                          final v = d.velocity.pixelsPerSecond.dx;
                          if (drag.dx > 110 || v > 900) {
                            _throw(top, true);
                          } else if (drag.dx < -110 || v < -900) {
                            _throw(top, false);
                          } else {
                            setState(() => drag = Offset.zero);
                          }
                        },
                        child: Transform.translate(
                          offset: pos,
                          child: Transform.rotate(
                            angle: pos.dx / 900,
                            child: Stack(children: [
                              _CardFace(top),
                              if (pos.dx.abs() > 20)
                                Positioned(
                                  top: 26,
                                  left: pos.dx > 0 ? 24 : null,
                                  right: pos.dx < 0 ? 24 : null,
                                  child: Opacity(
                                    opacity: prog,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      decoration: ShapeDecoration(
                                          color: pos.dx > 0 ? const Color(0xFFF6F5F1) : const Color(0xFF141414), shape: const StadiumBorder()),
                                      child: Text(pos.dx > 0 ? 'OPEN →' : '← NOT TONIGHT',
                                          style: ts(14, w: FontWeight.w600, ls: .06, c: pos.dx > 0 ? const Color(0xFF141414) : const Color(0xFFF6F5F1))),
                                    ),
                                  ),
                                ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ]);
                },
              ),
      ),
      if (deck.isNotEmpty)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Pressable(
            onTap: () => _throw(deck.first, false),
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: C.surface, shape: BoxShape.circle),
              child: const Ico(Icons.close_rounded),
            ),
          ),
          SizedBox(
            width: 130,
            child: Text('← not tonight\nopen it →', textAlign: TextAlign.center, style: ts(12.5, c: C.ink3, h: 1.35)),
          ),
          Pressable(
            onTap: () => _throw(deck.first, true),
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: C.ink, shape: BoxShape.circle),
              child: Ico(Icons.arrow_forward_rounded, color: C.onInk),
            ),
          ),
        ]),
      if (lastSkipped != null && app.recipe(lastSkipped!) != null && app.skippedToday.contains(lastSkipped))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Center(
            child: Pressable(
              onTap: () {
                app.unskip(lastSkipped!);
                setState(() => lastSkipped = null);
              },
              child: Text.rich(TextSpan(children: [
                TextSpan(text: 'Skipped ${app.recipe(lastSkipped!)!.title} · ', style: ts(13, c: C.ink3)),
                TextSpan(text: 'undo', style: ts(13, w: FontWeight.w500).copyWith(decoration: TextDecoration.underline)),
              ])),
            ),
          ),
        ),
    ]);
  }
}

class _CardFace extends StatelessWidget {
  const _CardFace(this.r, {this.showInfo = true, this.dim = false});
  final SavedRecipe r;
  final bool showInfo, dim;
  @override
  Widget build(BuildContext context) {
    final (h, n) = app.haveCount(r);
    final meta = r.meta;
    final arts = <String>{};
    for (final i in r.ingredients) {
      final k = Art.keyFor(i);
      if (k != null && !{'salt', 'water', 'black_pepper', 'vegetable_oil', 'olive_oil'}.contains(k)) arts.add(Art.pathFor(k));
      if (arts.length == 3) break;
    }
    return DecoratedBox(
      decoration: const SqDeco(
        radius: 34,
        shadows: [BoxShadow(color: Color(0x1A000000), blurRadius: 30, offset: Offset(0, 14))],
      ),
      child: sqClip(34,
        Stack(fit: StackFit.expand, children: [
          r.thumb != null ? Image.file(r.thumb!, fit: BoxFit.cover, cacheWidth: 800) : RecipeCover(r, radius: 0),
          if (dim) ColoredBox(color: C.canvas.withValues(alpha: .4)),
          if (showInfo) ...[
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [.42, 1],
                  colors: [Colors.transparent, Color(0xA6000000)],
                ),
              ),
            ),
            Positioned(
              right: 12,
              top: 12,
              child: Row(children: [
                for (final a in arts)
                  Padding(
                    padding: const EdgeInsets.only(left: 0),
                    child: Image.asset(a, width: 46, height: 46),
                  ),
              ]),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 20,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (meta != null)
                  Text(
                    [meta['extractor_key'], meta['uploader'] ?? meta['channel']].where((e) => e != null).join(' · ').toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(11.5, w: FontWeight.w500, c: Colors.white.withValues(alpha: .8), ls: .06),
                  ),
                const SizedBox(height: 4),
                Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(24, w: FontWeight.w500, c: Colors.white, h: 1.15)),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  if (r.minutes != null) _glassTag('${r.minutes!.round()} min'),
                  _glassTag('$h of $n at home'),
                  if (app.prices.isNotEmpty && app.costToShop(r).$2 == app.costToShop(r).$3)
                    _glassTag(app.costToShop(r).$3 == 0 ? 'nothing to buy' : 'KES ${kes(app.costToShop(r).$1)} to buy'),
                  if (!app.cooked(r.id)) _glassTag('untried'),
                  if (seasonReason(app.recipeKeys(r), DateTime.now().month, app.cheaperKeys, (k) => _cap(Art.label(k))) case final why?) _glassTag(why),
                ]),
              ]),
            ),
          ],
        ]),
      ),
    );
  }

  String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  Widget _glassTag(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: ShapeDecoration(color: Colors.white.withValues(alpha: .22), shape: const StadiumBorder()),
        child: Text(t, style: ts(12.5, w: FontWeight.w500, c: Colors.white)),
      );
}

// ---------------- bento ----------------

class _Bento extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _Bento();
  @override
  Widget build(BuildContext context) {
    final week = app.weekOf(DateTime.now());
    final t = today();
    final now = DateTime.now();
    final cooked = app.cookedIn(now.year, now.month);
    final days = DateTime(now.year, now.month + 1, 0).day;
    final cookedDays = cooked.map((c) => c.date.day).toSet();
    final buy = app.grocery.where((g) => !g.done).toList();
    final untried = app.untried;
    SavedRecipe? oldest = untried.isEmpty ? null : (untried.toList()..sort((a, b) => a.saved.compareTo(b.saved))).first;

    Widget tile(Color bg, Widget child, VoidCallback onTap, {double h = 156}) => Pressable(
          onTap: onTap,
          child: Container(
            height: h,
            padding: const EdgeInsets.all(16),
            decoration: ShapeDecoration(color: bg, shape: squircle(24)),
            child: child,
          ),
        );
    Widget big(String n, String rest, {Color? c, Color? sub}) => Text.rich(TextSpan(children: [
          TextSpan(text: n, style: ts(28, w: FontWeight.w300, c: c ?? C.ink)),
          TextSpan(text: ' $rest', style: ts(15, c: sub ?? C.ink2)),
        ]));

    return Column(children: [
      Row(children: [
        Expanded(
          child: tile(
            C.butter,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow('This week', color: C.ink2),
              const SizedBox(height: 4),
              big('${app.plannedDinners(week)}', 'of 7 planned'),
              const Spacer(),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final d in week) _dayDot(d, d == t),
              ]),
              const SizedBox(height: 4),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final d in week)
                  SizedBox(
                    width: 18,
                    child: Text('MTWTFSS'[d.weekday - 1],
                        textAlign: TextAlign.center,
                        style: ts(10, c: d == t ? C.ink : C.ink2, w: d == t ? FontWeight.w600 : FontWeight.w400)),
                  ),
              ]),
            ]),
            () => Shell.tab.value = 4,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: tile(
            C.panel,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow('Cooked in ${months[now.month - 1].substring(0, 3)}', color: C.onPanel.withValues(alpha: .5)),
              const SizedBox(height: 4),
              big('${cooked.length}', cooked.length == 1 ? 'meal' : 'meals', c: C.onPanel, sub: C.onPanel.withValues(alpha: .5)),
              const Spacer(),
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (var d = 1; d <= days; d++)
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cookedDays.contains(d)
                          ? C.onPanel
                          : d == now.day
                              ? C.saffron
                              : C.onPanel.withValues(alpha: .16),
                    ),
                  ),
              ]),
            ]),
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CookedScreen())),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: tile(
            C.dhania,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow('Grocery', color: C.ink2),
              const SizedBox(height: 4),
              big('${buy.length}', 'to buy'),
              const Spacer(),
              if (buy.isEmpty)
                Text('Nothing on the list', style: ts(13, c: C.ink2))
              else
                SizedBox(
                  height: 42,
                  child: Stack(children: [
                    for (var k = 0; k < math.min(4, buy.length); k++)
                      Positioned(left: k * 30.0, child: Image.asset(buy[k].art, width: 42, height: 42)),
                  ]),
                ),
            ]),
            () => Shell.tab.value = 3,
            h: 140,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: tile(
            C.lilac,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow('Untried', color: C.ink2),
              const SizedBox(height: 4),
              big('${untried.length}', 'saved'),
              const Spacer(),
              if (oldest != null)
                Text('oldest: ${oldest.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(13, h: 1.25)),
            ]),
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LibraryScreen(untriedOnly: true))),
            h: 140,
          ),
        ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Builder(builder: (_) {
          final p = app.budgetPeriod;
          final (from, to) = periodRange(p, now);
          final spent = total(inRange(app.spends, from, to));
          final b = app.budgetKes;
          final over = b != null && spent > b;
          return tile(
            C.powder,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow('Money', color: C.ink2),
              const SizedBox(height: 4),
              big(kes(b == null ? spent : (b - spent).abs()), b == null ? 'spent' : (over ? 'over' : 'left')),
              const Spacer(),
              if (b != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (spent / b).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: C.ink.withValues(alpha: .1),
                    color: over ? C.saffron : C.ink,
                  ),
                ),
              const SizedBox(height: 6),
              Text(b == null ? '${p.noun} · set a budget' : 'of KES ${kes(b)} ${p.noun}', style: ts(12.5, c: C.ink2)),
            ]),
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MoneyScreen())),
            h: 140,
          );
        })),
        const SizedBox(width: 12),
        Expanded(child: Builder(builder: (_) {
          final body = app.body;
          final s = sumOf(app.mealsBetween(t, t.add(const Duration(days: 1))));
          final tg = body == null ? null : targetsFor(body);
          return tile(
            C.peach,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow('Wellness', color: C.ink2),
              const SizedBox(height: 4),
              if (tg == null) big('Set up', '') else big('${(s['kcal']! / 10).round() * 10}', 'kcal today'),
              const Spacer(),
              Text(
                tg == null ? 'targets from your body' : '${s['protein_g']!.round()} of ${tg.protein.round()} g protein',
                style: ts(12.5, c: C.ink2),
              ),
            ]),
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WellnessScreen())),
            h: 140,
          );
        })),
      ]),
    ]);
  }

  Widget _dayDot(DateTime d, bool isToday) {
    final m = app.meal(d, 'dinner');
    final r = m == null ? null : app.recipe(m.recipeId);
    final inner = r?.thumb != null
        ? ClipOval(child: Image.file(r!.thumb!, width: 18, height: 18, fit: BoxFit.cover, cacheWidth: 60))
        : const SizedBox.square(dimension: 18, child: Hatch(radius: 9));
    return Container(
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: isToday ? C.ink : Colors.transparent, width: 1.5)),
      child: inner,
    );
  }
}

// ---------------- import in progress ----------------

class _Failed extends StatelessWidget {
  const _Failed(this.url);
  final String url;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ImportScreen(url: url))),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: ShapeDecoration(color: C.surface, shape: squircle(18)),
          child: Row(children: [
            Icon(Icons.refresh_rounded, size: 20, color: C.ink2),
            const SizedBox(width: 10),
            Expanded(
              child: Text("Didn't save · ${Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? 'a link'}",
                  style: ts(14, c: C.ink2), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Text('Try again', style: ts(14, w: FontWeight.w500)),
            const SizedBox(width: 6),
            IconBtn(icon: Icons.close_rounded, size: 18, color: C.ink3, onTap: () => app.dropFailed(url)),
          ]),
        ),
      );
}

class _Importing extends StatelessWidget {
  const _Importing(this.imp, {this.more = 0});
  final Importer imp;
  final int more;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ImportState>(
        valueListenable: imp.state,
        builder: (context, s, _) {
          final idx = Stage.values.indexOf(s.stage);
          return Pressable(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ImportScreen(url: imp.url))),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
              decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
              child: Row(children: [
                Image.asset('assets/art/bowl-peach.png', width: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.error != null ? "Couldn't save that one" : (more > 0 ? 'Saving recipes · ${more + 1} to go' : 'Saving a recipe…'),
                        style: ts(15, w: FontWeight.w500)),
                    Text(s.error != null ? 'Tap to see why' : (s.waiting ?? stageLabels[s.stage] ?? 'Done'),
                        style: ts(13, c: C.ink2)),
                  ]),
                ),
                SizedBox(
                  width: 60,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: (idx + .5) / 4,
                      minHeight: 4,
                      color: s.error != null ? C.ink3 : C.saffron,
                      backgroundColor: C.sunken,
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}
