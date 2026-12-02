import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../data/events.dart';
import '../extract/art.dart';
import '../theme.dart' hide ts;
import '../theme.dart' as th;
import '../ui/kit.dart' show months, weekdays, Hatch;
import '../ui/share_card.dart';
import '../widgets.dart';
import '../screens/grocery.dart' show toast;
import 'wrapped_cards.dart';
import 'wrapped_data.dart';
import 'wrapped_gloss.dart';
import 'wrapped_insights.dart';
import 'wrapped_player.dart';
import 'wrapped_store.dart';

/// What the slides need besides the numbers.
class WCtx {
  WCtx(this.d, {this.sample = false, this.intention});
  final WrappedData d;
  final bool sample;
  final Map<String, dynamic>? intention; // last year's, reported in the yearly

  /// Every remarkable fact about this person's period, best first.
  late final List<Insight> insights = buildInsights(d);
  final _used = <String>{};
  final _picked = <String, List<Insight>>{};

  /// The best unused insights for a slide's topics (remembered per slide, so a
  /// rebuild shows the same tiles). Mixes tile kinds; never repeats a fact.
  List<Insight> pick(String slide, List<String> topics, {int n = 3, Set<String> not = const {}}) => _picked[slide] ??= () {
        final out = <Insight>[];
        bool ok(Insight i) =>
            !_used.contains(i.id) && !not.contains(i.id) && out.where((o) => o.kind == i.kind).length < (i.kind == TileKind.art ? 3 : 1);
        for (final topic in topics) {
          // the slide's own topic first, then its neighbours
          for (final i in insights) {
            if (out.length < n && i.topics.contains(topic) && !out.contains(i) && ok(i)) out.add(i);
          }
        }
        for (final i in insights) {
          if (out.length < 2 && ok(i) && !out.contains(i)) out.add(i); // never a lonely tile
        }
        _used.addAll(out.map((i) => i.id));
        return out;
      }();

  Period get p => d.p;
  String get label => p.yearly ? 'MISE · ${p.year}' : 'MISE · ${p.label.toUpperCase()}';

  List<ImageProvider> imagesFor(int a, int b) => [
        for (final r in [d.dish?.r, ...d.top.take(5).map((t) => t.recipe)])
          if (r?.thumb != null) FileImage(File(r!.thumb!)),
      ];
}

// ---------------------------------------------------------------- bits

/// Wrapped has its own colours whatever the app theme is: text defaults to ink.
TextStyle ts(double size, {FontWeight w = FontWeight.w400, Color c = K.ink, double h = 1.25, double ls = 0, bool tab = false}) =>
    th.ts(size, w: w, c: c, h: h, ls: ls, tab: tab);

String art(String key) => Art.pathFor(key);
const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
String ingName(String key) {
  final s = Art.label(key);
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

String dm(DateTime d) => '${d.day} ${months[d.month - 1].substring(0, 3)}';
String hm(double mins) {
  final m = mins.round();
  return m < 60 ? '$m min' : '${m ~/ 60}h ${m % 60}m';
}

Color pastelFor(String cat) => switch (cat) {
      'veg' || 'herb' || 'fruit' => V.lime,
      'meat' || 'seafood' || 'dairy' => V.tomato,
      'grain' || 'spice' || 'baking' => V.sun,
      _ => V.violet,
    };

TextStyle big(double s, {Color c = K.ink, FontWeight w = FontWeight.w300}) => ts(s, w: w, c: c, h: 1.02, ls: -.02);
TextStyle body(double s, {Color c = V.soft, FontWeight w = FontWeight.w400}) => ts(s, w: w, c: c, h: 1.35);
Widget eyebrow(String s, {Color c = V.faint}) => Text(s.toUpperCase(), style: ts(11.5, w: FontWeight.w600, c: c, ls: .14));

/// A recipe's cover: its photo, else a pastel tile with its signature object.
Widget cover(WRecipe? r, {double radius = 26, String? photo, int cache = 700}) {
  final f = photo ?? r?.thumb;
  return ClipRSuperellipse(borderRadius: BorderRadius.circular(radius),
    child: f != null && File(f).existsSync()
        ? Image.file(File(f), fit: BoxFit.cover, cacheWidth: cache, width: double.infinity, height: double.infinity)
        : ColoredBox(
            color: K.pastels[(r?.id.hashCode ?? 0).abs() % 5],
            child: Center(child: FractionallySizedBox(widthFactor: .55, child: Image.asset(art(r?.art ?? 'prep_bowl')))),
          ),
  );
}

/// Page frame: top clear of the progress bar, content from the top or bottom.
Widget page({required List<Widget> children, double top = 120, double bottom = 56, MainAxisAlignment align = MainAxisAlignment.start}) =>
    Padding(
      padding: EdgeInsets.fromLTRB(28, top, 28, bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: align, children: children),
    );

Widget pill(String s, {Color bg = K.surface, Color fg = K.ink, IconData? icon, VoidCallback? onTap}) => Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 6)],
          Text(s, style: ts(14.5, w: FontWeight.w500, c: fg)),
        ]),
      ),
    );

void shareWrapped(BuildContext context, WCtx c) {
  final pages = [if (c.d.persona != null) 'Persona', if (c.d.dish != null || c.d.top.isNotEmpty) c.p.yearly ? 'Top 5' : 'Dish', 'Summary'];
  if (!c.sample) Events.log('wrapped_shared', {'key': c.p.key});
  showCardSheet(
    context,
    title: c.p.yearly ? 'Share your year' : 'Share your week',
    fileName: 'mise-wrapped-${c.p.key}',
    pages: pages,
    builder: (f, k) => WrappedCard(c, f, pages[k.clamp(0, pages.length - 1)]),
  );
}

// ================================================================ weekly

List<WSlide> weeklySlides(WCtx c) {
  final d = c.d;
  final out = <WSlide>[_wCover(c)];
  if (d.tier >= 2) out.add(_wDots(c));
  if (d.tier >= 1 && d.dish != null) out.add(_wDish(c));
  if (d.tier >= 1 && d.hero != null) out.add(_wHero(c));
  if (d.tier >= 2) out.add(_wTime(c));
  out.add(_wSaves(c));
  if (d.tier >= 2 && (d.bought.values.fold(0, (a, b) => a + b) >= 3 || d.rescued.isNotEmpty)) out.add(_wSokoni(c));
  if (d.money != null) out.add(_lMoney(c));
  if (d.health != null) out.add(_lHealth(c));
  out.add(_finale(c));
  return out;
}

WSlide _wCover(WCtx c) {
  final d = c.d;
  if (d.n == 0) {
    return WSlide('cover', bg: V.sky, build: (t) {
      return page(children: [
        Rise(t, 0, eyebrow('${dm(d.p.from)} – ${dm(d.p.to.subtract(const Duration(days: 1)))}')),
        const Spacer(),
        Center(
          child: AnimatedBuilder(
            animation: t,
            builder: (_, ch) => Transform.translate(offset: Offset(0, -6 * (1 - iv(t, 0, .4, Curves.easeOutBack))), child: ch),
            child: Image.asset(art('garlic'), width: 230),
          ),
        ),
        const Spacer(),
        Rise(t, .1, Text('Quiet week.\nThe stove got a rest.', style: big(46))),
        const SizedBox(height: 14),
        Rise(t, .18, Text('No cooks logged this week, and that\'s fine. Here\'s what\'s waiting for you.', style: body(17))),
      ]);
    });
  }
  final arts = [for (final x in d.cooks) art(x.r?.art ?? d.hero?.$1 ?? 'prep_bowl')];
  return WSlide('cover', bg: V.mint, secs: 6.5, build: (t) {
    return Stack(children: [
      page(children: [
        Rise(t, 0, eyebrow('${dm(d.p.from)} – ${dm(d.p.to.subtract(const Duration(days: 1)))}')),
        const SizedBox(height: 10),
        CountUp(t, d.n, b: .35, style: big(210, w: FontWeight.w200)),
        Rise(t, .12, Text("You cooked ${d.n} time${d.n == 1 ? '' : 's'} this week.", style: big(34, w: FontWeight.w400))),
        const SizedBox(height: 10),
        Rise(t, .2, Text('${d.n} meal${d.n == 1 ? '' : 's'}. ${d.daysCooked} day${d.daysCooked == 1 ? '' : 's'}. The kitchen was on fire.', style: body(18))),
        if (d.streak >= 2) ...[
          const SizedBox(height: 16),
          Rise(t, .28, pill('${d.streak} weeks in a row', bg: K.butter)),
        ],
      ]),
      Positioned(left: 0, right: 0, bottom: 0, child: Pile(arts: arts.take(12).toList(), delay: .9, every: .22)),
      if (arts.length > 12)
        Positioned(right: 28, bottom: 26, child: Text('+${arts.length - 12}', style: ts(18, w: FontWeight.w500))),
    ]);
  });
}

WSlide _wDots(WCtx c) {
  final d = c.d;
  final head = d.planned > 0 ? 'Planned ${d.planned}.\nCooked ${d.plannedCooked}. Solid.' : '${d.n} meals on\nthe board.';
  return WSlide('dots', bg: V.night, dark: true, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('The week in dots', c: K.onPanel.withValues(alpha: .5))),
      const SizedBox(height: 12),
      Rise(t, .04, Text(head, style: big(44, c: K.onPanel))),
      const SizedBox(height: 40),
      Row(children: [
        const SizedBox(width: 34),
        for (final w in weekdays) Expanded(child: Center(child: Text(w.substring(0, 1), style: ts(13, w: FontWeight.w600, c: K.onPanel.withValues(alpha: .45))))),
      ]),
      const SizedBox(height: 10),
      for (var s = 0; s < 3; s++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            SizedBox(width: 34, child: Text('BLD'[s], style: ts(13, w: FontWeight.w600, c: K.onPanel.withValues(alpha: .45)))),
            for (var k = 0; k < 7; k++)
              Expanded(
                child: Center(
                  child: AnimatedBuilder(
                    animation: t,
                    builder: (_, ch) {
                      final v = iv(t, .12 + k * .03, .2 + k * .03, Curves.easeOutBack);
                      return Transform.scale(scale: v, child: ch);
                    },
                    child: Dot(d.grid[k].cells[s], size: 38),
                  ),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 18),
      Rise(t, .4, Wrap(spacing: 16, runSpacing: 8, children: [
        for (final (k, l) in [('cooked', 'Cooked'), ('leftover', 'Leftovers'), ('planned', 'Planned, not cooked')])
          Row(mainAxisSize: MainAxisSize.min, children: [Dot(k, size: 14), const SizedBox(width: 6), Text(l, style: ts(13, c: K.onPanel.withValues(alpha: .6)))]),
      ])),
      const Spacer(),
      Bento(c.pick('dots', ['plan', 'rhythm']), t, dark: true, at: .42),
    ]);
  });
}

WSlide _wDish(WCtx c) {
  final d = c.d;
  final x = d.dish!;
  final line = d.n == 1
      ? 'One meal, and it counted.'
      : (x.c.again ? 'You said you\'d make it again.' : (x.c.rating > 0 ? '${x.c.rating}/5 from you.' : 'Your pick of the week.'));
  return WSlide('dish', bg: V.tomato, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Dish of the week')),
      const SizedBox(height: 18),
      AspectRatio(
        aspectRatio: 1.12,
        child: Stack(children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: t,
              builder: (_, ch) {
                final v = iv(t, 0, .12);
                if (v == 1) return ch!;
                return ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 22 * (1 - v), sigmaY: 22 * (1 - v)), child: ch);
              },
              child: cover(x.r, photo: x.c.photo, radius: 34, cache: 1100),
            ),
          ),
          if (x.c.rating > 0)
            Positioned(
              right: 14,
              top: 14,
              child: Rise(t, .14, _glassChip('${'★' * x.c.rating}  ${x.c.rating}/5')),
            ),
        ]),
      ),
      const SizedBox(height: 22),
      Rise(t, .1, Text(x.r?.title ?? 'Something good', maxLines: 2, overflow: TextOverflow.ellipsis, style: big(36))),
      const SizedBox(height: 8),
      Rise(t, .18, Text(line, style: body(17))),
      const Spacer(),
      Bento(c.pick('dish', ['dish', 'explore']), t, accent: V.tomato, at: .3),
    ]);
  });
}

Widget _glassChip(String s) => ClipRRect(
      borderRadius: BorderRadius.circular(40),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .55),
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: Colors.white.withValues(alpha: .7), width: .6),
          ),
          child: Text(s, style: ts(14, w: FontWeight.w600)),
        ),
      ),
    );

WSlide _wHero(WCtx c) {
  final d = c.d;
  final (key, n, cat) = d.hero!;
  final name = ingName(key);
  return WSlide('hero', bg: pastelFor(cat), secs: 6, build: (t) {
    return Stack(children: [
      Positioned(
        left: 0,
        right: 0,
        top: 170,
        child: Center(
          child: AnimatedBuilder(
            animation: t,
            builder: (_, ch) {
              final v = iv(t, 0, .18, Curves.easeOutBack);
              return Transform.rotate(
                angle: (t.value - .5) * .2, // a slow 6° turn across the slide
                child: Transform.scale(scale: .4 + .6 * v, child: Opacity(opacity: iv(t, 0, .06), child: ch)),
              );
            },
            child: Container(
              decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 60, offset: const Offset(0, 30))]),
              child: Image.asset(art(key), width: 300),
            ),
          ),
        ),
      ),
      page(children: [
        Rise(t, 0, eyebrow('Hero ingredient')),
        const Spacer(),
        Rise(t, .14, Text('This week belonged to ${name.toLowerCase()}.', style: big(40))),
        const SizedBox(height: 10),
        Rise(t, .2, Text(n >= 2 ? '$name in $n of ${d.n} meals. Your usual.' : 'Starring: $name.', style: body(18))),
        const SizedBox(height: 22),
        Bento(c.pick('hero', ['ingredient', 'explore'], not: {'hero'}), t, accent: pastelFor(cat), at: .3),
      ]),
    ]);
  });
}

WSlide _wTime(WCtx c) {
  final d = c.d;
  final perDay = List<double>.filled(7, 0);
  for (final x in d.cooks) {
    perDay[x.c.at.weekday - 1] += x.minutes;
  }
  final maxDay = perDay.fold<double>(60, (a, b) => b > a ? b : a);
  final about = d.timedMostly ? '' : 'about ';
  String delta() {
    if (d.baselineMin == null) return 'Every minute of it worth it.';
    final x = (d.totalMin - d.baselineMin!).round();
    if (x.abs() < 10) return 'Right on your usual.';
    return '${x > 0 ? '+' : '−'}${x.abs()} min vs your usual.';
  }

  return WSlide('time', bg: V.pink, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Time at the stove')),
      const SizedBox(height: 12),
      CountUp(t, d.totalMin, b: .3, style: big(92, w: FontWeight.w200), format: (v) => '$about${hm(v.toDouble())}'.trim()),
      Rise(t, .14, Text(delta(), style: body(19, c: K.ink))),
      const Spacer(),
      SizedBox(
        height: 200,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var k = 0; k < 7; k++)
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                AnimatedBuilder(
                  animation: t,
                  builder: (_, _) {
                    final dots = (perDay[k] / maxDay * 9 * iv(t, .1 + k * .03, .3 + k * .03)).round();
                    return Column(children: [
                      for (var j = 0; j < dots; j++)
                        const Padding(padding: EdgeInsets.only(top: 5), child: Dot('cooked', size: 13, color: K.ink)),
                    ]);
                  },
                ),
                const SizedBox(height: 8),
                Text(weekdays[k].substring(0, 1), style: ts(13, w: FontWeight.w600, c: V.soft)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 22),
      Bento(c.pick('time', ['time', 'rhythm']), t, accent: V.pink, at: .34),
    ]);
  });
}

WSlide _wSaves(WCtx c) {
  final d = c.d;
  final S = d.saves.length;
  final stack = d.n == 0 && S == 0 ? d.waiting : d.saves.reversed.take(5).toList();
  final head = d.n == 0
      ? (S > 0 ? '$S saved this week,\nready when you are.' : 'Waiting for\nyou.')
      : (S > 0 ? 'Saved $S.\nCooked ${d.savesCooked} of them.' : 'No new saves.\nYou cooked from the shelf.');
  final cooked = {for (final x in d.cooks) x.c.recipeId};
  return WSlide('saves', bg: V.mint, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Saved vs cooked')),
      const SizedBox(height: 12),
      Rise(t, .04, Text(head, style: big(44))),
      const Spacer(),
      if (stack.isNotEmpty)
        SizedBox(
          height: 250,
          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
            for (var k = 0; k < stack.length; k++)
              AnimatedBuilder(
                animation: t,
                builder: (_, ch) {
                  final lift = cooked.contains(stack[k].id) ? iv(t, .25 + k * .05, .4 + k * .05, Curves.easeOutBack) : 0.0;
                  final spread = (k - (stack.length - 1) / 2);
                  return Transform.translate(
                    offset: Offset(spread * 58, -lift * 30 + spread.abs() * 8),
                    child: Transform.rotate(angle: spread * .09 * (1 - lift), child: Transform.scale(scale: 1 + lift * .08, child: ch)),
                  );
                },
                child: SizedBox(width: 150, height: 188, child: cover(stack[k], radius: 22)),
              ),
          ]),
        ),
      const SizedBox(height: 24),
      if (d.n > 0)
        Bento(c.pick('saves', ['saves', 'source']), t, accent: V.mint, at: .4)
      else if (d.waiting.isNotEmpty)
        Rise(t, .42, Text('The oldest one: ${d.waiting.first.title}.', style: body(17))),
    ]);
  });
}

WSlide _wSokoni(WCtx c) {
  final d = c.d;
  final pools = {
    'Mama mboga': ['tomato', 'sukuma_wiki', 'red_onion', 'dhania', 'carrot'],
    'Butchery': ['beef_cubes', 'chicken_thigh', 'steak', 'minced_beef'],
    'Supermarket': ['white_rice', 'butter', 'egg', 'soy_sauce', 'wheat_flour'],
  };
  return WSlide('sokoni', bg: V.lime, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('The market run')),
      const SizedBox(height: 12),
      Rise(t, .04, Text('Where it\nall came from.', style: big(44))),
      const SizedBox(height: 30),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final shop in shopOrder)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Column(children: [
                SizedBox(
                  height: 150,
                  child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                    for (var k = 0; k < (d.bought[shop] ?? 0).clamp(0, 5); k++)
                      AnimatedBuilder(
                        animation: t,
                        builder: (_, ch) {
                          final v = iv(t, .15 + k * .06 + shopOrder.indexOf(shop) * .03, .3 + k * .06 + shopOrder.indexOf(shop) * .03, Curves.bounceOut);
                          return Positioned(bottom: 6 + k * 18 + (1 - v) * 220, left: 10.0 + (k % 2) * 30, child: Opacity(opacity: v > 0 ? 1 : 0, child: ch));
                        },
                        child: Image.asset(art(pools[shop]![k % pools[shop]!.length]), width: 54, height: 54),
                      ),
                  ]),
                ),
                Container(
                  height: 70,
                  decoration: ShapeDecoration(color: K.surface.withValues(alpha: .7), shape: squircle(20)),
                  alignment: Alignment.center,
                  child: CountUp(t, d.bought[shop] ?? 0, a: .1, b: .35, style: big(34, w: FontWeight.w400)),
                ),
                const SizedBox(height: 8),
                Text(shop, style: ts(13.5, w: FontWeight.w500)),
              ]),
            ),
          ),
      ]),
      const Spacer(),
      if (d.rescued.isNotEmpty)
        Rise(t, .45, Text('You rescued the ${Art.label(d.rescued.first)} before it turned. Clean work.', style: body(19, c: K.ink))),
    ]);
  });
}

// ---------------------------------------------------------------- money and health (both)

String _k(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

Widget _tile(String top, String big_, Color bg, {Color fg = K.ink}) => Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: ShapeDecoration(color: bg, shape: squircle(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(top, style: ts(12.5, c: fg.withValues(alpha: .65))),
        const SizedBox(height: 6),
        Text(big_, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(21, w: FontWeight.w400, c: fg, h: 1.1)),
      ]),
    );

WSlide _lMoney(WCtx c) {
  final m = c.d.money!;
  final week = !c.p.yearly;
  final b = m.budget;
  return WSlide('money', bg: V.sun, secs: 6.5, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('The food money')),
      const SizedBox(height: 12),
      Rise(t, .04, Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('KES ', style: big(26, w: FontWeight.w400)),
        CountUp(t, m.spent, a: .06, b: .32, style: big(64), format: (v) => _k(v)),
      ])),
      Rise(t, .08, Text(week ? 'on food this week.' : 'on food this year.', style: body(20, c: K.ink))),
      const SizedBox(height: 22),
      if (b != null) ...[
        Rise(t, .14, ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: AnimatedBuilder(
            animation: t,
            builder: (_, _) => LinearProgressIndicator(
              value: (m.spent / b * iv(t, .16, .45)).clamp(0.0, 1.0),
              minHeight: 12,
              backgroundColor: K.ink.withValues(alpha: .12),
              color: K.ink,
            ),
          ),
        )),
        const SizedBox(height: 8),
        Rise(t, .18, Text(
          m.spent <= b ? 'KES ${_k(b - m.spent)} under your budget.' : 'KES ${_k(m.spent - b)} over your budget.',
          style: body(17, c: K.ink),
        )),
        if (week && m.days > 0) ...[
          const SizedBox(height: 14),
          Rise(t, .22, Row(children: [
            for (var i = 0; i < m.days; i++)
              Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(shape: BoxShape.circle, color: i < m.daysUnder ? K.ink : K.ink.withValues(alpha: .15)),
              ),
            const SizedBox(width: 4),
            Text('${m.daysUnder} of ${m.days} days on budget', style: ts(13.5, c: V.soft)),
          ])),
        ],
      ],
      const Spacer(),
      Rise(t, .3, Row(children: [
        if (m.perMeal != null) ...[Expanded(child: _tile('Each home meal', 'KES ${_k(m.perMeal!)}', K.surface)), const SizedBox(width: 10)],
        if (m.topKind != null) Expanded(child: _tile('Most went on', '${m.topKind}\n${(m.topShare * 100).round()}%', K.surface)),
      ])),
      const SizedBox(height: 10),
      if (m.eatingOut > 0)
        Rise(t, .36, _tile('Eating out, snacks and drinks', 'KES ${_k(m.eatingOut)}', const Color(0xFF121212), fg: const Color(0xFFF6F5F1))),
    ]);
  });
}

WSlide _lHealth(WCtx c) {
  final h = c.d.health!;
  return WSlide('health', bg: V.mint, secs: 6.5, build: (t) {
    final pr = h.proteinLine == null ? null : (h.proteinPerMeal / h.proteinLine!).clamp(0.0, 1.6);
    return page(children: [
      Rise(t, 0, eyebrow('Your plate')),
      const SizedBox(height: 12),
      Rise(t, .04, Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        CountUp(t, h.kcalPerMeal, a: .06, b: .32, style: big(64), format: (v) => _k((v / 10).round() * 10)),
        Text(' kcal', style: big(26, w: FontWeight.w400)),
      ])),
      Rise(t, .08, Text('a meal, on average, from ${h.meals} you logged.', style: body(20, c: K.ink))),
      const SizedBox(height: 24),
      if (pr != null) ...[
        Rise(t, .14, Text('Protein · ${h.proteinPerMeal.round()} g a meal', style: ts(14.5, w: FontWeight.w500))),
        const SizedBox(height: 8),
        Rise(t, .16, LayoutBuilder(builder: (_, k) => SizedBox(
          height: 18,
          child: Stack(children: [
            Positioned.fill(top: 3, bottom: 3, child: DecoratedBox(decoration: BoxDecoration(color: K.ink.withValues(alpha: .12), borderRadius: BorderRadius.circular(6)))),
            AnimatedBuilder(
              animation: t,
              builder: (_, _) => Positioned(left: 0, top: 3, bottom: 3, width: k.maxWidth * pr / 1.6 * iv(t, .18, .5),
                  child: DecoratedBox(decoration: BoxDecoration(color: K.ink, borderRadius: BorderRadius.circular(6)))),
            ),
            Positioned(left: k.maxWidth / 1.6 - 1, top: 0, bottom: 0, width: 2, child: const ColoredBox(color: K.ink)),
          ]),
        ))),
        const SizedBox(height: 6),
        Rise(t, .2, Text(pr >= 1 ? 'Every meal pulled its weight.' : 'The line is a meal\'s share of your day.', style: ts(13.5, c: V.soft))),
      ],
      const SizedBox(height: 22),
      if (h.waterDays > 0)
        Rise(t, .26, Row(children: [
          for (var i = 0; i < h.waterDays.clamp(0, 7); i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(i < h.waterHit ? Icons.water_drop_rounded : Icons.water_drop_outlined, size: 28, color: K.ink.withValues(alpha: i < h.waterHit ? 1 : .35)),
            ),
          const SizedBox(width: 6),
          Expanded(child: Text('Water goal on ${h.waterHit} of ${h.waterDays} days', style: ts(14, c: K.ink))),
        ])),
      const Spacer(),
      Rise(t, .34, Row(children: [
        if (h.best != null) ...[Expanded(child: _tile('Best at', h.best!, K.surface)), const SizedBox(width: 10)],
        if (h.lacking != null) Expanded(child: _tile('Ran low on', h.lacking!, const Color(0xFF121212), fg: const Color(0xFFF6F5F1))),
      ])),
    ]);
  });
}

// ---------------------------------------------------------------- finale (both)

WSlide _finale(WCtx c) => WSlide('finale', bg: V.night, dark: true, secs: 7, manual: true, build: (t) => _Finale(c, t));

class _Finale extends StatefulWidget {
  const _Finale(this.c, this.t);
  final WCtx c;
  final Animation<double> t;
  @override
  State<_Finale> createState() => _FinaleState();
}

class _FinaleState extends State<_Finale> {
  bool why = false;
  bool planned = false;
  String? picked;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted && widget.c.d.persona != null) HapticFeedback.heavyImpact();
    });
    picked = WrappedStore.intentionFor(widget.c.p.year)?['kind'] as String?;
  }

  void _plan() {
    final s = widget.c.d.suggestion;
    if (s == null || planned) return;
    if (widget.c.sample) {
      toast(context, 'Sample data · nothing was planned');
      return;
    }
    // first free dinner next week
    final mon = Period.week(DateTime.now()).to;
    for (var k = 0; k < 7; k++) {
      final day = DateTime(mon.year, mon.month, mon.day + k);
      if (app.meal(day, 'dinner') == null) {
        app.setMeal(day, 'dinner', s.$1.id);
        HapticFeedback.mediumImpact();
        setState(() => planned = true);
        toast(context, 'Planned for ${weekdays[k]} dinner');
        return;
      }
    }
    toast(context, 'Next week is already full');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, d = c.d, t = widget.t, p = d.persona;
    final y = d.p.yearly;
    return page(top: 110, children: [
      if (p != null) ...[
        Rise(t, 0, eyebrow(y ? '${d.p.year}, you were' : 'This week you were', c: K.onPanel.withValues(alpha: .5))),
        const SizedBox(height: 14),
        SizedBox(
          height: 170,
          child: Stack(clipBehavior: Clip.none, children: [
            for (var k = 0; k < 3; k++)
              AnimatedBuilder(
                animation: t,
                builder: (_, ch) {
                  final v = iv(t, .05 + k * .05, .2 + k * .05, Curves.easeOutBack);
                  return Positioned(
                    left: 10.0 + k * 108,
                    top: (k.isOdd ? 0 : 30) + (1 - v) * 80,
                    child: Opacity(opacity: v.clamp(0, 1), child: Transform.rotate(angle: (k - 1) * .2, child: ch)),
                  );
                },
                child: Image.asset(art(p.art[k]), width: 140, height: 140),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        Rise(t, .16, Text(p.name, style: big(52, c: K.saffron, w: FontWeight.w400))),
        const SizedBox(height: 10),
        Rise(t, .22, Text(p.line, style: body(18, c: K.onPanel))),
        const SizedBox(height: 14),
        Rise(t, .28, Pressable(
          onTap: () => setState(() => why = !why),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: ShapeDecoration(color: Colors.white.withValues(alpha: .08), shape: const StadiumBorder()),
              child: Text(why ? p.why : 'Why?', style: ts(13.5, w: FontWeight.w500, c: K.onPanel.withValues(alpha: .8))),
            ),
          ),
        )),
      ] else ...[
        Rise(t, 0, eyebrow(y ? '${d.p.year}' : 'Next week', c: K.onPanel.withValues(alpha: .5))),
        const SizedBox(height: 14),
        Rise(t, .06, Text(d.n == 0 ? 'Next week is\na fresh pot.' : 'A good start.\nKeep the stove warm.', style: big(46, c: K.onPanel))),
      ],
      if (d.milestones.isNotEmpty) ...[
        const SizedBox(height: 18),
        Rise(t, .34, Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in d.milestones) pill(m.label, bg: K.butter, icon: Icons.auto_awesome_rounded),
        ])),
      ],
      const Spacer(),
      if (!y && d.suggestion != null)
        Rise(t, .38, Container(
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(color: Colors.white.withValues(alpha: .07), shape: squircle(24)),
          child: Row(children: [
            SizedBox(width: 74, height: 74, child: cover(d.suggestion!.$1, radius: 18, cache: 300)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p == null ? 'Next week:' : 'Next week, try:', style: ts(13, c: K.onPanel.withValues(alpha: .55))),
                Text(d.suggestion!.$1.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(17, w: FontWeight.w500, c: K.onPanel, h: 1.2)),
                if (d.suggestion!.$2 != null)
                  Text('You already have the ${Art.label(d.suggestion!.$2!)}.', style: ts(13, c: K.onPanel.withValues(alpha: .55))),
              ]),
            ),
          ]),
        )),
      if (y && d.intentions.isNotEmpty) ...[
        Rise(t, .38, Text('One thing for ${d.p.year + 1}?', style: ts(14, w: FontWeight.w500, c: K.onPanel.withValues(alpha: .6)))),
        const SizedBox(height: 10),
        Rise(t, .42, Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in d.intentions)
            pill(i.label,
                bg: picked == i.kind ? K.saffron : Colors.white.withValues(alpha: .08),
                fg: picked == i.kind ? K.ink : K.onPanel,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => picked = i.kind);
                  if (!c.sample) WrappedStore.setIntention(d.p.year, i);
                }),
        ])),
      ],
      const SizedBox(height: 16),
      Rise(t, .45, Row(children: [
        if (!y && d.suggestion != null) ...[
          Expanded(child: pill(planned ? 'Planned' : 'Add to plan', bg: Colors.white.withValues(alpha: .1), fg: K.onPanel,
              icon: planned ? Icons.check_rounded : Icons.event_rounded, onTap: _plan)),
          const SizedBox(width: 10),
        ],
        Expanded(child: pill('Share', bg: K.saffron, icon: Icons.ios_share_rounded, onTap: () => shareWrapped(context, c))),
      ])),
    ]);
  }
}

// ================================================================ yearly

List<WSlide> yearlySlides(WCtx c) {
  final d = c.d;
  if (d.mini) {
    return [
      _yCover(c),
      _yNumber(c),
      if (d.quiz.isNotEmpty) _yQuiz(c),
      if (d.creators.isNotEmpty || d.platforms.isNotEmpty) _yCreators(c),
      _finale(c),
    ];
  }
  return [
    _yCover(c),
    _yNumber(c),
    _yHours(c),
    if (d.quiz.isNotEmpty) _yQuiz(c),
    if (d.top.isNotEmpty) _yTop(c),
    if (d.top.isNotEmpty) _yOne(c),
    if (d.topIngs.isNotEmpty) _yIngs(c),
    _yMonths(c),
    if (d.creators.isNotEmpty || d.platforms.isNotEmpty) _yCreators(c),
    _wSaves(c),
    if (d.days.isNotEmpty) _yDays(c),
    _yPlates(c),
    if (d.money != null) _lMoney(c),
    if (d.health != null) _lHealth(c),
    _yCompare(c),
    _finale(c),
  ];
}

WSlide _yCover(WCtx c) {
  final d = c.d;
  final arts = [
    for (var k = 0; k < 30; k++)
      art(d.topIngs.isEmpty ? ['tomato', 'garlic', 'red_onion', 'chilli', 'egg'][k % 5] : d.topIngs[k % d.topIngs.length].$1),
  ];
  return WSlide('cover', bg: V.pink, secs: 7, manual: true, build: (t) {
    return Stack(children: [
      Positioned(left: 0, right: 0, bottom: 0, child: Pile(arts: arts, every: .09, delay: .2, height: 460, sizes: [for (var k = 0; k < 30; k++) 64.0 + (k % 4) * 10])),
      page(children: [
        const SizedBox(height: 20),
        Rise(t, 0, Text('${d.p.year}.', style: big(120, w: FontWeight.w200))),
        Rise(t, .06, Text('Your year in\nthe kitchen.', style: big(52))),
        const SizedBox(height: 16),
        Rise(t, .14, Text(d.mini ? 'Since ${months[d.firstEver!.month - 1]}. Let\'s go.' : 'Let\'s go. Tap to start.', style: body(19, c: K.ink))),
      ]),
    ]);
  });
}

WSlide _yNumber(WCtx c) {
  final d = c.d;
  final days = d.yearGrid.length;
  final first = d.firstEver;
  return WSlide('number', bg: V.night, dark: true, secs: 7, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('The number', c: K.onPanel.withValues(alpha: .5))),
      const SizedBox(height: 8),
      Rise(t, .02, Text('You cooked', style: big(36, c: K.onPanel, w: FontWeight.w400))),
      CountUp(t, d.n, b: .3, style: big(170, c: K.saffron, w: FontWeight.w200)),
      Rise(t, .14, Text('${d.daysCooked} days with the stove on.', style: body(19, c: K.onPanel))),
      const Spacer(),
      // the year, one dot per day: Dec … Nov, filling month by month
      AnimatedBuilder(
        animation: t,
        builder: (_, _) {
          final upto = (iv(t, .15, .75, Curves.linear) * days).round();
          return Wrap(spacing: 3.2, runSpacing: 3.2, children: [
            for (var k = 0; k < days; k++)
              Dot(
                k > upto
                    ? 'empty'
                    : (first != null && d.p.from.add(Duration(days: k)).isBefore(DateTime(first.year, first.month, first.day))
                        ? 'before'
                        : (d.yearGrid[k] > 0 ? 'cooked' : 'empty')),
                size: 8.5,
              ),
          ]);
        },
      ),
    ]);
  });
}

WSlide _yHours(WCtx c) {
  final d = c.d;
  final about = d.timedMostly ? '' : 'about ';
  return WSlide('hours', bg: V.sun, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Hours')),
      const Spacer(),
      CountUp(t, d.totalMin / 60, b: .35, style: big(190, w: FontWeight.w200)),
      Rise(t, .12, Text('${about}hours at the stove.', style: big(38))),
      const SizedBox(height: 12),
      Rise(t, .2, Text('That\'s ${(d.totalMin / d.n.clamp(1, 1 << 30)).round()} min a cook, on average.', style: body(18))),
      const Spacer(),
      Bento(c.pick('hours', ['time', 'rhythm']), t, accent: V.sun, at: .3),
    ]);
  });
}

WSlide _yQuiz(WCtx c) => WSlide('quiz', bg: V.sky, secs: 6, manual: true, build: (t) => _Quiz(c, t));

class _Quiz extends StatefulWidget {
  const _Quiz(this.c, this.t);
  final WCtx c;
  final Animation<double> t;
  @override
  State<_Quiz> createState() => _QuizState();
}

class _QuizState extends State<_Quiz> {
  int? tapped;
  @override
  Widget build(BuildContext context) {
    final d = widget.c.d, t = widget.t;
    final right = d.quiz.indexWhere((q) => q.$2);
    final count = d.top.first.count;
    return page(children: [
      Rise(t, 0, eyebrow('Guess')),
      const SizedBox(height: 12),
      Rise(t, .04, Text(tapped == null ? 'Which one did\nyou cook most?' : (tapped == right ? 'Called it.\n$count times.' : 'Close. It was this,\n$count times.'),
          style: big(44))),
      const Spacer(),
      for (var k = 0; k < d.quiz.length; k++)
        Rise(t, .1 + k * .05, Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tapped != null
                ? null
                : () {
                    setState(() => tapped = k);
                    k == right ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
                  },
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 300),
              opacity: tapped == null || k == right ? 1 : .35,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.all(10),
                decoration: ShapeDecoration(
                  color: tapped != null && k == right ? K.saffron : K.surface,
                  shape: squircle(26),
                ),
                child: Row(children: [
                  SizedBox(width: 92, height: 92, child: cover(d.quiz[k].$1, radius: 18, cache: 300)),
                  const SizedBox(width: 16),
                  Expanded(child: Text(d.quiz[k].$1.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(19, w: FontWeight.w500, h: 1.2))),
                ]),
              ),
            ),
          ),
        )),
      const SizedBox(height: 4),
      Text(tapped == null ? 'Tap one' : 'Tap the right side to go on', style: body(14, c: V.faint)),
    ]);
  }
}

WSlide _yTop(WCtx c) {
  final top = c.d.top.take(5).toList();
  return WSlide('top', bg: V.tomato, secs: 7, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Your top ${top.length}')),
      const SizedBox(height: 12),
      Rise(t, .02, Text('Number one:\n${top.first.recipe.title}.', maxLines: 3, overflow: TextOverflow.ellipsis, style: big(34))),
      const Spacer(),
      for (var k = 0; k < top.length; k++)
        // revealed from five up to one
        Rise(t, .1 + (top.length - 1 - k) * .08, Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            SizedBox(width: 34, child: Text('${k + 1}', style: big(k == 0 ? 36 : 26, w: FontWeight.w300))),
            SizedBox(width: k == 0 ? 74 : 52, height: k == 0 ? 74 : 52, child: cover(top[k].recipe, radius: 16, cache: 300)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(top[k].recipe.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(k == 0 ? 19 : 16, w: FontWeight.w500, h: 1.15)),
                Text('${top[k].count} times', style: ts(13.5, c: V.soft)),
              ]),
            ),
          ]),
        )),
      const SizedBox(height: 8),
      Bento(c.pick('top', ['dish', 'explore'], n: 2), t, accent: V.tomato, at: .5),
    ]);
  });
}

WSlide _yOne(WCtx c) {
  final d = c.d;
  final one = d.top.first;
  final cs = d.cooks.where((x) => x.c.recipeId == one.recipe.id).toList();
  final monthsIn = {for (final x in cs) x.c.at.month}.length;
  return WSlide('one', bg: V.mint, secs: 6, build: (t) {
    return Stack(children: [
      Positioned(
        left: 20,
        right: 20,
        top: 96,
        bottom: 260,
        child: AnimatedBuilder(
          animation: t,
          builder: (_, ch) => Transform.scale(scale: 1.06 - .06 * iv(t, 0, 1, Curves.linear), child: ch),
          child: cover(one.recipe, photo: one.photo, radius: 36, cache: 1100),
        ),
      ),
      Positioned(
        left: 34,
        top: 116,
        child: Rise(t, .1, Wrap(direction: Axis.vertical, spacing: 8, children: [
          _glassChip('First made ${dm(cs.first.c.at)}'),
          _glassChip('${one.count} times'),
          if (one.avg > 0) _glassChip('${one.avg.toStringAsFixed(1)}/5 average'),
          _glassChip('in $monthsIn month${monthsIn == 1 ? '' : 's'}'),
        ])),
      ),
      Positioned(
        left: 28,
        right: 28,
        bottom: 56,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Rise(t, .16, Text(one.recipe.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: big(38))),
          const SizedBox(height: 8),
          Rise(t, .22, Text('First made ${dm(cs.first.c.at)}. Still going. This one\'s yours.', style: body(18))),
        ]),
      ),
    ]);
  });
}

WSlide _yIngs(WCtx c) {
  final d = c.d;
  final top = d.topIngs;
  final mx = top.first.$2;
  final arts = <String>[], sizes = <double>[];
  for (final (k, n) in top) {
    final copies = (n / mx * 5).ceil().clamp(1, 5);
    for (var j = 0; j < copies; j++) {
      arts.add(art(k));
      sizes.add(70 + 50 * n / mx);
    }
  }
  return WSlide('ings', bg: V.lime, secs: 7, build: (t) {
    return Stack(children: [
      Positioned(left: 0, right: 0, bottom: 0, child: Pile(arts: arts, sizes: sizes, every: .16, delay: .6, height: 420)),
      page(children: [
        Rise(t, 0, eyebrow('Top ingredients')),
        const SizedBox(height: 12),
        Rise(t, .04, Text('Your kitchen ran\non ${Art.label(top.first.$1)}.', style: big(42))),
        const SizedBox(height: 10),
        Rise(t, .1, Text('${ingName(top.first.$1)} showed up in ${top.first.$2} meals.', style: body(18))),
        const SizedBox(height: 18),
        for (var k = 1; k < top.length; k++)
          Rise(t, .14 + k * .04, Text('${k + 1}  ${ingName(top[k].$1)} · ${top[k].$2}', style: ts(16, w: FontWeight.w500, h: 1.6))),
      ]),
    ]);
  });
}

WSlide _yMonths(WCtx c) {
  final d = c.d;
  const names = ['Dec', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov'];
  var bestM = 0;
  for (var m = 0; m < 12; m++) {
    if (d.months[m] > d.months[bestM]) bestM = m;
  }
  final mx = d.months[bestM].clamp(1, 1 << 30);
  final startIdx = d.firstEver == null || d.firstEver!.isBefore(d.p.from) ? 0 : (d.firstEver!.month == 12 ? 0 : d.firstEver!.month);
  final full = months[(bestM + 11) % 12];
  return WSlide('months', bg: V.night, dark: true, secs: 7, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Month by month', c: K.onPanel.withValues(alpha: .5))),
      const SizedBox(height: 12),
      Rise(t, .04, Text('$full was your\nbiggest: ${d.months[bestM]} cooks.', style: big(42, c: K.onPanel))),
      const SizedBox(height: 10),
      if (d.monthTop[bestM] != null) Rise(t, .1, Text('$full was all ${shortDish(d.monthTop[bestM]!.title).toLowerCase()}.', style: body(18, c: K.onPanel))),
      const Spacer(),
      AnimatedBuilder(
        animation: t,
        builder: (_, _) {
          final sweep = (iv(t, .1, .8, Curves.linear) * 12).floor().clamp(0, 11);
          final r = d.monthTop[sweep];
          return Column(children: [
            SizedBox(
              height: 110,
              child: r == null
                  ? null
                  : Row(children: [
                      SizedBox(width: 96, height: 96, child: cover(r, radius: 20, cache: 300)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text('${names[sweep]} · ${r.title}', maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: ts(16, w: FontWeight.w500, c: K.onPanel)),
                      ),
                    ]),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 150,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var m = 0; m < 12; m++)
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (m < startIdx)
                        const SizedBox(width: 18, height: 60, child: Hatch(radius: 6))
                      else
                        for (var j = 0; j < (d.months[m] / mx * 8 * iv(t, .05 + m * .03, .25 + m * .03)).round(); j++)
                          Padding(padding: const EdgeInsets.only(top: 4), child: Dot(m == sweep ? 'cooked' : 'leftover', size: 12)),
                      const SizedBox(height: 8),
                      Text(names[m].substring(0, 1), style: ts(12, w: FontWeight.w600, c: K.onPanel.withValues(alpha: m == sweep ? 1 : .45))),
                    ]),
                  ),
              ]),
            ),
          ]);
        },
      ),
      const SizedBox(height: 14),
      Bento(c.pick('months', ['rhythm', 'plan']), t, dark: true, at: .55),
    ]);
  });
}

WSlide _yCreators(WCtx c) {
  final d = c.d;
  final total = d.platforms.values.fold(0, (a, b) => a + b);
  final topPlat = d.platforms.entries.isEmpty ? null : (d.platforms.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  final named = d.creators.length >= 3 || (d.mini && d.creators.isNotEmpty);
  return WSlide('creators', bg: V.mint, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Who fed you')),
      const SizedBox(height: 12),
      Rise(t, .04, Text(named ? '${d.creators.first.$1}\nfed you ${d.creators.first.$2} times.' : 'Most of your cooking\nstarted on $topPlat.',
          maxLines: 3, overflow: TextOverflow.ellipsis, style: big(40))),
      const SizedBox(height: 26),
      if (named)
        for (var k = 0; k < d.creators.length && k < 3; k++)
          Rise(t, .1 + k * .05, Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              SizedBox(width: 34, child: Text('${k + 1}', style: big(26))),
              Expanded(child: Text(d.creators[k].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(19, w: FontWeight.w500))),
              Text('${d.creators[k].$2}', style: ts(17, c: V.soft, tab: true)),
            ]),
          )),
      const Spacer(),
      if (total > 0) ...[
        Rise(t, .4, Row(children: [
          for (final e in d.platforms.entries)
            Expanded(
              flex: e.value,
              child: Container(height: 14, margin: const EdgeInsets.only(right: 3), decoration: ShapeDecoration(
                color: K.pastels[d.platforms.keys.toList().indexOf(e.key) % 5] == K.lilac ? K.ink : K.pastels[d.platforms.keys.toList().indexOf(e.key) % 5],
                shape: const StadiumBorder(),
              )),
            ),
        ])),
        const SizedBox(height: 10),
        Rise(t, .44, Text(d.platforms.entries.map((e) => '${e.key} ${(e.value * 100 / total).round()}%').join('  ·  '), style: body(15, c: K.ink))),
      ],
      const SizedBox(height: 16),
      Bento(c.pick('creators', ['source', 'saves', 'explore'], n: 2), t, accent: V.mint, at: .5),
    ]);
  });
}

WSlide _yDays(WCtx c) {
  final d = c.d;
  return WSlide('days', bg: V.night, dark: true, secs: 7, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow('Days to remember', c: K.onPanel.withValues(alpha: .5))),
      const SizedBox(height: 12),
      Rise(t, .04, Text('A few days\nworth keeping.', style: big(44, c: K.onPanel))),
      const Spacer(),
      for (var k = 0; k < d.days.length; k++)
        Rise(t, .12 + k * .1, Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(color: Colors.white.withValues(alpha: .07), shape: squircle(24)),
          child: Row(children: [
            Container(
              width: 70,
              height: 76,
              decoration: ShapeDecoration(color: K.saffron, shape: squircle(18)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('${d.days[k].day.day}', style: big(30, w: FontWeight.w400)),
                Text(months[d.days[k].day.month - 1].substring(0, 3).toUpperCase(), style: ts(11, w: FontWeight.w600, ls: .1)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.days[k].title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(18, w: FontWeight.w500, c: K.onPanel, h: 1.2)),
                const SizedBox(height: 2),
                Text(d.days[k].sub, style: ts(14, c: K.onPanel.withValues(alpha: .6))),
              ]),
            ),
            if (d.days[k].photo != null || d.days[k].recipe != null)
              SizedBox(width: 64, height: 64, child: cover(d.days[k].recipe, photo: d.days[k].photo, radius: 16, cache: 240)),
          ]),
        )),
    ]);
  });
}

WSlide _yPlates(WCtx c) {
  final d = c.d;
  final photos = d.plates.length >= 4;
  final n = photos ? d.plates.length : d.plateCovers.length;
  return WSlide('plates', bg: V.pink, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow(photos ? 'Your plates' : 'What you cooked from')),
      const SizedBox(height: 12),
      Rise(t, .04, Text('You made\nall of this.', style: big(46))),
      const Spacer(),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (var k = 0; k < n; k++)
            AnimatedBuilder(
              animation: t,
              builder: (_, ch) {
                final v = iv(t, .08 + k * .04, .22 + k * .04, Curves.easeOutBack);
                return Transform.scale(scale: v, child: ch);
              },
              child: photos ? cover(null, photo: d.plates[k], radius: 18, cache: 360) : cover(d.plateCovers[k], radius: 18, cache: 360),
            ),
        ],
      ),
    ]);
  });
}

WSlide _yCompare(WCtx c) {
  final d = c.d;
  final intent = c.intention;
  String? intentLine;
  if (intent != null) {
    final kind = intent['kind'], target = intent['target'] as int? ?? 0;
    final got = switch (kind) {
      'uncooked' => d.cooks.where((x) => x.firstTime).length,
      'cuisines' => d.cuisines,
      'weeks' => d.activeWeeks,
      _ => 0,
    };
    intentLine = 'Last year you said: ${intent['label']}. You got $got of $target.${got >= target ? ' Nailed it.' : ''}';
  }
  final rows = <(String, num, num)>[];
  String head;
  if (d.lastYearN != null) {
    rows.add(('Cooks', d.lastYearN!, d.n));
    if (d.lastYearFirstTimers != null) rows.add(('New dishes', d.lastYearFirstTimers!, d.firstTimers));
    final x = d.n - d.lastYearN!;
    head = x >= 0 ? '$x more meals\nthan last year.' : '${-x} fewer meals.\nStill cooking.';
  } else if (d.halves != null) {
    rows.add(('Cooks', d.halves!.$1, d.halves!.$2));
    head = d.halves!.$2 >= d.halves!.$1 ? 'You picked up\nspeed.' : 'A strong start.';
  } else {
    head = '${d.firstTimers} new dishes\nyou\'d never made.';
  }
  final labels = d.lastYearN != null ? ('${d.p.year - 1}', '${d.p.year}') : ('First half', 'Second half');
  return WSlide('compare', bg: V.lime, secs: 6, build: (t) {
    return page(children: [
      Rise(t, 0, eyebrow(d.lastYearN != null ? 'Year over year' : 'Your year')),
      const SizedBox(height: 12),
      Rise(t, .04, Text(head, style: big(44))),
      const SizedBox(height: 10),
      Rise(t, .1, Text('${d.firstTimers} new dishes · ${d.cuisines} cuisines${d.rescued.isNotEmpty ? ' · ${d.rescued.length} rescues' : ''}', style: body(18, c: K.ink))),
      const Spacer(),
      for (final (name, a, b) in rows) ...[
        Rise(t, .2, Text(name, style: ts(14, w: FontWeight.w600, c: V.soft))),
        const SizedBox(height: 8),
        for (final (lab, v, col) in [(labels.$1, a, K.surface), (labels.$2, b, K.ink)])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(width: 96, child: Text(lab, style: ts(14, c: V.soft))),
              Expanded(
                child: AnimatedBuilder(
                  animation: t,
                  builder: (_, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: (v / [a, b, 1].reduce((x, y) => x > y ? x : y) * iv(t, .25, .55)).clamp(.02, 1.0),
                    child: Container(height: 26, decoration: ShapeDecoration(color: col, shape: const StadiumBorder())),
                  ),
                ),
              ),
              SizedBox(width: 44, child: Text('$v', textAlign: TextAlign.right, style: ts(16, w: FontWeight.w500, tab: true))),
            ]),
          ),
        const SizedBox(height: 10),
      ],
      if (intentLine != null) Rise(t, .4, Text(intentLine, style: body(17, c: K.ink))),
      const SizedBox(height: 12),
      Bento(c.pick('compare', ['explore', 'market', 'ingredient']), t, accent: V.lime, at: .5),
    ]);
  });
}
