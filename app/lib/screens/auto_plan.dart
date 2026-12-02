import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../data/events.dart';
import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;

/// One pick of the planner, with the reason it won.
class PlanPick {
  PlanPick(this.day, this.slot, this.r, this.why);
  final DateTime day;
  final String slot;
  SavedRecipe r;
  String why;
}

/// The planner: for every empty dinner left this week, score every recipe and
/// take the best, greedily, day by day. Runs on the phone (instant, offline).
///  - uses what's about to turn (earlier days first)
///  - uses what you already have
///  - quick on weeknights, longer cooks and untried dishes at the weekend
///  - your ratings and "make again"
///  - variety: nothing cooked in the last 4 days, no repeats, no same cuisine twice running
///  - breakfast: breakfast dishes and anything quick; lunch: quick and light
List<PlanPick> autoPlan(List<DateTime> week, {Set<String> avoid = const {}, Set<String> which = const {'dinner'}}) {
  final t = today();
  final out = <PlanPick>[];
  final used = <String>{...avoid};
  // dinners first (they get the best fits), then lunches, then breakfasts
  for (final slot in ['dinner', 'lunch', 'breakfast']) {
    if (!which.contains(slot)) continue;
    out.addAll(_planSlot(week, slot, t, used));
  }
  out.sort((a, b) {
    final x = a.day.compareTo(b.day);
    return x != 0 ? x : slots.indexOf(a.slot).compareTo(slots.indexOf(b.slot));
  });
  return out;
}

final _retried = <String>{};

const _breakfastWords = ['pancake', 'egg', 'toast', 'oat', 'porridge', 'smoothie', 'bread', 'mandazi', 'chapati', 'omelette', 'sandwich', 'granola', 'uji', 'french toast'];

List<PlanPick> _planSlot(List<DateTime> week, String slot, DateTime t, Set<String> avoid) {
  final days = [for (final d in week) if (!d.isBefore(t) && app.meal(d, slot) == null) d];
  final taken = {...avoid, for (final d in week) ...slots.map((s) => app.meal(d, s)?.recipeId).whereType<String>()};
  // a small library can't fill 21 meals without repeats: breakfasts and lunches may come round again
  final repeatOk = slot != 'dinner';
  final recent = {for (final c in app.log) if (DateTime.now().difference(c.date).inDays < 4) c.recipeId};
  final rating = <String, List<int>>{};
  final again = <String>{};
  for (final c in app.log) {
    if (c.rating > 0) (rating[c.recipeId] ??= []).add(c.rating);
    if (c.again) again.add(c.recipeId);
  }
  final out = <PlanPick>[];
  String? lastCuisine;
  for (var k = 0; k < days.length; k++) {
    final d = days[k];
    final weekend = d.weekday >= 5; // Fri–Sun
    (double, String)? best;
    SavedRecipe? bestR;
    for (final r in app.recipes) {
      if (taken.contains(r.id)) continue;
      var s = 0.0;
      final reasons = <(double, String)>[];
      if (slot != 'dinner') {
        final mins = r.minutes?.toDouble() ?? 30;
        final course = '${r.card['course'] ?? ''}'.toLowerCase();
        final title = r.title.toLowerCase();
        if (slot == 'breakfast') {
          final isB = course.contains('breakfast') || course.contains('brunch') || _breakfastWords.any(title.contains);
          if (isB) {
            s += 5;
            reasons.add((3, 'a proper breakfast'));
          } else if (mins > 25) {
            continue; // no 45-minute stews before work
          }
          if (mins <= 20) {
            s += 2;
            reasons.add((1.6, '${mins.round()} min before the day starts'));
          }
        } else {
          if (mins > 50) continue;
          if (mins <= 35) {
            s += 2.5;
            reasons.add((1.6, 'a ${mins.round()} min lunch'));
          }
          if (course.contains('lunch') || course.contains('salad') || course.contains('side')) s += 2;
        }
      }
      // what's about to turn, earlier days weigh more
      for (final i in r.ingredients) {
        final p = app.pantry[Art.keyFor(i)];
        if (p != null && p.useSoon) {
          final v = 4 * (1 - k / 7);
          s += v;
          reasons.add((v, 'uses the ${p.name.toLowerCase()} before it turns'));
          break;
        }
      }
      final (h, n) = app.haveCount(r);
      if (n > 0) {
        s += 3 * h / n;
        if (h == n) reasons.add((2.5, 'everything is at home'));
      }
      final m = r.minutes?.toDouble();
      if (slot == 'dinner' && !weekend && m != null) {
        if (m <= 40) {
          s += 2;
          reasons.add((1.5, '${m.round()} min, easy weeknight'));
        } else if (m > 60) {
          s -= 2;
        }
      }
      if (slot == 'dinner' && weekend) {
        if (m != null && m > 50) {
          s += 1.5;
          reasons.add((1.4, 'a weekend cook, ${m.round()} min'));
        }
        if (!app.cooked(r.id)) {
          s += 1;
          reasons.add((1.2, 'something new for the weekend'));
        }
      }
      final rs = rating[r.id];
      if (rs != null) {
        final avg = rs.reduce((a, b) => a + b) / rs.length;
        s += avg * .5;
        if (avg >= 4) reasons.add((1.3, 'you rated it ${avg.toStringAsFixed(1)}'));
      }
      if (again.contains(r.id)) s += 1;
      if (recent.contains(r.id)) s -= 4;
      final cu = '${r.card['cuisine'] ?? ''}'.toLowerCase();
      if (cu.isNotEmpty && cu == lastCuisine) s -= 1.5;
      if (best == null || s > best.$1) {
        reasons.sort((a, b) => b.$1.compareTo(a.$1));
        best = (s, reasons.isEmpty ? 'a good fit for ${weekdays[d.weekday - 1]}' : reasons.first.$2);
        bestR = r;
      }
    }
    if (bestR == null && repeatOk && taken.isNotEmpty) {
      taken.clear(); // let favourites come round again, then try this day once more
      avoid.clear();
      if (k < days.length && !_retried.contains('$slot$k')) {
        _retried.add('$slot$k');
        k--;
        continue;
      }
    }
    if (bestR == null) break;
    out.add(PlanPick(d, slot, bestR, best!.$2));
    taken.add(bestR.id);
    avoid.add(bestR.id);
    lastCuisine = '${bestR.card['cuisine'] ?? ''}'.toLowerCase();
  }
  return out;
}

Future<void> openAutoPlan(BuildContext context, List<DateTime> week) => showMiseSheet(context, top: 110, (ctx) => _AutoPlan(week));

class _AutoPlan extends StatefulWidget {
  const _AutoPlan(this.week);
  final List<DateTime> week;
  @override
  State<_AutoPlan> createState() => _AutoPlanState();
}

class _AutoPlanState extends State<_AutoPlan> {
  final which = <String>{'breakfast', 'lunch', 'dinner'};
  late List<PlanPick> picks = _plan();
  bool shop = true;

  List<PlanPick> _plan() {
    _retried.clear();
    return autoPlan(widget.week, which: which);
  }

  /// Tap a day: swap it for the next best that isn't already in the plan.
  void _swap(int k) {
    final avoid = {for (final p in picks) p.r.id};
    _retried.clear();
    final alt = autoPlan([picks[k].day], avoid: avoid, which: {picks[k].slot}).where((p) => p.slot == picks[k].slot).toList();
    if (alt.isEmpty) {
      toast(context, 'That\'s every recipe that fits');
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      picks[k].r = alt.first.r;
      picks[k].why = alt.first.why;
    });
  }

  void _apply() {
    // breakfasts and lunches first: a dinner only adds leftovers to a lunch that's still empty
    for (final p in [...picks.where((p) => p.slot != 'dinner'), ...picks.where((p) => p.slot == 'dinner')]) {
      app.setMeal(p.day, p.slot, p.r.id);
    }
    final added = shop ? app.shopForWeek(widget.week) : 0;
    Events.log('auto_plan', {'n': picks.length, 'shop': shop});
    HapticFeedback.heavyImpact();
    Navigator.of(context).pop();
    toast(context, 'Planned ${picks.length} meal${picks.length == 1 ? '' : 's'}${added > 0 ? ' · $added to buy' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    if (picks.isEmpty && which.length == 3) {
      return Padding(
        padding: const EdgeInsets.all(26),
        child: Column(children: [
          const SizedBox(height: 30),
          const Mascot(size: 120, mood: Mood.oops),
          const SizedBox(height: 10),
          Text('Nothing left to plan', style: ts(20, w: FontWeight.w500)),
          const SizedBox(height: 4),
          Text('Every dinner this week is set, or the library is empty.', textAlign: TextAlign.center, style: ts(14.5, c: C.ink2)),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your week, planned', style: ts(28, w: FontWeight.w300, ls: -.015)),
              Text('${picks.length} meal${picks.length == 1 ? '' : 's'} · tap one to swap it', style: ts(14, c: C.ink2)),
            ]),
          ),
          const Mascot(size: 70, mood: Mood.happy),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          for (final s in slots)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Chip2(s[0].toUpperCase() + s.substring(1), on: which.contains(s), onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  which.contains(s) ? which.remove(s) : which.add(s);
                  picks = _plan();
                });
              }),
            ),
        ]),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: picks.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, k) {
              final p = picks[k];
              return Pressable(
                onTap: () => _swap(k),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
                  child: Row(children: [
                    Container(
                      width: 52,
                      height: 62,
                      decoration: ShapeDecoration(color: {'breakfast': C.peach, 'lunch': C.dhania}[p.slot] ?? C.butter, shape: squircle(16)),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(weekdays[p.day.weekday - 1].toUpperCase(), style: ts(11, w: FontWeight.w600, ls: .08)),
                        Text('${p.day.day}', style: ts(20, w: FontWeight.w300, h: 1.05)),
                        Text(p.slot.substring(0, 1).toUpperCase() + p.slot.substring(1, p.slot == 'breakfast' ? 5 : p.slot.length), style: ts(9.5, c: C.ink2)),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(width: 54, height: 62, child: RecipeCover(p.r, radius: 14, cache: 200)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                        child: Column(
                          key: ValueKey('${p.r.id}${p.slot}${p.day.day}'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15.5, w: FontWeight.w500)),
                            const SizedBox(height: 2),
                            Text(p.why, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, c: C.ink2, h: 1.3)),
                          ],
                        ),
                      ),
                    ),
                    Ico(Icons.sync_rounded, size: 18, color: C.ink3),
                    const SizedBox(width: 4),
                  ]),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Pressable(
          onTap: () => setState(() => shop = !shop),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              Icon(shop ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: shop ? C.ink : C.ink3),
              const SizedBox(width: 10),
              Text('Add what\'s missing to the grocery list', style: ts(14.5)),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(width: double.infinity, child: BlackPill('Plan it', icon: Icons.event_available_rounded, onTap: _apply)),
      ]),
    );
  }
}
