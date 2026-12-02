import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../extract/art.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import 'cook_mode.dart';
import 'log_photo.dart';
import 'wellness.dart';
import 'recipe_screen.dart';
import '../wrapped/wrapped_data.dart';
import '../wrapped/wrapped_player.dart';

/// Kitchen diary: the month as a calendar of what you cooked, plus your notes.
class CookedScreen extends StatefulWidget {
  const CookedScreen({super.key});
  @override
  State<CookedScreen> createState() => _CookedScreenState();
}

class _CookedScreenState extends State<CookedScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  int? day;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: barStyle(true),
      child: Scaffold(resizeToAvoidBottomInset: false, 
        backgroundColor: C.panel,
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            final entries = app.cookedIn(month.year, month.month)..sort((a, b) => b.at.compareTo(a.at));
            final byDay = <int, CookEntry>{};
            for (final e in entries.reversed) {
              byDay[e.date.day] = e;
            }
            final first = DateTime(month.year, month.month, 1);
            final lead = first.weekday - 1;
            final days = DateTime(month.year, month.month + 1, 0).day;
            final t = today();
            final counts = <String, int>{};
            for (final e in entries) {
              counts[e.recipeId] = (counts[e.recipeId] ?? 0) + 1;
            }
            final top = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
            final cuisines = <String, int>{};
            for (final e in entries) {
              final c = '${app.recipe(e.recipeId)?.card['cuisine'] ?? 'Other'}';
              cuisines[c] = (cuisines[c] ?? 0) + 1;
            }
            final shown = day == null ? entries : entries.where((e) => e.date.day == day).toList();
            final dim = C.onPanel.withValues(alpha: .45);
            return PhoneCanvas(
              child: Stack(children: [
                ListView(
                padding: const EdgeInsets.fromLTRB(20, 52, 20, 60),
                children: [
                  Row(children: [
                    IconBtn(icon: Icons.arrow_back_rounded, color: C.onPanel, onTap: () => Navigator.of(context).pop()),
                    IconBtn(icon: Icons.add_a_photo_outlined, color: C.onPanel, onTap: () => logDishPhoto(context)),
                    IconBtn(icon: Icons.monitor_heart_outlined, color: C.onPanel, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WellnessScreen()))),
                    const Spacer(),
                    IconBtn(icon: Icons.chevron_left_rounded, color: dim, onTap: () => setState(() {
                          month = DateTime(month.year, month.month - 1);
                          day = null;
                        })),
                    Text('${months[month.month - 1]} ${month.year}', style: ts(14, c: C.onPanel.withValues(alpha: .7))),
                    IconBtn(icon: Icons.chevron_right_rounded, color: dim, onTap: () => setState(() {
                          month = DateTime(month.year, month.month + 1);
                          day = null;
                        })),
                  ]),
                  const SizedBox(height: 14),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('${entries.length}', style: ts(72, w: FontWeight.w200, c: C.onPanel, h: .9)),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('${entries.length == 1 ? 'meal' : 'meals'} cooked\nfrom ${app.recipes.length} saved',
                          style: ts(15, c: C.onPanel.withValues(alpha: .6), h: 1.3)),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  const _Recaps(),
                  const SizedBox(height: 22),
                  Row(children: [
                    for (final w in 'MTWTFSS'.split(''))
                      Expanded(child: Text(w, textAlign: TextAlign.center, style: ts(11, c: dim))),
                  ]),
                  const SizedBox(height: 8),
                  GridView.count(
        padding: EdgeInsets.zero,
                    crossAxisCount: 7,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    children: [
                      for (var k = 0; k < lead; k++) const SizedBox(),
                      for (var d = 1; d <= days; d++) _cell(d, byDay[d], DateTime(month.year, month.month, d) == t),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: _box('Most cooked', top.isEmpty
                          ? Text('Nothing yet', style: ts(14, c: dim))
                          : Row(children: [
                              Image.asset(Art.forRecipe(app.recipe(top.first.key)?.ingredients ?? const []), width: 38),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text.rich(TextSpan(children: [
                                  TextSpan(text: app.recipe(top.first.key)?.title ?? '', style: ts(14, c: C.onPanel, h: 1.2)),
                                  TextSpan(text: '  ×${top.first.value}', style: ts(14, c: dim)),
                                ]), maxLines: 3, overflow: TextOverflow.ellipsis),
                              ),
                            ])),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _box('By cuisine', cuisines.isEmpty
                          ? Text('—', style: ts(14, c: dim))
                          : Column(children: [
                              for (final c in cuisines.entries.take(4))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(children: [
                                    Expanded(child: Text(c.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, c: C.onPanel))),
                                    for (var k = 0; k < 5; k++)
                                      Container(
                                        margin: const EdgeInsets.only(left: 4),
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: k < c.value ? C.onPanel : C.onPanel.withValues(alpha: .14),
                                        ),
                                      ),
                                  ]),
                                ),
                            ])),
                    ),
                  ]),
                  const SizedBox(height: 22),
                  Row(children: [
                    Eyebrow(day == null ? 'Cook log' : '${months[month.month - 1]} $day', color: dim),
                    const Spacer(),
                    if (day != null) Pressable(onTap: () => setState(() => day = null), child: Text('Show all', style: ts(13, c: dim))),
                  ]),
                  const SizedBox(height: 8),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text('Finish a recipe in cook mode and it lands here, with your rating and a note for next time.',
                          style: ts(14, c: dim, h: 1.45)),
                    ),
                  for (final e in shown) _logRow(e),
                ],
              ),
                StatusScrim(color: C.panel),
              ]),
            );
          },
        ),
      ));

  Widget _cell(int d, CookEntry? e, bool isToday) {
    final r = e == null ? null : app.recipe(e.recipeId);
    return Pressable(
      onTap: () => setState(() => day = e == null ? null : d),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: isToday ? Border.all(color: C.saffron, width: 1.5) : (day == d ? Border.all(color: C.onPanel, width: 1.5) : null),
        ),
        padding: const EdgeInsets.all(2.5),
        child: ClipOval(
          child: e?.photoFile != null
              ? Image.file(e!.photoFile!, fit: BoxFit.cover, cacheWidth: 120)
              : r?.thumb != null
              ? Image.file(r!.thumb!, fit: BoxFit.cover, cacheWidth: 120)
              : ColoredBox(
                  color: e != null ? C.peach : Colors.transparent,
                  child: Center(child: Text('$d', style: ts(13, c: C.onPanel.withValues(alpha: .45)))),
                ),
        ),
      ),
    );
  }

  Widget _box(String title, Widget child) => Container(
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(color: C.onPanel.withValues(alpha: .06), shape: squircle(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Eyebrow(title, color: C.onPanel.withValues(alpha: .45)),
          const SizedBox(height: 10),
          child,
        ]),
      );

  Widget _logRow(CookEntry e) {
    final r = app.recipe(e.recipeId);
    if (r == null) return const SizedBox();
    final d = e.date;
    return Pressable(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(r))),
      onLongPress: () => showLogSheet(context, r, entry: e),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          SizedBox(
            width: 52,
            height: 52,
            child: e.photoFile != null
                ? ClipRSuperellipse(borderRadius: BorderRadius.circular(14),
                    child: Image.file(e.photoFile!, fit: BoxFit.cover, cacheWidth: 160),
                  )
                : RecipeCover(r, radius: 14, cache: 160),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, c: C.onPanel)),
              const SizedBox(height: 2),
              Text(
                '${weekdays[d.weekday - 1]} ${d.day}${e.note.isNotEmpty ? ' · "${e.note}"' : (e.again ? ' · would make again' : '')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ts(12.5, c: C.onPanel.withValues(alpha: .5)),
              ),
            ]),
          ),
          Row(children: [
            for (var k = 0; k < e.rating; k++) Ico(Icons.star_rounded, size: 15, color: C.saffron),
          ]),
        ]),
      ),
    );
  }
}

/// Every recap, any time: this week so far, past weeks you cooked or saved in,
/// and the year so far (the archive Spotify / Apple keep for Wrapped / Replay).
class _Recaps extends StatelessWidget {
  const _Recaps();
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final since = [
      ...app.log.map((c) => c.date),
      ...app.recipes.map((r) => r.saved),
    ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    final weeks = <(Period, int)>[];
    var w = Period.week(now);
    for (var k = 0; k < 26 && since != null && w.to.isAfter(since); k++) {
      final n = app.log.where((c) => w.contains(c.date)).length;
      final saved = app.recipes.where((r) => w.contains(r.saved)).length;
      if (k == 0 || n + saved > 0) weeks.add((w, n));
      w = w.previous;
    }
    final year = Period.year(now.month == 12 ? now.year + 1 : now.year);
    final lastYear = now.month == 12 || now.month == 1 ? Period.year(now.month == 12 ? now.year : now.year - 1) : null;
    Widget chip(String a, String b, VoidCallback onTap, {bool hot = false}) => Pressable(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
            decoration: ShapeDecoration(color: hot ? C.saffron : Colors.white.withValues(alpha: .08), shape: squircle(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a, style: ts(14, w: FontWeight.w500, c: hot ? const Color(0xFF141414) : C.onPanel)),
              Text(b, style: ts(12, c: (hot ? Colors.black : Colors.white).withValues(alpha: .55))),
            ]),
          ),
        );
    return SizedBox(
      height: 58,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        if (lastYear != null) chip('${lastYear.year}', 'Your year', () => openWrapped(context, lastYear), hot: true),
        for (final (p, n) in weeks)
          chip(p.from == Period.week(now).from ? 'This week' : p.label, p.from == Period.week(now).from ? 'so far · $n' : '$n meal${n == 1 ? '' : 's'}',
              () => openWrapped(context, p)),
        chip('${year.year} so far', 'Your year', () => openWrapped(context, year)),
      ]),
    );
  }
}
