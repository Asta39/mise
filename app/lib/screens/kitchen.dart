import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../extract/art.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import 'kitchen_photo.dart';

/// Your kitchen: tap the cut-outs you have. Long-press = running low.
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key});
  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

const _staples = {
  'Fresh': ['sukuma_wiki', 'tomato', 'red_onion', 'hoho', 'carrot', 'potato', 'cabbage', 'spinach', 'dhania', 'garlic',
    'ginger', 'green_chilli', 'lemon', 'avocado', 'banana', 'egg', 'milk', 'butter', 'chicken_thigh', 'beef_cubes',
    'minced_beef', 'tilapia', 'yoghurt', 'cheddar'],
  'Cupboard': ['white_rice', 'maize_flour', 'wheat_flour', 'spaghetti', 'kidney_beans', 'green_grams', 'lentils', 'oats',
    'vegetable_oil', 'olive_oil', 'sugar', 'honey', 'tomato_paste', 'coconut_milk', 'soy_sauce', 'tea_leaves', 'bread',
    'peanut_butter', 'tinned_tomatoes'],
  'Spices': ['salt', 'black_pepper', 'stock_cube', 'curry_powder', 'pilau_masala', 'garam_masala', 'paprika', 'chilli_powder',
    'cumin', 'turmeric', 'cinnamon', 'cardamom', 'garlic_powder', 'dried_herbs'],
};

class _KitchenScreenState extends State<KitchenScreen> {
  final q = TextEditingController();
  List<String> hits = [];

  @override
  Widget build(BuildContext context) => Scaffold(resizeToAvoidBottomInset: false, 
        backgroundColor: C.canvas,
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) => PhoneCanvas(
            child: Stack(children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(20, 52, 20, 60),
                children: [
                  Row(children: [
                    IconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop()),
                    const Spacer(),
                    Pressable(
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(padding: const EdgeInsets.all(10), child: Text('Done', style: ts(15, w: FontWeight.w500))),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text('Your kitchen', style: ts(36, w: FontWeight.w300, ls: -.015)),
                  const SizedBox(height: 4),
                  Text(
                    'Tap what you have · ${app.pantry.length} in, ${app.pantry.values.where((p) => p.useSoon).length} to use soon',
                    style: ts(14, c: C.ink2),
                  ),
                  const SizedBox(height: 14),
                  Pressable(
                    onTap: () => fillKitchenFromPhoto(context),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
                      decoration: ShapeDecoration(color: C.panel, shape: squircle(24)),
                      child: Row(children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.onPanel.withValues(alpha: .3), width: 1.2)),
                          child: Icon(Icons.photo_camera_outlined, size: 21, color: C.onPanel),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Fill it from a photo', style: ts(16, w: FontWeight.w500, c: C.onPanel)),
                            Text('Your fridge, a market bag or a receipt', style: ts(13, c: C.onPanel.withValues(alpha: .6))),
                          ]),
                        ),
                        for (final k in ['tomato', 'egg', 'sukuma_wiki'])
                          Padding(padding: const EdgeInsets.only(left: 2), child: Image.asset(Art.pathFor(k), width: 30, height: 30)),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: ShapeDecoration(color: C.sunken, shape: squircle(15)),
                    child: Row(children: [
                      Ico(Icons.search_rounded, size: 18, color: C.ink3),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: q,
                          style: ts(15),
                          onChanged: (v) => setState(() => hits = Art.search(v)),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Add anything: "ndengu", "royco"…',
                            hintStyle: ts(15, c: C.ink3),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  if (hits.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _grid(hits),
                  ],
                  for (final sec in ['Fresh', 'Cupboard', 'Spices']) ...[
                    const SizedBox(height: 18),
                    Eyebrow(sec),
                    const SizedBox(height: 8),
                    _grid({
                      ...app.pantry.values.where((p) => shelfFor(p.cat) == sec).map((p) => p.key),
                      ..._staples[sec]!,
                    }.toList()),
                  ],
                  const SizedBox(height: 14),
                  Text('Long-press something to mark it running low.', style: ts(12.5, c: C.ink3)),
                ],
              ),
              const StatusScrim(),
            ]),
          ),
        ),
      );

  Widget _grid(List<String> keys) => GridView.count(
        padding: EdgeInsets.zero,
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 4,
        childAspectRatio: .96,
        children: [for (final k in keys) _cell(k)],
      );

  Widget _cell(String key) {
    final p = app.pantry[key];
    final on = p != null;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        app.toggleKitchen(key);
      },
      onLongPress: on
          ? () {
              HapticFeedback.mediumImpact();
              p.low = !p.low;
              if (p.low) app.addGroceryText(p.name);
              app.changed();
            }
          : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: ShapeDecoration(color: on ? C.surface : Colors.transparent, shape: squircle(18)),
        padding: const EdgeInsets.only(top: 6),
        child: Column(children: [
          AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: on ? 1 : .35,
            child: ColorFiltered(
              colorFilter: on
                  ? const ColorFilter.mode(Colors.transparent, BlendMode.dst)
                  : const ColorFilter.matrix([.33, .33, .33, 0, 0, .33, .33, .33, 0, 0, .33, .33, .33, 0, 0, 0, 0, 0, 1, 0]),
              child: Image.asset(Art.pathFor(key), width: 56, height: 56),
            ),
          ),
          const SizedBox(height: 2),
          Text(on ? p.name : Art.label(key), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, c: on ? C.ink : C.ink3)),
          if (on && (p.useSoon || p.low))
            Text(p.low ? 'running low' : 'use soon', style: ts(10, w: FontWeight.w600, c: p.low ? C.ink2 : C.ink)),
        ]),
      ),
    );
  }
}
