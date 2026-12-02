import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/oops.dart';
import '../data/app_state.dart';
import '../extract/art.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/ate_sheet.dart' show mealSlots, cap, slotFor, hm;
import '../ui/kit.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;

/// A packaged food from Open Food Facts (only the barcode is sent).
class Product {
  Product(this.code, this.name, this.brand, this.quantity, this.image, this.perServing, this.basis);
  final String code, name, brand, quantity;
  final String? image;
  final Map<String, num> perServing; // Mise's nutrient keys
  final String basis; // "per serving (30 g)" | "per 100 g"
}

/// Open Food Facts nutriments -> Mise's nutrient keys, per serving when it can.
/// Minerals and vitamins come in grams there; Mise uses mg and µg.
(Map<String, num>, String) offNutrition(Map n, num? servingG, String? servingLabel) {
  num? v(String k, String basis) => n['${k}_$basis'] is num ? n['${k}_$basis'] as num : null;
  final hasServing = v('energy-kcal', 'serving') != null;
  final scale = hasServing ? 1.0 : (servingG != null && servingG > 0 ? servingG / 100 : 1.0);
  final basis = hasServing ? 'serving' : '100g';
  num? get(String k, [num mult = 1]) {
    final x = v(k, basis);
    return x == null ? null : x * scale * mult;
  }

  final out = <String, num>{};
  void put(String key, num? x) {
    if (x != null) out[key] = double.parse(x.toStringAsFixed(x.abs() >= 10 ? 0 : 2));
  }

  put('kcal', get('energy-kcal'));
  put('protein_g', get('proteins'));
  put('carbs_g', get('carbohydrates'));
  put('fat_g', get('fat'));
  put('fibre_g', get('fiber'));
  put('sugar_g', get('sugars'));
  put('salt_g', get('salt'));
  put('iron_mg', get('iron', 1000));
  put('calcium_mg', get('calcium', 1000));
  put('potassium_mg', get('potassium', 1000));
  put('vit_a_ug', get('vitamin-a', 1e6));
  put('vit_c_mg', get('vitamin-c', 1000));
  put('folate_ug', get('folates', 1e6));
  put('b12_ug', get('vitamin-b12', 1e6));
  put('zinc_mg', get('zinc', 1000));
  final label = hasServing
      ? 'per serving${servingLabel != null && servingLabel.isNotEmpty ? ' ($servingLabel)' : ''}'
      : servingG != null && servingG > 0
          ? 'per serving (${servingG.round()} g)'
          : 'per 100 g';
  return (out, label);
}

Future<Product?> lookupProduct(String code) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await c.getUrl(Uri.parse('https://world.openfoodfacts.org/api/v2/product/$code.json'
        '?fields=product_name,brands,quantity,serving_size,serving_quantity,nutriments,image_front_small_url'));
    req.headers.set('User-Agent', 'Mise-app/1.1 (Android)');
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) return null;
    final j = jsonDecode(body) as Map<String, dynamic>;
    if (j['status'] != 1 || j['product'] is! Map) return null;
    final p = j['product'] as Map;
    final name = '${p['product_name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    final (n, basis) = offNutrition((p['nutriments'] as Map?) ?? const {}, p['serving_quantity'] is num ? p['serving_quantity'] as num : num.tryParse('${p['serving_quantity']}'), p['serving_size'] as String?);
    return Product(code, name, '${p['brands'] ?? ''}'.split(',').first.trim(), '${p['quantity'] ?? ''}', p['image_front_small_url'] as String?, n, basis);
  } finally {
    c.close();
  }
}

/// Scan a barcode, look it up, then: ate it, add to the kitchen, or to the list.
Future<void> scanProduct(BuildContext context) async {
  String? code;
  try {
    code = await Native.scanBarcode();
  } on PlatformException catch (e) {
    if (context.mounted) toast(context, friendly(e.message ?? 'camera not available').line);
    return;
  }
  if (code == null || !context.mounted) return;
  await showMiseSheet(context, top: 150, (ctx) => _ProductSheet(code!));
}

class _ProductSheet extends StatefulWidget {
  const _ProductSheet(this.code);
  final String code;
  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  Product? p;
  bool loading = true, failed = false;
  String slot = slotFor(DateTime.now());
  double servings = 1;
  final name = TextEditingController();

  @override
  void initState() {
    super.initState();
    lookupProduct(widget.code).then((x) {
      if (mounted) setState(() {
        p = x;
        loading = false;
      });
    }).catchError((_) {
      if (mounted) setState(() {
        loading = false;
        failed = true;
      });
    });
  }

  void _ate() {
    final x = p!;
    final now = DateTime.now();
    app.addSnack({
      't': now.millisecondsSinceEpoch,
      'code': x.code,
      'name': x.name,
      'brand': x.brand,
      'sv': servings,
      'slot': slot,
      'n': x.perServing.isEmpty ? null : x.perServing,
    });
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop();
    toast(context, 'Logged ${x.name} · ${cap(slot)} ${hm(now)}');
  }

  void _kitchen(String n) {
    final key = Art.keyForText(n.toLowerCase());
    app.addToKitchen(key ?? 'x_${n.toLowerCase().replaceAll(RegExp(r'[^a-z]+'), '_')}', name: n, cat: key != null ? Art.catOf(key) : 'other');
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop();
    toast(context, 'Added to your kitchen');
  }

  void _grocery(String n) {
    app.addGroceryText(n);
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop();
    toast(context, 'On your grocery list');
  }

  Widget _action(IconData i, String t, Color c, VoidCallback onTap) => Expanded(
        child: Pressable(
          onTap: onTap,
          child: Container(
            height: 92,
            padding: const EdgeInsets.all(12),
            decoration: ShapeDecoration(color: c, shape: squircle(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Icon(i, size: 22, color: C.onCream),
              Text(t, style: ts(14.5, w: FontWeight.w500, c: C.onCream)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2, color: C.ink2)),
          const SizedBox(height: 12),
          Text('Looking up ${widget.code}…', style: ts(14, c: C.ink2)),
        ]),
      );
    }
    if (p == null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + keyboardInset(context)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(failed ? 'Couldn\'t look it up' : 'Not in the database yet', style: ts(26, w: FontWeight.w300, ls: -.015)),
          const SizedBox(height: 4),
          Text(failed ? 'Check your connection and scan again.' : 'Open Food Facts doesn\'t know ${widget.code} yet. Type what it is to add it anyway.',
              style: ts(14.5, c: C.ink2, h: 1.4)),
          const SizedBox(height: 16),
          if (!failed)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: ShapeDecoration(color: C.surface, shape: squircle(18)),
              child: TextField(
                controller: name,
                textCapitalization: TextCapitalization.sentences,
                style: ts(17),
                cursorColor: C.ink,
                decoration: InputDecoration(border: InputBorder.none, hintText: 'e.g. Brookside milk 500 ml', hintStyle: ts(17, c: C.ink3)),
              ),
            ),
          const Spacer(),
          if (!failed)
            Row(children: [
              _action(Icons.kitchen_outlined, 'To my kitchen', C.dhania, () => name.text.trim().isEmpty ? null : _kitchen(name.text.trim())),
              const SizedBox(width: 10),
              _action(Icons.shopping_basket_outlined, 'To my list', C.butter, () => name.text.trim().isEmpty ? null : _grocery(name.text.trim())),
            ]),
        ]),
      );
    }
    final x = p!;
    final n = x.perServing;
    String f(String k, String unit) => n[k] == null ? '—' : '${(n[k]! * servings).round()} $unit';
    return ListView(padding: const EdgeInsets.fromLTRB(22, 14, 22, 30), children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 84,
          height: 84,
          decoration: ShapeDecoration(color: C.surface, shape: squircle(20)),
          clipBehavior: Clip.antiAlias,
          child: x.image == null
              ? Center(child: Ico(Icons.qr_code_2_rounded, size: 30, color: C.ink3))
              : Image.network(x.image!, fit: BoxFit.contain, errorBuilder: (_, _, _) => Center(child: Ico(Icons.qr_code_2_rounded, color: C.ink3))),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(x.name, style: ts(22, w: FontWeight.w400, h: 1.15)),
            const SizedBox(height: 4),
            Text([x.brand, x.quantity].where((s) => s.isNotEmpty).join(' · '), style: ts(13.5, c: C.ink2)),
          ]),
        ),
      ]),
      const SizedBox(height: 14),
      if (n.isNotEmpty)
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: ShapeDecoration(color: const Color(0xFF121212), shape: squircle(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(f('kcal', ''), style: ts(36, w: FontWeight.w200, c: const Color(0xFFF6F5F1), h: 1)),
              const SizedBox(width: 6),
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('kcal ${x.basis}', style: ts(13, c: const Color(0x99F6F5F1)))),
            ]),
            const SizedBox(height: 8),
            Text('Protein ${f('protein_g', 'g')} · Carbs ${f('carbs_g', 'g')} · Fat ${f('fat_g', 'g')}', style: ts(13, c: const Color(0xCCF6F5F1))),
            Text('Sugar ${f('sugar_g', 'g')} · Salt ${n['salt_g'] == null ? '—' : '${(n['salt_g']! * servings).toStringAsFixed(1)} g'}',
                style: ts(13, c: const Color(0x99F6F5F1))),
          ]),
        ),
      const SizedBox(height: 18),
      Text('I ate it', style: ts(15, w: FontWeight.w500)),
      const SizedBox(height: 8),
      Seg(items: [for (final s in mealSlots) cap(s)], index: mealSlots.indexOf(slot), onChanged: (k) => setState(() => slot = mealSlots[k])),
      const SizedBox(height: 10),
      Row(children: [
        for (final v in const [.5, 1.0, 2.0])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Chip2(v == .5 ? 'Half' : v == 1 ? 'One' : 'Two', on: servings == v, onTap: () => setState(() => servings = v)),
          ),
      ]),
      const SizedBox(height: 12),
      BlackPill('Log it', icon: Icons.check_rounded, onTap: _ate),
      const SizedBox(height: 22),
      Text('Or keep it', style: ts(15, w: FontWeight.w500)),
      const SizedBox(height: 8),
      Row(children: [
        _action(Icons.kitchen_outlined, 'To my kitchen', C.dhania, () => _kitchen(x.name)),
        const SizedBox(width: 10),
        _action(Icons.shopping_basket_outlined, 'To my list', C.butter, () => _grocery(x.name)),
      ]),
      const SizedBox(height: 14),
      Text('Product data from Open Food Facts.', style: ts(12, c: C.ink3)),
    ]);
  }
}
