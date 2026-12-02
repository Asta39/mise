import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/oops.dart';
import '../data/app_state.dart';
import '../data/events.dart';
import '../data/settings.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;

/// Fill the kitchen from one photo: the fridge, a market haul, or a receipt.
/// Mise lists the food it sees (receipt brands become ingredients, non-food is
/// skipped), you untick anything wrong, and the rest goes onto the shelf.
Future<void> fillKitchenFromPhoto(BuildContext context) => showMiseSheet(context, top: 70, (ctx) => const _FillKitchen());

class _Found {
  _Found(this.key, this.name, this.cat, {this.on = true, this.had = false, this.kes});
  final String key, name, cat;
  final num? kes; // read off a receipt
  bool on;
  final bool had; // already on the shelf: adding again marks it fresh
}

class _FillKitchen extends StatefulWidget {
  const _FillKitchen();
  @override
  State<_FillKitchen> createState() => _FillKitchenState();
}

class _FillKitchenState extends State<_FillKitchen> {
  int step = 0; // 0 choose, 1 looking, 2 review, 3 nothing found
  String? photo, waiting, kind, error, store;
  num? total;
  final found = <_Found>[];

  static const _prompt = '''This is a photo taken in a Kenyan home: the inside of a fridge or cupboard, a bag of shopping from the market or supermarket, or a shopping receipt.
List every distinct FOOD item you can see or read, as a home cook would name it, in plain lowercase English (e.g. "sukuma wiki", "tomatoes", "red onions", "eggs", "milk", "maize flour", "beef").
For a receipt, read each line and turn brand names into the ingredient: Royco -> stock cube, Ketepa or Kericho Gold -> tea leaves, Kabras or Mumias -> sugar, Elianto or Fresh Fri or Golden Fry -> vegetable oil, Jogoo or Hostess or Soko -> maize flour, Exe or Ajab -> wheat flour, Brookside or KCC -> milk, Blue Band -> margarine. Skip anything that is not food (soap, tissue, bags, airtime).
Give each item a category: veg, fruit, herb, meat, seafood, dairy, grain, spice, baking, drink or other. At most 40 items, no duplicates.
On a receipt, also give each item's line price in Kenyan shillings as "kes" (a number); otherwise null. Drinks and snacks (soda, juice, crisps, biscuits, sweets) count as food here.
For a receipt, also give the shop's name as "store" (e.g. "Naivas", "Carrefour", "Quickmart") and the receipt's grand total in shillings as "total"; otherwise null.
Reply with ONLY this JSON: {"kind":"fridge|haul|receipt|other","store":null,"total":null,"items":[{"name":"","cat":"","kes":null}]}''';

  Future<void> _get(bool camera) async {
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    final out = '${(await app.newPhotoPath()).replaceAll('.jpg', '')}-kitchen.jpg';
    String? p;
    try {
      if (camera) {
        final raw = '$out.raw.jpg';
        if (await Native.takePhoto(raw)) {
          p = await Native.shrink(raw, out);
          try {
            File(raw).deleteSync();
          } catch (_) {}
        }
      } else {
        p = await Native.pickImage(out);
      }
    } on PlatformException catch (e) {
      if (mounted) toast(context, friendly(e.message ?? 'camera not available').line);
    }
    if (p == null || !mounted) return;
    setState(() {
      photo = p;
      step = 1;
    });
    try {
      final j = await Groq.visionJson(_prompt, File(p), onWait: (w) => mounted ? setState(() => waiting = w) : null);
      final seen = <String>{};
      for (final it in (j['items'] as List? ?? const []).cast<Map>()) {
        final name = '${it['name'] ?? ''}'.trim().toLowerCase();
        if (name.isEmpty) continue;
        final hit = Art.keyForText(name);
        final key = hit ?? 'x_${name.replaceAll(RegExp(r'[^a-z]+'), '_')}';
        if (!seen.add(key)) continue;
        final cat = hit != null ? Art.catOf(hit) : '${it['cat'] ?? 'other'}';
        final had = app.pantry.containsKey(key);
        found.add(_Found(key, hit != null ? Art.label(hit) : name, cat, on: !had, had: had, kes: it['kes'] is num ? it['kes'] as num : null));
      }
      kind = j['kind'] as String?;
      store = (j['store'] as String?)?.trim();
      if (store != null && store!.isEmpty) store = null;
      total = j['total'] is num ? j['total'] as num : null;
      HapticFeedback.mediumImpact();
      if (mounted) setState(() => step = found.isEmpty ? 3 : 2);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is HttpException ? e.message : '$e'.replaceFirst('FormatException: ', '');
          step = 3;
        });
      }
    }
    // the photo was only needed to read; don't keep it around
    try {
      File(p).deleteSync();
    } catch (_) {}
  }

  void _add() {
    final pick = found.where((f) => f.on).toList();
    final lines = <({String key, String name, String cat, num kes})>[];
    for (final f in pick) {
      app.addToKitchen(f.key, name: f.name, cat: f.cat);
      if (f.kes != null && f.kes! > 0) {
        // a receipt is a real price, and real spend
        app.setPrice(f.key, f.kes, shop: shopFor(f.cat));
        lines.add((key: f.key, name: f.name, cat: f.cat, kes: f.kes!));
      }
    }
    if (lines.isNotEmpty) app.addReceipt(lines, store: store, total: total);
    Events.log('kitchen_photo', {'kind': kind, 'added': pick.length});
    HapticFeedback.heavyImpact();
    Navigator.of(context).pop();
    toast(context, 'Added ${pick.length} to your kitchen');
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: switch (step) {
          0 => _choose(),
          1 => _looking(),
          2 => _review(),
          _ => _nothing(),
        },
      );

  Widget _choose() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 24),
        const Center(child: Mascot(size: 190, mood: Mood.listen)),
        const SizedBox(height: 6),
        Center(child: Text('What\'s in the kitchen?', style: ts(30, w: FontWeight.w300, ls: -.015))),
        const SizedBox(height: 4),
        Center(
          child: Text('Your fridge, a market bag or a receipt.\nI\'ll put it all on the shelf.',
              textAlign: TextAlign.center, style: ts(15.5, c: C.ink2, h: 1.4)),
        ),
        const SizedBox(height: 30),
        Row(children: [
          Expanded(child: _big(Icons.photo_camera_outlined, 'Take a photo', C.dhania, () => _get(true))),
          const SizedBox(width: 10),
          Expanded(child: _big(Icons.receipt_long_outlined, 'From gallery', C.butter, () => _get(false))),
        ]),
        const SizedBox(height: 16),
        Text('The photo is only read, never kept.', style: ts(13, c: C.ink3)),
      ]);

  Widget _big(IconData i, String t, Color c, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          height: 140,
          padding: const EdgeInsets.all(16),
          decoration: ShapeDecoration(color: c, shape: squircle(26)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Icon(i, size: 30, color: C.ink),
            Text(t, style: ts(17, w: FontWeight.w500)),
          ]),
        ),
      );

  Widget _looking() => Column(children: [
        SizedBox(
          height: 300,
          width: double.infinity,
          child: ClipRSuperellipse(borderRadius: BorderRadius.circular(28), child: Image.file(File(photo!), fit: BoxFit.cover, cacheWidth: 1000)),
        ),
        const SizedBox(height: 22),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Mascot(size: 60, mood: Mood.think, tappable: false),
          const SizedBox(width: 12),
          Text(waiting ?? 'Taking stock…', style: ts(16, c: C.ink2)),
        ]),
      ]);

  Widget _nothing() => error != null
      ? Padding(
          padding: const EdgeInsets.only(top: 30),
          child: OopsCard(friendly(error), onRetry: () => setState(() {
                step = 0;
                found.clear();
                error = null;
              })),
        )
      : Column(children: [
        const SizedBox(height: 40),
        const Mascot(size: 110, mood: Mood.oops),
        const SizedBox(height: 10),
        Text('I couldn\'t spot any food in that one.', textAlign: TextAlign.center, style: ts(17, w: FontWeight.w500)),
        const SizedBox(height: 4),
        Text('Try a brighter photo, or the receipt flat on a table.', style: ts(14, c: C.ink2)),
        const SizedBox(height: 18),
        BlackPill('Try again', onTap: () => setState(() {
              step = 0;
              found.clear();
              error = null;
            })),
      ]);

  Widget _review() {
    final n = found.where((f) => f.on).length;
    final title = switch (kind) {
      'receipt' => 'From your receipt',
      'haul' => 'From your shopping',
      'fridge' => 'In your fridge',
      _ => 'I spotted',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: ts(28, w: FontWeight.w300, ls: -.015)),
            Text('${found.length} found · tap to leave one out', style: ts(14, c: C.ink2)),
          ]),
        ),
        const Mascot(size: 70, mood: Mood.happy),
      ]),
      const SizedBox(height: 14),
      Expanded(
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: .86,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            for (final f in found)
              Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => f.on = !f.on);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                  decoration: ShapeDecoration(
                    color: f.on ? C.surface : C.sunken,
                    shape: squircle(22, side: BorderSide(color: f.on ? C.ink : Colors.transparent, width: 1.4)),
                  ),
                  child: Stack(children: [
                    Column(children: [
                      Expanded(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 180),
                          opacity: f.on ? 1 : .35,
                          child: Image.asset(Art.pathFor(f.key.startsWith('x_') ? null : f.key, f.cat)),
                        ),
                      ),
                      Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, w: FontWeight.w500, c: f.on ? C.ink : C.ink3)),
                      if (f.had) Text('already in', style: ts(11, c: C.ink3)),
                    ]),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Icon(f.on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                          size: 20, color: f.on ? C.ink : C.ink3),
                    ),
                  ]),
                ),
              ),
          ],
        ),
      ),
      SizedBox(
        width: double.infinity,
        child: BlackPill(n == 0 ? 'Nothing picked' : 'Add $n to your kitchen', icon: Icons.add_rounded, onTap: n == 0 ? null : _add),
      ),
    ]);
  }
}
