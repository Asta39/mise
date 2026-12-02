import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../data/settings.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../ui/mascot.dart';
import 'settings_screen.dart';

/// First run only (empty library, no key yet): what Mise does, and the one
/// thing it needs before it can read videos.
Future<void> maybeWelcome(BuildContext context) async {
  if (Settings.welcomed) return;
  if (app.recipes.isNotEmpty || Settings.key.isNotEmpty) {
    Settings.welcomed = true; // already set up before this screen existed
    return;
  }
  Settings.welcomed = true;
  await showMiseSheet(context, top: 90, (ctx) {
    Widget line(IconData i, String t, String sub, Color c) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: ShapeDecoration(color: c, shape: squircle(15)),
              child: Icon(i, size: 22, color: C.ink),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: ts(16, w: FontWeight.w500)),
                Text(sub, style: ts(13.5, c: C.ink2, h: 1.3)),
              ]),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Center(child: Mascot(size: 170, mood: Mood.happy)),
        Center(child: Text('Welcome to Mise', style: ts(32, w: FontWeight.w300, ls: -.015))),
        const SizedBox(height: 4),
        Center(child: Text('Recipes from any video, ready to cook.', style: ts(15.5, c: C.ink2))),
        const SizedBox(height: 26),
        line(Icons.ios_share_rounded, 'Share a video to Mise', 'From TikTok, Instagram, YouTube or a recipe website.', C.peach),
        line(Icons.kitchen_outlined, 'Tell it what\'s in your kitchen', 'A photo of the fridge or a receipt does it.', C.dhania),
        line(Icons.auto_awesome_rounded, 'Ask what to cook', 'Mise knows your recipes and what you have.', C.butter),
        const Spacer(),
        Text('Mise reads videos with your own free Groq key. Everything stays on this phone.', style: ts(13, c: C.ink3, h: 1.4)),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: BlackPill('Add my Groq key', icon: Icons.key_rounded, onTap: () {
            final nav = Navigator.of(ctx);
            nav.pop();
            nav.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
          }),
        ),
      ]),
    );
  });
}
