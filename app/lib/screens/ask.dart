import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import '../ui/oops.dart';
import '../data/app_state.dart';
import '../data/events.dart';
import '../data/settings.dart';
import 'settings_screen.dart';
import '../extract/art.dart';
import '../extract/groq.dart';
import '../extract/pipeline.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;
import 'cook_mode.dart';
import 'recipe_screen.dart';

/// Ask Mise — a streamed chat over your library + kitchen. Answers arrive word
/// by word (Groq SSE) and are rendered as markdown (gpt_markdown, BSD-3), with
/// your recipes as tappable cards inside the reply, a savable "Mise idea", and
/// follow-up chips. The conversation is kept on the phone (filesDir/ask_chat.json).
Future<void> openAsk(BuildContext context, [String? q, bool voice = false]) => Navigator.of(context).push(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, a, b) => AskScreen(initial: q, voice: voice),
      transitionsBuilder: (_, a, b, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: SlideTransition(position: Tween(begin: const Offset(0, .06), end: Offset.zero).animate(c), child: child),
        );
      },
    ));

const _system = '''You are Mise, the cooking companion inside Ian's personal recipe app, in Nairobi, Kenya.
You know his saved recipe LIBRARY and what is in his KITCHEN right now (both below). Talk like a warm, sharp friend who cooks: short, concrete, a little witty, metric units. Reply in English only, never Swahili phrases; Kenyan ingredient names (sukuma, dhania, hoho) are fine. No emojis.

FORMAT (markdown):
- Keep prose under about 90 words. Bold sparingly. Short bullet lists only when listing.
- To suggest a saved recipe, put a card token alone on its own line:
[[recipe:ID|TAG|reason]]
  ID exactly as in the library. TAG is one of: have (everything is at home), swap (1-2 things missing but the kitchen has a sound substitute in the SAME role; name it in the reason), shop (needs buying; name what). At most 3 cards. Never invent ids.
- Substitutions keep the role: fat for fat, acid for acid, fresh aromatic for fresh aromatic, protein for protein. Never a dried spice for fresh garlic, ginger, onion or herbs.
- Only if a new dish NOT in the library would really help, add ONE idea block built from the kitchen plus basics. The card shows its ingredients and steps, so do NOT repeat them in prose: one or two lines introducing it is enough.
```idea
{"title":"...","why":"one line","minutes":25,"ingredients":[{"name":"...","qty":200,"unit":"g"}],"steps":["..."]}
```
- For questions about technique, timing, swaps or storage, just answer; cards only when they help.
- When the answer leads to something Mise can do, offer it as buttons (the user taps; never claim you did it). At most 3:
```do
[{"type":"grocery","items":["tomatoes","dhania"]},{"type":"plan","recipe":"ID","day":"fri","slot":"dinner"},{"type":"cook","recipe":"ID"}]
```
  grocery = things to buy; plan = put a saved recipe on a day (mon..sun, the next one) and slot (breakfast|lunch|dinner); cook = start cooking a saved recipe now.
- If the user's message starts with [photo: ...], that is what Mise saw in a picture they sent; answer about it.
- ALWAYS finish with 2 or 3 short follow-ups the user might tap next:
```next
["...", "..."]
```''';

// ---------------------------------------------------------------- model

class Turn {
  Turn(this.user, this.text, {this.done = true});
  final bool user;
  String text;
  bool done;
  String? error;
  Map<String, dynamic> toJson() => {'u': user, 't': text};
  static Turn from(Map j) => Turn(j['u'] == true, '${j['t']}');
}

sealed class Part {}

class TextPart extends Part {
  TextPart(this.md);
  final String md;
}

class RecipePart extends Part {
  RecipePart(this.id, this.tag, this.why);
  final String id, tag, why;
}

class IdeaPart extends Part {
  IdeaPart(this.idea);
  final Map<String, dynamic> idea;
}

class ActionsPart extends Part {
  ActionsPart(this.actions);
  final List<Map<String, dynamic>> actions;
}

class PendingPart extends Part {
  PendingPart(this.kind);
  final String kind; // recipe | idea
}

final _token = RegExp(r'\[\[recipe:([^|\]]+)\|?([^|\]]*)\|?([^\]]*)\]\]|```idea\s*([\s\S]*?)```|```next\s*([\s\S]*?)(?:```|$)|```do\s*([\s\S]*?)```');

/// Split a (possibly half-streamed) reply into markdown, cards and the
/// follow-ups. Half-written tokens at the tail become a shimmering placeholder.
(List<Part>, List<String>) parseReply(String text, {bool streaming = false}) {
  // the model likes non-breaking hyphens / narrow spaces; Outfit has no glyphs for them
  text = text
      .replaceAll(RegExp('[\u2010\u2011\u2012]'), '-')
      .replaceAll(RegExp('[\u00A0\u202F\u2007]'), ' ');
  final parts = <Part>[];
  final next = <String>[];
  var at = 0;
  void addText(String s) {
    final t = s.trim();
    if (t.isNotEmpty) parts.add(TextPart(t));
  }

  for (final m in _token.allMatches(text)) {
    addText(text.substring(at, m.start));
    at = m.end;
    if (m.group(1) != null) {
      parts.add(RecipePart(m.group(1)!.trim(), m.group(2)!.trim(), m.group(3)!.trim()));
    } else if (m.group(4) != null) {
      try {
        parts.add(IdeaPart(jsonDecode(m.group(4)!.trim()) as Map<String, dynamic>));
      } catch (_) {}
    } else if (m.group(5) != null) {
      try {
        next.addAll(List<String>.from(jsonDecode(m.group(5)!.trim()) as List));
      } catch (_) {}
    } else if (m.group(6) != null) {
      try {
        final acts = [for (final a in jsonDecode(m.group(6)!.trim()) as List) Map<String, dynamic>.from(a as Map)];
        if (acts.isNotEmpty) parts.add(ActionsPart(acts.take(3).toList()));
      } catch (_) {}
    }
  }
  var tail = text.substring(at);
  String? pending;
  for (final (mark, kind) in [('[[', 'recipe'), ('```idea', 'idea'), ('```', '')]) {
    // (a half-arrived ```do or ```next block is simply hidden until it completes)
    final i = tail.indexOf(mark);
    if (i >= 0) {
      pending ??= kind.isEmpty ? null : kind;
      tail = tail.substring(0, i);
    }
  }
  if (streaming) tail = tail.replaceFirst(RegExp(r'[\[`]+$'), '');
  addText(tail);
  if (pending != null && streaming) parts.add(PendingPart(pending));
  return (parts, next);
}

/// The plain words of a reply (for copy / read aloud).
String plainReply(String text) {
  final (parts, _) = parseReply(text);
  final b = StringBuffer();
  for (final p in parts) {
    switch (p) {
      case TextPart(:final md):
        b.writeln(md.replaceAll(RegExp(r'[*_#>`]'), ''));
      case RecipePart(:final id, :final why):
        b.writeln('${app.recipe(id)?.title ?? ''}. $why');
      case IdeaPart(:final idea):
        b.writeln('Idea: ${idea['title']}. ${idea['why']}');
      case ActionsPart():
        break;
      case PendingPart():
        break;
    }
  }
  return b.toString().trim();
}

// ---------------------------------------------------------------- screen

class AskScreen extends StatefulWidget {
  const AskScreen({super.key, this.initial, this.voice = false});
  final String? initial;
  final bool voice;
  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final turns = <Turn>[];
  final ctl = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  StreamSubscription<String>? sub;
  bool rec = false, hearing = false, stick = true;
  String? waiting;
  int speaking = -1;
  final saved = <String>{};
  Timer? flush, thinkTick;
  int think = 0;
  Directory? _dir; // filesDir/chats: one json per conversation
  String chatId = '${DateTime.now().millisecondsSinceEpoch}';

  bool get busy => sub != null;
  DateTime cheer = DateTime(2000); // a happy hop when a reply lands

  Mood get _mood {
    if (rec || hearing) return Mood.listen;
    if (busy) return Mood.think;
    if (DateTime.now().isBefore(cheer)) return Mood.happy;
    if (turns.lastOrNull?.error != null) return Mood.oops;
    return Mood.idle;
  }

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (!scroll.hasClients) return;
      stick = scroll.position.maxScrollExtent - scroll.offset < 80; // reading back up: stop auto-scroll
    });
    _restore().then((_) {
      if (widget.initial != null) _send(widget.initial!);
      if (widget.voice) _mic();
    });
  }

  Future<void> _restore() async {
    final root = (await Store.root()).parent.path;
    _dir = Directory('$root/chats')..createSync(recursive: true);
    // the old single-chat file becomes the first saved chat
    final old = File('$root/ask_chat.json');
    if (old.existsSync()) {
      try {
        final j = jsonDecode(old.readAsStringSync()) as Map<String, dynamic>;
        if ((j['turns'] as List).isNotEmpty) File('${_dir!.path}/${j['at']}.json').writeAsStringSync(jsonEncode(j));
      } catch (_) {}
      old.deleteSync();
    }
    // pick up the latest conversation if it's from the last 12 hours
    final last = _chats().firstOrNull;
    if (last != null && DateTime.now().millisecondsSinceEpoch - (last['at'] as int) < 12 * 3600 * 1000) _open(last);
  }

  /// Saved conversations, newest first.
  List<Map<String, dynamic>> _chats() {
    final out = <Map<String, dynamic>>[];
    for (final f in _dir?.listSync().whereType<File>() ?? const <File>[]) {
      try {
        out.add({...jsonDecode(f.readAsStringSync()) as Map<String, dynamic>, 'id': f.uri.pathSegments.last.replaceAll('.json', '')});
      } catch (_) {}
    }
    out.sort((a, b) => (b['at'] as int).compareTo(a['at'] as int));
    return out;
  }

  void _open(Map<String, dynamic> j) {
    _stop();
    setState(() {
      chatId = '${j['id']}';
      turns
        ..clear()
        ..addAll([for (final t in j['turns'] as List) Turn.from(t as Map)]);
    });
    _toEnd(jump: true);
  }

  void _persist() {
    final done = turns.where((t) => t.done && t.error == null).toList();
    if (done.isEmpty || _dir == null) return;
    try {
      File('${_dir!.path}/$chatId.json').writeAsStringSync(jsonEncode({
        'at': DateTime.now().millisecondsSinceEpoch,
        'title': done.firstWhere((t) => t.user, orElse: () => done.first).text,
        'turns': done,
      }));
    } catch (_) {}
  }

  /// Past chats: tap to carry on, long-press to delete.
  Future<void> _history() async {
    _persist();
    final pick = await showMiseSheet<Map<String, dynamic>>(context, top: 120, (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            final chats = _chats();
            String when(int ms) {
              final d = DateTime.fromMillisecondsSinceEpoch(ms);
              final days = today().difference(DateTime(d.year, d.month, d.day)).inDays;
              return days == 0 ? 'Today' : (days == 1 ? 'Yesterday' : '${weekdays[d.weekday - 1]} ${d.day} ${months[d.month - 1].substring(0, 3)}');
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Your chats', style: ts(28, w: FontWeight.w300, ls: -.015)),
                Text(chats.isEmpty ? 'Nothing saved yet' : '${chats.length} saved · long-press to delete', style: ts(14, c: C.ink2)),
                const SizedBox(height: 14),
                Expanded(
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: chats.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, k) {
                      final c = chats[k];
                      final n = (c['turns'] as List).length;
                      return Pressable(
                        onTap: () => Navigator.of(ctx).pop(c),
                        onLongPress: () {
                          HapticFeedback.mediumImpact();
                          File('${_dir!.path}/${c['id']}.json').deleteSync();
                          if (c['id'] == chatId) turns.clear();
                          set(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                          decoration: ShapeDecoration(color: c['id'] == chatId ? C.butter : C.surface, shape: squircle(20)),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('${c['title'] ?? 'Chat'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15.5, w: FontWeight.w500)),
                                Text('${when(c['at'] as int)} · ${n ~/ 2} question${n ~/ 2 == 1 ? '' : 's'}', style: ts(12.5, c: C.ink3)),
                              ]),
                            ),
                            Ico(Icons.chevron_right_rounded, size: 20, color: C.ink3),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ]),
            );
          },
        ));
    if (pick != null && mounted) _open(pick);
    if (mounted) setState(() {});
  }

  String _context() {
    final now = DateTime.now();
    final b = StringBuffer();
    b.writeln('NOW: ${weekdays[now.weekday - 1]} ${now.hour}:${now.minute.toString().padLeft(2, '0')}');
    b.writeln('\nKITCHEN (${app.pantry.length}): ${app.shelf.map((p) => p.useSoon ? '${p.name} (use soon, ${p.days}d)' : p.name).join(', ')}');
    b.writeln('\nLIBRARY:');
    for (final r in app.recipes) {
      final (h, n) = app.haveCount(r);
      final miss = app.missing(r).map((i) => i['name']).take(8).join(', ');
      b.writeln('- id=${r.id} | ${r.title} | ${r.minutes?.round() ?? '?'} min | ${r.card['cuisine'] ?? ''} | '
          'have $h/$n | missing: ${miss.isEmpty ? 'nothing' : miss}${app.cooked(r.id) ? ' | cooked before' : ' | untried'}'
          '${app.costToShop(r).$2 > 0 ? ' | about KES ${app.costToShop(r).$1.round()} to buy the missing' : ''}');
    }
    final plan = [
      for (var k = 0; k < 7; k++)
        for (final s in slots)
          if (app.meal(today().add(Duration(days: k)), s) case final m?)
            '${weekdays[today().add(Duration(days: k)).weekday - 1]} $s: ${app.recipe(m.recipeId)?.title ?? '?'}',
    ];
    if (plan.isNotEmpty) b.writeln('\nPLANNED THIS WEEK: ${plan.join('; ')}');
    if (app.budget != null) b.writeln('\nGROCERY BUDGET: KES ${app.budget!.round()} a week, KES ${app.spentThisWeek.round()} spent so far');
    return b.toString();
  }

  void _send(String q) {
    q = q.trim();
    if (q.isEmpty || busy) return;
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    Events.log('ask', {'q': q, 'voice': hearing});
    ctl.clear();
    HapticFeedback.lightImpact();
    final reply = Turn(false, '', done: false);
    setState(() {
      turns.addAll([Turn(true, q), reply]);
      stick = true;
    });
    _toEnd();
    final history = turns.where((t) => t.done && t.error == null).toList();
    final recent = history.length > 12 ? history.sublist(history.length - 12) : history;
    final msgs = [
      {'role': 'system', 'content': '$_system\n\n${_context()}'},
      for (final t in recent) {'role': t.user ? 'user' : 'assistant', 'content': t.text},
    ];
    thinkTick = Timer.periodic(const Duration(milliseconds: 1600), (_) => mounted ? setState(() => think++) : null);
    var first = true;
    sub = Groq.stream(messages: msgs, onWait: (w) => mounted ? setState(() => waiting = w) : null).listen(
      (d) {
        reply.text += d;
        if (first) {
          first = false;
          thinkTick?.cancel();
          HapticFeedback.selectionClick();
        }
        // batch tokens into ~30 fps repaints
        flush ??= Timer(const Duration(milliseconds: 33), () {
          flush = null;
          if (!mounted) return;
          setState(() {});
          if (stick) _toEnd();
        });
      },
      onError: (e) {
        reply.error = e is HttpException ? e.message : '$e';
        _end(reply);
      },
      onDone: () => _end(reply),
      cancelOnError: true,
    );
  }

  void _end(Turn reply) {
    thinkTick?.cancel();
    flush?.cancel();
    flush = null;
    sub = null;
    reply.done = true;
    if (reply.text.trim().isEmpty && reply.error == null) reply.error = 'No answer came back. Try again?';
    HapticFeedback.lightImpact();
    if (reply.error == null) {
      cheer = DateTime.now().add(const Duration(milliseconds: 1800));
      Timer(const Duration(milliseconds: 1850), () => mounted ? setState(() {}) : null);
    }
    if (mounted) {
      setState(() => waiting = null);
      if (stick) _toEnd();
    }
    _persist();
  }

  void _stop() {
    sub?.cancel();
    final r = turns.lastOrNull;
    if (r != null && !r.user) _end(r);
  }

  void _retry() {
    if (busy || turns.length < 2) return;
    final q = turns[turns.length - 2].text;
    setState(() => turns.removeRange(turns.length - 2, turns.length));
    _send(q);
  }

  void _newChat() {
    _stop();
    Native.stopSpeak();
    HapticFeedback.mediumImpact();
    _persist();
    setState(() {
      turns.clear();
      speaking = -1;
      chatId = '${DateTime.now().millisecondsSinceEpoch}';
    });
  }

  Future<void> _mic() async {
    if (busy || hearing) return;
    if (!rec) {
      try {
        await Native.recStart();
        HapticFeedback.mediumImpact();
        setState(() => rec = true);
      } on PlatformException catch (e) {
        if (mounted) toast(context, friendly(e.message ?? 'mic permission denied').line);
      }
      return;
    }
    final path = await Native.recStop();
    HapticFeedback.lightImpact();
    setState(() {
      rec = false;
      hearing = true;
    });
    try {
      final q = path == null ? '' : await Groq.voice(File(path));
      if (!mounted) return;
      if (q.trim().isEmpty) {
        toast(context, "Didn't catch that. Try again?");
      } else {
        _send(q);
      }
    } catch (e) {
      if (mounted) toast(context, friendly(e).line);
    } finally {
      if (mounted) setState(() => hearing = false);
    }
  }

  void _speak(int i) {
    if (speaking == i) {
      Native.stopSpeak();
      setState(() => speaking = -1);
      return;
    }
    Native.speak(plainReply(turns[i].text));
    setState(() => speaking = i);
  }

  @override
  void dispose() {
    sub?.cancel();
    flush?.cancel();
    thinkTick?.cancel();
    if (rec) Native.recStop();
    if (speaking >= 0) Native.stopSpeak();
    _persist();
    super.dispose();
  }

  void _toEnd({bool jump = false}) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!scroll.hasClients) return;
        final end = scroll.position.maxScrollExtent;
        jump ? scroll.jumpTo(end) : scroll.animateTo(end, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      });

  Future<void> _saveIdea(Map<String, dynamic> a) async {
    final root = await Store.root();
    final dir = Directory('${root.path}/${DateTime.now().millisecondsSinceEpoch}')..createSync(recursive: true);
    final ings = [
      for (final i in (a['ingredients'] as List? ?? const []).cast<Map>())
        {
          'group': null, 'name': i['name'], 'original_name': i['name'], 'prep': null,
          'metric_qty': i['qty'], 'metric_unit': i['unit'], 'original_qty': i['qty']?.toString(), 'original_unit': i['unit'],
          'to_taste': false, 'optional': false, 'estimated': false, 'source': 'inferred',
          'art_key': Art.keyForText('${i['name']}'), 'category': Art.catOf(Art.keyForText('${i['name']}')),
        }
    ];
    final card = {
      'is_recipe': true,
      'title': a['title'],
      'summary': a['why'],
      'cuisine': null,
      'course': 'main',
      'servings': null,
      'prep_minutes': null,
      'cook_minutes': null,
      'total_minutes': a['minutes'],
      'difficulty': 'easy',
      'ingredients': ings,
      'steps': [
        for (final s in (a['steps'] as List? ?? const [])) {'text': s, 'minutes': null, 'temp_c': null, 'temp_original': null, 'ingredients_used': []}
      ],
      'equipment': [], 'tips': [], 'tags': ['mise idea'], 'dietary': [],
      'kenya_notes': [], 'confidence': .7, 'missing': [],
    };
    File('${dir.path}/recipe.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(card));
    File('${dir.path}/meta.json').writeAsStringSync(jsonEncode({'extractor_key': 'Mise idea', 'title': a['title']}));
    await app.reloadRecipes();
    HapticFeedback.mediumImpact();
    setState(() => saved.add('${a['title']}'));
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final kb = keyboardInset(context);
    final last = turns.lastOrNull;
    final (_, follow) = last != null && !last.user && last.done ? parseReply(last.text) : (const <Part>[], const <String>[]);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: C.canvas,
      body: PhoneCanvas(
        child: Stack(children: [
          Positioned.fill(
            child: turns.isEmpty
                ? _empty()
                : ListView(
                    controller: scroll,
                    padding: EdgeInsets.fromLTRB(20, 118, 20, 130 + kb + (follow.isNotEmpty ? 48 : 0)),
                    children: [
                      for (var i = 0; i < turns.length; i++) turns[i].user ? _user(turns[i].text) : _reply(i),
                    ],
                  ),
          ),
          _top(),
          // follow-ups float just above the composer
          if (follow.isNotEmpty && !busy)
            Positioned(
              left: 0,
              right: 0,
              bottom: 96 + kb,
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final f in follow.take(3))
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Pressable(
                        onTap: () => _send(f),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: ShapeDecoration(
                            color: C.surface,
                            shape: StadiumBorder(side: BorderSide(color: C.line)),
                          ),
                          child: Text(f, style: ts(13.5, w: FontWeight.w500)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Positioned(left: 14, right: 14, bottom: 22 + kb, child: _composer()),
        ]),
      ),
    );
  }

  Widget _top() => Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 46, 8, 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [C.canvas, C.canvas, C.canvas.withValues(alpha: 0)],
              stops: const [0, .75, 1],
            ),
          ),
          child: Row(children: [
            IconBtn(icon: Icons.keyboard_arrow_down_rounded, onTap: () => Navigator.of(context).pop()),
            Hero(tag: 'mise-mascot', child: Mascot(size: 46, mood: _mood)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Mise', style: ts(17, w: FontWeight.w500)),
                Text(busy ? (waiting ?? 'thinking…') : 'knows ${app.recipes.length} recipes · ${app.pantry.length} in your kitchen',
                    style: ts(12, c: C.ink3)),
              ]),
            ),
            IconBtn(icon: Icons.history_rounded, onTap: _history),
            if (turns.isNotEmpty) IconBtn(icon: Icons.edit_note_rounded, onTap: _newChat),
          ]),
        ),
      );

  Widget _empty() {
    final h = DateTime.now().hour;
    final greet = h < 12 ? 'Morning' : (h < 17 ? 'Afternoon' : 'Evening');
    final soon = app.shelf.where((p) => p.useSoon).toList();
    final have = app.shelf.toList();
    final cards = <(String, String, Color)>[
      if (soon.isNotEmpty)
        ('Use up the ${soon.first.name.toLowerCase()} before it turns', soon.first.art, C.dhania)
      else
        ('What can I make with what I have?', have.isNotEmpty ? have.first.art : Art.pathFor('tomato'), C.dhania),
      ('Dinner in 30 minutes, tonight', Art.pathFor('chilli'), C.peach),
      ('Plan 3 dinners for this week', Art.pathFor('carrot'), C.butter),
      ('Something new I haven\'t tried', Art.pathFor('lemon'), C.lilac),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 140, 22, 140),
      children: [
        Center(child: Mascot(size: 180, mood: rec || hearing ? Mood.listen : Mood.idle)),
        const SizedBox(height: 26),
        Text('$greet, Ian.', textAlign: TextAlign.center, style: ts(30, w: FontWeight.w300, ls: -.01)),
        const SizedBox(height: 6),
        Text('What are we cooking?', textAlign: TextAlign.center, style: ts(17, c: C.ink2)),
        const SizedBox(height: 34),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.25,
          children: [
            for (final (q, art, tint) in cards)
              Pressable(
                onTap: () => _send(q),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: ShapeDecoration(color: tint, shape: squircle(24)),
                  child: Stack(children: [
                    Positioned(right: -6, top: -6, child: Image.asset(art, width: 58, height: 58)),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Text(q, maxLines: 3, style: ts(15, w: FontWeight.w500, h: 1.25)),
                    ),
                  ]),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _user(String t) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(top: 18, bottom: 6, left: 70),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: ShapeDecoration(color: C.ink, shape: squircle(22)),
          child: () {
            // a photo message: show the question, with what Mise saw underneath
            final m = RegExp(r'^\[photo: (.*?)\] (.*)$', dotAll: true).firstMatch(t);
            if (m == null) return Text(t, style: ts(15.5, c: C.onInk, h: 1.35));
            return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.photo_camera_outlined, size: 16, color: C.onInk),
                const SizedBox(width: 6),
                Flexible(child: Text(m.group(2)!, style: ts(15.5, c: C.onInk, h: 1.35))),
              ]),
              const SizedBox(height: 4),
              Text('Mise saw: ${m.group(1)}', style: ts(12.5, c: C.onInk.withValues(alpha: .65), h: 1.3)),
            ]);
          }(),
        ),
      );

  static const _thinking = ['Checking your kitchen…', 'Reading your recipes…', 'Thinking about dinner…', 'Tasting the options…'];

  Widget _reply(int i) {
    final t = turns[i];
    final (parts, _) = parseReply(t.text, streaming: !t.done);
    final md = ts(16, h: 1.5);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (t.text.isEmpty && t.error == null)
          Row(children: [
            const Mascot(size: 36, mood: Mood.think, tappable: false),
            const SizedBox(width: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(waiting ?? _thinking[think % _thinking.length], key: ValueKey(waiting ?? think), style: ts(14.5, c: C.ink2)),
            ),
          ]),
        for (final p in parts)
          switch (p) {
            TextPart(md: final m) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GptMarkdown(m, style: md),
              ),
            RecipePart() => _recipeCard(p),
            IdeaPart(:final idea) => _ideaCard(idea),
            ActionsPart(:final actions) => _actions(actions, t.done),
            PendingPart(:final kind) => _pendingCard(kind),
          },
        if (!t.done && t.text.isNotEmpty) const _Caret(),
        if (t.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: OopsCard(
              friendly(t.error),
              compact: true,
              onRetry: i == turns.length - 1 ? _retry : null,
              onSettings: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ),
        if (t.done && t.error == null)
          Row(children: [
            IconBtn(
              icon: Icons.copy_rounded,
              size: 17,
              color: C.ink3,
              onTap: () {
                Clipboard.setData(ClipboardData(text: plainReply(t.text)));
                toast(context, 'Copied');
              },
            ),
            IconBtn(icon: speaking == i ? Icons.stop_circle_outlined : Icons.volume_up_outlined, size: 18, color: C.ink3, onTap: () => _speak(i)),
            if (i == turns.length - 1) IconBtn(icon: Icons.refresh_rounded, size: 18, color: C.ink3, onTap: _retry),
          ]),
      ]),
    );
  }

  final _did = <String>{};

  /// Buttons under a reply: add to the grocery list, plan a meal, start cooking.
  Widget _actions(List<Map<String, dynamic>> acts, bool ready) {
    final buttons = <Widget>[];
    for (final a in acts) {
      final key = jsonEncode(a);
      final done = _did.contains(key);
      String? label;
      IconData icon = Icons.bolt_rounded;
      VoidCallback? run;
      final r = app.recipe('${a['recipe'] ?? ''}');
      switch (a['type']) {
        case 'grocery':
          final items = [for (final x in (a['items'] as List? ?? const [])) '$x'.trim()].where((x) => x.isNotEmpty).toList();
          if (items.isEmpty) continue;
          label = done ? 'Added to grocery' : 'Add ${items.length} to grocery';
          icon = Icons.shopping_basket_outlined;
          run = () {
            for (final it in items) {
              final k = Art.keyForText(it);
              if (!app.grocery.any((g) => !g.done && ((k != null && g.key == k) || g.name.toLowerCase() == it.toLowerCase()))) app.addGroceryText(it);
            }
          };
        case 'plan':
          if (r == null) continue;
          const names = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
          final wd = names.indexOf('${a['day'] ?? ''}'.toLowerCase().padRight(3).substring(0, 3));
          final slot = slots.contains(a['slot']) ? '${a['slot']}' : 'dinner';
          var day = today();
          if (wd >= 0) {
            while (day.weekday - 1 != wd) {
              day = day.add(const Duration(days: 1));
            }
          }
          label = done ? 'Planned' : 'Plan for ${weekdays[day.weekday - 1]} $slot';
          icon = Icons.event_available_outlined;
          run = () => app.setMeal(day, slot, r.id);
        case 'cook':
          if (r == null) continue;
          label = 'Start cooking';
          icon = Icons.play_arrow_rounded;
          run = () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CookMode(r)));
      }
      if (label == null) continue;
      buttons.add(Pressable(
        onTap: !ready || (done && a['type'] != 'cook')
            ? null
            : () {
                HapticFeedback.mediumImpact();
                run?.call();
                if (a['type'] != 'cook') setState(() => _did.add(key));
              },
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
          decoration: ShapeDecoration(color: done ? C.sunken : C.ink, shape: const StadiumBorder()),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(done ? Icons.check_rounded : icon, size: 17, color: done ? C.ink2 : C.onInk),
            const SizedBox(width: 7),
            Text(label, style: ts(13.5, w: FontWeight.w500, c: done ? C.ink2 : C.onInk)),
          ]),
        ),
      ));
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: Wrap(spacing: 8, runSpacing: 8, children: buttons));
  }

  /// Send a picture: Mise looks at it first, then answers about what it saw.
  Future<void> _photo() async {
    if (busy || hearing) return;
    if (Settings.key.isEmpty) {
      toast(context, 'Paste your Groq key in Settings first');
      return;
    }
    final camera = await showMiseSheet<bool>(context, top: 620, (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Show Mise a photo', style: ts(22, w: FontWeight.w500)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: BlackPill('Camera', icon: Icons.photo_camera_outlined, onTap: () => Navigator.of(ctx).pop(true))),
              const SizedBox(width: 10),
              Expanded(child: BlackPill('Gallery', icon: Icons.photo_library_outlined, onTap: () => Navigator.of(ctx).pop(false))),
            ]),
          ]),
        ));
    if (camera == null || !mounted) return;
    final out = '${(await app.newPhotoPath()).replaceAll('.jpg', '')}-ask.jpg';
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
    } catch (_) {}
    if (p == null || !mounted) return;
    setState(() => hearing = true); // the mascot leans in while it looks
    try {
      final j = await Groq.visionJson(
          'Look at this photo from a home kitchen. Reply with ONLY this JSON: {"sees":"one plain sentence listing the food, ingredients or dish visible, with rough amounts"}',
          File(p));
      final q = ctl.text.trim();
      if (mounted) _send('[photo: ${j['sees']}] ${q.isEmpty ? 'What can I make with this?' : q}');
    } catch (_) {
      if (mounted) toast(context, 'Couldn\'t read that photo. Try another?');
    } finally {
      if (mounted) setState(() => hearing = false);
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
  }

  Widget _pendingCard(String kind) => Container(
        height: kind == 'idea' ? 150 : 96,
        margin: const EdgeInsets.only(bottom: 10),
        decoration: ShapeDecoration(color: kind == 'idea' ? C.panel : C.surface, shape: squircle(24)),
        child: const Center(child: Mascot(size: 46, mood: Mood.think, tappable: false)),
      );

  Widget _recipeCard(RecipePart p) {
    final r = app.recipe(p.id);
    if (r == null) return const SizedBox.shrink();
    final (h, n) = app.haveCount(r);
    final tag = switch (p.tag) {
      'have' => ('All at home', C.dhania),
      'swap' => ('One swap', C.butter),
      _ => ('Needs shopping', C.peach),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecipeScreen(r))),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: ShapeDecoration(color: C.surface, shape: squircle(24)),
          child: Row(children: [
            SizedBox(width: 74, height: 92, child: RecipeCover(r, radius: 16, cache: 240)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  _tag(tag.$1, tag.$2),
                  const SizedBox(width: 8),
                  Text('$h/$n at home', style: ts(12, c: C.ink3, tab: true)),
                ]),
                const SizedBox(height: 6),
                Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w500, h: 1.2)),
                if (p.why.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(p.why, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, c: C.ink2, h: 1.35)),
                ],
              ]),
            ),
            Ico(Icons.chevron_right_rounded, size: 20, color: C.ink3),
          ]),
        ),
      ),
    );
  }

  Widget _ideaCard(Map<String, dynamic> a) {
    final title = '${a['title'] ?? ''}'.trim();
    if (title.isEmpty) return const SizedBox.shrink();
    final ings = (a['ingredients'] as List? ?? const []).cast<Map>();
    final steps = (a['steps'] as List? ?? const []).cast<Object>();
    final done = saved.contains(title) || app.recipes.any((r) => r.title == title);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(color: C.panel, shape: squircle(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _tag('Mise idea', C.saffron),
          const Spacer(),
          if (a['minutes'] is num) Text('${(a['minutes'] as num).round()} min', style: ts(13, c: C.onPanel.withValues(alpha: .6))),
        ]),
        const SizedBox(height: 10),
        Text(title, style: ts(20, w: FontWeight.w500, c: C.onPanel, h: 1.15)),
        if (a['why'] != null) ...[
          const SizedBox(height: 4),
          Text('${a['why']}', style: ts(13.5, c: C.onPanel.withValues(alpha: .65), h: 1.4)),
        ],
        const SizedBox(height: 10),
        Wrap(children: [
          for (final i in ings.take(9)) Image.asset(Art.pathFor(Art.keyForText('${i['name']}'), 'other'), width: 42, height: 42),
        ]),
        if (steps.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (var k = 0; k < steps.length && k < 4; k++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('${k + 1}.  ${steps[k]}', maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: ts(13, c: C.onPanel.withValues(alpha: .8), h: 1.35)),
            ),
        ],
        const SizedBox(height: 12),
        Pressable(
          onTap: done ? null : () => _saveIdea(a),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: ShapeDecoration(color: done ? C.onPanel.withValues(alpha: .12) : C.onPanel, shape: const StadiumBorder()),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(done ? Icons.check_rounded : Icons.bookmark_add_outlined, size: 18, color: done ? C.onPanel : C.onCream),
              const SizedBox(width: 8),
              Text(done ? 'Saved to your library' : 'Save as a recipe card', style: ts(14, w: FontWeight.w500, c: done ? C.onPanel : C.onCream)),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _tag(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: ShapeDecoration(color: c, shape: const StadiumBorder()),
        child: Text(t.toUpperCase(), style: ts(10.5, w: FontWeight.w600, ls: .06, c: c == C.saffron ? C.onCream : C.ink)),
      );

  /// Floating liquid-glass composer: the conversation scrolls (and refracts) behind it.
  Widget _composer() {
    final bright = C.dark ? Brightness.dark : Brightness.light;
    if (!Settings.glass.value) return Enamel(radius: 30, child: _composerRow());
    return LiquidGlassLayer(
      settings: LiquidGlassSettings.ios27Regular(brightness: bright, tintAmount: .25).copyWith(refractionHeight: 18, refractionAmount: 40),
      defaultAppearance: LiquidGlassAppearance.ios27Regular(brightness: bright),
      child: LiquidGlass(
        shape: const LiquidRoundedSuperellipse(borderRadius: 30),
        shadows: [BoxShadow(color: Colors.black.withValues(alpha: .10), blurRadius: 30, offset: const Offset(0, 12))],
        child: _composerRow(),
      ),
    );
  }

  Widget _composerRow() => Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 7, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: TextField(
              controller: ctl,
              focusNode: focus,
              minLines: 1,
              maxLines: 4,
              style: ts(16),
              textInputAction: TextInputAction.send,
              onSubmitted: _send,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                hintText: rec
                    ? 'Listening… tap ■ when done'
                    : (hearing ? 'Writing it down…' : (turns.isEmpty ? 'Ask about dinner, swaps, timing…' : 'Ask a follow-up…')),
                hintStyle: ts(16, c: C.ink3),
              ),
            ),
          ),
        ),
        if (!busy && !rec)
          Pressable(
            onTap: _photo,
            child: SizedBox(width: 40, height: 46, child: Icon(Icons.photo_camera_outlined, size: 22, color: C.ink2)),
          ),
        if (ctl.text.trim().isEmpty && !busy)
          Pressable(
            onTap: _mic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: rec ? C.saffron : Colors.transparent, shape: BoxShape.circle),
              child: hearing
                  ? Padding(padding: const EdgeInsets.all(13), child: CircularProgressIndicator(strokeWidth: 2, color: C.ink2))
                  : Icon(rec ? Icons.stop_rounded : Icons.mic_none_rounded, size: 23, color: rec ? C.onCream : C.ink2),
            ),
          )
        else
          Pressable(
            onTap: busy ? _stop : () => _send(ctl.text),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: C.ink, shape: BoxShape.circle),
              child: Icon(busy ? Icons.stop_rounded : Icons.arrow_upward_rounded, size: 21, color: C.onInk),
            ),
          ),
      ]),
    );
}

/// A soft saffron dot pulsing at the end of a reply while it's still arriving.
class _Caret extends StatefulWidget {
  const _Caret();
  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);
  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: .25, end: 1.0).animate(a),
        child: Container(width: 10, height: 10, margin: const EdgeInsets.only(top: 2, bottom: 8), decoration: BoxDecoration(color: C.saffron, shape: BoxShape.circle)),
      );
}
