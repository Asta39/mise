import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import 'shop_mode.dart';
import 'money.dart';
import '../data/settings.dart';
import '../extract/groq.dart';
import '../wrapped/wrapped_insights.dart' show TickGauge;

/// One merged list, grouped how Nairobi shopping works. Ticked items go into your kitchen.
class GroceryScreen extends StatefulWidget {
  const GroceryScreen({super.key, this.inTab = false});
  final bool inTab;
  @override
  State<GroceryScreen> createState() => _GroceryScreenState();
}

class _GroceryScreenState extends State<GroceryScreen> {
  int by = 0; // 0 shop, 1 recipe
  bool showDone = false;
  final add = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final open = app.grocery.where((g) => !g.done).toList();
        final done = app.grocery.where((g) => g.done).toList();
        final recipeIds = {for (final g in open) ...g.recipes};
        final groups = <String, List<GroceryItem>>{};
        if (by == 0) {
          for (final s in shopOrder) {
            final l = open.where((g) => g.shop == s).toList();
            if (l.isNotEmpty) groups[s] = l;
          }
        } else {
          for (final g in open) {
            final names = g.recipes.map((id) => app.recipe(id)?.title).whereType<String>().toList();
            final k = names.isEmpty ? 'Added by you' : names.first;
            (groups[k] ??= []).add(g);
          }
        }
        final week = app.weekOf(DateTime.now());
        final planned = app.plannedDinners(week);
        return PhoneCanvas(
          child: Stack(children: [
            ListView(
              padding: EdgeInsets.fromLTRB(20, widget.inTab ? 66 : 52, 20, widget.inTab ? 200 : 120),
              children: [
                Row(children: [
                  if (!widget.inTab) IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop()),
                  const Spacer(),
                  if (open.isNotEmpty)
                    Pressable(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShopMode())),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
                        decoration: ShapeDecoration(color: C.ink, shape: const StadiumBorder()),
                        child: Row(children: [
                          Icon(Icons.storefront_outlined, size: 18, color: C.onInk),
                          const SizedBox(width: 7),
                          Text('Shopping mode', style: ts(13.5, w: FontWeight.w500, c: C.onInk)),
                        ]),
                      ),
                    ),
                  if (open.isNotEmpty)
                    IconBtn(icon: Icons.ios_share_rounded, onTap: () => Native.shareText(app.groceryText(), title: 'Send the list')),
                ]),
                Text('Grocery', style: ts(36, w: FontWeight.w300, ls: -.015)),
                const SizedBox(height: 4),
                Text(
                  open.isEmpty
                      ? 'Nothing to buy'
                      : '${open.length} to buy${recipeIds.isEmpty ? '' : ' · for ${recipeIds.length} recipe${recipeIds.length == 1 ? '' : 's'}'}',
                  style: ts(14, c: C.ink2),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Chip2('By shop', on: by == 0, onTap: () => setState(() => by = 0)),
                  const SizedBox(width: 6),
                  Chip2('By recipe', on: by == 1, onTap: () => setState(() => by = 1)),
                  const Spacer(),
                  if (planned > 0)
                    Chip2('+ This week', color: C.butter, onTap: () {
                      final n = app.shopForWeek(week);
                      HapticFeedback.lightImpact();
                      _toast(context, n == 0 ? 'Already on the list' : 'Added $n from this week\'s plan');
                    }),
                ]),
                const SizedBox(height: 14),
                if (open.isNotEmpty || app.budget != null) ...[const _Money(), const SizedBox(height: 12)],
                if (open.isNotEmpty && app.prices.isEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    decoration: ShapeDecoration(color: C.dhania, shape: squircle(22)),
                    child: Row(children: [
                      const Ico(Icons.kitchen_outlined, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Tick what you buy. It moves into your kitchen and comes off the recipes\' missing lists.',
                            style: ts(13, h: 1.35)),
                      ),
                    ]),
                  ),
                if (open.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 30),
                    child: Column(children: [
                      Image.asset('assets/ing/grain_sack.webp', width: 130),
                      const SizedBox(height: 10),
                      Text('All bought', style: ts(18, w: FontWeight.w500)),
                      const SizedBox(height: 4),
                      Text('Add a recipe\'s missing things from its page,\nor plan the week and tap "+ This week".',
                          textAlign: TextAlign.center, style: ts(14, c: C.ink2, h: 1.4)),
                    ]),
                  ),
                for (final g in groups.entries) ...[
                  const SizedBox(height: 18),
                  Eyebrow('${g.key} · ${g.value.length}'),
                  const SizedBox(height: 4),
                  for (final it in g.value) _row(it),
                ],
                if (done.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Row(children: [
                    Pressable(
                      onTap: () => setState(() => showDone = !showDone),
                      child: Row(children: [
                        Eyebrow('Bought · ${done.length}'),
                        Ico(showDone ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: C.ink3),
                      ]),
                    ),
                    const Spacer(),
                    Pressable(
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        final n = app.unbuyAll();
                        _toast(context, 'Put $n back on the list');
                      },
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Text('Untick all', style: ts(13, w: FontWeight.w500, c: C.ink2))),
                    ),
                    Pressable(onTap: app.clearDone, child: Text('Clear', style: ts(13, w: FontWeight.w500, c: C.ink2))),
                  ]),
                  if (showDone) for (final it in done) _row(it),
                ],
              ],
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: keyboardInset(context) > 0 ? keyboardInset(context) + 12 : (widget.inTab ? 108 : 26),
              child: Container(
                height: 54,
                padding: const EdgeInsets.only(left: 18, right: 8),
                decoration: ShapeDecoration(color: C.sunken, shape: const StadiumBorder()),
                child: Row(children: [
                  Ico(Icons.add_rounded, size: 20, color: C.ink3),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: add,
                      style: ts(15),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (v) {
                        if (v.trim().isEmpty) return;
                        app.addGroceryText(v);
                        add.clear();
                      },
                      decoration: InputDecoration(border: InputBorder.none, hintText: 'Add item…', hintStyle: ts(15, c: C.ink3)),
                    ),
                  ),
                ]),
              ),
            ),
            const StatusScrim(),
          ]),
        );
      },
    );
    return widget.inTab ? body : Scaffold(resizeToAvoidBottomInset: false, backgroundColor: C.canvas, body: body);
  }

  Widget _row(GroceryItem g) {
    final covers = g.recipes.map(app.recipe).where((r) => r?.thumb != null).take(3).toList();
    // swipe left to take something off the list without buying it
    return Dismissible(
      key: ObjectKey(g),
      direction: DismissDirection.endToStart,
      onDismissed: (_) {
        HapticFeedback.lightImpact();
        app.removeGrocery(g);
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        decoration: ShapeDecoration(color: C.sunken, shape: squircle(16)),
        child: Text('Remove', style: ts(14, w: FontWeight.w500, c: C.ink2)),
      ),
      child: _rowBody(g, covers),
    );
  }

  Widget _rowBody(GroceryItem g, List covers) {
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        app.toggleBought(g);
      },
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: g.done ? .4 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Image.asset(g.art, width: 44, height: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [
                  if (g.qty.isNotEmpty) TextSpan(text: '${g.qty}  ', style: ts(16, w: FontWeight.w600, tab: true)),
                  TextSpan(
                    text: g.name,
                    style: ts(16).copyWith(decoration: g.done ? TextDecoration.lineThrough : null),
                  ),
                  if (g.maybeHave && !g.done) TextSpan(text: '  · maybe at home?', style: ts(13, c: C.ink3)),
                ])),
                if (covers.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    for (final r in covers)
                      Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: SizedBox(width: 16, height: 16, child: RecipeCover(r, radius: 5, cache: 60)),
                      ),
                  ]),
                ],
              ]),
            ),
            if (!g.done)
              Pressable(
                onTap: () => priceSheet(context, g),
                child: Container(
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: ShapeDecoration(
                    color: app.priceOf(g) == null ? Colors.transparent : C.sunken,
                    shape: StadiumBorder(side: BorderSide(color: app.priceOf(g) == null ? C.line : Colors.transparent)),
                  ),
                  child: Text(
                    app.priceOf(g) == null ? '+ price' : '${app.priceIsGuess(g) ? '≈ ' : ''}${kes(app.priceOf(g)!)}',
                    style: ts(12.5, w: FontWeight.w500, c: app.priceOf(g) == null || app.priceIsGuess(g) ? C.ink3 : C.ink, tab: true),
                  ),
                ),
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: g.done ? C.ink : Colors.transparent,
                border: Border.all(color: g.done ? C.ink : C.line, width: 1.6),
              ),
              child: g.done ? Ico(Icons.check_rounded, size: 15, color: C.onInk) : null,
            ),
          ]),
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String msg) {
  final o = Overlay.of(context);
  late OverlayEntry e;
  e = OverlayEntry(
    builder: (_) => PhoneCanvas(
      child: Stack(children: [
        Positioned(
          left: 40,
          right: 40,
          bottom: 190,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: ShapeDecoration(color: C.ink, shape: StadiumBorder()),
              child: Text(msg, style: ts(14, w: FontWeight.w500, c: C.onInk).copyWith(decoration: TextDecoration.none)),
            ),
          ),
        ),
      ]),
    ),
  );
  o.insert(e);
  Future.delayed(const Duration(milliseconds: 1800), e.remove);
}

void toast(BuildContext context, String msg) => _toast(context, msg);

/// "1,250" in KES, no decimals.
String kes(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

Future<num?> _askNumber(BuildContext context, String title, String hint, {num? initial, String? sub}) {
  final c = TextEditingController(text: initial == null ? '' : '${initial.round()}');
  return showMiseSheet<num>(context, top: 520, (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(ctx)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(22, w: FontWeight.w500)),
          if (sub != null) Text(sub, style: ts(14, c: C.ink2)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: ShapeDecoration(color: C.sunken, shape: squircle(16)),
            child: Row(children: [
              Text('KES', style: ts(15, w: FontWeight.w500, c: C.ink2)),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: c,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  style: ts(22, w: FontWeight.w300, tab: true),
                  decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: ts(22, w: FontWeight.w300, c: C.ink3)),
                  onSubmitted: (v) => Navigator.of(ctx).pop(num.tryParse(v.trim()) ?? 0),
                ),
              ),
            ]),
          ),
          const Spacer(),
          SizedBox(width: double.infinity, child: BlackPill('Save', onTap: () => Navigator.of(ctx).pop(num.tryParse(c.text.trim()) ?? 0))),
        ]),
      ));
}

/// What you pay for one buy of this item. Saved for next time; 0 clears it.
Future<void> priceSheet(BuildContext context, GroceryItem g) async {
  final v = await _askNumber(context, g.name, 'what you pay', initial: app.priceOf(g), sub: 'For one buy at ${g.shop}. Mise remembers it.');
  if (v != null) app.setPrice(app.priceKey(g), v, shop: g.shop);
}

/// The money bento: this list against your weekly budget, spent so far, and
/// how many items still need a price (with typical Nairobi prices on tap).
class _Money extends StatefulWidget {
  const _Money();
  @override
  State<_Money> createState() => _MoneyState();
}

class _MoneyState extends State<_Money> {
  bool busy = false;

  Future<void> _typical() async {
    if (busy) return;
    if (Settings.key.isEmpty) {
      _toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    final need = app.grocery.where((g) => !g.done && app.priceOf(g) == null).toList();
    if (need.isEmpty) return;
    setState(() => busy = true);
    try {
      final j = await Groq.json(
        system: 'You know current everyday food prices in Nairobi, Kenya (mama mboga stalls, butcheries, supermarkets like Naivas and Carrefour). '
            'For each item give the typical price in Kenyan shillings of ONE normal household buy of the amount listed '
            '(e.g. a bunch of sukuma, 1 kg tomatoes, a 2 kg packet of flour if only a little is needed). Whole shillings.',
        user: jsonEncode([for (final g in need) {'id': app.priceKey(g), 'item': g.name, 'amount': g.qty, 'shop': g.shop}]),
        schema: {
          'type': 'object',
          'additionalProperties': false,
          'required': ['prices'],
          'properties': {
            'prices': {
              'type': 'array',
              'items': {
                'type': 'object',
                'additionalProperties': false,
                'required': ['id', 'kes'],
                'properties': {'id': {'type': 'string'}, 'kes': {'type': 'number'}},
              },
            },
          },
        },
        name: 'prices',
      );
      final ids = {for (final g in need) app.priceKey(g): g};
      for (final x in (j['prices'] as List).cast<Map>()) {
        final g = ids['${x['id']}'];
        if (g != null) app.setPrice('${x['id']}', x['kes'] as num, est: true, shop: g.shop);
      }
      HapticFeedback.mediumImpact();
    } catch (_) {
      if (mounted) _toast(context, 'Couldn\'t get prices. Try again?');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _budget() => app.budgetKes == null ? budgetSheet(context) : Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MoneyScreen()));

  @override
  Widget build(BuildContext context) {
    final (cost, unknown) = app.listCost;
    final spent = app.spentThisWeek;
    final b = app.budget;
    final left = b == null ? null : b - spent;
    final over = left != null && cost > left;
    Widget card(Color bg, Widget child, VoidCallback? onTap) => Pressable(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: SqDeco(color: bg, radius: 24, shadows: [BoxShadow(color: Colors.black.withValues(alpha: .07), blurRadius: 20, offset: const Offset(0, 10))]),
            child: child,
          ),
        );
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 11,
          child: card(
            const Color(0xFF121212),
            Stack(children: [
              Text(b == null ? 'This list\ntap to set a budget' : 'This list\nof KES ${kes(left! < 0 ? 0 : left)} left',
                  style: ts(12.5, c: const Color(0x99F6F5F1), h: 1.15)),
              Positioned(
                left: -4,
                right: -4,
                bottom: 0,
                height: 70,
                child: CustomPaint(
                  painter: TickGauge(b == null || left! <= 0 ? (b == null ? 0 : 1) : (cost / left).clamp(0.0, 1.0), over ? const Color(0xFFF0442C) : C.saffron),
                  child: Align(
                    alignment: const Alignment(0, 1.2),
                    child: Text(kes(cost), style: ts(26, w: FontWeight.w300, c: const Color(0xFFF6F5F1), tab: true)),
                  ),
                ),
              ),
            ]),
            _budget,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 9,
          child: card(
            C.butter,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Spent this week', style: ts(12.5, c: C.ink2)),
              const Spacer(),
              Text(kes(spent), style: ts(30, w: FontWeight.w300, h: 1, tab: true)),
              Text(b == null ? 'KES' : 'of KES ${kes(b)}', style: ts(12, c: C.ink2)),
            ]),
            _budget,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 9,
          child: card(
            C.surface,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(unknown == 0 ? 'All priced' : 'No price yet', style: ts(12.5, c: C.ink2)),
              const Spacer(),
              if (busy)
                SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2, color: C.saffron))
              else
                Text('$unknown', style: ts(30, w: FontWeight.w300, h: 1)),
              Text(unknown == 0 ? '≈ means a guess' : 'tap for typical', style: ts(12, c: C.ink2)),
            ]),
            unknown == 0 ? null : _typical,
          ),
        ),
      ]),
    );
  }
}
