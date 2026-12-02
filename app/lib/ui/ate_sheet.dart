import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../widgets.dart';
import 'kit.dart';

const mealSlots = ['breakfast', 'lunch', 'dinner', 'snack'];
const slotTimes = {'breakfast': (8, 0), 'lunch': (13, 0), 'dinner': (19, 0), 'snack': (16, 0)};

String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Which meal the hour most likely was.
String slotFor(DateTime t) => t.hour < 11 ? 'breakfast' : t.hour < 16 ? 'lunch' : t.hour < 22 ? 'dinner' : 'snack';

String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "Today · dinner · 19:00", "Yesterday · lunch · 13:10", "Sat 28 · …"
String whenLabel(CookEntry c) {
  final d = c.date, t = today();
  final day = DateTime(d.year, d.month, d.day);
  final dl = day == t ? 'Today' : day == t.subtract(const Duration(days: 1)) ? 'Yesterday' : '${weekdays[d.weekday - 1]} ${d.day}';
  return [dl, if (c.slot != null) c.slot!, hm(d)].join(' · ');
}

/// "I ate this": which meal, which day, what time, how much. Logged like a cooked
/// meal, so it counts in Wellness and on the Cooked page.
Future<CookEntry?> ateSheet(BuildContext context, SavedRecipe r, {DateTime? day, String? slot}) {
  final now = DateTime.now();
  var s = slot ?? slotFor(now);
  var d = day == null ? today() : DateTime(day.year, day.month, day.day);
  // a planned slot starts at its usual time; "now" when it's today and that time hasn't come yet
  DateTime defaultTime(DateTime dd, String sl) {
    final (h, m) = slotTimes[sl]!;
    final t = DateTime(dd.year, dd.month, dd.day, h, m);
    return t.isAfter(now) ? (dd == today() ? now : t) : t;
  }

  var at = slot == null && day == null ? now : defaultTime(d, s);
  var servings = 1.0;
  return showMiseSheet<CookEntry>(context, top: 300, (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final days = [for (var k = 0; k < 7; k++) today().subtract(Duration(days: k))];
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('I ate this', style: ts(28, w: FontWeight.w300, ls: -.015)),
              Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, c: C.ink2)),
              const SizedBox(height: 18),
              Text('Which meal', style: ts(13, c: C.ink2)),
              const SizedBox(height: 6),
              Seg(
                items: [for (final x in mealSlots) cap(x)],
                index: mealSlots.indexOf(s),
                onChanged: (k) => set(() {
                  s = mealSlots[k];
                  at = defaultTime(d, s);
                }),
              ),
              const SizedBox(height: 16),
              Text('When', style: ts(13, c: C.ink2)),
              const SizedBox(height: 6),
              SizedBox(
                height: 38,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final x in days)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Chip2(
                        x == today() ? 'Today' : x == today().subtract(const Duration(days: 1)) ? 'Yesterday' : '${weekdays[x.weekday - 1]} ${x.day}',
                        on: x == d,
                        onTap: () => set(() {
                          d = x;
                          at = DateTime(x.year, x.month, x.day, at.hour, at.minute);
                          if (at.isAfter(now)) at = now;
                        }),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                decoration: ShapeDecoration(color: C.butter, shape: squircle(22)),
                child: Row(children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('At', style: ts(12.5, c: C.onCream.withValues(alpha: .65))),
                    Text(hm(at), style: ts(32, w: FontWeight.w300, h: 1.05, c: C.onCream, tab: true)),
                  ]),
                  const Spacer(),
                  for (final (icon, by) in [(Icons.remove_rounded, -15), (Icons.add_rounded, 15)])
                    Pressable(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        final n = at.add(Duration(minutes: by));
                        if (n.isAfter(now) || n.day != at.day) return;
                        set(() => at = n);
                      },
                      child: Container(
                        width: 44,
                        height: 44,
                        margin: const EdgeInsets.only(left: 8),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.onCream.withValues(alpha: .25), width: 1.2)),
                        child: Icon(icon, size: 20, color: C.onCream),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 16),
              Text('How much', style: ts(13, c: C.ink2)),
              const SizedBox(height: 6),
              Row(children: [
                for (final v in const [.5, 1.0, 1.5, 2.0])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Chip2(v == .5 ? 'Half' : v == 1 ? '1 portion' : v == 1.5 ? '1½' : '2 portions', on: servings == v, onTap: () => set(() => servings = v)),
                  ),
              ]),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: BlackPill('Log it', icon: Icons.check_rounded, onTap: () {
                  HapticFeedback.mediumImpact();
                  final e = app.logAte(r.id, at, s, servings: servings);
                  Navigator.of(ctx).pop(e);
                }),
              ),
            ]),
          );
        },
      ));
}
