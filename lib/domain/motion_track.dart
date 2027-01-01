import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'item_keys.dart';
import 'project.dart';

/// What to follow: a box on the canvas. [x], [y] are its centre and [w], [h] its size, all fractions of the
/// canvas measured from the top left.
@immutable
class TrackBox {
  const TrackBox(this.x, this.y, this.w, this.h);
  final double x, y, w, h;

  static const minSide = .03;
  static const maxSide = .6;

  /// This box kept inside the canvas and between [minSide] and [maxSide] on each side.
  TrackBox clamped() {
    final cw = w.clamp(minSide, maxSide).toDouble();
    final ch = h.clamp(minSide, maxSide).toDouble();
    return TrackBox(
      x.clamp(cw / 2, 1 - cw / 2).toDouble(),
      y.clamp(ch / 2, 1 - ch / 2).toDouble(),
      cw,
      ch,
    );
  }

  TrackBox copyWith({double? x, double? y, double? w, double? h}) =>
      TrackBox(x ?? this.x, y ?? this.y, w ?? this.w, h ?? this.h);

  Map<String, double> toJson() => {'x': x, 'y': y, 'w': w, 'h': h};

  @override
  bool operator ==(Object other) =>
      other is TrackBox &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;
  @override
  int get hashCode => Object.hash(x, y, w, h);
}

/// One followed point: the main clip's source ms, the centre as canvas fractions (top left), and how sure
/// the tracker was (about -1..1; 1 is a perfect match).
@immutable
class TrackSample {
  const TrackSample(this.ms, this.x, this.y, [this.score = 1]);
  final int ms;
  final double x, y, score;

  @override
  bool operator ==(Object other) =>
      other is TrackSample &&
      other.ms == ms &&
      other.x == x &&
      other.y == y &&
      other.score == score;
  @override
  int get hashCode => Object.hash(ms, x, y, score);
  @override
  String toString() => 'TrackSample($ms, $x, $y)';
}

/// A tracking run's answer. [lostAtMs] is set when the tracker lost the thing before the end.
@immutable
class TrackResult {
  const TrackResult(this.samples, {this.lostAtMs});
  final List<TrackSample> samples;
  final int? lostAtMs;

  /// The native answer: `{'samples': [[ms, x, y, score], …], 'lostAtMs': int?}`.
  static TrackResult fromNative(Object? raw) {
    if (raw is! Map) throw const FormatException('Tracking gave no answer.');
    final list = raw['samples'];
    if (list is! List) throw const FormatException('Tracking gave no path.');
    final samples = <TrackSample>[];
    for (final s in list) {
      if (s is! List || s.length < 3 || s.take(3).any((v) => v is! num)) {
        throw const FormatException('Tracking gave a broken point.');
      }
      final ms = (s[0] as num).round();
      final x = (s[1] as num).toDouble(), y = (s[2] as num).toDouble();
      if (!x.isFinite || !y.isFinite) continue;
      if (samples.isNotEmpty && ms <= samples.last.ms) continue;
      samples.add(
        TrackSample(
          ms,
          x.clamp(0.0, 1.0).toDouble(),
          y.clamp(0.0, 1.0).toDouble(),
          s.length > 3 && s[3] is num ? (s[3] as num).toDouble() : 1,
        ),
      );
    }
    if (samples.isEmpty) throw const FormatException('Nothing was followed.');
    final lost = raw['lostAtMs'];
    return TrackResult(samples, lostAtMs: lost is num ? lost.round() : null);
  }
}

/// Fewer points on nearly the same path: Douglas-Peucker on position (time kept in order), so no point
/// is further than [tolerance] (canvas fractions) from the simplified path at its time.
List<TrackSample> simplifyPath(List<TrackSample> path, double tolerance) {
  if (path.length <= 2) return path;
  final keep = List<bool>.filled(path.length, false)
    ..[0] = true
    ..[path.length - 1] = true;
  void walk(int a, int b) {
    if (b - a < 2) return;
    final pa = path[a], pb = path[b];
    final span = (pb.ms - pa.ms).toDouble();
    var worst = -1.0;
    var at = -1;
    for (var i = a + 1; i < b; i++) {
      final p = path[i];
      final f = span <= 0 ? 0.0 : (p.ms - pa.ms) / span;
      final d = math.max(
        (pa.x + (pb.x - pa.x) * f - p.x).abs(),
        (pa.y + (pb.y - pa.y) * f - p.y).abs(),
      );
      if (d > worst) {
        worst = d;
        at = i;
      }
    }
    if (worst > tolerance) {
      keep[at] = true;
      walk(a, at);
      walk(at, b);
    }
  }

  walk(0, path.length - 1);
  return [
    for (var i = 0; i < path.length; i++)
      if (keep[i]) path[i],
  ];
}

/// The path as at most [maxKeys] points, as close as that allows, at least [keyGapMs] apart.
List<TrackSample> fitPath(
  List<TrackSample> path, {
  int maxKeys = ClipAnim.maxKeysPerTrack,
}) {
  final spaced = <TrackSample>[];
  for (final p in path) {
    if (spaced.isEmpty || p.ms - spaced.last.ms >= keyGapMs) spaced.add(p);
  }
  var tolerance = .0015;
  var out = simplifyPath(spaced, tolerance);
  while (out.length > maxKeys) {
    tolerance *= 1.5;
    out = simplifyPath(spaced, tolerance);
  }
  return out;
}

/// [keys] with the [xProp] / [yProp] keys between [fromMs] and [toMs] replaced by [points]
/// (time, x, y in the item's own units), joined by straight lines.
ClipAnim withFollowedPath(
  ClipAnim keys,
  String xProp,
  String yProp,
  List<(int, double, double)> points,
  int fromMs,
  int toMs,
) {
  List<Keyframe> merged(String prop, double Function((int, double, double)) v) {
    final kept = [
      for (final k in keys.keys(prop))
        if (k.ms < fromMs - keyGapMs || k.ms > toMs + keyGapMs) k,
    ];
    return [...kept, for (final p in points) Keyframe(p.$1, v(p))]
      ..sort((a, b) => a.ms.compareTo(b.ms));
  }

  return ClipAnim({
    ...keys.tracks,
    xProp: merged(xProp, (p) => p.$2),
    yProp: merged(yProp, (p) => p.$3),
  });
}

/// [samples] as keys on [xProp] / [yProp] of [keys]: [timeOf] turns a sample's source ms into the item's key
/// time (samples outside [lo]..[hi] are dropped) and [valueOf] its position into the item's units. Keys
/// already outside the followed stretch stay, and the path is fitted into the room they leave.
ClipAnim followKeys(
  ClipAnim keys,
  String xProp,
  String yProp,
  List<TrackSample> samples,
  int Function(int sourceMs) timeOf,
  (double, double) Function(TrackSample) valueOf, {
  required int lo,
  required int hi,
}) {
  final inside = [
    for (final s in samples)
      if (timeOf(s.ms) >= lo && timeOf(s.ms) <= hi) s,
  ];
  if (inside.isEmpty) return keys;
  final from = timeOf(inside.first.ms), to = timeOf(inside.last.ms);
  int outside(String p) => keys
      .keys(p)
      .where((k) => k.ms < from - keyGapMs || k.ms > to + keyGapMs)
      .length;
  final room =
      ClipAnim.maxKeysPerTrack - math.max<int>(outside(xProp), outside(yProp));
  if (room < 2) return keys;
  final points = <(int, double, double)>[];
  for (final s in fitPath(inside, maxKeys: room)) {
    final t = timeOf(s.ms);
    // A fast clip squeezes source time: keep keys apart on the item's own clock too.
    if (points.isNotEmpty && t - points.last.$1 < keyGapMs) continue;
    final (x, y) = valueOf(s);
    points.add((t, x, y));
  }
  return withFollowedPath(keys, xProp, yProp, points, from, to);
}

/// How a followed path becomes an item's keys: the item keeps its distance from the tracked point as
/// it was at the first sample.
class FollowPlan {
  const FollowPlan._();

  /// Timeline ms of the main clip's source ms [sourceMs] (the clip starts at [clipStartMs]).
  static int timelineMs(TimelineClip clip, int clipStartMs, int sourceMs) =>
      clipStartMs +
      (clip.timelineUsFor((sourceMs - clip.sourceInMs) * 1000) / 1000).round();

  /// [s] following [result] on the clip that starts at [clipStartMs]. Sticker positions are -1..1 across
  /// the canvas (y down) and its keys count from its start.
  static Sticker sticker(
    Sticker s,
    TrackResult result,
    TimelineClip clip,
    int clipStartMs,
  ) {
    int local(int ms) => timelineMs(clip, clipStartMs, ms) - s.startMs;
    final first = result.samples.first;
    final shown = s.at(local(first.ms).clamp(0, s.durationMs).toInt());
    final dx = shown.x - (2 * first.x - 1), dy = shown.y - (2 * first.y - 1);
    return s.copyWith(
      keys: followKeys(
        s.keys,
        'x',
        'y',
        result.samples,
        local,
        (p) => (
          (2 * p.x - 1 + dx).clamp(-1.0, 1.0).toDouble(),
          (2 * p.y - 1 + dy).clamp(-1.0, 1.0).toDouble(),
        ),
        lo: 0,
        hi: s.durationMs,
      ),
    );
  }

  /// [o] following [result]: the layer's centre is -1..1 across the canvas (y down) and its keys are in
  /// its own source ms.
  static VideoOverlay layer(
    VideoOverlay o,
    TrackResult result,
    TimelineClip clip,
    int clipStartMs,
    double projectAspect,
    double sourceAspect,
  ) {
    int layerMs(int ms) =>
        o.sourceInMs + timelineMs(clip, clipStartMs, ms) - o.startMs;
    final first = result.samples.first;
    final t0 = layerMs(first.ms).toDouble();
    final cx = o.keys.valueAt('x', t0, o.centerX());
    final cy = o.keys.valueAt('y', t0, o.centerY(projectAspect, sourceAspect));
    final dx = cx - (2 * first.x - 1), dy = cy - (2 * first.y - 1);
    return o.copyWith(
      keys: followKeys(
        o.keys,
        'x',
        'y',
        result.samples,
        layerMs,
        (p) => (
          (2 * p.x - 1 + dx).clamp(-1.0, 1.0).toDouble(),
          (2 * p.y - 1 + dy).clamp(-1.0, 1.0).toDouble(),
        ),
        lo: o.sourceInMs,
        hi: o.sourceOutMs,
      ),
    );
  }

  /// [clip]'s title following [result] on the same clip, keyed in the clip's source ms. A title's x/y
  /// is the point of its box that sits at 0.9 × (x, y) of the frame, so the box's centre is at
  /// (x, y) × (0.9 − box), where [box] is the title's width and height as shares of the frame. The
  /// text keeps its distance from the tracked point as it was at the first sample.
  static TimelineClip title(
    TimelineClip clip,
    TrackResult result,
    (double, double) box,
  ) {
    final t = clip.title;
    if (t == null) return clip;
    final kx = math.max(.05, .9 - box.$1), ky = math.max(.05, .9 - box.$2);
    final first = result.samples.first;
    final t0 = first.ms.toDouble();
    final cx = t.keys.valueAt('x', t0, t.x) * kx;
    final cy = t.keys.valueAt('y', t0, t.y) * ky;
    final dx = cx - (2 * first.x - 1), dy = cy - (2 * first.y - 1);
    return clip.copyWith(
      title: t.copyWith(
        keys: followKeys(
          t.keys,
          'x',
          'y',
          result.samples,
          (ms) => ms,
          (p) => (
            ((2 * p.x - 1 + dx) / kx).clamp(-1.0, 1.0).toDouble(),
            ((2 * p.y - 1 + dy) / ky).clamp(-1.0, 1.0).toDouble(),
          ),
          lo: t.sourceInMs,
          hi: t.sourceOutMs,
        ),
      ),
    );
  }

  /// [clip]'s mask following [result] on the same clip: mask x is 0..1 from the left, y 0..1 from the
  /// bottom, keyed in the clip's source ms.
  static TimelineClip mask(TimelineClip clip, TrackResult result) {
    final m = clip.mask;
    if (m == null) return clip;
    final first = result.samples.first;
    final t0 = first.ms.toDouble();
    final dx = clip.anim.valueAt('mask.x', t0, m.x) - first.x;
    final dy = clip.anim.valueAt('mask.y', t0, m.y) - (1 - first.y);
    return clip.copyWith(
      anim: followKeys(
        clip.anim,
        'mask.x',
        'mask.y',
        result.samples,
        (ms) => ms,
        (p) => (
          (p.x + dx).clamp(0.0, 1.0).toDouble(),
          (1 - p.y + dy).clamp(0.0, 1.0).toDouble(),
        ),
        lo: clip.sourceInMs,
        hi: clip.sourceOutMs,
      ),
    );
  }
}
