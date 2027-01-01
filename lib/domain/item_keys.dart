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
      final from = k.valueAt('rotation', localMs.toDouble(), rotation.toDouble());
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
          y: ((my + 1) / 2 - rh / 2).clamp(0.0, math.max(0.0, 1 - rh)).toDouble(),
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
