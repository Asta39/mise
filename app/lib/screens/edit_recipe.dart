import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../extract/art.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets.dart';
import 'library.dart' show confirmDeleteRecipe;

/// Fix what the extraction got wrong: title, servings, time, every ingredient and step.
class EditRecipe extends StatefulWidget {
  const EditRecipe(this.r, {super.key});
  final SavedRecipe r;
  @override
  State<EditRecipe> createState() => _EditRecipeState();
}

class _Ing {
  _Ing(this.src)
      : qty = TextEditingController(text: _n(src['metric_qty'])),
        unit = TextEditingController(text: '${src['metric_unit'] ?? ''}'),
        name = TextEditingController(text: '${src['name'] ?? ''}');
  final Map src;
  final TextEditingController qty, unit, name;
  static String _n(dynamic q) => q == null ? '' : (q is num && q == q.roundToDouble() ? '${q.round()}' : '$q');
}

class _EditRecipeState extends State<EditRecipe> {
  late final Map<String, dynamic> card = jsonDecode(jsonEncode(widget.r.card)) as Map<String, dynamic>;
  late final title = TextEditingController(text: '${card['title']}');
  late final serves = TextEditingController(text: _Ing._n(card['servings']));
  late final minutes = TextEditingController(text: _Ing._n(card['total_minutes']));
  late final ings = [for (final i in (card['ingredients'] as List).cast<Map>()) _Ing(i)];
  late final steps = [
    for (final s in (card['steps'] as List).cast<Map>()) (s, TextEditingController(text: '${s['text']}'))
  ];
  bool dirty = false;

  Future<void> _save() async {
    final out = <Map>[];
    for (final i in ings) {
      final name = i.name.text.trim();
      if (name.isEmpty) continue;
      final m = Map<String, dynamic>.from(i.src);
      if (name != '${m['name']}') m['art_key'] = Art.keyForText(name); // re-match the art
      m['name'] = name;
      m['metric_qty'] = num.tryParse(i.qty.text.trim());
      m['metric_unit'] = i.unit.text.trim().isEmpty ? null : i.unit.text.trim();
      m['estimated'] = false;
      out.add(m);
    }
    card['title'] = title.text.trim().isEmpty ? card['title'] : title.text.trim();
    card['servings'] = num.tryParse(serves.text.trim());
    card['total_minutes'] = num.tryParse(minutes.text.trim());
    card['ingredients'] = out;
    card['steps'] = [
      for (final s in steps)
        if (s.$2.text.trim().isNotEmpty) {...Map<String, dynamic>.from(s.$1), 'text': s.$2.text.trim()}
    ];
    card['edited'] = true;
    card.remove('nutrition'); // re-estimated from the new ingredients next time
    File('${widget.r.dir}/recipe.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(card));
    await app.reloadRecipes();
    HapticFeedback.mediumImpact();
    if (mounted) Navigator.of(context).pop(true);
  }

  Widget _field(TextEditingController c, String hint, {double size = 16, int? lines = 1, TextInputType? kb, FontWeight w = FontWeight.w400}) =>
      TextField(
        controller: c,
        maxLines: lines,
        minLines: 1,
        keyboardType: kb,
        style: ts(size, w: w),
        onChanged: (_) => dirty = true,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: hint,
          hintStyle: ts(size, c: C.ink3, w: w),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
        ),
      );

  Widget _box(Widget child, {EdgeInsets pad = const EdgeInsets.symmetric(horizontal: 14, vertical: 4)}) => Container(
        padding: pad,
        decoration: ShapeDecoration(color: C.surface, shape: squircle(16)),
        child: child,
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: C.canvas,
        body: PhoneCanvas(
          child: Stack(children: [
            ListView(
              padding: EdgeInsets.fromLTRB(20, 52, 20, 140 + keyboardInset(context)),
              children: [
                Row(children: [
                  IconBtn(icon: Icons.close_rounded, onTap: () => Navigator.of(context).pop()),
                  const Spacer(),
                  Pressable(
                    onTap: _save,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      decoration: ShapeDecoration(color: C.ink, shape: StadiumBorder()),
                      child: Text('Save', style: ts(15, w: FontWeight.w500, c: C.onInk)),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                const Eyebrow('Edit recipe'),
                _field(title, 'Title', size: 28, lines: null, w: FontWeight.w300),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _box(Row(children: [Text('Serves ', style: ts(14, c: C.ink2)), Expanded(child: _field(serves, '—', kb: TextInputType.number))]))),
                  const SizedBox(width: 10),
                  Expanded(child: _box(Row(children: [Expanded(child: _field(minutes, '—', kb: TextInputType.number)), Text(' min', style: ts(14, c: C.ink2))]))),
                ]),
                const SizedBox(height: 24),
                Row(children: [
                  Text('Ingredients', style: ts(20, w: FontWeight.w500)),
                  const Spacer(),
                  Chip2('Add', icon: Icons.add_rounded, onTap: () => setState(() => ings.add(_Ing({'source': 'inferred'})))),
                ]),
                const SizedBox(height: 8),
                for (final i in ings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _box(
                      Row(children: [
                        Image.asset(Art.pathFor(Art.keyForText(i.name.text), 'other'), width: 34, height: 34),
                        const SizedBox(width: 8),
                        SizedBox(width: 52, child: _field(i.qty, 'qty', kb: const TextInputType.numberWithOptions(decimal: true), w: FontWeight.w600)),
                        SizedBox(width: 44, child: _field(i.unit, 'unit')),
                        Expanded(child: _field(i.name, 'ingredient')),
                        IconBtn(icon: Icons.remove_circle_outline_rounded, color: C.ink3, size: 20, onTap: () => setState(() => ings.remove(i))),
                      ]),
                      pad: const EdgeInsets.only(left: 10, right: 0),
                    ),
                  ),
                const SizedBox(height: 22),
                Row(children: [
                  Text('Method', style: ts(20, w: FontWeight.w500)),
                  const Spacer(),
                  Chip2('Add step', icon: Icons.add_rounded, onTap: () => setState(() => steps.add(({'text': ''}, TextEditingController())))),
                ]),
                const SizedBox(height: 8),
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorder: (a, b) => setState(() {
                    if (b > a) b--;
                    steps.insert(b, steps.removeAt(a));
                  }),
                  children: [
                    for (var k = 0; k < steps.length; k++)
                      Padding(
                        key: ObjectKey(steps[k]),
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _box(
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            ReorderableDragStartListener(
                              index: k,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(0, 10, 8, 0),
                                child: Text((k + 1).toString().padLeft(2, '0'), style: ts(14, w: FontWeight.w600, c: C.ink3, tab: true)),
                              ),
                            ),
                            Expanded(child: _field(steps[k].$2, 'Step', lines: null, size: 15)),
                            IconBtn(icon: Icons.remove_circle_outline_rounded, color: C.ink3, size: 20, onTap: () => setState(() => steps.removeAt(k))),
                          ]),
                          pad: const EdgeInsets.only(left: 12),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('Hold a step number to drag it into a new place.', style: ts(12.5, c: C.ink3)),
                const SizedBox(height: 30),
                Center(
                  child: Pressable(
                    onTap: () async {
                      final nav = Navigator.of(context);
                      if (await confirmDeleteRecipe(context, widget.r)) {
                        nav.pop('deleted');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      decoration: ShapeDecoration(shape: StadiumBorder(side: BorderSide(color: C.line, width: 1.2))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Ico(Icons.delete_outline_rounded, size: 19, color: C.ink2),
                        const SizedBox(width: 8),
                        Text('Delete recipe', style: ts(15, w: FontWeight.w500, c: C.ink2)),
                      ]),
                    ),
                  ),
                ),
              ],
            ),
            const StatusScrim(),
          ]),
        ),
      );
}
