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
/// the tracker was (about -1..1; 1 is a perfect match). When size and turn were followed too, [scale] is
/// the thing's size against the first frame and [rot] how far it turned since then (clockwise degrees).
@immutable
class TrackSample {
  const TrackSample(
    this.ms,
    this.x,
    this.y, [
    this.score = 1,
    this.scale = 1,
    this.rot = 0,
  ]);
  final int ms;
  final double x, y, score, scale, rot;

  @override
  bool operator ==(Object other) =>
      other is TrackSample &&
      other.ms == ms &&
      other.x == x &&
      other.y == y &&
      other.score == score &&
      other.scale == scale &&
      other.rot == rot;
  @override
  int get hashCode => Object.hash(ms, x, y, score, scale, rot);
  @override
  String toString() => 'TrackSample($ms, $x, $y, ×$scale, $rot°)';
}

/// A tracking run's answer. [lostAtMs] is set when the tracker lost the thing before the end; [shape]
/// when the samples also say how it grew and turned.
@immutable
class TrackResult {
  const TrackResult(this.samples, {this.lostAtMs, this.shape = false});
  final List<TrackSample> samples;
  final int? lostAtMs;
  final bool shape;

  /// The native answer: `{'samples': [[ms, x, y, score, scale?, rot?], …], 'lostAtMs': int?, 'shape': bool}`.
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
      double at(int i, double fallback) {
        final v = s.length > i && s[i] is num ? (s[i] as num).toDouble() : null;
        return v != null && v.isFinite ? v : fallback;
      }

      samples.add(
        TrackSample(
          ms,
          x.clamp(0.0, 1.0).toDouble(),
          y.clamp(0.0, 1.0).toDouble(),
          at(3, 1),
          at(4, samples.isEmpty ? 1 : samples.last.scale).clamp(.2, 5).toDouble(),
          at(5, samples.isEmpty ? 0 : samples.last.rot),
        ),
      );
    }
    if (samples.isEmpty) throw const FormatException('Nothing was followed.');
    final lost = raw['lostAtMs'];
    return TrackResult(
      samples,
      lostAtMs: lost is num ? lost.round() : null,
      shape: raw['shape'] == true,
    );
  }
}

/// Fewer points on nearly the same path: Douglas-Peucker on position (time kept in order), so no point
/// is further than [tolerance] (canvas fractions) from the simplified path at its time. Size and turn
/// count too: a size change of 0.01 weighs like 0.0015 of the canvas, and so does a degree of turn.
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
      final d = [
        (pa.x + (pb.x - pa.x) * f - p.x).abs(),
        (pa.y + (pb.y - pa.y) * f - p.y).abs(),
        (pa.scale + (pb.scale - pa.scale) * f - p.scale).abs() * .15,
        (pa.rot + (pb.rot - pa.rot) * f - p.rot).abs() * .0015,
      ].reduce(math.max);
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
/// (time, x, y in the item's own units), joined by straight lines. [more] replaces other properties'
/// keys over the same stretch the same way (time, value).
ClipAnim withFollowedPath(
  ClipAnim keys,
  String xProp,
  String yProp,
  List<(int, double, double)> points,
  int fromMs,
  int toMs, {
  Map<String, List<(int, double)>> more = const {},
}) {
  List<Keyframe> merged(String prop, Iterable<(int, double)> values) {
    final kept = [
      for (final k in keys.keys(prop))
        if (k.ms < fromMs - keyGapMs || k.ms > toMs + keyGapMs) k,
    ];
    return [...kept, for (final v in values) Keyframe(v.$1, v.$2)]
      ..sort((a, b) => a.ms.compareTo(b.ms));
  }

  return ClipAnim({
    ...keys.tracks,
    xProp: merged(xProp, [for (final p in points) (p.$1, p.$2)]),
    yProp: merged(yProp, [for (final p in points) (p.$1, p.$3)]),
    for (final e in more.entries) e.key: merged(e.key, e.value),
  });
}

/// [samples] as keys on [xProp] / [yProp] of [keys]: [timeOf] turns a sample's source ms into the item's key
/// time (samples outside [lo]..[hi] are dropped) and [valueOf] its position into the item's units. Keys
/// already outside the followed stretch stay, and the path is fitted into the room they leave. [more]
/// keys other properties at the same moments (a sample's value for each).
ClipAnim followKeys(
  ClipAnim keys,
  String xProp,
  String yProp,
  List<TrackSample> samples,
  int Function(int sourceMs) timeOf,
  (double, double) Function(TrackSample) valueOf, {
  required int lo,
  required int hi,
  Map<String, double Function(TrackSample)> more = const {},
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
      ClipAnim.maxKeysPerTrack -
      [xProp, yProp, ...more.keys].map(outside).reduce(math.max);
  if (room < 2) return keys;
  final points = <(int, double, double)>[];
  final extra = {for (final p in more.keys) p: <(int, double)>[]};
  for (final s in fitPath(inside, maxKeys: room)) {
    final t = timeOf(s.ms);
    // A fast clip squeezes source time: keep keys apart on the item's own clock too.
    if (points.isNotEmpty && t - points.last.$1 < keyGapMs) continue;
    final (x, y) = valueOf(s);
    points.add((t, x, y));
    for (final e in more.entries) {
      extra[e.key]!.add((t, e.value(s)));
    }
  }
  return withFollowedPath(keys, xProp, yProp, points, from, to, more: extra);
}

/// The offset ([dx], [dy]) (-1..1 across a canvas [aspect] wide for 1 high, y down) grown [scale] times
/// and turned [deg] degrees clockwise on the picture, so it stays on the same spot of a thing that grew
/// and turned like that.
(double, double) turnedOffset(
  double dx,
  double dy,
  double scale,
  double deg,
  double aspect,
) {
  final a = deg * math.pi / 180, c = math.cos(a), s = math.sin(a);
  final px = dx * aspect;
  return (scale * (c * px - s * dy) / aspect, scale * (s * px + c * dy));
}

/// Where a title's box centre is (-1..1, y down) for the anchor [x], [y]: the point (x, y) of the box
/// (box-relative, -1..1) sits at 0.9 × (x, y) of the frame, and the box is sized [scale] times and turned
/// [deg] degrees clockwise about that point, as the renderer's overlay does. [box] is the box's size as
/// shares of a frame [aspect] wide for 1 high.
(double, double) titleCentre(
  double x,
  double y,
  (double, double) box,
  double scale,
  double deg,
  double aspect,
) {
  final dw = math.min(box.$1 * scale, .85), dh = math.min(box.$2 * scale, .85);
  final (ox, oy) = turnedOffset(x * dw, y * dh, 1, deg, aspect);
  return (.9 * x - ox, .9 * y - oy);
}

/// The inverse of [titleCentre]: the anchor that puts the title's box centre at ([cx], [cy]).
(double, double) titleAnchor(
  double cx,
  double cy,
  (double, double) box,
  double scale,
  double deg,
  double aspect,
) {
  final dw = math.min(box.$1 * scale, .85), dh = math.min(box.$2 * scale, .85);
  final a = deg * math.pi / 180, c = math.cos(a), s = math.sin(a);
  // centre = M · anchor with M = [[.9 - c·dw, s·dh/aspect], [-s·aspect·dw, .9 - c·dh]].
  final m00 = .9 - c * dw, m01 = s * dh / aspect;
  final m10 = -s * aspect * dw, m11 = .9 - c * dh;
  final det = m00 * m11 - m01 * m10;
  return ((m11 * cx - m01 * cy) / det, (m00 * cy - m10 * cx) / det);
}

/// How a followed path becomes an item's keys: the item keeps its distance from the tracked point as
/// it was at the first sample. When the result also followed size and turn ([TrackResult.shape]), the
/// item grows and turns with the thing (its scale and rotation keys, or a mask's size and angle), and its
/// distance from the point grows and turns too, so it stays on the same spot of the thing; [aspect] is
/// the canvas's width over its height, which that turn needs.
class FollowPlan {
  const FollowPlan._();

  /// Timeline ms of the main clip's source ms [sourceMs] (the clip starts at [clipStartMs]).
  static int timelineMs(TimelineClip clip, int clipStartMs, int sourceMs) =>
      clipStartMs +
      (clip.timelineUsFor((sourceMs - clip.sourceInMs) * 1000) / 1000).round();

  /// How much [p] grew and turned since [first].
  static (double, double) _change(TrackSample p, TrackSample first) =>
      (p.scale / first.scale, p.rot - first.rot);

  static double _scaleKey(double v) => v.clamp(.1, 4.0).toDouble();
  static double _turnKey(double v) => v.clamp(-360.0, 360.0).toDouble();

  /// The position keys (and, with [TrackResult.shape], scale and rotation keys) of an item whose centre is
  /// -1..1 across the canvas (y down) and whose keys are timed by [timeOf].
  static ClipAnim _centreKeys(
    ClipAnim keys,
    TrackResult result,
    int Function(int) timeOf,
    double cx,
    double cy,
    double restScale,
    double restTurn,
    double aspect, {
    required int lo,
    required int hi,
  }) {
    final first = result.samples.first;
    final t0 = timeOf(first.ms).toDouble();
    final dx = cx - (2 * first.x - 1), dy = cy - (2 * first.y - 1);
    final scale0 = keys.valueAt('scale', t0, restScale);
    final turn0 = keys.valueAt('rotation', t0, restTurn);
    (double, double) offset(TrackSample p) {
      if (!result.shape) return (dx, dy);
      final (k, deg) = _change(p, first);
      return turnedOffset(dx, dy, k, deg, aspect);
    }

    return followKeys(
      keys,
      'x',
      'y',
      result.samples,
      timeOf,
      (p) {
        final (ox, oy) = offset(p);
        return (
          (2 * p.x - 1 + ox).clamp(-1.0, 1.0).toDouble(),
          (2 * p.y - 1 + oy).clamp(-1.0, 1.0).toDouble(),
        );
      },
      lo: lo,
      hi: hi,
      more: result.shape
          ? {
              'scale': (p) => _scaleKey(scale0 * _change(p, first).$1),
              'rotation': (p) => _turnKey(turn0 + _change(p, first).$2),
            }
          : const {},
    );
  }

  /// [s] following [result] on the clip that starts at [clipStartMs]. Sticker positions are -1..1 across
  /// the canvas (y down) and its keys count from its start.
  static Sticker sticker(
    Sticker s,
    TrackResult result,
    TimelineClip clip,
    int clipStartMs, {
    double aspect = 1,
  }) {
    int local(int ms) => timelineMs(clip, clipStartMs, ms) - s.startMs;
    final first = result.samples.first;
    final shown = s.at(local(first.ms).clamp(0, s.durationMs).toInt());
    return s.copyWith(
      keys: _centreKeys(
        s.keys,
        result,
        local,
        shown.x,
        shown.y,
        1,
        s.rotation.toDouble(),
        aspect,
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
    final t0 = layerMs(result.samples.first.ms).toDouble();
    return o.copyWith(
      keys: _centreKeys(
        o.keys,
        result,
        layerMs,
        o.keys.valueAt('x', t0, o.centerX()),
        o.keys.valueAt('y', t0, o.centerY(projectAspect, sourceAspect)),
        1,
        0,
        projectAspect,
        lo: o.sourceInMs,
        hi: o.sourceOutMs,
      ),
    );
  }

  /// [clip]'s title following [result] on the same clip, keyed in the clip's source ms. A title's x/y
  /// is the point of its box that sits at 0.9 × (x, y) of the frame, and the box grows and turns about
  /// that point ([titleCentre]); [box] is the title's width and height as shares of the frame. The text's
  /// centre keeps its distance from the tracked point as it was at the first sample, and each key's
  /// anchor is worked back from that centre with the size and turn the text has then.
  static TimelineClip title(
    TimelineClip clip,
    TrackResult result,
    (double, double) box, {
    double aspect = 1,
  }) {
    final t = clip.title;
    if (t == null) return clip;
    final first = result.samples.first;
    final t0 = first.ms.toDouble();
    final scale0 = t.keys.valueAt('scale', t0, 1);
    final turn0 = t.keys.valueAt('rotation', t0, 0);
    final (cx, cy) = titleCentre(
      t.keys.valueAt('x', t0, t.x),
      t.keys.valueAt('y', t0, t.y),
      box,
      scale0,
      turn0,
      aspect,
    );
    final dx = cx - (2 * first.x - 1), dy = cy - (2 * first.y - 1);
    (double, double, double, double) pose(TrackSample p) {
      if (!result.shape) {
        final ms = p.ms.toDouble();
        return (
          dx,
          dy,
          t.keys.valueAt('scale', ms, 1),
          t.keys.valueAt('rotation', ms, 0),
        );
      }
      final (k, deg) = _change(p, first);
      final (ox, oy) = turnedOffset(dx, dy, k, deg, aspect);
      return (ox, oy, _scaleKey(scale0 * k), _turnKey(turn0 + deg));
    }

    return clip.copyWith(
      title: t.copyWith(
        keys: followKeys(
          t.keys,
          'x',
          'y',
          result.samples,
          (ms) => ms,
          (p) {
            final (ox, oy, k, deg) = pose(p);
            final (x, y) = titleAnchor(
              2 * p.x - 1 + ox,
              2 * p.y - 1 + oy,
              box,
              k,
              deg,
              aspect,
            );
            return (
              x.clamp(-1.0, 1.0).toDouble(),
              y.clamp(-1.0, 1.0).toDouble(),
            );
          },
          lo: t.sourceInMs,
          hi: t.sourceOutMs,
          more: result.shape
              ? {
                  'scale': (p) => pose(p).$3,
                  'rotation': (p) => pose(p).$4,
                }
              : const {},
        ),
      ),
    );
  }

  /// [clip]'s mask following [result] on the same clip: mask x is 0..1 from the left, y 0..1 from the
  /// bottom, keyed in the clip's source ms. With size and turn, its width and height grow with the thing
  /// and its angle (counter-clockwise) turns with it.
  static TimelineClip mask(
    TimelineClip clip,
    TrackResult result, {
    double aspect = 1,
  }) {
    final m = clip.mask;
    if (m == null) return clip;
    final first = result.samples.first;
    final t0 = first.ms.toDouble();
    final dx = clip.anim.valueAt('mask.x', t0, m.x) - first.x;
    // Measured downwards, like the samples.
    final dy = (1 - clip.anim.valueAt('mask.y', t0, m.y)) - first.y;
    final w0 = clip.anim.valueAt('mask.w', t0, m.w);
    final h0 = clip.anim.valueAt('mask.h', t0, m.h);
    final rot0 = clip.anim.valueAt('mask.rot', t0, m.rotation);
    (double, double) offset(TrackSample p) {
      if (!result.shape) return (dx, dy);
      final (k, deg) = _change(p, first);
      // The mask's units are shares of the frame (0..1), half the -1..1 span: the same turn applies.
      return turnedOffset(dx, dy, k, deg, aspect);
    }

    double size(double v) => v.clamp(.02, 2.0).toDouble();
    return clip.copyWith(
      anim: followKeys(
        clip.anim,
        'mask.x',
        'mask.y',
        result.samples,
        (ms) => ms,
        (p) {
          final (ox, oy) = offset(p);
          return (
            (p.x + ox).clamp(0.0, 1.0).toDouble(),
            (1 - (p.y + oy)).clamp(0.0, 1.0).toDouble(),
          );
        },
        lo: clip.sourceInMs,
        hi: clip.sourceOutMs,
        more: result.shape
            ? {
                'mask.w': (p) => size(w0 * _change(p, first).$1),
                'mask.h': (p) => size(h0 * _change(p, first).$1),
                'mask.rot': (p) =>
                    (rot0 - _change(p, first).$2).clamp(-180.0, 180.0).toDouble(),
              }
            : const {},
      ),
    );
  }
}
