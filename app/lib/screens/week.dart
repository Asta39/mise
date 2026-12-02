import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import 'auto_plan.dart';
import 'cook_together.dart';
import 'cook_mode.dart';
import 'grocery.dart';
import 'recipe_screen.dart';
import 'shell.dart';
import '../ui/ate_sheet.dart';

/// The week as seven plates; plan breakfast, lunch and dinner per day.
class WeekScreen extends StatefulWidget {
  const WeekScreen({super.key, this.inTab = false});
  final bool inTab;
  @override
  State<WeekScreen> createState() => _WeekScreenState();
}

class _WeekScreenState extends State<WeekScreen> {
  DateTime anchor = today();
  DateTime sel = today();

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final week = app.weekOf(anchor);
        final t = today();
        final range = '${week.first.day} ${months[week.first.month - 1].substring(0, 3)} – ${week.last.day} ${months[week.last.month - 1].substring(0, 3)}';
        final isThis = week.contains(t);
        return PhoneCanvas(
          child: Stack(children: [
            ListView(
              padding: EdgeInsets.fromLTRB(20, widget.inTab ? 62 : 52, 20, widget.inTab ? 200 : 120),
              children: [
                Row(children: [
                  if (!widget.inTab) IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop()),
                  const Spacer(),
                  IconBtn(icon: Icons.chevron_left_rounded, onTap: () => setState(() {
                        anchor = anchor.subtract(const Duration(days: 7));
                        sel = app.weekOf(anchor).first;
                      })),
                  Text(months[week.first.month - 1], style: ts(14, w: FontWeight.w500)),
                  IconBtn(icon: Icons.chevron_right_rounded, onTap: () => setState(() {
                        anchor = anchor.add(const Duration(days: 7));
                        sel = app.weekOf(anchor).first;
                      })),
                ]),
                Text(isThis ? 'This week' : 'Week of ${week.first.day}', style: ts(36, w: FontWeight.w300, ls: -.015)),
                const SizedBox(height: 4),
                Text('$range · ${app.plannedDinners(week)} of 7 dinners planned', style: ts(14, c: C.ink2)),
                if (!week.last.isBefore(t)) ...[
                  const SizedBox(height: 12),
                  Pressable(
                    onTap: () => openAutoPlan(context, week),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                      decoration: ShapeDecoration(color: C.panel, shape: squircle(22)),
                      child: Row(children: [
                        Icon(Icons.auto_awesome_rounded, size: 20, color: C.saffron),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Plan my week', style: ts(16, w: FontWeight.w500, c: C.onPanel)),
                            Text('Breakfast, lunch and dinner, around what you have', style: ts(12.5, c: C.onPanel.withValues(alpha: .6))),
                          ]),
                        ),
                        Icon(Icons.chevron_right_rounded, color: C.onPanel.withValues(alpha: .6)),
                      ]),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(children: [for (final d in week) Expanded(child: _day(d, d == sel, d == t, d.isBefore(t)))]),
                if (!sel.isBefore(t) && app.recipes.length >= 2) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Chip2('Cook a full meal', icon: Icons.alarm_rounded, onTap: () => openCookTogether(context, sel)),
                  ),
                ],
                for (final slot in slots) ...[
                  const SizedBox(height: 16),
                  Padding(padding: const EdgeInsets.only(left: 4, bottom: 6), child: Eyebrow(slot)),
                  _slot(sel, slot),
                ],
                const SizedBox(height: 22),
                Row(children: [
                  Text('Drag onto a day', style: ts(15, w: FontWeight.w500)),
                  const Spacer(),
                  Text('Untried ${app.untried.length}', style: ts(13, c: C.ink3)),
                ]),
                const SizedBox(height: 10),
                SizedBox(
                  height: 90,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final r in [...app.untried, ...app.recipes.where((r) => app.cooked(r.id))])
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: LongPressDraggable<String>(
                          data: r.id,
                          onDragStarted: HapticFeedback.mediumImpact,
                          feedback: SizedBox(width: 84, height: 84, child: RecipeCover(r, radius: 20, cache: 200)),
                          childWhenDragging: const SizedBox(width: 84, height: 84, child: Hatch(radius: 20)),
                          child: SizedBox(width: 84, height: 84, child: RecipeCover(r, radius: 20, cache: 200)),
                        ),
                      ),
                  ]),
                ),
              ],
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: widget.inTab ? 108 : 26,
              child: BlackPill(
                'Shop for ${isThis ? 'this week' : 'that week'}',
                icon: Icons.shopping_basket_outlined,
                onTap: () {
                  final n = app.shopForWeek(week);
                  HapticFeedback.lightImpact();
                  toast(context, n == 0 ? 'Nothing new to buy' : 'Added $n to grocery');
                  Shell.tab.value = 3;
                  if (!widget.inTab) Navigator.of(context).popUntil((r) => r.isFirst);
                },
              ),
            ),
            const StatusScrim(),
          ]),
        );
      },
    );
    return widget.inTab ? body : Scaffold(resizeToAvoidBottomInset: false, backgroundColor: C.canvas, body: body);
  }

  Widget _day(DateTime d, bool on, bool isToday, bool past) {
    final meals = slots.map((s) => app.meal(d, s)).whereType<Meal>().toList();
    return DragTarget<String>(
      onAcceptWithDetails: (det) {
        app.setMeal(d, 'dinner', det.data);
        setState(() => sel = d);
      },
      builder: (context, cand, _) => Pressable(
        onTap: () => setState(() => sel = d),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
          decoration: ShapeDecoration(
            color: cand.isNotEmpty ? C.butter : (on ? C.ink : Colors.transparent),
            shape: squircle(20),
          ),
          child: Column(children: [
            Text(weekdays[d.weekday - 1], style: ts(11, c: on ? C.onInk.withValues(alpha: .6) : C.ink3)),
            const SizedBox(height: 2),
            Text('${d.day}', style: ts(20, c: on ? C.onInk : (past ? C.ink3 : C.ink), w: isToday ? FontWeight.w600 : FontWeight.w400)),
            const SizedBox(height: 8),
            SizedBox(
              height: 20,
              child: meals.isEmpty
                  ? Center(child: Container(width: 5, height: 5, decoration: BoxDecoration(shape: BoxShape.circle, color: on ? C.onInk.withValues(alpha: .3) : C.line)))
                  : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (final m in meals.take(2))
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? C.ink : C.canvas, width: 1.5)),
                          child: ClipOval(
                            child: app.recipe(m.recipeId)?.thumb != null
                                ? Opacity(opacity: past ? .5 : 1, child: Image.file(app.recipe(m.recipeId)!.thumb!, fit: BoxFit.cover, cacheWidth: 60))
                                : ColoredBox(color: C.peach),
                          ),
                        ),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _slot(DateTime d, String slot) {
    final m = app.meal(d, slot);
    final r = m == null ? null : app.recipe(m.recipeId);
    if (m == null || r == null) {
      return Pressable(
        onTap: () => openFillSheet(context, d, slot),
        child: SizedBox(
          height: 76,
          child: Hatch(
            radius: 24,
            child: Row(children: [
              const SizedBox(width: 26),
              Ico(Icons.add_rounded, color: C.ink3),
              const SizedBox(width: 14),
              Text('Add $slot', style: ts(15, c: C.ink2)),
            ]),
          ),
        ),
      );
    }
    final dark = slot == 'dinner' && !m.leftover;
    final fg = dark ? C.onPanel : C.ink;
    final sub = dark ? C.onPanel.withValues(alpha: .6) : C.ink2;
    final start = app.startAt(m);
    return Pressable(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(r))),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: ShapeDecoration(color: dark ? C.panel : C.surface, shape: squircle(24)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 64, height: 64, child: RecipeCover(r, radius: 16, cache: 200)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (m.leftover)
                Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: ShapeDecoration(color: C.powder, shape: StadiumBorder()),
                  child: Text('LEFTOVERS', style: ts(10.5, w: FontWeight.w600, ls: .06)),
                ),
              Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(15.5, w: FontWeight.w500, c: fg, h: 1.2)),
              const SizedBox(height: 4),
              if (!m.leftover)
                Pressable(
                  onTap: () async {
                    final p = (m.eatAt ?? defaultEat[slot]!).split(':');
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
                    );
                    if (picked != null) {
                      m.eatAt = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                      app.changed();
                      app.rescheduleRemind(d, slot);
                    }
                  },
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: 'Eat at ', style: ts(13, c: sub)),
                    TextSpan(text: m.eatAt ?? '—', style: ts(13, w: FontWeight.w600, c: fg).copyWith(decoration: TextDecoration.underline)),
                    if (start != null) ...[
                      TextSpan(text: '  →  start at ', style: ts(13, c: sub)),
                      TextSpan(text: start, style: ts(13, w: FontWeight.w600, c: dark ? C.saffron : C.ink)),
                    ],
                  ])),
                )
              else
                Text('from the day before', style: ts(13, c: sub)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                // eaten (today or earlier): log it, or show when you did
                if (!d.isAfter(today()))
                  Builder(builder: (_) {
                    final ate = app.ateFor(d, slot, r.id);
                    if (ate != null) {
                      return _mini('Ate · ${hm(ate.date)}', dark, filled: true, icon: Icons.check_rounded, onTap: () => _eaten(d, slot, r, ate));
                    }
                    return _mini('Ate it', dark, icon: Icons.restaurant_rounded, onTap: () {
                      HapticFeedback.mediumImpact();
                      final (h, mi) = _eatTime(m.eatAt ?? defaultEat[slot]!);
                      var at = DateTime(d.year, d.month, d.day, h, mi);
                      if (at.isAfter(DateTime.now())) at = DateTime.now();
                      app.logAte(r.id, at, slot);
                      toast(context, 'Logged ${slot == 'dinner' ? 'dinner' : slot} · ${hm(at)}');
                    });
                  }),
                if (app.ateFor(d, slot, r.id) == null)
                  _mini('Cook', dark, filled: !d.isAfter(today()) ? false : true, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CookMode(r)))),
                if (!m.leftover && app.ateFor(d, slot, r.id) == null) ...[
                  _mini(m.remind ? 'Reminder on' : 'Remind me', dark, icon: m.remind ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, onTap: () {
                    final ok = app.toggleRemind(d, slot);
                    HapticFeedback.lightImpact();
                    if (!ok) toast(context, 'Start time has passed');
                    else if (m.remind) toast(context, 'We\'ll nudge you at ${app.startAt(m)}');
                  }),
                ],
                _mini('Swap', dark, onTap: () => openFillSheet(context, d, slot)),
                Pressable(
                  onTap: () => app.clearMeal(d, slot),
                  child: Padding(padding: const EdgeInsets.all(4), child: Ico(Icons.close_rounded, size: 18, color: dark ? C.onPanel.withValues(alpha: .6) : C.ink3)),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  (int, int) _eatTime(String hhmm) {
    final p = hhmm.split(':');
    return (int.tryParse(p[0]) ?? 19, int.tryParse(p.length > 1 ? p[1] : '0') ?? 0);
  }

  /// Already eaten: change the time or portions, or take it back.
  Future<void> _eaten(DateTime d, String slot, SavedRecipe r, CookEntry ate) => showMiseSheet(context, top: 600, (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('You ate this', style: ts(26, w: FontWeight.w300, ls: -.015)),
          const SizedBox(height: 4),
          Text('${r.title} · ${whenLabel(ate)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(14.5, c: C.ink2, h: 1.35)),
          const Spacer(),
          Row(children: [
            Expanded(
              child: Pressable(
                onTap: () {
                  HapticFeedback.lightImpact();
                  app.removeEntry(ate);
                  Navigator.of(ctx).pop();
                },
                child: Container(
                  height: 56,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(color: C.sunken, shape: const StadiumBorder()),
                  child: Text('I didn\'t', style: ts(16, w: FontWeight.w500)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: BlackPill('Change', onTap: () async {
                Navigator.of(ctx).pop();
                final e = await ateSheet(context, r, day: d, slot: slot);
                if (e != null) app.removeEntry(ate);
              }),
            ),
          ]),
        ]),
      ));

  Widget _mini(String t, bool dark, {bool filled = false, IconData? icon, VoidCallback? onTap}) {
    final fg = filled ? (dark ? const Color(0xFF141414) : C.onInk) : (dark ? C.onPanel : C.ink);
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: ShapeDecoration(
          color: filled ? (dark ? C.onPanel : C.ink) : (dark ? C.onPanel.withValues(alpha: .12) : C.sunken),
          shape: const StadiumBorder(),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Ico(icon, size: 14, color: fg), const SizedBox(width: 4)],
          Text(t, style: ts(12.5, w: FontWeight.w500, c: fg)),
        ]),
      ),
    );
  }
}

// ---------------- fill a meal ----------------

Future<void> openFillSheet(BuildContext context, DateTime d, String slot) =>
    showMiseSheet(context, top: 130, (ctx) => _FillSheet(day: d, slot: slot));

class _FillSheet extends StatefulWidget {
  const _FillSheet({required this.day, required this.slot});
  final DateTime day;
  final String slot;
  @override
  State<_FillSheet> createState() => _FillSheetState();
}

class _FillSheetState extends State<_FillSheet> {
  int tab = 0;
  String q = '';

  String _why(SavedRecipe r) {
    final (h, n) = app.haveCount(r);
    for (final i in r.ingredients) {
      final p = app.pantry[Art.keyFor(i)];
      if (p != null && p.useSoon) return 'uses your ${p.name} (${p.days} days in)';
    }
    if (h == n && n > 0) return 'all at home${r.minutes != null ? ' · ${r.minutes!.round()} min' : ''}';
    return '$h of $n at home${r.minutes != null ? ' · ${r.minutes!.round()} min' : ''}';
  }

  void _fillGaps() {
    final nav = Navigator.of(context);
    final host = nav.context; // the Plan screen, still there after the sheet closes
    nav.pop();
    openAutoPlan(host, app.weekOf(widget.day));
  }

  @override
  Widget build(BuildContext context) {
    final weekIds = {for (final d in app.weekOf(widget.day)) ...slots.map((s) => app.meal(d, s)?.recipeId).whereType<String>()};
    var list = switch (tab) {
      0 => app.deck('Tonight').where((r) => !weekIds.contains(r.id)).toList(),
      1 => app.untried,
      _ => app.recipes,
    };
    if (q.isNotEmpty) list = list.where((r) => r.title.toLowerCase().contains(q.toLowerCase())).toList();
    final kb = keyboardInset(context);
    return Padding(
      padding: EdgeInsets.only(bottom: kb),
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 30), children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow('${weekdays[widget.day.weekday - 1]} ${widget.day.day} · ${widget.slot}'),
              const SizedBox(height: 4),
              Text("What's for ${widget.slot}?", style: ts(22, w: FontWeight.w500)),
            ]),
          ),
          IconBtn(icon: Icons.close_rounded, color: C.ink3, onTap: () => Navigator.of(context).pop()),
        ]),
        const SizedBox(height: 12),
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
                decoration: InputDecoration(border: InputBorder.none, hintText: 'Search your recipes', hintStyle: ts(15, c: C.ink3)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Seg(items: const ['Best fit', 'Untried', 'All'], index: tab, onChanged: (v) => setState(() => tab = v)),
        const SizedBox(height: 14),
        GridView.count(
        padding: EdgeInsets.zero,
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 14,
          crossAxisSpacing: 12,
          childAspectRatio: .74,
          children: [
            for (final r in list)
              Pressable(
                onTap: () {
                  app.setMeal(widget.day, widget.slot, r.id);
                  HapticFeedback.lightImpact();
                  Navigator.of(context).pop();
                },
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: RecipeCover(r, cache: 400)),
                  const SizedBox(height: 7),
                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, w: FontWeight.w500)),
                  Text(_why(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, c: C.ink2)),
                ]),
              ),
            if (tab == 0)
              Pressable(
                onTap: _fillGaps,
                child: Hatch(
                  radius: 22,
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Ico(Icons.auto_awesome_rounded, color: C.saffron),
                      const SizedBox(height: 6),
                      Text('Let Mise fill\nevery empty dinner', textAlign: TextAlign.center, style: ts(13, c: C.ink2, h: 1.3)),
                    ]),
                  ),
                ),
              ),
          ],
        ),
      ]),
    );
  }
}
