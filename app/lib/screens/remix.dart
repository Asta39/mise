import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/oops.dart';
import '../data/app_state.dart';
import '../data/events.dart';
import '../data/settings.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../extract/pipeline.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;
import 'recipe_screen.dart';

/// Remix a recipe: "for 2", "vegetarian", "no oven", "Kenyan twist"… Mise
/// rewrites it into a new card (linked to the original, same cover) and opens it.
Future<void> remixRecipe(BuildContext context, SavedRecipe r) => showMiseSheet(context, top: 150, (ctx) => _Remix(r));

const _ideas = [
  ('For 2', 'Scale it for 2 people', Icons.people_outline_rounded),
  ('Vegetarian', 'Make it vegetarian; swap the meat for something hearty that fits', Icons.eco_outlined),
  ('No oven', 'No oven: cook it on the stove (jiko or gas) only', Icons.local_fire_department_outlined),
  ('Kenyan twist', 'Give it a Kenyan twist with ingredients from a Nairobi market', Icons.public_rounded),
  ('Healthier', 'Make it lighter and healthier without losing the point of the dish', Icons.favorite_border_rounded),
  ('Spicier', 'Make it properly spicy', Icons.whatshot_outlined),
  ('Use my kitchen', 'Adapt it to use what is in my kitchen, swapping in the same role', Icons.kitchen_outlined),
  ('Quicker', 'Make it faster, under 30 minutes if possible', Icons.bolt_rounded),
];

const _schema = {
  'type': 'object',
  'additionalProperties': false,
  'required': ['title', 'summary', 'servings', 'total_minutes', 'changes', 'ingredients', 'steps'],
  'properties': {
    'title': {'type': 'string'},
    'summary': {'type': 'string', 'description': 'one sentence'},
    'servings': {'type': ['number', 'null']},
    'total_minutes': {'type': ['number', 'null']},
    'changes': {'type': 'array', 'items': {'type': 'string'}, 'description': '2-4 short lines: what changed and why'},
    'ingredients': {
      'type': 'array',
      'items': {
        'type': 'object',
        'additionalProperties': false,
        'required': ['name', 'qty', 'unit', 'prep'],
        'properties': {
          'name': {'type': 'string'},
          'qty': {'type': ['number', 'null']},
          'unit': {'type': ['string', 'null']},
          'prep': {'type': ['string', 'null']},
        },
      },
    },
    'steps': {
      'type': 'array',
      'items': {
        'type': 'object',
        'additionalProperties': false,
        'required': ['text', 'minutes'],
        'properties': {'text': {'type': 'string'}, 'minutes': {'type': ['number', 'null']}},
      },
    },
  },
};

class _Remix extends StatefulWidget {
  const _Remix(this.r);
  final SavedRecipe r;
  @override
  State<_Remix> createState() => _RemixState();
}

class _RemixState extends State<_Remix> {
  final ask = TextEditingController();
  final picked = <String>{};
  bool busy = false;
  String? waiting;

  Future<void> _go() async {
    final wants = [
      for (final (k, w, _) in _ideas)
        if (picked.contains(k)) w,
      if (ask.text.trim().isNotEmpty) ask.text.trim(),
    ];
    if (wants.isEmpty || busy) return;
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    setState(() => busy = true);
    final c = widget.r.card;
    final src = {
      'title': c['title'],
      'servings': c['servings'],
      'total_minutes': c['total_minutes'],
      'ingredients': [
        for (final i in widget.r.ingredients) [i['metric_qty'], i['metric_unit'], i['name'], i['prep']].where((x) => x != null).join(' ')
      ],
      'steps': [for (final s in widget.r.steps) s['text']],
    };
    try {
      final j = await Groq.json(
        system: 'You are a sharp home cook in Nairobi, Kenya, rewriting a recipe as asked. Keep what makes the dish good; '
            'change only what the request needs. Metric quantities, short imperative steps, English only. '
            'Substitutions keep the same role (fat for fat, acid for acid, fresh aromatic for fresh aromatic). '
            'Title: the new version, short (e.g. "Vegetarian Pilau"). No emojis.',
        user: 'KITCHEN: ${app.shelf.map((p) => p.name).join(', ')}\n\nRECIPE:\n${jsonEncode(src)}\n\nREMIX: ${wants.join('; ')}',
        schema: _schema,
        name: 'remix',
        onWait: (w) => mounted ? setState(() => waiting = w) : null,
      );
      final id = await _save(j, wants);
      Events.log('remix', {'from': widget.r.id, 'id': id, 'ask': picked.toList()});
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      final nav = Navigator.of(context);
      nav.pop();
      final nr = app.recipe(id);
      if (nr != null) nav.push(MaterialPageRoute(builder: (_) => RecipeScreen(nr)));
    } catch (e) {
      if (mounted) toast(context, friendly(e).line);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String> _save(Map<String, dynamic> j, List<String> wants) async {
    final root = await Store.root();
    final dir = Directory('${root.path}/${DateTime.now().millisecondsSinceEpoch}')..createSync(recursive: true);
    final card = {
      'is_recipe': true,
      'title': j['title'],
      'summary': j['summary'],
      'cuisine': widget.r.card['cuisine'],
      'course': widget.r.card['course'],
      'servings': j['servings'],
      'prep_minutes': null,
      'cook_minutes': null,
      'total_minutes': j['total_minutes'],
      'difficulty': widget.r.card['difficulty'],
      'ingredients': [
        for (final i in (j['ingredients'] as List).cast<Map>())
          {
            'group': null, 'name': i['name'], 'original_name': i['name'], 'prep': i['prep'],
            'metric_qty': i['qty'], 'metric_unit': i['unit'], 'original_qty': i['qty']?.toString(), 'original_unit': i['unit'],
            'to_taste': false, 'optional': false, 'estimated': false, 'source': 'inferred',
            'art_key': Art.keyForText('${i['name']}'), 'category': Art.catOf(Art.keyForText('${i['name']}')),
          }
      ],
      'steps': [
        for (final s in (j['steps'] as List).cast<Map>())
          {'text': s['text'], 'minutes': s['minutes'], 'temp_c': null, 'temp_original': null, 'ingredients_used': []}
      ],
      'equipment': [], 'tips': [...(j['changes'] as List? ?? const [])], 'tags': ['remix'], 'dietary': [],
      'kenya_notes': [], 'confidence': .8, 'missing': [], 'remix_of': widget.r.id, 'remix': wants,
    };
    final cover = widget.r.thumb;
    if (cover != null) cover.copySync('${dir.path}/thumb.jpg');
    File('${dir.path}/recipe.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(card));
    File('${dir.path}/meta.json').writeAsStringSync(jsonEncode({
      'extractor_key': 'Remix',
      'title': j['title'],
      'uploader': 'from ${widget.r.title}',
      'webpage_url': widget.r.meta?['webpage_url'],
    }));
    await app.reloadRecipes();
    return dir.path.split('/').last;
  }

  @override
  Widget build(BuildContext context) {
    final kb = keyboardInset(context);
    if (busy) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Mascot(size: 150, mood: Mood.think, tappable: false),
          const SizedBox(height: 10),
          Text(waiting ?? 'Remixing ${widget.r.title}…', textAlign: TextAlign.center, style: ts(17, c: C.ink2)),
        ]),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + kb),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Remix it', style: ts(30, w: FontWeight.w300, ls: -.015)),
              Text(widget.r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, c: C.ink2)),
            ]),
          ),
          const Mascot(size: 74, mood: Mood.happy),
        ]),
        const SizedBox(height: 18),
        Expanded(
          child: GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.6,
            children: [
              for (final (k, _, icon) in _ideas)
                Pressable(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => picked.contains(k) ? picked.remove(k) : picked.add(k));
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: ShapeDecoration(color: picked.contains(k) ? C.ink : C.sunken, shape: squircle(20)),
                    child: Row(children: [
                      Icon(icon, size: 20, color: picked.contains(k) ? C.onInk : C.ink),
                      const SizedBox(width: 10),
                      Text(k, style: ts(15, w: FontWeight.w500, c: picked.contains(k) ? C.onInk : C.ink)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: ShapeDecoration(color: C.sunken, shape: squircle(18)),
          child: TextField(
            controller: ask,
            style: ts(15.5),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(border: InputBorder.none, hintText: 'Or say it: "no coconut", "for a party of 10"…', hintStyle: ts(15, c: C.ink3)),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: BlackPill(
            'Remix',
            icon: Icons.auto_awesome_rounded,
            onTap: picked.isEmpty && ask.text.trim().isEmpty ? null : _go,
          ),
        ),
      ]),
    );
  }
}
