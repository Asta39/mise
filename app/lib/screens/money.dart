import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../data/events.dart';
import '../data/money.dart';
import '../data/settings.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../theme.dart';
import '../ui/charts.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import '../wrapped/wrapped_insights.dart' show TickGauge;
import 'grocery.dart' show toast;
import 'kitchen_photo.dart';
import '../data/mpesa.dart';
import '../native.dart';

/// Money: what you've spent on food, against a budget for the period you choose,
/// and what to change. Spend comes from ticked grocery items, scanned receipts
/// and anything you add by hand.
class MoneyScreen extends StatefulWidget {
  const MoneyScreen({super.key});
  @override
  State<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends State<MoneyScreen> {
  late Period period = app.budgetPeriod;
  int? bar;
  bool asking = false, allRows = false;
  List<Map>? review;
  String? openReceipt;

  @override
  void initState() {
    super.initState();
    Events.log('money_open');
  }

  Future<void> _ask(MoneyReport r) async {
    if (asking) return;
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    setState(() => asking = true);
    final now = DateTime.now();
    final last = inRange(app.spends, now.subtract(const Duration(days: 30)), now.add(const Duration(minutes: 1)));
    final items = <String, Map<String, dynamic>>{};
    for (final s in last) {
      final it = items.putIfAbsent('${s.group}|${s.name}', () => {'item': s.name.isEmpty ? s.group : s.name, 'group': s.group, 'times': 0, 'kes': 0});
      it['times'] = (it['times'] as int) + 1;
      it['kes'] = (it['kes'] as num) + s.kes;
    }
    try {
      final j = await Groq.json(
        system: 'You are a practical money coach for a home cook in Nairobi, Kenya. You get 30 days of food spending (KES) and the budget. '
            'Give at most 4 cards. kind is one of: cut (stop or sharply reduce buying this, it is not helping), swap (a cheaper way to get the same thing, '
            'e.g. buy in bulk, mama mboga instead of supermarket, a cheaper protein), keep (money well spent, keep doing it). '
            'Be specific to the items listed, short (title under 6 words, body under 28 words), friendly, no lecturing. '
            'save_kes is a realistic monthly saving in shillings (0 for keep).',
        user: jsonEncode({
          'budget': app.budgetKes == null ? null : {'kes': app.budgetKes, 'per': app.budgetPeriod.name},
          'spent_last_30_days': total(last).round(),
          'meals_cooked_last_30_days': app.log.where((c) => c.date.isAfter(now.subtract(const Duration(days: 30)))).length,
          'items': items.values.toList()..sort((a, b) => (b['kes'] as num).compareTo(a['kes'] as num)),
        }),
        schema: {
          'type': 'object',
          'additionalProperties': false,
          'required': ['cards'],
          'properties': {
            'cards': {
              'type': 'array',
              'items': {
                'type': 'object',
                'additionalProperties': false,
                'required': ['kind', 'title', 'body', 'save_kes'],
                'properties': {
                  'kind': {'type': 'string', 'enum': ['cut', 'swap', 'keep']},
                  'title': {'type': 'string'},
                  'body': {'type': 'string'},
                  'save_kes': {'type': 'number'},
                },
              },
            },
          },
        },
        name: 'money_check',
      );
      Events.log('money_check');
      if (mounted) setState(() => review = (j['cards'] as List).cast<Map>().take(4).toList());
    } catch (_) {
      if (mounted) toast(context, 'Couldn\'t get a money check. Try again?');
    } finally {
      if (mounted) setState(() => asking = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: barStyle(C.dark),
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: C.canvas,
          body: ListenableBuilder(
            listenable: app,
            builder: (context, _) {
              final r = buildMoney(
                all: app.spends,
                period: period,
                now: DateTime.now(),
                budgetKes: app.budgetKes,
                budgetPeriod: app.budgetPeriod,
                cooked: app.cookedKeys,
                budgetSince: app.budgetSince == null ? null : DateTime.fromMillisecondsSinceEpoch(app.budgetSince!),
                catBudgets: app.catBudgets,
              );
              return PhoneCanvas(
                child: Stack(children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(20, 52, 20, 150),
                    children: [
                      Row(children: [
                        IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop()),
                        const Spacer(),
                        IconBtn(icon: Icons.tune_rounded, onTap: () => budgetSheet(context)),
                      ]),
                      Text('Money', style: ts(40, w: FontWeight.w300, ls: -.02)),
                      Text(
                        r.rows.isEmpty ? 'Nothing spent ${period.noun} yet' : 'KES ${kesStr(r.spent)} on food ${period.noun}',
                        style: ts(15, c: C.ink2),
                      ),
                      const SizedBox(height: 16),
                      Seg(
                        items: [for (final p in Period.values) p.label],
                        index: period.index,
                        onChanged: (k) {
                          HapticFeedback.selectionClick();
                          setState(() {
                            period = Period.values[k];
                            bar = null;
                          });
                        },
                      ),
                      const SizedBox(height: 14),
                      _hero(r),
                      const SizedBox(height: 10),
                      _bento(r),
                      const SizedBox(height: 10),
                      _mpesaCard(),
                      const SizedBox(height: 14),
                      _chart(r),
                      if (r.byKind.isNotEmpty) ...[const SizedBox(height: 14), _where(r)],
                      for (final i in r.insights.where((i) => !const {'per_meal', 'streak', 'pace'}.contains(i.id))) ...[
                        const SizedBox(height: 14),
                        _insight(i),
                      ],
                      const SizedBox(height: 14),
                      _review(r),
                      if (app.receipts.isNotEmpty) ...[const SizedBox(height: 26), const Eyebrow('Receipts'), const SizedBox(height: 10), _receipts()],
                      if (r.rows.isNotEmpty) ...[const SizedBox(height: 26), Eyebrow('Spent ${period.noun}'), const SizedBox(height: 10), _rows(r)],
                      if (app.spend.isEmpty) _empty(),
                    ],
                  ),
                  const StatusScrim(),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 28,
                    child: Row(children: [
                      Expanded(
                        child: Pressable(
                          onTap: () => fillKitchenFromPhoto(context),
                          child: Container(
                            height: 56,
                            decoration: BoxDecoration(
                              color: C.surface,
                              borderRadius: BorderRadius.circular(28),
                              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 24, offset: const Offset(0, 10))],
                            ),
                            alignment: Alignment.center,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              const Ico(Icons.receipt_long_outlined, size: 20),
                              const SizedBox(width: 8),
                              Text('Scan a receipt', style: ts(15.5, w: FontWeight.w500)),
                            ]),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: BlackPill('Add a spend', icon: Icons.add_rounded, onTap: () => addSpendSheet(context))),
                    ]),
                  ),
                ]),
              );
            },
          ),
        ),
      );

  // ---------------- hero: black tick-gauge card ----------------

  Widget _hero(MoneyReport r) {
    const fg = Color(0xFFF6F5F1);
    final b = r.budget;
    final over = b != null && r.spent > b;
    final pace = r.insights.where((i) => i.id == 'pace').firstOrNull;
    return Pressable(
      onTap: () => budgetSheet(context),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
        decoration: ShapeDecoration(color: const Color(0xFF121212), shape: squircle(30)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Eyebrow(b == null ? 'Spent ${r.period.noun}' : (over ? 'Over budget ${r.period.noun}' : 'Left ${r.period.noun}'), color: fg.withValues(alpha: .5)),
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: 'KES ', style: ts(18, c: fg.withValues(alpha: .6))),
                  TextSpan(text: kesStr(b == null ? r.spent : (r.left!.abs())), style: ts(46, w: FontWeight.w200, c: over ? C.saffron : fg, h: 1, tab: true)),
                ]),
              ),
              const SizedBox(height: 8),
              if (b == null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: const ShapeDecoration(color: Color(0xFFF6F5F1), shape: StadiumBorder()),
                  child: Text('Set a budget', style: ts(13.5, w: FontWeight.w500, c: C.onCream)),
                )
              else ...[
                Text(
                  over
                      ? 'Spent ${kesStr(r.spent)} of ${kesStr(b)}'
                      : r.period == Period.day
                          ? 'Your daily share of the budget'
                          : r.partial
                              ? 'of KES ${kesStr(b)} since ${r.budgetFrom!.day} ${months[r.budgetFrom!.month - 1].substring(0, 3)} · ${kesStr(r.dailyShare!)} a day'
                              : r.daysLeft <= 1
                                  ? 'Last day of the ${r.period.name}'
                                  : 'KES ${kesStr(r.perDayLeft!)} a day for the next ${r.daysLeft} days',
                  style: ts(13.5, c: fg.withValues(alpha: .7)),
                ),
                if (pace != null) ...[
                  const SizedBox(height: 4),
                  Text(pace.tone == 'good' ? 'On pace to finish KES ${kesStr(pace.kes!)} under' : 'On pace to go KES ${kesStr(pace.kes!)} over',
                      style: ts(12.5, c: pace.tone == 'good' ? const Color(0xFF8CC084) : C.saffron)),
                ],
              ],
            ]),
          ),
          SizedBox(
            width: 120,
            height: 74,
            child: CustomPaint(painter: TickGauge(b == null ? 0 : r.used.clamp(0.0, 1.0), over ? C.saffron : const Color(0xFFF6F5F1))),
          ),
        ]),
      ),
    );
  }

  // ---------------- bento: butter dots + white card ----------------

  Widget _bento(MoneyReport r) {
    final now = DateTime.now();
    final allow = app.budgetKes == null ? null : convertBudget(app.budgetKes!, app.budgetPeriod, Period.day, now);
    // one dot per day of the period (a year shows its months)
    final states = <int>[];
    final buckets = r.period == Period.day ? bucketsFor(Period.week, now) : r.buckets;
    final yearly = r.period == Period.year;
    final since = r.trackFrom;
    for (final b in buckets) {
      if (b.from.isAfter(now) || (since != null && b.to.isBefore(since.add(const Duration(minutes: 1))))) {
        states.add(0);
      } else if (b.kes == 0) {
        states.add(3);
      } else if (allow == null) {
        states.add(1);
      } else {
        final cap = yearly ? convertBudget(app.budgetKes!, app.budgetPeriod, Period.month, b.from) : allow;
        states.add(b.kes <= cap ? 1 : 2);
      }
    }
    final under = since == null ? 0 : states.where((s) => s == 1 || s == 3).length;
    final perMeal = r.insights.where((i) => i.id == 'per_meal').firstOrNull;
    final streak = r.insights.where((i) => i.id == 'streak').firstOrNull;
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 11,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            decoration: ShapeDecoration(color: C.butter, shape: squircle(26)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(streak?.title ?? (allow == null ? 'Days you spent' : '$under ${yearly ? (under == 1 ? 'month' : 'months') : (under == 1 ? 'day' : 'days')} on budget'),
                  style: ts(13, w: FontWeight.w500, c: C.onCream)),
              Text(allow == null ? 'set a budget to see over / under' : 'saffron = over', style: ts(11.5, c: C.onCream.withValues(alpha: .6))),
              const Spacer(),
              DayDots(states: states, fg: C.onCream),
            ]),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 9,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            decoration: ShapeDecoration(color: C.surface, shape: squircle(26)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Each home meal', style: ts(13, c: C.ink2)),
              const Spacer(),
              Text(perMeal == null ? '—' : kesStr(perMeal.kes!), style: ts(36, w: FontWeight.w200, h: 1, tab: true)),
              Text(perMeal == null ? 'cook and tick to see' : 'KES ${r.period.noun}', style: ts(12, c: C.ink2)),
            ]),
          ),
        ),
      ]),
    );
  }

  // ---------------- M-Pesa ----------------

  Widget _mpesaCard() => Pressable(
        onTap: () => showMiseSheet(context, top: 110, (ctx) => const _Mpesa()),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: ShapeDecoration(color: C.dhania, shape: squircle(22)),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: const ShapeDecoration(color: Color(0xFF3E8E5A), shape: StadiumBorder()),
              child: const Center(child: Icon(Icons.sms_outlined, size: 20, color: Colors.white)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(app.lastMpesa == 0 ? 'Import from M-Pesa' : 'New M-Pesa payments?', style: ts(15.5, w: FontWeight.w500, c: C.onCream)),
                Text('Food shops and restaurants you paid, read on this phone', style: ts(12.5, c: C.onCream.withValues(alpha: .65))),
              ]),
            ),
            Ico(Icons.arrow_forward_rounded, size: 20, color: C.onCream),
          ]),
        ),
      );

  // ---------------- spend over time ----------------

  Widget _chart(MoneyReport r) {
    final now = DateTime.now();
    final per = switch (r.period) { Period.year => Period.month, _ => Period.day };
    final line = app.budgetKes == null ? null : convertBudget(app.budgetKes!, app.budgetPeriod, per, now);
    final hi = r.buckets.indexWhere((b) => b.isNow);
    final sel = bar == null || bar! >= r.buckets.length ? null : r.buckets[bar!];
    final peak = r.buckets.fold<Bucket?>(null, (a, b) => a == null || b.kes > a.kes ? b : a);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sel == null ? 'Spending' : _bucketName(sel, r.period), style: ts(13, c: C.ink2)),
              Text(sel == null ? (peak == null || peak.kes == 0 ? 'Nothing yet' : 'Biggest: ${_bucketName(peak, r.period)}') : 'KES ${kesStr(sel.kes)}',
                  style: ts(20, w: FontWeight.w400, tab: true)),
            ]),
          ),
          if (line != null)
            Row(children: [
              Container(width: 14, height: 2, color: C.saffron),
              const SizedBox(width: 6),
              Text('${kesStr(line)} ${per == Period.month ? 'a month' : 'a day'}', style: ts(12, c: C.ink2)),
            ]),
        ]),
        const SizedBox(height: 14),
        Bars(
          values: [for (final b in r.buckets) b.kes],
          line: line,
          highlight: bar == null ? hi : null,
          selected: bar,
          onTap: (i) {
            HapticFeedback.selectionClick();
            setState(() => bar = bar == i ? null : i);
          },
        ),
        const SizedBox(height: 6),
        Row(children: [
          for (var i = 0; i < r.buckets.length; i++)
            Expanded(
              child: Text(r.buckets[i].label,
                  textAlign: TextAlign.center,
                  style: ts(10.5, w: r.buckets[i].isNow ? FontWeight.w600 : FontWeight.w400, c: r.buckets[i].isNow ? C.ink : C.ink3)),
            ),
        ]),
      ]),
    );
  }

  String _bucketName(Bucket b, Period p) => p == Period.year
      ? months[b.from.month - 1]
      : b.isNow
          ? 'Today'
          : '${weekdays[b.from.weekday - 1]} ${b.from.day}';

  // ---------------- where it went ----------------

  Widget _where(MoneyReport r) {
    final l = r.byKind.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final sum = l.fold(0.0, (a, e) => a + e.value);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Where it went', style: ts(13, c: C.ink2)),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: SizedBox(
            height: 18,
            child: Row(children: [
              for (final e in l)
                Expanded(flex: (e.value / sum * 1000).round().clamp(1, 1000), child: Container(color: kindColors[e.key], margin: const EdgeInsets.only(right: 2))),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        for (final e in l)
          Pressable(
            onTap: () => _catBudget(e.key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(children: [
                Row(children: [
                  Container(width: 12, height: 12, decoration: ShapeDecoration(color: kindColors[e.key], shape: squircle(4))),
                  const SizedBox(width: 10),
                  Expanded(child: Text(e.key, style: ts(14.5))),
                  Text(r.catBudget[e.key] == null ? '${(e.value / sum * 100).round()}%' : 'of ${kesStr(r.catBudget[e.key]!)}',
                      style: ts(13, c: r.catBudget[e.key] != null && e.value > r.catBudget[e.key]! ? C.saffron : C.ink3, tab: true)),
                  const SizedBox(width: 12),
                  SizedBox(width: 74, child: Text(kesStr(e.value), textAlign: TextAlign.right, style: ts(14.5, w: FontWeight.w500, tab: true))),
                ]),
                if (r.catBudget[e.key] != null) ...[
                  const SizedBox(height: 5),
                  Padding(
                    padding: const EdgeInsets.only(left: 22),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: (e.value / r.catBudget[e.key]!).clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: C.ink.withValues(alpha: .07),
                        color: e.value > r.catBudget[e.key]! ? C.saffron : kindColors[e.key],
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        const SizedBox(height: 4),
        Text('Tap a category to give it a monthly budget.', style: ts(12, c: C.ink3)),
      ]),
    );
  }

  Future<void> _catBudget(String kind) {
    final c = TextEditingController(text: app.catBudgets[kind] == null ? '' : '${app.catBudgets[kind]!.round()}');
    return showMiseSheet(context, top: 470, (ctx) => Padding(
          padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(kind, style: ts(28, w: FontWeight.w300, ls: -.015)),
            Text('A monthly budget for this category. Empty turns it off.', style: ts(14, c: C.ink2)),
            const SizedBox(height: 14),
            numberField(c, kind == 'Eating out' ? '2,000' : '3,000'),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: BlackPill('Save', onTap: () {
                HapticFeedback.mediumImpact();
                app.setCatBudget(kind, double.tryParse(c.text));
                Navigator.of(ctx).pop();
              }),
            ),
          ]),
        ));
  }

  // ---------------- insight cards ----------------

  Widget _art(Item i, {double size = 40}) {
    final k = artKey(i.key, i.label);
    return k != null
        ? Image.asset(Art.pathFor(k, Art.catOf(k)), width: size, height: size)
        : SizedBox.square(dimension: size, child: Center(child: Ico(i.label == 'Eating out' ? Icons.restaurant_outlined : Icons.local_cafe_outlined, size: size * .5)));
  }

  Widget _insight(Insight i) {
    final dark = i.id == 'unused';
    final bg = switch (i.id) { 'unused' => const Color(0xFF121212), 'treats' => C.lilac, 'often' => C.surface, 'creep' || 'cat_over' => C.peach, 'cheaper' => C.dhania, _ => C.surface };
    final fg = dark ? const Color(0xFFF6F5F1) : (bg == C.surface ? C.ink : C.onCream);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: ShapeDecoration(color: bg, shape: squircle(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(i.title, style: ts(19, w: FontWeight.w500, c: fg, h: 1.2))),
          if (i.kes != null) Text('KES ${kesStr(i.kes!)}', style: ts(15, w: FontWeight.w500, c: dark ? C.saffron : fg, tab: true)),
        ]),
        const SizedBox(height: 6),
        Text(i.body, style: ts(13.5, c: fg.withValues(alpha: .7), h: 1.4)),
        if (i.items.isNotEmpty) ...[
          const SizedBox(height: 12),
          if (i.id == 'often')
            Wrap(spacing: 6, runSpacing: 10, children: [
              for (final it in i.items)
                SizedBox(
                  width: 70,
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      _art(it, size: 52),
                      Positioned(
                        right: -6,
                        top: -4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: ShapeDecoration(color: C.ink, shape: const StadiumBorder()),
                          child: Text('×${it.n}', style: ts(11, w: FontWeight.w600, c: C.onInk)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(it.label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(12, c: fg)),
                    Text(kesStr(it.kes), style: ts(11.5, c: fg.withValues(alpha: .55), tab: true)),
                  ]),
                ),
            ])
          else
            for (final it in i.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  _art(it, size: 34),
                  const SizedBox(width: 10),
                  Expanded(child: Text(it.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, c: fg))),
                  if (it.extra != null) Text('${it.extra}  ', style: ts(12.5, c: fg.withValues(alpha: .55))),
                  if (it.n > 1 && it.extra == null) Text('×${it.n}  ', style: ts(12.5, c: fg.withValues(alpha: .55))),
                  Text(kesStr(it.kes), style: ts(14.5, w: FontWeight.w500, c: fg, tab: true)),
                ]),
              ),
        ],
      ]),
    );
  }

  // ---------------- AI money check ----------------

  Widget _review(MoneyReport r) {
    if (review != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Eyebrow('Mise\'s money check'),
        const SizedBox(height: 10),
        for (final c in review!)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: ShapeDecoration(
                  color: switch ('${c['kind']}') { 'cut' => C.peach, 'swap' => C.butter, _ => C.dhania },
                  shape: const StadiumBorder(),
                ),
                child: Text('${c['kind']}'.toUpperCase(), style: ts(10.5, w: FontWeight.w600, c: C.onCream, ls: .06)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${c['title']}', style: ts(16, w: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text('${c['body']}', style: ts(13.5, c: C.ink2, h: 1.4)),
                  if ((c['save_kes'] as num? ?? 0) > 0) ...[
                    const SizedBox(height: 6),
                    Text('Save about KES ${kesStr(c['save_kes'] as num)} a month', style: ts(12.5, w: FontWeight.w500, c: C.success)),
                  ],
                ]),
              ),
            ]),
          ),
      ]);
    }
    if (app.spend.length < 3) return const SizedBox.shrink();
    return Pressable(
      onTap: () => _ask(r),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 18, 8),
        decoration: ShapeDecoration(color: C.powder, shape: squircle(26)),
        child: Row(children: [
          Mascot(size: 72, mood: asking ? Mood.think : Mood.happy, tappable: false),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asking ? 'Looking at your month…' : 'Ask Mise for a money check', style: ts(16.5, w: FontWeight.w500, c: C.onCream)),
              Text('What to cut, what to swap, what\'s worth it', style: ts(13, c: C.onCream.withValues(alpha: .65))),
            ]),
          ),
          if (asking) SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: C.onCream)) else Ico(Icons.arrow_forward_rounded, color: C.onCream),
        ]),
      ),
    );
  }

  // ---------------- receipts & rows ----------------

  Widget _receipts() {
    final l = app.receipts.reversed.toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
      child: Column(children: [
        for (final r in l) ...[
          Pressable(
            onTap: () => setState(() => openReceipt = openReceipt == r['id'] ? null : r['id'] as String),
            onLongPress: () => _confirmDelete('Delete this receipt?', 'Its ${r['n']} items come off your spending. Your kitchen stays as it is.',
                () => app.removeReceipt(r['id'] as String)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: ShapeDecoration(color: C.sunken, shape: squircle(12)),
                  child: const Center(child: Ico(Icons.receipt_long_outlined, size: 20)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['store'] ?? 'Receipt'}', style: ts(15, w: FontWeight.w500)),
                    Text('${_when(DateTime.fromMillisecondsSinceEpoch(r['t'] as int))} · ${r['n']} food item${r['n'] == 1 ? '' : 's'}',
                        style: ts(12.5, c: C.ink3)),
                  ]),
                ),
                Text('KES ${kesStr(r['total'] as num)}', style: ts(15, w: FontWeight.w500, tab: true)),
              ]),
            ),
          ),
          if (openReceipt == r['id']) ...[
            for (final s in app.spends.where((s) => s.rid == r['id']))
              Padding(
                padding: const EdgeInsets.fromLTRB(52, 2, 0, 2),
                child: Row(children: [
                  Expanded(child: Text(s.name, style: ts(13.5, c: C.ink2))),
                  Text(kesStr(s.kes), style: ts(13.5, c: C.ink2, tab: true)),
                ]),
              ),
            if ((r['total'] as num) - (r['food'] as num) > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(52, 2, 0, 8),
                child: Row(children: [
                  Expanded(child: Text('Other items (not food)', style: ts(13.5, c: C.ink3))),
                  Text(kesStr((r['total'] as num) - (r['food'] as num)), style: ts(13.5, c: C.ink3, tab: true)),
                ]),
              ),
          ],
        ],
      ]),
    );
  }

  Widget _rows(MoneyReport r) {
    final l = allRows ? r.rows : r.rows.take(12).toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(22)),
      child: Column(children: [
        for (final s in l)
          Pressable(
            onLongPress: s.src != 'manual' && s.src != 'mpesa'
                ? null
                : () => _confirmDelete('Delete this spend?', '${s.name.isEmpty ? s.kind : s.name}, KES ${kesStr(s.kes)}', () => app.removeSpendAt(s.t)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: artKey(s.key, s.name) != null
                      ? Image.asset(Art.pathFor(artKey(s.key, s.name), s.cat))
                      : Container(
                          decoration: ShapeDecoration(color: kindColors[s.group]!.withValues(alpha: .35), shape: squircle(12)),
                          child: Center(
                              child: Ico(s.group == 'Eating out' ? Icons.restaurant_outlined : s.group == 'Drinks & snacks' ? Icons.local_cafe_outlined : Icons.shopping_bag_outlined,
                                  size: 20)),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name.isEmpty ? (s.kind ?? 'Spend') : s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15)),
                    Text('${_when(s.at)} · ${switch (s.src) { 'receipt' => 'receipt', 'manual' => s.kind ?? 'added', 'mpesa' => 'M-Pesa · ${s.kind ?? ''}', _ => s.shop ?? 'grocery list' }}',
                        style: ts(12.5, c: C.ink3)),
                  ]),
                ),
                Text(kesStr(s.kes), style: ts(15, w: FontWeight.w500, tab: true)),
              ]),
            ),
          ),
        if (r.rows.length > 12)
          Pressable(
            onTap: () => setState(() => allRows = !allRows),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(allRows ? 'Show less' : 'Show all ${r.rows.length}', style: ts(14, w: FontWeight.w500, c: C.ink2)),
            ),
          ),
      ]),
    );
  }

  Widget _empty() => Padding(
        padding: const EdgeInsets.only(top: 30),
        child: Column(children: [
          const Mascot(size: 120, mood: Mood.listen),
          const SizedBox(height: 8),
          Text('Your spending shows up here', style: ts(18, w: FontWeight.w500)),
          const SizedBox(height: 4),
          Text('Tick priced items off the grocery list, scan a receipt, or add a spend.',
              textAlign: TextAlign.center, style: ts(14, c: C.ink2, h: 1.4)),
        ]),
      );

  String _when(DateTime d) {
    final t = today();
    final day = DateTime(d.year, d.month, d.day);
    final hm = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (day == t) return 'Today $hm';
    if (day == t.subtract(const Duration(days: 1))) return 'Yesterday';
    return '${weekdays[d.weekday - 1]} ${d.day} ${months[d.month - 1].substring(0, 3)}';
  }

  Future<void> _confirmDelete(String title, String body, VoidCallback go) async {
    HapticFeedback.mediumImpact();
    final ok = await showMiseSheet<bool>(context, top: 640, (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: ts(24, w: FontWeight.w300)),
            const SizedBox(height: 6),
            Text(body, style: ts(14.5, c: C.ink2, h: 1.4)),
            const Spacer(),
            Row(children: [
              Expanded(child: _plain('Keep', () => Navigator.of(ctx).pop(false))),
              const SizedBox(width: 10),
              Expanded(child: BlackPill('Delete', onTap: () => Navigator.of(ctx).pop(true))),
            ]),
          ]),
        ));
    if (ok == true) go();
  }
}

/// The picture for a spend: its catalogue key, else one matched from its name, else none (an icon is drawn).
String? artKey(String? key, String name) {
  if (key != null && !key.startsWith('x_')) return key;
  return Art.keyForText(name.toLowerCase());
}

Widget _plain(String t, VoidCallback onTap) => Pressable(
      onTap: onTap,
      child: Container(
        height: 56,
        alignment: Alignment.center,
        decoration: ShapeDecoration(color: C.sunken, shape: const StadiumBorder()),
        child: Text(t, style: ts(16, w: FontWeight.w500)),
      ),
    );

/// A big number field in the Mise style.
Widget numberField(TextEditingController c, String hint, {String prefix = 'KES ', bool autofocus = true}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: ShapeDecoration(color: C.surface, shape: squircle(20)),
      child: Row(children: [
        if (prefix.isNotEmpty) Text(prefix, style: ts(20, c: C.ink3)),
        Expanded(
          child: TextField(
            controller: c,
            autofocus: autofocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            style: ts(30, w: FontWeight.w300, tab: true),
            cursorColor: C.ink,
            decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: ts(30, w: FontWeight.w300, c: C.ink3)),
          ),
        ),
      ]),
    );

/// Budget: amount + the period it's for.
Future<void> budgetSheet(BuildContext context) {
  final c = TextEditingController(text: app.budgetKes == null ? '' : '${app.budgetKes!.round()}');
  var p = app.budgetPeriod;
  return showMiseSheet(context, top: 380, (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Food budget', style: ts(28, w: FontWeight.w300, ls: -.015)),
            Text('Groceries, receipts and anything you add count towards it.', style: ts(14, c: C.ink2)),
            const SizedBox(height: 16),
            Seg(items: [for (final x in Period.values) x.label], index: p.index, onChanged: (k) => set(() => p = Period.values[k])),
            const SizedBox(height: 12),
            numberField(c, p == Period.day ? '500' : p == Period.week ? '3,500' : p == Period.month ? '15,000' : '180,000'),
            const SizedBox(height: 8),
            Builder(builder: (_) {
              final v = double.tryParse(c.text);
              if (v == null || v <= 0) return Text('Leave it empty to turn the budget off.', style: ts(13, c: C.ink3));
              final now = DateTime.now();
              return Text(
                'About KES ${kesStr(convertBudget(v, p, Period.day, now))} a day · ${kesStr(convertBudget(v, p, Period.week, now))} a week · ${kesStr(convertBudget(v, p, Period.month, now))} a month',
                style: ts(13, c: C.ink2),
              );
            }),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: BlackPill('Save', onTap: () {
                HapticFeedback.mediumImpact();
                app.setBudget(double.tryParse(c.text), p);
                Navigator.of(ctx).pop();
              }),
            ),
          ]),
        ),
      ));
}

/// Something you paid for that isn't on the grocery list.
Future<void> addSpendSheet(BuildContext context) {
  final amount = TextEditingController(), what = TextEditingController();
  var kind = 'Groceries';
  return showMiseSheet(context, top: 330, (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Add a spend', style: ts(28, w: FontWeight.w300, ls: -.015)),
            Text('Lunch out, a delivery, a quick shop.', style: ts(14, c: C.ink2)),
            const SizedBox(height: 16),
            numberField(amount, '0'),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: ShapeDecoration(color: C.surface, shape: squircle(20)),
              child: TextField(
                controller: what,
                textCapitalization: TextCapitalization.sentences,
                style: ts(17),
                cursorColor: C.ink,
                decoration: InputDecoration(border: InputBorder.none, hintText: 'What was it? (optional)', hintStyle: ts(17, c: C.ink3)),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final k in manualKinds) Chip2(k, on: kind == k, onTap: () => set(() => kind = k)),
            ]),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: BlackPill('Add', icon: Icons.add_rounded, onTap: () {
                final v = double.tryParse(amount.text);
                if (v == null || v <= 0) return;
                HapticFeedback.mediumImpact();
                app.addSpend(v, what.text.trim(), kind);
                Navigator.of(ctx).pop();
                toast(context, 'Added KES ${kesStr(v)}');
              }),
            ),
          ]),
        ),
      ));
}


/// Import food payments from M-Pesa messages: explain, ask, then let you pick.
class _Mpesa extends StatefulWidget {
  const _Mpesa();
  @override
  State<_Mpesa> createState() => _MpesaState();
}

class _MpesaState extends State<_Mpesa> {
  int step = 0; // 0 explain, 1 reading, 2 pick, 3 nothing / denied
  String? note;
  List<MpesaPayment> found = [];
  final picked = <String>{};
  final kindOf = <String, String>{};
  final dupes = <String>{};
  int newest = 0;

  Future<void> _go() async {
    final ok = await Native.smsAccess();
    if (!ok) {
      setState(() {
        step = 3;
        note = 'Mise needs to read your messages for this. You can allow it any time from here.';
      });
      return;
    }
    setState(() => step = 1);
    final since = app.lastMpesa > 0 ? app.lastMpesa : DateTime.now().subtract(const Duration(days: 60)).millisecondsSinceEpoch;
    final msgs = await Native.mpesaMessages(since);
    final have = app.mpesaCodes;
    final out = <MpesaPayment>[];
    for (final m in msgs) {
      newest = (m['t'] as int) > newest ? m['t'] as int : newest;
      final p = parseMpesa('${m['body']}');
      if (p != null && !have.contains(p.code) && !out.any((o) => o.code == p.code)) out.add(p);
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    for (final p in out) {
      kindOf[p.code] = p.kind ?? 'Groceries';
      // the same shop and amount as a receipt you scanned that day: probably the same shop visit
      final dupe = app.receipts.any((r) {
        final t = DateTime.fromMillisecondsSinceEpoch(r['t'] as int);
        return t.year == p.at.year && t.month == p.at.month && t.day == p.at.day && ((r['total'] as num) - p.kes).abs() < 1;
      });
      if (dupe) dupes.add(p.code);
      if (p.food && !dupe) picked.add(p.code);
    }
    if (!mounted) return;
    setState(() {
      found = out;
      step = out.isEmpty ? 3 : 2;
      note = out.isEmpty ? 'No new payments to shops since you last looked.' : null;
    });
    if (out.isEmpty && newest > 0) app.addMpesa(const [], newest);
  }

  void _add() {
    final sel = [
      for (final p in found)
        if (picked.contains(p.code)) (code: p.code, kes: p.kes, merchant: p.merchant, at: p.at, kind: kindOf[p.code]!)
    ];
    app.addMpesa(sel, newest);
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop();
    toast(context, sel.isEmpty ? 'Nothing added' : 'Added ${sel.length} from M-Pesa');
  }

  Widget _row(MpesaPayment p) {
    final on = picked.contains(p.code);
    final k = kindOf[p.code]!;
    return Pressable(
      onTap: () => setState(() => on ? picked.remove(p.code) : picked.add(p.code)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 22, color: on ? C.ink : C.line),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.merchant, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15)),
              Text(
                '${weekdays[p.at.weekday - 1]} ${p.at.day} ${months[p.at.month - 1].substring(0, 3)}${dupes.contains(p.code) ? ' · matches a receipt you scanned' : ''}',
                style: ts(12.5, c: dupes.contains(p.code) ? C.saffron : C.ink3),
              ),
            ]),
          ),
          Pressable(
            onTap: () => setState(() => kindOf[p.code] = k == 'Groceries' ? 'Eating out' : 'Groceries'),
            child: Container(
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: ShapeDecoration(color: (kindColors[k] ?? C.sunken).withValues(alpha: .35), shape: const StadiumBorder()),
              child: Text(k, style: ts(11.5, w: FontWeight.w500)),
            ),
          ),
          Text(kesStr(p.kes), style: ts(15, w: FontWeight.w500, tab: true)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (step == 0 || step == 3) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('From M-Pesa', style: ts(28, w: FontWeight.w300, ls: -.015)),
          const SizedBox(height: 10),
          if (note != null) Text(note!, style: ts(15, c: C.ink2, h: 1.45)) else ...[
            Text('Mise reads your M-Pesa confirmation messages on this phone and picks out what you paid to food shops and restaurants.',
                style: ts(15, c: C.ink2, h: 1.45)),
            const SizedBox(height: 12),
            for (final l in const [
              'Only messages from MPESA. Nothing else is read.',
              'Money you sent to people, bills and airtime are left out.',
              'Nothing leaves your phone. You choose what to add.',
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.check_rounded, size: 18, color: C.success)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(l, style: ts(14.5, h: 1.4))),
                ]),
              ),
          ],
          const Spacer(),
          SizedBox(width: double.infinity, child: BlackPill(note == null ? 'Allow and look' : 'Try again', onTap: _go)),
        ]),
      );
    }
    if (step == 1) {
      return Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2, color: C.ink2)));
    }
    final food = found.where((p) => p.food).toList(), other = found.where((p) => !p.food).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${found.length} payment${found.length == 1 ? '' : 's'} found', style: ts(26, w: FontWeight.w300, ls: -.015)),
        Text('Tick what was food. Tap the label to switch Groceries / Eating out.', style: ts(13.5, c: C.ink2)),
        const SizedBox(height: 10),
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
            if (food.isNotEmpty) ...[const Eyebrow('Food shops and restaurants'), for (final p in food) _row(p)],
            if (other.isNotEmpty) ...[const SizedBox(height: 14), const Eyebrow('Other shops'), for (final p in other) _row(p)],
          ]),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: BlackPill(picked.isEmpty ? 'Add none' : 'Add ${picked.length} to Money', icon: Icons.add_rounded, onTap: _add),
        ),
      ]),
    );
  }
}
