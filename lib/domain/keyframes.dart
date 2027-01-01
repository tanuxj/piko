import 'dart:math';

/// Interpolation between two keyframes, applied to segment progress 0..1.
/// The Kotlin twin lives in KeyTracks.kt; both must give the same numbers.
enum Interp {
  linear('Linear'),
  hold('Hold'),
  easeIn('Ease in'),
  easeOut('Ease out'),
  easeInOut('Ease in-out'),
  smooth('Smooth'),
  overshoot('Overshoot'),
  bounce('Bounce'),
  elastic('Elastic'),
  spring('Spring'),
  bezier('Custom');

  const Interp(this.label);
  final String label;
}

double easeValue(Interp type, List<double>? bz, double t0) {
  final t = t0.clamp(0.0, 1.0).toDouble();
  switch (type) {
    case Interp.linear:
      return t;
    case Interp.hold:
      return t >= 1 ? 1 : 0;
    case Interp.easeIn:
      return t * t * t;
    case Interp.easeOut:
      return 1 - pow(1 - t, 3).toDouble();
    case Interp.easeInOut:
      return t < .5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3).toDouble() / 2;
    case Interp.smooth:
      return t * t * t * (t * (6 * t - 15) + 10);
    case Interp.overshoot:
      const c1 = 1.70158, c3 = c1 + 1;
      return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2);
    case Interp.bounce:
      const n = 7.5625, d = 2.75;
      if (t < 1 / d) return n * t * t;
      if (t < 2 / d) {
        final u = t - 1.5 / d;
        return n * u * u + .75;
      }
      if (t < 2.5 / d) {
        final u = t - 2.25 / d;
        return n * u * u + .9375;
      }
      final u = t - 2.625 / d;
      return n * u * u + .984375;
    case Interp.elastic:
      if (t == 0 || t == 1) return t;
      return pow(2, -10 * t) * sin((t * 10 - .75) * (2 * pi / 3)) + 1;
    case Interp.spring:
      return t >= 1 ? 1 : 1 - exp(-6 * t) * cos(10 * t);
    case Interp.bezier:
      return cubicBezierEase(bz!, t);
  }
}

/// CSS-style cubic-bezier(x1, y1, x2, y2): solve x(s) = t and return y(s).
double cubicBezierEase(List<double> p, double t) {
  final x1 = p[0], y1 = p[1], x2 = p[2], y2 = p[3];
  double cx(double s) =>
      3 * (1 - s) * (1 - s) * s * x1 + 3 * (1 - s) * s * s * x2 + s * s * s;
  double cy(double s) =>
      3 * (1 - s) * (1 - s) * s * y1 + 3 * (1 - s) * s * s * y2 + s * s * s;
  var lo = 0.0, hi = 1.0;
  for (var i = 0; i < 30; i++) {
    final mid = (lo + hi) / 2;
    if (cx(mid) < t) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return cy((lo + hi) / 2);
}

/// What can be animated, with the range the engine accepts.
class AnimProp {
  const AnimProp(
    this.id,
    this.label,
    this.min,
    this.max,
    this.neutral,
    this.unit,
  );
  final String id, label, unit;
  final double min, max, neutral;
}

const animProps = <AnimProp>[
  AnimProp('x', 'Position X', -1, 1, 0, ''),
  AnimProp('y', 'Position Y', -1, 1, 0, ''),
  AnimProp('scale', 'Scale', .1, 4, 1, '×'),
  AnimProp('rotation', 'Rotation', -360, 360, 0, '°'),
  AnimProp('opacity', 'Opacity', 0, 1, 1, ''),
];

/// What a text, sticker or overlay layer can animate. Values are absolute: position is the item's
/// centre (text: its anchor) from -1 to 1 across the frame, scale multiplies its size, rotation is
/// clockwise degrees, opacity 0..1.
const itemAnimPropIds = {'x', 'y', 'scale', 'rotation', 'opacity'};

/// Audio automation: a gain multiplier on the clip volume, and stereo position.
const audioAnimProps = <AnimProp>[
  AnimProp('volume', 'Volume', 0, 2, 1, '×'),
  AnimProp('pan', 'Pan', -1, 1, 0, ''),
];

/// Mask shape properties, animatable when the clip has a mask.
const maskAnimProps = <AnimProp>[
  AnimProp('mask.x', 'Mask X', 0, 1, .5, ''),
  AnimProp('mask.y', 'Mask Y', 0, 1, .5, ''),
  AnimProp('mask.w', 'Mask width', .02, 2, .6, ''),
  AnimProp('mask.h', 'Mask height', .02, 2, .6, ''),
  AnimProp('mask.rot', 'Mask angle', -180, 180, 0, '°'),
  AnimProp('mask.feather', 'Mask feather', 0, 1, .1, ''),
];

/// Adjust (colour) settings, animatable on any video clip. Same ranges as the static sliders.
const colorAnimProps = <AnimProp>[
  AnimProp('color.exposure', 'Brightness', -2, 2, 0, ''),
  AnimProp('color.contrast', 'Contrast', -1, 1, 0, ''),
  AnimProp('color.saturation', 'Saturation', -1, 1, 0, ''),
  AnimProp('color.warmth', 'Warmth', -1, 1, 0, ''),
];

/// How much of a clip's grade (wheels, curves, HSL, light and LUT) shows, 0..1. Keyed, it fades a
/// grade in or out; 1 (the rest value) is the full grade.
const gradeAmountProp = AnimProp('grade.mix', 'Grade amount', 0, 1, 1, '');

/// What an adjustment layer can animate: the colour settings plus its vignette.
const adjustAnimProps = <AnimProp>[
  ...colorAnimProps,
  AnimProp('vignette', 'Vignette', 0, 1, 0, ''),
];

AnimProp? animPropFor(String id) {
  for (final p in [
    ...animProps,
    ...audioAnimProps,
    ...maskAnimProps,
    ...adjustAnimProps,
    gradeAmountProp,
  ]) {
    if (p.id == id) return p;
  }
  final m = RegExp(r'^fx([0-7])\.([ab])$').firstMatch(id);
  if (m != null) {
    return AnimProp(
      id,
      'Effect ${int.parse(m.group(1)!) + 1} ${m.group(2) == 'a' ? 'amount' : 'setting'}',
      0,
      1,
      .5,
      '',
    );
  }
  return null;
}

class Keyframe {
  const Keyframe(this.ms, this.value, {this.interp = Interp.linear, this.bz});
  final int ms;
  final double value;
  final Interp interp;

  /// Handles x1, y1, x2, y2 for [Interp.bezier].
  final List<double>? bz;

  Keyframe copyWith({
    int? ms,
    double? value,
    Interp? interp,
    List<double>? bz,
  }) {
    final i = interp ?? this.interp;
    return Keyframe(
      ms ?? this.ms,
      value ?? this.value,
      interp: i,
      bz: i == Interp.bezier ? (bz ?? this.bz ?? const [.42, 0, .58, 1]) : null,
    );
  }

  Map<String, Object?> toJson() => {
    'ms': ms,
    'v': value,
    if (interp != Interp.linear) 'i': interp.name,
    if (interp == Interp.bezier) 'bz': bz,
  };

  factory Keyframe.fromJson(Map json) {
    final i = Interp.values.asNameMap()[json['i']] ?? Interp.linear;
    return Keyframe(
      json['ms'] as int,
      (json['v'] as num).toDouble(),
      interp: i,
      bz: i == Interp.bezier
          ? (json['bz'] as List?)?.map((e) => (e as num).toDouble()).toList() ??
                const [.42, 0, .58, 1]
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Keyframe &&
      other.ms == ms &&
      other.value == value &&
      other.interp == interp &&
      _listEq(other.bz, bz);
  @override
  int get hashCode =>
      Object.hash(ms, value, interp, bz == null ? 0 : Object.hashAll(bz!));
}

bool _listEq(List<double>? a, List<double>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// All animated properties of one clip. Keyframe times are source milliseconds.
class ClipAnim {
  const ClipAnim([this.tracks = const {}]);
  final Map<String, List<Keyframe>> tracks;

  /// Room for a tracked path (see motion_track.dart) as well as hand-set keys.
  static const maxKeysPerTrack = 256;

  bool get isEmpty => tracks.isEmpty;
  List<Keyframe> keys(String prop) => tracks[prop] ?? const [];
  bool animated(String prop) => tracks.containsKey(prop);

  double valueAt(String prop, double ms, double fallback) {
    final k = tracks[prop];
    if (k == null || k.isEmpty) return fallback;
    if (ms <= k.first.ms) return k.first.value;
    if (ms >= k.last.ms) return k.last.value;
    var i = 0;
    while (i < k.length - 2 && ms >= k[i + 1].ms) {
      i++;
    }
    final a = k[i], b = k[i + 1];
    final t = (ms - a.ms) / (b.ms - a.ms);
    return a.value + (b.value - a.value) * easeValue(a.interp, a.bz, t);
  }

  /// Keyframe at exactly [ms] (within 1 ms) for [prop], or null.
  int? indexAt(String prop, int ms) {
    final k = keys(prop);
    for (var i = 0; i < k.length; i++) {
      if ((k[i].ms - ms).abs() <= 1) return i;
    }
    return null;
  }

  /// The same animation played backwards around [pivotMs]: a key at time t moves to pivotMs - t and
  /// each segment keeps its own easing, flipped so a slow start becomes a slow end. Keys that would
  /// land before 0 are dropped. Used when a clip is reversed (its source time runs the other way).
  ClipAnim mirrored(int pivotMs) {
    final next = <String, List<Keyframe>>{};
    for (final e in tracks.entries) {
      final source = e.value;
      final keys = <Keyframe>[];
      for (var j = 0; j < source.length; j++) {
        final key = source[source.length - 1 - j];
        final ms = pivotMs - key.ms;
        if (ms < 0) continue;
        // Reversed segment j goes from source[n-1-j] back to source[n-2-j], so it uses that key's easing.
        final segment = j < source.length - 1
            ? source[source.length - 2 - j]
            : key;
        keys.add(
          _mirroredEase(
            Keyframe(ms, key.value, interp: segment.interp, bz: segment.bz),
          ),
        );
      }
      if (keys.isNotEmpty) next[e.key] = List.unmodifiable(keys);
    }
    return ClipAnim(next);
  }

  /// The same animation moved by [deltaMs] (negative moves it earlier). When keys fall before 0 the
  /// value the animation had at 0 is kept as a key there, so the start looks the same.
  ClipAnim shifted(int deltaMs) {
    if (deltaMs == 0) return this;
    final next = <String, List<Keyframe>>{};
    for (final e in tracks.entries) {
      final keys = <Keyframe>[];
      Keyframe? before;
      for (final key in e.value) {
        final ms = key.ms + deltaMs;
        if (ms < 0) {
          before = key;
        } else {
          keys.add(Keyframe(ms, key.value, interp: key.interp, bz: key.bz));
        }
      }
      if (before != null && (keys.isEmpty || keys.first.ms > 0)) {
        keys.insert(
          0,
          Keyframe(
            0,
            valueAt(e.key, -deltaMs.toDouble(), before.value),
            interp: before.interp,
            bz: before.bz,
          ),
        );
      }
      if (keys.isNotEmpty) next[e.key] = List.unmodifiable(keys);
    }
    return ClipAnim(next);
  }

  static Keyframe _mirroredEase(Keyframe k) {
    switch (k.interp) {
      case Interp.easeIn:
        return Keyframe(k.ms, k.value, interp: Interp.easeOut);
      case Interp.easeOut:
        return Keyframe(k.ms, k.value, interp: Interp.easeIn);
      case Interp.bezier:
        final b = k.bz ?? const [.42, 0, .58, 1];
        return Keyframe(
          k.ms,
          k.value,
          interp: Interp.bezier,
          bz: [1 - b[2], 1 - b[3], 1 - b[0], 1 - b[1]],
        );
      default:
        return k;
    }
  }

  /// Every key of [prop] moved by [delta], kept inside [lo]..[hi]. Used when an item is nudged as a whole.
  ClipAnim offset(String prop, double delta, double lo, double hi) {
    final k = keys(prop);
    if (k.isEmpty || delta == 0) return this;
    return withTrack(prop, [
      for (final e in k)
        e.copyWith(value: (e.value + delta).clamp(lo, hi).toDouble()),
    ]);
  }

  ClipAnim withTrack(String prop, List<Keyframe> keys) {
    final next = {...tracks};
    if (keys.isEmpty) {
      next.remove(prop);
    } else {
      next[prop] = List.unmodifiable(keys);
    }
    return ClipAnim(next);
  }

  /// Adds or replaces the key at [ms], keeping the outgoing interpolation of a replaced key.
  ClipAnim withKey(String prop, int ms, double value, {Interp? interp}) {
    final k = [...keys(prop)];
    final at = indexAt(prop, ms);
    if (at != null) {
      k[at] = k[at].copyWith(value: value, interp: interp);
    } else {
      k.add(Keyframe(ms, value, interp: interp ?? Interp.easeInOut));
      k.sort((a, b) => a.ms.compareTo(b.ms));
    }
    return withTrack(prop, k);
  }

  /// Checks an item's animation (text, sticker, overlay layer): only position, scale, rotation and opacity.
  void validateItem({Iterable<String> extra = const []}) {
    if (tracks.keys.any(
      (k) => !itemAnimPropIds.contains(k) && !extra.contains(k),
    )) {
      throw const FormatException('Unknown animated property.');
    }
    validate();
  }

  void validate() {
    for (final e in tracks.entries) {
      final p = animPropFor(e.key);
      if (p == null) throw const FormatException('Unknown animated property.');
      final k = e.value;
      if (k.isEmpty || k.length > maxKeysPerTrack) {
        throw const FormatException('Invalid keyframe count.');
      }
      for (var i = 0; i < k.length; i++) {
        if (k[i].ms < 0 ||
            !k[i].value.isFinite ||
            k[i].value < p.min - 1e-9 ||
            k[i].value > p.max + 1e-9 ||
            (i > 0 && k[i].ms <= k[i - 1].ms)) {
          throw const FormatException('Invalid keyframe.');
        }
        final bz = k[i].bz;
        if (k[i].interp == Interp.bezier &&
            (bz == null ||
                bz.length != 4 ||
                bz[0] < 0 ||
                bz[0] > 1 ||
                bz[2] < 0 ||
                bz[2] > 1)) {
          throw const FormatException('Invalid curve handles.');
        }
      }
    }
  }

  Map<String, Object?> toJson() => {
    for (final e in tracks.entries)
      e.key: e.value.map((k) => k.toJson()).toList(),
  };

  factory ClipAnim.fromJson(Object? json) {
    if (json is! Map) return const ClipAnim();
    final out = <String, List<Keyframe>>{};
    for (final e in json.entries) {
      if (animPropFor(e.key as String) == null || e.value is! List) continue;
      final keys = [
        for (final k in e.value as List) Keyframe.fromJson(k as Map),
      ];
      if (keys.isNotEmpty) out[e.key as String] = keys;
    }
    return ClipAnim(out);
  }

  @override
  bool operator ==(Object other) {
    if (other is! ClipAnim || other.tracks.length != tracks.length) {
      return false;
    }
    for (final e in tracks.entries) {
      final o = other.tracks[e.key];
      if (o == null || o.length != e.value.length) return false;
      for (var i = 0; i < o.length; i++) {
        if (o[i] != e.value[i]) return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(tracks.keys);
}
