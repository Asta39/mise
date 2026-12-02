import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../extract/art.dart';
import '../theme.dart';
import '../widgets.dart';
import 'wrapped_data.dart';
import 'wrapped_player.dart';
import 'wrapped_source.dart';
import 'wrapped_store.dart';

/// Builds are cheap but read every recipe's meta: keep the last few.
final _memo = <String, WrappedData>{};
WrappedData wrappedFor(Period p) {
  final k = '${p.key}|${app.log.length}|${app.recipes.length}|${app.plan.length}';
  return _memo[k] ??= () {
    if (_memo.length > 8) _memo.clear();
    return buildWrapped(snapshotFromApp(), p, now: DateTime.now());
  }();
}

/// Home: the latest recap. Unopened → a big card near the top; opened → a
/// quiet row lower down until the next one drops (Sunday 18:00 / 1 Dec).
class WrappedHome extends StatelessWidget {
  const WrappedHome({super.key, required this.fresh});
  final bool fresh; // true: show unopened ones (top slot); false: opened ones (bottom slot)

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final items = <Widget>[];
    final y = Period.homeYear(now);
    if (y != null && WrappedStore.isSeen(y.key) != fresh) {
      final d = wrappedFor(y);
      if (d.n > 0) items.add(fresh ? _Big(y, d) : _Row(y, d));
    }
    final w = Period.homeWeek(now);
    if (WrappedStore.isSeen(w.key) != fresh) {
      final d = wrappedFor(w);
      // nothing at all happened that week (before you had Mise): no card
      if (d.n > 0 || d.saves.isNotEmpty) items.add(fresh ? _Big(w, d) : _Row(w, d));
    }
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: fresh ? 0 : 12, bottom: fresh ? 18 : 0),
      child: Column(children: [
        for (var k = 0; k < items.length; k++) ...[if (k > 0) const SizedBox(height: 10), items[k]],
      ]),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.p, this.d);
  final Period p;
  final WrappedData d;
  @override
  Widget build(BuildContext context) {
    final arts = <String>{
      if (d.persona != null) ...d.persona!.art.map(Art.pathFor),
      if (d.hero != null) Art.pathFor(d.hero!.$1),
      for (final c in d.cooks.reversed) if (c.r?.art != null) Art.pathFor(c.r!.art),
    }.take(3).toList();
    if (arts.isEmpty) arts.addAll([Art.pathFor('garlic'), Art.pathFor('tomato')]);
    final sub = d.n == 0
        ? 'A quiet week. ${d.saves.length} saved, ready when you are.'
        : '${d.n} meal${d.n == 1 ? '' : 's'}${d.hero != null ? ' · starring ${Art.label(d.hero!.$1)}' : ''}';
    return Pressable(
      onTap: () {
        HapticFeedback.mediumImpact();
        openWrapped(context, p).then((_) => app.changed());
      },
      child: Container(
        height: 168,
        decoration: ShapeDecoration(color: p.yearly ? C.saffron : const Color(0xFF121212), shape: squircle(30)),
        child: Stack(clipBehavior: Clip.none, children: [
          for (var k = 0; k < arts.length; k++)
            Positioned(
              right: -8.0 + k * 58,
              top: k.isOdd ? 6 : 40,
              child: Transform.rotate(angle: (k - 1) * .25, child: Image.asset(arts[k], width: k == 0 ? 120 : 84)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.yearly ? 'MISE · ${p.year}' : 'YOUR WEEK · ${p.label.toUpperCase()}',
                  style: ts(11, w: FontWeight.w600, c: (p.yearly ? Colors.black : Colors.white).withValues(alpha: .55), ls: .14)),
              const SizedBox(height: 8),
              SizedBox(
                width: 220,
                child: Text(p.yearly ? 'Your year in the\nkitchen is ready.' : 'Your week\nis served.',
                    style: ts(26, w: FontWeight.w300, c: p.yearly ? const Color(0xFF141414) : const Color(0xFFF6F5F1), h: 1.08)),
              ),
              const Spacer(),
              Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: p.yearly ? const Color(0xFF141414) : C.saffron, shape: BoxShape.circle),
                  child: Icon(Icons.play_arrow_rounded, size: 22, color: p.yearly ? C.saffron : const Color(0xFF141414)),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: ts(13.5, c: (p.yearly ? Colors.black : Colors.white).withValues(alpha: .7))),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.p, this.d);
  final Period p;
  final WrappedData d;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () => openWrapped(context, p).then((_) => app.changed()),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: ShapeDecoration(color: C.surface, shape: squircle(20)),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: p.yearly ? C.saffron : C.ink, shape: BoxShape.circle),
              child: Icon(Icons.replay_rounded, size: 18, color: p.yearly ? const Color(0xFF141414) : C.onInk),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(p.yearly ? 'Your ${p.year} in the kitchen' : '${p.label} recap · ${d.n} meal${d.n == 1 ? '' : 's'}',
                  style: ts(15, w: FontWeight.w500)),
            ),
            Ico(Icons.chevron_right_rounded, color: C.ink3),
          ]),
        ),
      );
}
