/// Keyframes on texts, stickers and overlay layers: what an item looks like at a moment, and how a
/// drag on the preview becomes keys. The native renderer evaluates the same keys (PikoVisuals.kt for
/// texts and stickers, VideoOverlaySpec.kt for layers), so the guide drawn here sits on the picture.
library;

import 'dart:math' as math;

import 'stickers.dart';
import 'video_overlay.dart';
import 'visual_edits.dart';

/// [value] written for [prop]: a key at [ms] when the property is animated or auto-key is on,
/// otherwise null (the caller changes the resting value instead).
ClipAnim? keyedWrite(
  ClipAnim keys,
  String prop,
  int ms,
  double value,
  bool autoKey,
) {
  if (!keys.animated(prop) && !autoKey) return null;
  final p = animPropFor(prop)!;
  return keys.withKey(prop, ms, value.clamp(p.min, p.max).toDouble());
}

/// Degrees folded into -180..180.
int _fold(double deg) {
  var d = deg % 360;
  if (d > 180) d -= 360;
  if (d < -180) d += 360;
  return d.round();
}

extension StickerKeyframes on Sticker {
  /// The sticker as drawn [localMs] after it starts: keyed values stand in for the resting ones.
  Sticker at(int localMs) {
    if (keys.isEmpty) return this;
    final t = localMs.toDouble();
    return copyWith(
      x: keys.valueAt('x', t, x).clamp(-1.0, 1.0).toDouble(),
      y: keys.valueAt('y', t, y).clamp(-1.0, 1.0).toDouble(),
      rotation: _fold(keys.valueAt('rotation', t, rotation.toDouble())),
      size: (size * keys.valueAt('scale', t, 1))
          .clamp(Sticker.minSize, Sticker.maxSize)
          .toDouble(),
    );
  }

  /// This sticker after a drag on the preview turned [shown] (what was drawn, see [at]) into [moved].
  /// Animated properties (or all of them with [autoKey]) get a key at [localMs]; the rest change
  /// their resting value, as before keyframes.
  Sticker placed(Sticker shown, Sticker moved, int localMs, bool autoKey) {
    var next = this;
    var k = keys;
    if (moved.x != shown.x) {
      final w = keyedWrite(k, 'x', localMs, moved.x, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(x: moved.x);
      }
    }
    if (moved.y != shown.y) {
      final w = keyedWrite(k, 'y', localMs, moved.y, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(y: moved.y);
      }
    }
    if (moved.rotation != shown.rotation) {
      // Keep turning in the same direction as the previous key rather than jumping round.
      final from = k.valueAt(
        'rotation',
        localMs.toDouble(),
        rotation.toDouble(),
      );
      var delta = (moved.rotation - shown.rotation).toDouble();
      if (delta > 180) delta -= 360;
      if (delta < -180) delta += 360;
      final w = keyedWrite(k, 'rotation', localMs, from + delta, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(rotation: moved.rotation);
      }
    }
    if (moved.size != shown.size && shown.size > 0) {
      final scale = k.valueAt('scale', localMs.toDouble(), 1);
      final w = keyedWrite(
        k,
        'scale',
        localMs,
        scale * moved.size / shown.size,
        autoKey,
      );
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(size: moved.size);
      }
    }
    return next.copyWith(keys: k);
  }
}

extension OverlayKeyframes on VideoOverlay {
  double _height(double projectAspect, double sourceAspect) =>
      height(projectAspect, sourceAspect);

  /// The layer as drawn at [sourceMs]: keyed centre, size and opacity, kept inside the canvas so the
  /// placing guide stays usable (the picture itself may move past the edge).
  VideoOverlay at(int sourceMs, double projectAspect, double sourceAspect) {
    if (keys.isEmpty) return this;
    final t = sourceMs.toDouble();
    final maxW = VideoOverlay.maxWidth(projectAspect, sourceAspect);
    final w = (width * keys.valueAt('scale', t, 1))
        .clamp(math.min(.01, maxW), maxW)
        .toDouble();
    final h = w * projectAspect / sourceAspect;
    final cx = keys.valueAt('x', t, centerX());
    final cy = keys.valueAt('y', t, centerY(projectAspect, sourceAspect));
    return copyWith(
      width: w,
      x: ((cx + 1) / 2 - w / 2).clamp(0.0, 1 - w).toDouble(),
      y: ((cy + 1) / 2 - h / 2).clamp(0.0, math.max(0.0, 1 - h)).toDouble(),
      opacity: keys.valueAt('opacity', t, opacity).clamp(0.0, 1.0).toDouble(),
    );
  }

  /// This layer after the placing guide turned [shown] (see [at]) into [moved], keyed like
  /// [StickerKeyframes.placed].
  VideoOverlay placed(
    VideoOverlay shown,
    VideoOverlay moved,
    int sourceMs,
    bool autoKey,
    double projectAspect,
    double sourceAspect,
  ) {
    var next = this;
    var k = keys;
    final sx = shown.centerX(), mx = moved.centerX();
    final sy = shown.centerY(projectAspect, sourceAspect);
    final my = moved.centerY(projectAspect, sourceAspect);
    if (moved.width != shown.width && shown.width > 0) {
      final scale = k.valueAt('scale', sourceMs.toDouble(), 1);
      final w = keyedWrite(
        k,
        'scale',
        sourceMs,
        scale * moved.width / shown.width,
        autoKey,
      );
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(width: moved.width);
      }
    }
    final rh = next._height(projectAspect, sourceAspect);
    if ((mx - sx).abs() > 1e-9) {
      final w = keyedWrite(k, 'x', sourceMs, mx, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(
          x: ((mx + 1) / 2 - next.width / 2)
              .clamp(0.0, 1 - next.width)
              .toDouble(),
        );
      }
    }
    if ((my - sy).abs() > 1e-9) {
      final w = keyedWrite(k, 'y', sourceMs, my, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(
          y: ((my + 1) / 2 - rh / 2)
              .clamp(0.0, math.max(0.0, 1 - rh))
              .toDouble(),
        );
      }
    }
    if (moved.opacity != shown.opacity) {
      final w = keyedWrite(k, 'opacity', sourceMs, moved.opacity, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(opacity: moved.opacity);
      }
    }
    return next.copyWith(keys: k).fit(projectAspect, sourceAspect);
  }
}

extension TitleKeyframes on ClipTitle {
  /// The text's anchor at [sourceMs] (the clip's source time).
  ClipTitle at(int sourceMs) {
    if (keys.isEmpty) return this;
    final t = sourceMs.toDouble();
    return copyWith(
      x: keys.valueAt('x', t, x).clamp(-1.0, 1.0).toDouble(),
      y: keys.valueAt('y', t, y).clamp(-1.0, 1.0).toDouble(),
    );
  }

  /// The text dragged to ([x], [y]) at [sourceMs]: keyed when its position is animated or auto-key is
  /// on, otherwise its resting place moves.
  ClipTitle movedTo(double x, double y, int sourceMs, bool autoKey) {
    var k = keys;
    var next = this;
    final shown = at(sourceMs);
    if (x != shown.x) {
      final w = keyedWrite(k, 'x', sourceMs, x, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(x: x);
      }
    }
    if (y != shown.y) {
      final w = keyedWrite(k, 'y', sourceMs, y, autoKey);
      if (w != null) {
        k = w;
      } else {
        next = next.copyWith(y: y);
      }
    }
    return next.copyWith(keys: k);
  }
}

/// Properties a text, sticker or overlay layer can animate, with [base] as their resting values.
List<AnimProp> itemAnimProps(Map<String, double> base) => [
  for (final p in animProps)
    AnimProp(p.id, p.label, p.min, p.max, base[p.id] ?? p.neutral, p.unit),
];

/// Every item property written at [ms] with its current value, so the pose is pinned there
/// (the ◆ button on the preview). Properties already keyed there are left alone.
ClipAnim keyAllAt(ClipAnim keys, int ms, Map<String, double> current) {
  var k = keys;
  for (final e in current.entries) {
    if (k.indexAt(e.key, ms) != null) continue;
    final p = animPropFor(e.key)!;
    k = k.withKey(e.key, ms, e.value.clamp(p.min, p.max).toDouble());
  }
  return k;
}

/// An animation copied from a clip, text, sticker or layer, to paste on another ("Copy animation").
/// Key times are kept from the item's start, so the motion plays at the same moments on the new item.
class AnimCopy {
  const AnimCopy(this.kind, this.tracks, this.labels);

  /// 'clip', 'text', 'sticker' or 'layer'.
  final String kind;

  /// Keys per property, with times counted from the item's start.
  final Map<String, List<Keyframe>> tracks;

  /// The label each copied property had, to match effect settings by name.
  final Map<String, String> labels;

  /// Copies the keys of [props] that lie in the item ([inMs]..[outMs]); null when there are none.
  static AnimCopy? of(
    ClipAnim anim,
    List<AnimProp> props,
    int inMs,
    int outMs,
    String kind,
  ) {
    final tracks = <String, List<Keyframe>>{};
    final labels = <String, String>{};
    for (final p in props) {
      final k = [
        for (final e in anim.keys(p.id))
          if (e.ms >= inMs && e.ms <= outMs) e.copyWith(ms: e.ms - inMs),
      ];
      if (k.isEmpty) continue;
      tracks[p.id] = k;
      labels[p.id] = p.label;
    }
    return tracks.isEmpty ? null : AnimCopy(kind, tracks, labels);
  }

  /// Whether the track of [p] may be pasted on an item of [kind]. Positions only go to the same kind
  /// (a clip's x is an offset, a sticker's x is its centre); effect settings only to the same effect.
  bool fits(AnimProp p, String kind) {
    if (!tracks.containsKey(p.id)) return false;
    if ((p.id == 'x' || p.id == 'y') && kind != this.kind) return false;
    if (p.id.startsWith('fx') && labels[p.id] != p.label) return false;
    return true;
  }

  /// How many of the copied tracks [pasteOn] would write on an item with [props].
  int countFor(List<AnimProp> props, String kind) =>
      props.where((p) => fits(p, kind)).length;

  /// [anim] with the copied tracks written over the matching ones, starting at [inMs]. A motion
  /// longer than the item is squeezed to fit; values are clamped to each property's range.
  ClipAnim pasteOn(
    ClipAnim anim,
    List<AnimProp> props,
    int inMs,
    int outMs,
    String kind,
  ) {
    final length = outMs - inMs;
    final span = tracks.values
        .expand((k) => k)
        .fold(0, (a, k) => math.max(a, k.ms));
    final f = span > length && span > 0 ? length / span : 1.0;
    var out = anim;
    for (final p in props) {
      if (!fits(p, kind)) continue;
      final keys = <Keyframe>[];
      for (final k in tracks[p.id]!) {
        final ms = inMs + (k.ms * f).round();
        if (keys.isNotEmpty && keys.last.ms >= ms) continue;
        keys.add(
          k.copyWith(ms: ms, value: k.value.clamp(p.min, p.max).toDouble()),
        );
      }
      out = out.withTrack(p.id, keys);
    }
    return out;
  }
}

/// Smallest gap kept between two keys of a track when several are moved together.
const keyGapMs = 20;

/// [keys] with the [marked] ones moved together by [deltaMs] and [dv]. The move is clamped so they
/// stay inside [lo]..[hi] and keep [keyGapMs] from the keys that are not moving; values are clamped
/// to [p]'s range.
List<Keyframe> moveKeys(
  List<Keyframe> keys,
  Set<int> marked,
  int deltaMs, {
  double dv = 0,
  required AnimProp p,
  required int lo,
  required int hi,
}) {
  var down = -1 << 40, up = 1 << 40;
  for (final i in marked) {
    if (i < 0 || i >= keys.length) continue;
    final ms = keys[i].ms;
    final before = i == 0
        ? lo
        : (marked.contains(i - 1) ? null : keys[i - 1].ms + keyGapMs);
    final after = i == keys.length - 1
        ? hi
        : (marked.contains(i + 1) ? null : keys[i + 1].ms - keyGapMs);
    if (before != null) down = math.max(down, before - ms);
    if (after != null) up = math.min(up, after - ms);
  }
  final d = deltaMs.clamp(math.min(0, down), math.max(0, up)).toInt();
  return [
    for (final (i, k) in keys.indexed)
      marked.contains(i)
          ? k.copyWith(
              ms: k.ms + d,
              value: (k.value + dv).clamp(p.min, p.max).toDouble(),
            )
          : k,
  ];
}

/// [keys] with the [marked] ones spread out ([factor] > 1, slower) or drawn together (< 1, faster)
/// around the first of them. Null when that would push a key past another, closer than
/// [keyGapMs], or outside [lo]..[hi].
List<Keyframe>? stretchKeys(
  List<Keyframe> keys,
  Set<int> marked,
  double factor, {
  required int lo,
  required int hi,
}) {
  final picked = marked.where((i) => i >= 0 && i < keys.length).toList()
    ..sort();
  if (picked.length < 2 || !factor.isFinite || factor <= 0) return null;
  final pivot = keys[picked.first].ms;
  final out = [
    for (final (i, k) in keys.indexed)
      marked.contains(i)
          ? k.copyWith(ms: pivot + ((k.ms - pivot) * factor).round())
          : k,
  ];
  for (var i = 0; i < out.length; i++) {
    if (out[i].ms < lo || out[i].ms > hi) return null;
    if (i > 0 && out[i].ms - out[i - 1].ms < keyGapMs) return null;
  }
  return out;
}
