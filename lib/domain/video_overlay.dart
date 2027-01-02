import 'dart:math' as math;

import 'clip_composite.dart';
import 'keyframes.dart';
import 'overlay_animation.dart';
import 'track_layout.dart';
export 'overlay_animation.dart';

/// One aspect-preserving video layer. Coordinates use the project canvas.
class VideoOverlay {
  const VideoOverlay({
    this.id = 'overlay',
    this.track = 0,
    required this.assetId,
    required this.sourceInMs,
    required this.sourceOutMs,
    this.startMs = 0,
    this.x = .61,
    this.y = .61,
    this.width = .35,
    this.opacity = 1,
    this.volume = 0,
    this.animation = const OverlayAnimation(),
    this.mask,
    this.key,
    this.cutout,
    this.keys = const ClipAnim(),
    this.blur = 0,
  });
  final OverlayAnimation animation;

  /// Motion blur, 0..1, as on clips: while the layer moves (keys, or a slide or zoom in or out) each
  /// frame is averaged over a shutter of up to 1/15 s.
  final double blur;

  /// True when the layer's place or size changes while it shows: the only time motion blur shows.
  bool get moves =>
      const ['x', 'y', 'scale', 'rotation'].any(keys.animated) ||
      (animation.enterMs > 0 &&
          const {
            OverlayEffect.slide,
            OverlayEffect.zoom,
          }.contains(animation.enter)) ||
      (animation.exitMs > 0 &&
          const {
            OverlayEffect.slide,
            OverlayEffect.zoom,
          }.contains(animation.exit));

  /// Keyframes for x, y (the layer's centre, -1..1 across the canvas), scale (times its width),
  /// rotation and opacity. Timed in the layer's source ms, so trims and splits keep them in place.
  final ClipAnim keys;

  /// The layer's resting centre in keyframe units (-1..1).
  double centerX() => 2 * (x + width / 2) - 1;
  double centerY(double projectAspect, double sourceAspect) =>
      2 * (y + height(projectAspect, sourceAspect) / 2) - 1;

  /// Stable identity, so several overlays can be told apart.
  final String id;

  /// 0 is the track just above the main video (V2), 1 is V3, and so on. A higher
  /// track is drawn over a lower one.
  final int track;

  /// Shape mask and chroma key for the overlay layer (static: not keyframed).
  final ClipMask? mask;
  final ChromaKey? key;

  /// Background removal (a person matte made on this phone); null when off.
  final ClipCutout? cutout;
  final String assetId;
  final int sourceInMs, sourceOutMs, startMs;
  final double x, y, width, opacity, volume;
  @override
  bool operator ==(Object other) =>
      other is VideoOverlay &&
      id == other.id &&
      track == other.track &&
      assetId == other.assetId &&
      sourceInMs == other.sourceInMs &&
      sourceOutMs == other.sourceOutMs &&
      startMs == other.startMs &&
      x == other.x &&
      y == other.y &&
      width == other.width &&
      opacity == other.opacity &&
      volume == other.volume &&
      animation == other.animation &&
      mask == other.mask &&
      key == other.key &&
      cutout == other.cutout &&
      keys == other.keys &&
      blur == other.blur;
  @override
  int get hashCode => Object.hash(
    id,
    track,
    assetId,
    sourceInMs,
    sourceOutMs,
    startMs,
    x,
    y,
    width,
    opacity,
    volume,
    animation,
    mask,
    key,
    keys.hashCode,
    cutout,
    blur,
  );
  int get durationMs => sourceOutMs - sourceInMs;

  /// Where the clip stops on the timeline, ignoring the end of the project.
  int get endMs => startMs + durationMs;
  int visibleMs(int projectMs) =>
      math.min(durationMs, math.max(0, projectMs - startMs));
  int visibleUs(int projectUs) =>
      math.min(durationMs * 1000, math.max(0, projectUs - startMs * 1000));
  double height(double projectAspect, double sourceAspect) =>
      width * projectAspect / sourceAspect;
  static double maxWidth(double projectAspect, double sourceAspect) =>
      math.min(1, sourceAspect / projectAspect);
  VideoOverlay fit(double projectAspect, double sourceAspect) {
    final maximum = maxWidth(projectAspect, sourceAspect);
    final w = width.clamp(math.min(.01, maximum), maximum).toDouble();
    final h = w * projectAspect / sourceAspect;
    return copyWith(width: w, x: x.clamp(0, 1 - w), y: y.clamp(0, 1 - h));
  }

  void validate({
    required int durationMs,
    required double projectAspect,
    required double sourceAspect,
  }) {
    animation.validate();
    mask?.validate();
    key?.validate();
    cutout?.validate();
    keys.validateItem(extra: maskAnimProps.map((p) => p.id));
    final h = height(projectAspect, sourceAspect);
    if (assetId.isEmpty ||
        id.isEmpty ||
        track < 0 ||
        track >= maxOverlayTracks ||
        sourceInMs < 0 ||
        sourceOutMs <= sourceInMs ||
        sourceOutMs > durationMs ||
        startMs < 0 ||
        [x, y, width, opacity, volume, blur].any((v) => !v.isFinite) ||
        blur < 0 ||
        blur > 1 ||
        width <= 0 ||
        x < 0 ||
        y < 0 ||
        x + width > 1.0000001 ||
        y + h > 1.0000001 ||
        opacity < 0 ||
        opacity > 1 ||
        volume < 0 ||
        volume > 1) {
      throw const FormatException(
        'Invalid video overlay range, position, or level.',
      );
    }
  }

  VideoOverlay copyWith({
    String? id,
    int? track,
    int? sourceInMs,
    int? sourceOutMs,
    int? startMs,
    double? x,
    double? y,
    double? width,
    double? opacity,
    double? volume,
    OverlayAnimation? animation,
    ClipMask? mask,
    ChromaKey? key,
    bool clearMask = false,
    bool clearKey = false,
    ClipCutout? cutout,
    bool clearCutout = false,
    ClipAnim? keys,
    double? blur,
  }) => VideoOverlay(
    id: id ?? this.id,
    track: track ?? this.track,
    assetId: assetId,
    sourceInMs: sourceInMs ?? this.sourceInMs,
    sourceOutMs: sourceOutMs ?? this.sourceOutMs,
    startMs: startMs ?? this.startMs,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    opacity: opacity ?? this.opacity,
    volume: volume ?? this.volume,
    animation: animation ?? this.animation,
    mask: clearMask ? null : mask ?? this.mask,
    key: clearKey ? null : key ?? this.key,
    cutout: clearCutout ? null : cutout ?? this.cutout,
    keys: keys ?? this.keys,
    blur: blur ?? this.blur,
  );
  Map<String, Object?> toJson() => {
    'id': id,
    if (track != 0) 'track': track,
    'assetId': assetId,
    'sourceInMs': sourceInMs,
    'sourceOutMs': sourceOutMs,
    'startMs': startMs,
    'x': x,
    'y': y,
    'width': width,
    'opacity': opacity,
    'volume': volume,
    'animation': animation.toJson(),
    if (mask != null) 'mask': mask!.toJson(),
    if (key != null) 'key': key!.toJson(),
    if (cutout != null) 'cutout': cutout!.toJson(),
    if (!keys.isEmpty) 'keys': keys.toJson(),
    if (blur > 0) 'blur': blur,
  };
  factory VideoOverlay.fromJson(Map<String, dynamic> j) => VideoOverlay(
    id: j['id'] as String? ?? 'overlay',
    track: j['track'] as int? ?? 0,
    assetId: j['assetId'] as String,
    sourceInMs: j['sourceInMs'] as int,
    sourceOutMs: j['sourceOutMs'] as int,
    startMs: j['startMs'] as int,
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    width: (j['width'] as num).toDouble(),
    opacity: (j['opacity'] as num).toDouble(),
    volume: (j['volume'] as num).toDouble(),
    animation: OverlayAnimation.fromJson(j['animation']),
    mask: ClipMask.fromJson(j['mask']),
    key: ChromaKey.fromJson(j['key']),
    cutout: ClipCutout.fromJson(j['cutout']),
    keys: ClipAnim.fromJson(j['keys']),
    blur: (j['blur'] as num?)?.toDouble() ?? 0,
  );
}

/// How far a layer may slide or stretch before it touches a neighbour on its track.
class OverlayRoom {
  const OverlayRoom({required this.earliestStartMs, this.latestEndMs});

  /// The layer cannot start before this (the end of the clip before it, or 0).
  final int earliestStartMs;

  /// The layer cannot end after this (the start of the clip after it); null when free.
  final int? latestEndMs;

  factory OverlayRoom.of(VideoOverlay layer, Iterable<VideoOverlay> all) {
    var earliest = 0;
    int? latest;
    for (final o in all) {
      if (o.id == layer.id || o.track != layer.track) continue;
      if (o.endMs <= layer.startMs) {
        earliest = math.max(earliest, o.endMs);
      } else if (o.startMs >= layer.endMs) {
        latest = latest == null ? o.startMs : math.min(latest, o.startMs);
      }
    }
    return OverlayRoom(earliestStartMs: earliest, latestEndMs: latest);
  }
}
