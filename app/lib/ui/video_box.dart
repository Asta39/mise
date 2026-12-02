import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// A video filling its box (cover), showing only [content] — the picture area
/// inside letterbox bars — so uploads with baked-in bars still fill the frame.
class VideoBox extends StatelessWidget {
  const VideoBox(this.v, {super.key, this.content = const Rect.fromLTRB(0, 0, 1, 1)});
  final VideoPlayerController v;
  final Rect content;
  @override
  Widget build(BuildContext context) {
    final s = v.value.size;
    if (!v.value.isInitialized || s.isEmpty) return const SizedBox.expand();
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: s.width * content.width,
        height: s.height * content.height,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: s.width,
            maxWidth: s.width,
            minHeight: s.height,
            maxHeight: s.height,
            child: Transform.translate(
              offset: Offset(-s.width * content.left, -s.height * content.top),
              child: SizedBox(width: s.width, height: s.height, child: VideoPlayer(v)),
            ),
          ),
        ),
      ),
    );
  }
}
