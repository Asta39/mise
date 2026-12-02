import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/oops.dart';
import '../data/app_state.dart';
import '../data/events.dart';
import '../native.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import '../widgets.dart';
import 'grocery.dart' show toast;

/// Import from a creator's profile: list their latest posts, tick the recipes
/// you want, and they all go into the import queue.
Future<void> openProfileImport(BuildContext context, String url) => showMiseSheet(context, top: 80, (ctx) => _Profile(url));

class _Post {
  _Post(this.url, this.title, this.thumb, this.secs);
  final String url, title;
  final String? thumb;
  final num? secs;
}

class _Profile extends StatefulWidget {
  const _Profile(this.url);
  final String url;
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  List<_Post>? posts;
  String? who, error;
  final picked = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final j = jsonDecode(await Native.profile(widget.url) ?? '{}') as Map<String, dynamic>;
      final out = <_Post>[];
      void walk(List? entries) {
        for (final e in (entries ?? const []).cast<Map>()) {
          if (e['entries'] is List) {
            walk(e['entries'] as List); // YouTube channels nest tabs (Videos, Shorts)
            continue;
          }
          final u = (e['url'] ?? e['webpage_url']) as String?;
          if (u == null || !u.startsWith('http') || out.any((p) => p.url == u)) continue;
          final thumbs = e['thumbnails'] as List?;
          out.add(_Post(u, '${e['title'] ?? e['description'] ?? 'Post'}'.trim(),
              (e['thumbnail'] ?? (thumbs != null && thumbs.isNotEmpty ? (thumbs.last as Map)['url'] : null)) as String?, e['duration'] as num?));
        }
      }

      walk(j['entries'] as List?);
      if (!mounted) return;
      setState(() {
        who = (j['uploader'] ?? j['channel'] ?? j['title']) as String?;
        posts = out.take(30).toList();
        if (out.isEmpty) error = 'No posts came back from that profile.';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      final ig = widget.url.contains('instagram.com');
      setState(() => error = ig
          ? 'Instagram doesn\'t let apps list a profile without logging in. Share the reels to Mise one by one and they\'ll queue up.'
          : friendly(e.message ?? 'unable to extract').line);
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn\'t read that profile.');
    }
  }

  void _queue() {
    var n = 0;
    for (final p in posts!.where((p) => picked.contains(p.url))) {
      if (app.byUrl(p.url) != null) continue;
      app.startImport(p.url);
      n++;
    }
    Events.log('profile_import', {'n': n});
    HapticFeedback.heavyImpact();
    Navigator.of(context).pop();
    toast(context, n == 0 ? 'Those are already saved' : 'Queued $n · saving in the background');
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(26),
        child: Column(children: [
          const SizedBox(height: 30),
          const Mascot(size: 120, mood: Mood.oops),
          const SizedBox(height: 12),
          Text(error!, textAlign: TextAlign.center, style: ts(16, h: 1.4)),
        ]),
      );
    }
    if (posts == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Mascot(size: 130, mood: Mood.think, tappable: false),
          const SizedBox(height: 10),
          Text('Looking through their posts…', style: ts(16, c: C.ink2)),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(who ?? 'Their posts', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(28, w: FontWeight.w300, ls: -.015)),
        Text('${posts!.length} latest posts · tick the recipes you want', style: ts(14, c: C.ink2)),
        const SizedBox(height: 14),
        Expanded(
          child: GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: .62,
            padding: EdgeInsets.zero,
            children: [
              for (final p in posts!)
                Pressable(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => picked.contains(p.url) ? picked.remove(p.url) : picked.add(p.url));
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Stack(children: [
                        Positioned.fill(
                          child: ClipRSuperellipse(borderRadius: BorderRadius.circular(18),
                            child: p.thumb == null
                                ? ColoredBox(color: C.sunken, child: Icon(Icons.play_arrow_rounded, color: C.ink3))
                                : Image.network(p.thumb!, fit: BoxFit.cover, errorBuilder: (_, _, _) => ColoredBox(color: C.sunken)),
                          ),
                        ),
                        if (app.byUrl(p.url) != null)
                          Positioned(
                            left: 6,
                            top: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: ShapeDecoration(color: C.butter, shape: const StadiumBorder()),
                              child: Text('Saved', style: ts(10.5, w: FontWeight.w600)),
                            ),
                          ),
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Icon(picked.contains(p.url) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                              size: 22, color: picked.contains(p.url) ? C.saffron : Colors.white),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 4),
                    Text(p.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(11.5, h: 1.2, c: C.ink2)),
                  ]),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: BlackPill(picked.isEmpty ? 'Pick some recipes' : 'Save ${picked.length} to Mise',
              icon: Icons.download_rounded, onTap: picked.isEmpty ? null : _queue),
        ),
      ]),
    );
  }
}
