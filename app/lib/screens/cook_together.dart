import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../data/events.dart';
import '../extract/pipeline.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;

/// Cook a full meal: pick the dishes and when you want to eat. Mise staggers
/// the starts so everything lands on the table together (longest dish first)
/// and can remind you at each start.
Future<void> openCookTogether(BuildContext context, DateTime day) => showMiseSheet(context, top: 90, (ctx) => _Together(day));

class _Together extends StatefulWidget {
  const _Together(this.day);
  final DateTime day;
  @override
  State<_Together> createState() => _TogetherState();
}

class _TogetherState extends State<_Together> {
  late final picked = <String>{
    for (final s in slots)
      if (app.meal(widget.day, s) case final m?) m.recipeId,
  };
  late DateTime eat = () {
    final d = widget.day, now = DateTime.now();
    var t = DateTime(d.year, d.month, d.day, 19);
    // too late for 7pm today: tomorrow at 7pm if it's already night, else two hours from now
    if (t.isBefore(now)) t = now.hour >= 21 ? t.add(const Duration(days: 1)) : DateTime(now.year, now.month, now.day, now.hour + 2);
    return t;
  }();

  List<SavedRecipe> get dishes =>
      [for (final r in app.recipes) if (picked.contains(r.id)) r]..sort((a, b) => (b.minutes ?? 30).compareTo(a.minutes ?? 30));

  DateTime startOf(SavedRecipe r) => eat.subtract(Duration(minutes: (r.minutes ?? 30).round()));
  String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void _remind() {
    final ds = dishes;
    for (var k = 0; k < 6; k++) {
      Native.cancel(9300 + k).catchError((_) {});
    }
    var n = 0;
    for (var k = 0; k < ds.length && k < 6; k++) {
      final at = startOf(ds[k]);
      if (at.isBefore(DateTime.now())) continue;
      Native.schedule(9300 + k, at, 'Start the ${ds[k].title}', 'To eat at ${hm(eat)}. ${(ds[k].minutes ?? 30).round()} min.', route: 'recipe:${ds[k].id}');
      n++;
    }
    Events.log('cook_together', {'n': ds.length, 'eat': hm(eat)});
    HapticFeedback.heavyImpact();
    Navigator.of(context).pop();
    toast(context, n == 0 ? 'Those start times have passed' : 'Set $n reminder${n == 1 ? '' : 's'} · eat at ${hm(eat)}');
  }

  @override
  Widget build(BuildContext context) {
    final ds = dishes;
    final longest = ds.isEmpty ? 30.0 : (ds.first.minutes ?? 30).toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Cook a full meal', style: ts(28, w: FontWeight.w300, ls: -.015)),
        Text('Everything on the table at the same time', style: ts(14, c: C.ink2)),
        const SizedBox(height: 14),
        // when to eat
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          decoration: ShapeDecoration(color: C.butter, shape: squircle(22)),
          child: Row(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(eat.day == DateTime.now().day ? 'Eat at' : 'Eat tomorrow at', style: ts(12.5, c: C.ink2)),
              Text(hm(eat), style: ts(34, w: FontWeight.w300, h: 1.05, tab: true)),
            ]),
            const Spacer(),
            for (final (icon, by) in [(Icons.remove_rounded, -15), (Icons.add_rounded, 15)])
              Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => eat = eat.add(Duration(minutes: by)));
                },
                child: Container(
                  width: 44,
                  height: 44,
                  margin: const EdgeInsets.only(left: 8),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.ink.withValues(alpha: .25), width: 1.2)),
                  child: Icon(icon, size: 20, color: C.ink),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        // the timeline: one bar per dish, all ending at "eat"
        if (ds.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: ShapeDecoration(color: const Color(0xFF121212), shape: squircle(22)),
            child: Column(children: [
              for (final r in ds)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    SizedBox(width: 46, child: Text(hm(startOf(r)), style: ts(13, w: FontWeight.w500, c: C.saffron, tab: true))),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FractionallySizedBox(
                          widthFactor: ((r.minutes ?? 30) / longest).clamp(.12, 1.0),
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            alignment: Alignment.centerLeft,
                            decoration: ShapeDecoration(color: Colors.white.withValues(alpha: .12), shape: const StadiumBorder()),
                            child: Text('${r.title} · ${(r.minutes ?? 30).round()} min', maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: ts(12.5, c: const Color(0xFFF6F5F1))),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
            ]),
          ),
        const SizedBox(height: 14),
        Text('Dishes', style: ts(15, w: FontWeight.w500)),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
            for (final r in app.recipes)
              Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => picked.contains(r.id) ? picked.remove(r.id) : picked.add(r.id));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    SizedBox(width: 44, height: 44, child: RecipeCover(r, radius: 12, cache: 160)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15))),
                    Text('${(r.minutes ?? 30).round()} min', style: ts(13, c: C.ink3, tab: true)),
                    const SizedBox(width: 10),
                    Icon(picked.contains(r.id) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                        size: 22, color: picked.contains(r.id) ? C.ink : C.line),
                  ]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: BlackPill(
            ds.length < 2 ? 'Pick at least 2 dishes' : 'Remind me when to start each',
            icon: Icons.alarm_rounded,
            onTap: ds.length < 2 ? null : _remind,
          ),
        ),
      ]),
    );
  }
}
