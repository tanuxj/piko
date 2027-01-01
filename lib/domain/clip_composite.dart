import 'dart:math' as math;

import 'package:flutter/foundation.dart';

enum MaskShape {
  rect('Rectangle'),
  ellipse('Ellipse'),
  linear('Gradient'),
  band('Band'),

  /// A free shape drawn point by point on the preview.
  pen('Pen');

  const MaskShape(this.label);
  final String label;
}

/// A shape that decides where a clip shows. Positions and sizes are fractions of the frame.
@immutable
class ClipMask {
  const ClipMask({
    this.shape = MaskShape.rect,
    this.x = .5,
    this.y = .5,
    this.w = .6,
    this.h = .6,
    this.rotation = 0,
    this.feather = .1,
    this.invert = false,
    this.strength = 1,
    this.points = const [],
    this.smooth = true,
  });
  final MaskShape shape;
  final double x, y, w, h, rotation, feather, strength;
  final bool invert;

  /// The corners of a [MaskShape.pen] mask, in the mask box (-1..1 across it, y up).
  final List<MaskPoint> points;

  /// A pen mask runs a smooth curve through its points instead of straight edges.
  final bool smooth;

  ClipMask copyWith({
    MaskShape? shape,
    double? x,
    double? y,
    double? w,
    double? h,
    double? rotation,
    double? feather,
    bool? invert,
    double? strength,
    List<MaskPoint>? points,
    bool? smooth,
  }) => ClipMask(
    shape: shape ?? this.shape,
    x: x ?? this.x,
    y: y ?? this.y,
    w: w ?? this.w,
    h: h ?? this.h,
    rotation: rotation ?? this.rotation,
    feather: feather ?? this.feather,
    invert: invert ?? this.invert,
    strength: strength ?? this.strength,
    points: points ?? this.points,
    smooth: smooth ?? this.smooth,
  );

  /// This mask as a pen mask (keeping its points, or starting from [defaultPenPoints]).
  ClipMask asPen() => copyWith(
    shape: MaskShape.pen,
    points: points.length >= 3 ? points : defaultPenPoints,
  );

  void validate() {
    bool ok(double v, double lo, double hi) => v.isFinite && v >= lo && v <= hi;
    if (!ok(x, 0, 1) ||
        !ok(y, 0, 1) ||
        !ok(w, .02, 2) ||
        !ok(h, .02, 2) ||
        !ok(rotation, -180, 180) ||
        !ok(feather, 0, 1) ||
        !ok(strength, 0, 1)) {
      throw const FormatException('Invalid mask settings.');
    }
    if (shape == MaskShape.pen &&
        (points.length < 3 ||
            points.length > maxPenPoints ||
            points.any((p) => !ok(p.x, -1, 1) || !ok(p.y, -1, 1)))) {
      throw const FormatException('A pen mask needs 3 to 16 points.');
    }
  }

  Map<String, Object?> toJson() => {
    'shape': shape.name,
    'x': x,
    'y': y,
    'w': w,
    'h': h,
    'rot': rotation,
    'feather': feather,
    'invert': invert,
    'strength': strength,
    if (shape == MaskShape.pen) 'points': [for (final p in points) p.toJson()],
    if (shape == MaskShape.pen && !smooth) 'smooth': false,
  };

  static ClipMask? fromJson(Object? json) {
    if (json is! Map) return null;
    double n(String k, double d) => (json[k] as num?)?.toDouble() ?? d;
    return ClipMask(
      shape:
          MaskShape.values.where((s) => s.name == json['shape']).firstOrNull ??
          MaskShape.rect,
      x: n('x', .5),
      y: n('y', .5),
      w: n('w', .6),
      h: n('h', .6),
      rotation: n('rot', 0),
      feather: n('feather', .1),
      invert: json['invert'] == true,
      strength: n('strength', 1),
      points: [
        if (json['points'] is List)
          for (final p in json['points'] as List)
            if (p is List && p.length == 2 && p[0] is num && p[1] is num)
              MaskPoint((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ],
      smooth: json['smooth'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClipMask &&
      other.shape == shape &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h &&
      other.rotation == rotation &&
      other.feather == feather &&
      other.invert == invert &&
      other.strength == strength &&
      other.smooth == smooth &&
      listEquals(other.points, points);
  @override
  int get hashCode => Object.hash(
    shape,
    x,
    y,
    w,
    h,
    rotation,
    feather,
    invert,
    strength,
    smooth,
    Object.hashAll(points),
  );
}

/// One point of a pen mask, in the mask box: -1..1 across it, y up (as the shader sees it).
@immutable
class MaskPoint {
  const MaskPoint(this.x, this.y);
  final double x, y;
  List<double> toJson() => [x, y];
  @override
  bool operator ==(Object other) =>
      other is MaskPoint && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() => 'MaskPoint($x, $y)';
}

const maxPenPoints = 16;

/// The shape a new pen mask starts from: six points round the box.
const defaultPenPoints = [
  MaskPoint(0, .85),
  MaskPoint(.75, .42),
  MaskPoint(.75, -.42),
  MaskPoint(0, -.85),
  MaskPoint(-.75, -.42),
  MaskPoint(-.75, .42),
];

/// The closed outline of a pen mask: its points joined by straight edges, or a smooth curve through
/// every point (uniform Catmull-Rom, [perEdge] samples an edge). Same as PenMask.outline in Kotlin.
List<MaskPoint> penOutline(
  List<MaskPoint> points,
  bool smooth, {
  int perEdge = 12,
}) {
  if (!smooth || points.length < 3) return points;
  final n = points.length;
  final out = <MaskPoint>[];
  for (var i = 0; i < n; i++) {
    final p0 = points[(i - 1 + n) % n], p1 = points[i];
    final p2 = points[(i + 1) % n], p3 = points[(i + 2) % n];
    for (var k = 0; k < perEdge; k++) {
      final t = k / perEdge, t2 = t * t, t3 = t2 * t;
      double c(double a, double b, double c, double d) =>
          .5 *
          (2 * b +
              (-a + c) * t +
              (2 * a - 5 * b + 4 * c - d) * t2 +
              (-a + 3 * b - 3 * c + d) * t3);
      out.add(MaskPoint(c(p0.x, p1.x, p2.x, p3.x), c(p0.y, p1.y, p2.y, p3.y)));
    }
  }
  return out;
}

/// Where point [q] of a mask box lands in the frame, as (from the left, from the top), both 0..1.
/// [x], [y] are the box centre (y up, as stored), [w], [h] its size and [aspect] the frame's width
/// over its height. The exact inverse of the mask shader.
(double, double) maskToFrame(
  MaskPoint q, {
  required double x,
  required double y,
  required double w,
  required double h,
  required double rotation,
  required double aspect,
}) {
  final px = q.x * w / 2 * aspect, py = q.y * h / 2;
  final a = rotation * math.pi / 180, s = math.sin(a), k = math.cos(a);
  final dx = k * px - s * py, dy = s * px + k * py;
  return (x + dx / aspect, 1 - (y + dy));
}

/// The inverse of [maskToFrame]: the mask-box point under frame position ([fx] from the left, [fy]
/// from the top).
MaskPoint frameToMask(
  double fx,
  double fy, {
  required double x,
  required double y,
  required double w,
  required double h,
  required double rotation,
  required double aspect,
}) {
  final dx = (fx - x) * aspect, dy = (1 - fy) - y;
  final a = -rotation * math.pi / 180, s = math.sin(a), k = math.cos(a);
  final px = k * dx - s * dy, py = s * dx + k * dy;
  return MaskPoint(px / (w / 2 * aspect), py / (h / 2));
}

/// Removes one colour (a green or blue screen) so what is behind the clip shows through.
@immutable
class ChromaKey {
  const ChromaKey({
    this.color = 0xFF00B140,
    this.similarity = .4,
    this.smoothness = .25,
    this.spill = .5,
  });
  static const green = 0xFF00B140;
  static const blue = 0xFF0047BB;

  /// 0xAARRGGBB
  final int color;
  final double similarity, smoothness, spill;

  ChromaKey copyWith({
    int? color,
    double? similarity,
    double? smoothness,
    double? spill,
  }) => ChromaKey(
    color: color ?? this.color,
    similarity: similarity ?? this.similarity,
    smoothness: smoothness ?? this.smoothness,
    spill: spill ?? this.spill,
  );

  void validate() {
    bool ok(double v) => v.isFinite && v >= 0 && v <= 1;
    if (!ok(similarity) ||
        !ok(smoothness) ||
        !ok(spill) ||
        color < 0 ||
        color > 0xFFFFFFFF) {
      throw const FormatException('Invalid chroma key settings.');
    }
  }

  Map<String, Object?> toJson() => {
    'color': color,
    'sim': similarity,
    'smooth': smoothness,
    'spill': spill,
  };

  static ChromaKey? fromJson(Object? json) {
    if (json is! Map || json['color'] is! num) return null;
    double n(String k, double d) => (json[k] as num?)?.toDouble() ?? d;
    return ChromaKey(
      color: (json['color'] as num).toInt(),
      similarity: n('sim', .4),
      smoothness: n('smooth', .25),
      spill: n('spill', .5),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChromaKey && mapEquals(toJson(), other.toJson());
  @override
  int get hashCode => Object.hashAll(toJson().values);
}

/// Properties of a mask that can be keyframed.
const maskAnimIds = [
  'mask.x',
  'mask.y',
  'mask.w',
  'mask.h',
  'mask.rot',
  'mask.feather',
];

/// Secondary colour correction: pick a range of colours and change only those. Angles are degrees.
@immutable
class ClipQualifier {
  const ClipQualifier({
    this.hue = 120,
    this.width = 30,
    this.softness = .5,
    this.satFloor = .15,
    this.hueShift = 0,
    this.satGain = 1,
    this.lumGain = 0,
  });

  /// Centre of the colours picked, 0..360.
  final double hue;

  /// Half-width of the colours picked, 5..180.
  final double width;

  /// How gradually the edge of the pick falls off, 0..1.
  final double softness;

  /// Greys below this saturation are left alone, 0..1.
  final double satFloor;
  final double hueShift, satGain, lumGain;

  bool get isNeutral => hueShift == 0 && satGain == 1 && lumGain == 0;

  ClipQualifier copyWith({
    double? hue,
    double? width,
    double? softness,
    double? satFloor,
    double? hueShift,
    double? satGain,
    double? lumGain,
  }) => ClipQualifier(
    hue: hue ?? this.hue,
    width: width ?? this.width,
    softness: softness ?? this.softness,
    satFloor: satFloor ?? this.satFloor,
    hueShift: hueShift ?? this.hueShift,
    satGain: satGain ?? this.satGain,
    lumGain: lumGain ?? this.lumGain,
  );

  void validate() {
    bool ok(double v, double lo, double hi) => v.isFinite && v >= lo && v <= hi;
    if (!ok(hue, 0, 360) ||
        !ok(width, 5, 180) ||
        !ok(softness, 0, 1) ||
        !ok(satFloor, 0, 1) ||
        !ok(hueShift, -180, 180) ||
        !ok(satGain, 0, 2) ||
        !ok(lumGain, -1, 1)) {
      throw const FormatException('Invalid colour selection.');
    }
  }

  Map<String, Object?> toJson() => {
    'hue': hue,
    'width': width,
    'soft': softness,
    'floor': satFloor,
    'shift': hueShift,
    'sat': satGain,
    'lum': lumGain,
  };

  static ClipQualifier? fromJson(Object? json) {
    if (json is! Map) return null;
    double n(String k, double d) => (json[k] as num?)?.toDouble() ?? d;
    return ClipQualifier(
      hue: n('hue', 120),
      width: n('width', 30),
      softness: n('soft', .5),
      satFloor: n('floor', .15),
      hueShift: n('shift', 0),
      satGain: n('sat', 1),
      lumGain: n('lum', 0),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClipQualifier && mapEquals(toJson(), other.toJson());
  @override
  int get hashCode => Object.hashAll(toJson().values);
}

/// What shows where a cut-out removed the background.
enum CutoutBackground {
  /// Transparent: the layers underneath show through (black on the main track with nothing below).
  none('None'),
  color('Colour'),
  blur('Blur');

  const CutoutBackground(this.label);
  final String label;
}

/// Background removal: [matte] is a person matte this phone made for the source between [fromMs]
/// and [toMs] (see NativeMedia.makeMatte). The matte keeps people; [invert] keeps the rest instead.
class ClipCutout {
  const ClipCutout({
    required this.matte,
    required this.fromMs,
    required this.toMs,
    this.background = CutoutBackground.none,
    this.color = 0xFF101014,
    this.feather = .3,
    this.invert = false,
  });

  /// Absolute path of the matte file, inside the project folder.
  final String matte;
  final int fromMs, toMs;
  final CutoutBackground background;

  /// 0xAARRGGBB, for [CutoutBackground.color].
  final int color;

  /// Edge softness, 0..1.
  final double feather;
  final bool invert;

  /// True when the clip uses footage outside the part the matte was made for.
  bool stale(int sourceInMs, int sourceOutMs) =>
      sourceInMs < fromMs - 50 || sourceOutMs > toMs + 50;

  ClipCutout copyWith({
    CutoutBackground? background,
    int? color,
    double? feather,
    bool? invert,
  }) => ClipCutout(
    matte: matte,
    fromMs: fromMs,
    toMs: toMs,
    background: background ?? this.background,
    color: color ?? this.color,
    feather: feather ?? this.feather,
    invert: invert ?? this.invert,
  );

  void validate() {
    if (matte.isEmpty ||
        fromMs < 0 ||
        toMs <= fromMs ||
        !feather.isFinite ||
        feather < 0 ||
        feather > 1 ||
        color < 0 ||
        color > 0xFFFFFFFF) {
      throw const FormatException('Invalid background removal settings.');
    }
  }

  Map<String, Object?> toJson() => {
    'matte': matte,
    'from': fromMs,
    'to': toMs,
    if (background != CutoutBackground.none) 'bg': background.name,
    if (background == CutoutBackground.color) 'color': color,
    'feather': feather,
    if (invert) 'invert': true,
  };

  static ClipCutout? fromJson(Object? json) {
    if (json is! Map || json['matte'] is! String) return null;
    if (json['from'] is! num || json['to'] is! num) return null;
    final c = ClipCutout(
      matte: json['matte'] as String,
      fromMs: (json['from'] as num).toInt(),
      toMs: (json['to'] as num).toInt(),
      background: CutoutBackground.values.firstWhere(
        (b) => b.name == json['bg'],
        orElse: () => CutoutBackground.none,
      ),
      color: (json['color'] as num?)?.toInt() ?? 0xFF101014,
      feather: (json['feather'] as num?)?.toDouble() ?? .3,
      invert: json['invert'] == true,
    );
    try {
      c.validate();
    } on FormatException {
      return null;
    }
    return c;
  }

  @override
  bool operator ==(Object other) =>
      other is ClipCutout && mapEquals(toJson(), other.toJson());
  @override
  int get hashCode => Object.hashAll(toJson().values);
}
