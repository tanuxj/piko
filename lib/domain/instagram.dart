import 'dart:ui' show Rect, Size;

import 'project.dart' show ProjectFrame;

/// Instagram delivery formats. Each maps to a project frame and describes the
/// areas of that frame the app's own interface covers.
enum InstagramPreset {
  reels('Reels', ProjectFrame.portrait, 'Full screen 9:16, up to 90 s', 90000),
  stories(
    'Stories',
    ProjectFrame.portrait,
    'Full screen 9:16, 60 s per card',
    60000,
  ),
  feed(
    'Feed',
    ProjectFrame.feed,
    '4:5 portrait, the tallest feed shape',
    60000,
  ),
  square('Square', ProjectFrame.square, '1:1, works everywhere', 60000);

  const InstagramPreset(this.label, this.frame, this.hint, this.maxMs);
  final String label;
  final ProjectFrame frame;
  final String hint;
  final int maxMs;

  /// Fractions of the frame covered by the interface, as (left, top, right,
  /// bottom). Reels and Stories hide the top bar and the caption/buttons; a
  /// feed post only loses its edges to cropping in the grid.
  SafeInsets get insets => switch (this) {
    InstagramPreset.reels => const SafeInsets(.06, .12, .16, .22),
    InstagramPreset.stories => const SafeInsets(.06, .14, .06, .20),
    InstagramPreset.feed => const SafeInsets(.05, .05, .05, .05),
    InstagramPreset.square => const SafeInsets(.05, .05, .05, .05),
  };

  /// The preset to show as current for a frame (Reels for 9:16).
  static InstagramPreset forFrame(ProjectFrame frame) => switch (frame) {
    ProjectFrame.portrait => InstagramPreset.reels,
    ProjectFrame.feed => InstagramPreset.feed,
    ProjectFrame.square => InstagramPreset.square,
    ProjectFrame.landscape => InstagramPreset.feed,
  };

  /// A short, factual warning if the project does not fit this preset, or null.
  String? warning(ProjectFrame current, int durationMs) {
    if (current != frame) {
      return 'This project is ${current.ratio}. $label uses ${frame.ratio}.';
    }
    if (durationMs > maxMs) {
      return '$label allows up to ${maxMs ~/ 1000} s; this is ${(durationMs / 1000).round()} s.';
    }
    return null;
  }
}

class SafeInsets {
  const SafeInsets(this.left, this.top, this.right, this.bottom);
  final double left, top, right, bottom;

  Rect rect(Size size) => Rect.fromLTRB(
    size.width * left,
    size.height * top,
    size.width * (1 - right),
    size.height * (1 - bottom),
  );

  /// True when a point given as fractions of the frame is inside the safe area.
  bool contains(double x, double y) =>
      x >= left && x <= 1 - right && y >= top && y <= 1 - bottom;
}
