import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../widgets.dart';
import 'mascot.dart';

enum OopsKind { offline, key, busy, muddled, groqDown, video, notRecipe, photo, permission, other }

/// An error, said like a person: a short title, one plain sentence, an icon,
/// and the raw text kept for "Details".
class Oops {
  const Oops(this.kind, this.title, this.body, this.icon, {this.raw});
  final OopsKind kind;
  final String title, body;
  final IconData icon;
  final String? raw;

  /// "Title. Body" for a toast.
  String get line => '$title. $body';
}

/// Reads an exception or an error string and says what went wrong in plain words.
Oops friendly(Object? e) {
  final raw = '$e'.replaceFirst(RegExp(r'^(FormatException|HttpException|PlatformException|SocketException|FileSystemException):\s*'), '').trim();
  final s = raw.toLowerCase();
  bool has(String x) => s.contains(x);
  final code = RegExp(r'groq (\d{3})').firstMatch(s)?.group(1);

  if (has('socketexception') || has('failed host lookup') || has('network is unreachable') || has('connection refused') ||
      has('connection closed') || has('timed out') || has('timeoutexception') || has('no address associated')) {
    return Oops(OopsKind.offline, 'No connection', 'Mise couldn\'t reach the internet. Check your Wi-Fi or data, then try again.',
        Icons.wifi_off_rounded, raw: raw);
  }
  if (has('add your groq key') || has('paste your groq key') || code == '401' || has('invalid api key') || has('invalid_api_key')) {
    return Oops(OopsKind.key, 'Your Groq key needs a look', 'Paste a working key in Settings (it\'s free at console.groq.com), then try again.',
        Icons.key_rounded, raw: raw);
  }
  if (code == '429' || has('rate limit') || has('rate_limit')) {
    return Oops(OopsKind.busy, 'Mise is catching its breath', 'Groq\'s free tier allows a few requests a minute. Give it a minute and try again.',
        Icons.hourglass_bottom_rounded, raw: raw);
  }
  if (has('json_validate_failed') || has('does not match the expected schema') || has('max completion tokens') || has('failed_generation')) {
    return Oops(OopsKind.muddled, 'The recipe came out muddled', 'Mise couldn\'t write a clean card from this one. Trying again usually works.',
        Icons.auto_fix_high_rounded, raw: raw);
  }
  if (code != null && code.startsWith('5')) {
    return Oops(OopsKind.groqDown, 'Groq is having a moment', 'The service Mise uses to read recipes is busy or down. Try again shortly.',
        Icons.cloud_off_rounded, raw: raw);
  }
  if (has('private') || has('login') || has('log in') || has('sign in') || has('unavailable') || has('removed') || has('not available') ||
      has('unable to extract') || has('unsupported url') || has('http error 404') || has('that page answered')) {
    return Oops(OopsKind.video, 'Couldn\'t get that video', 'It may be private, deleted, or need a login. Try another link, or share a screenshot of the recipe.',
        Icons.videocam_off_rounded, raw: raw);
  }
  if (has('couldn\'t find a recipe') || has('no recipe') || has('not a recipe')) {
    return Oops(OopsKind.notRecipe, 'No recipe in that one', 'Mise couldn\'t find ingredients and steps. If the recipe is only in the pictures, share a screenshot instead.',
        Icons.menu_book_rounded, raw: raw);
  }
  if (has('photo') || has('image') || has('camera')) {
    return Oops(OopsKind.photo, 'That photo didn\'t work', 'Try a brighter, closer shot, or pick another from the gallery.', Icons.photo_camera_outlined, raw: raw);
  }
  if (has('permission') || has('denied')) {
    return Oops(OopsKind.permission, 'Mise needs your OK', 'Allow it when Android asks, or turn it on in the phone\'s settings for Mise.', Icons.lock_outline_rounded, raw: raw);
  }
  return Oops(OopsKind.other, 'Something went sideways', 'Try again. If it keeps happening, the details below help.', Icons.refresh_rounded, raw: raw);
}

/// The error, designed: the mascot looking sorry, what happened in plain words,
/// the way forward, and the raw text tucked behind "Details".
class OopsCard extends StatefulWidget {
  const OopsCard(this.oops, {super.key, this.onRetry, this.onSettings, this.dark = false, this.compact = false});
  final Oops oops;
  final VoidCallback? onRetry, onSettings;
  final bool dark, compact;
  @override
  State<OopsCard> createState() => _OopsCardState();
}

class _OopsCardState extends State<OopsCard> {
  bool details = false;

  @override
  Widget build(BuildContext context) {
    final o = widget.oops;
    final fg = widget.dark ? const Color(0xFFF6F5F1) : C.ink;
    final sub = fg.withValues(alpha: .65);
    final bg = widget.dark ? Colors.white.withValues(alpha: .07) : C.surface;
    return Container(
      padding: EdgeInsets.fromLTRB(18, widget.compact ? 14 : 18, 18, 16),
      decoration: ShapeDecoration(color: bg, shape: squircle(28)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          if (!widget.compact) ...[
            const Mascot(size: 76, mood: Mood.oops, tappable: false),
            const SizedBox(width: 10),
          ] else ...[
            Container(
              width: 40,
              height: 40,
              decoration: ShapeDecoration(color: C.saffron.withValues(alpha: .18), shape: const CircleBorder()),
              child: Icon(o.icon, size: 20, color: C.saffron),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.title, style: ts(widget.compact ? 17 : 20, w: FontWeight.w500, c: fg, h: 1.2)),
              const SizedBox(height: 4),
              Text(o.body, style: ts(14.5, c: sub, h: 1.4)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          if (o.kind == OopsKind.key && widget.onSettings != null)
            _btn('Open Settings', fg, filled: true, onTap: widget.onSettings!)
          else if (widget.onRetry != null)
            _btn('Try again', fg, filled: true, icon: Icons.refresh_rounded, onTap: widget.onRetry!),
          const Spacer(),
          if (o.raw != null && o.raw!.isNotEmpty)
            Pressable(
              onTap: () => setState(() => details = !details),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Details', style: ts(13, w: FontWeight.w500, c: sub)),
                  Icon(details ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: sub),
                ]),
              ),
            ),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: details
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Pressable(
                    onLongPress: () {
                      Clipboard.setData(ClipboardData(text: o.raw!));
                      HapticFeedback.lightImpact();
                    },
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: ShapeDecoration(color: fg.withValues(alpha: .06), shape: squircle(16)),
                      child: Text(o.raw!, maxLines: 8, overflow: TextOverflow.ellipsis, style: ts(12, c: sub, h: 1.4)),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }

  Widget _btn(String t, Color fg, {bool filled = false, IconData? icon, required VoidCallback onTap}) => Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: ShapeDecoration(color: filled ? fg : Colors.transparent, shape: const StadiumBorder()),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 18, color: widget.dark ? const Color(0xFF141414) : C.onInk), const SizedBox(width: 6)],
            Text(t, style: ts(14.5, w: FontWeight.w500, c: widget.dark ? const Color(0xFF141414) : C.onInk)),
          ]),
        ),
      );
}
