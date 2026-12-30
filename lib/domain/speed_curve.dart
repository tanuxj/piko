/// A smooth speed curve across one clip: speed is a function of the *source* time, so trimming,
/// splitting and moving a clip never changes how a given moment of footage is played.
///
/// The Kotlin twin lives in SpeedCurve.kt; both must give the same numbers. To make that exact, only
/// plain arithmetic (+ - * /) is used and the curve is evaluated on a fixed grid of [stepMs] source
/// milliseconds: every grid step plays at one constant speed (the curve's value in the middle of the
/// step). Media3 is handed exactly those constant steps, so preview, export and the editor's timeline
/// agree to the microsecond.
class SpeedPoint {
  const SpeedPoint(this.ms, this.speed);

  /// Source time in the asset, in milliseconds.
  final int ms;
  final double speed;

  Map<String, Object?> toJson() => {'ms': ms, 'speed': speed};

  @override
  bool operator ==(Object other) =>
      other is SpeedPoint && other.ms == ms && other.speed == speed;
  @override
  int get hashCode => Object.hash(ms, speed);
  @override
  String toString() => '$ms ms @ ${speed}x';
}

class SpeedCurve {
  const SpeedCurve(this.points, {this.smooth = true});

  static const minSpeed = 0.1;
  static const maxSpeed = 8.0;
  static const maxPoints = 24;

  /// Closest two points may be (source ms), so a point stays grabbable and a ramp stays a ramp.
  static const minGapMs = 40;

  /// The constant-speed grid in source milliseconds.
  static const stepMs = 20;

  /// Sorted by [SpeedPoint.ms], at least one.
  final List<SpeedPoint> points;

  /// True: speed eases between points (smoothstep). False: it changes in straight lines.
  final bool smooth;

  /// A constant speed is a curve with one point.
  bool get isConstant => points.every((p) => p.speed == points.first.speed);

  double get slowest =>
      points.fold(maxSpeed, (m, p) => p.speed < m ? p.speed : m);
  double get fastest =>
      points.fold(minSpeed, (m, p) => p.speed > m ? p.speed : m);

  /// The curve's value at source time [ms]; it holds the first/last point's speed outside the points.
  double at(double ms) {
    final p = points;
    if (ms <= p.first.ms) return p.first.speed;
    if (ms >= p.last.ms) return p.last.speed;
    var i = 0;
    while (i < p.length - 2 && ms >= p[i + 1].ms) {
      i++;
    }
    final a = p[i], b = p[i + 1];
    var t = (ms - a.ms) / (b.ms - a.ms);
    if (smooth) t = t * t * (3 - 2 * t);
    return a.speed + (b.speed - a.speed) * t;
  }

  /// The constant speed that grid step [step] (source ms [step]*[stepMs]..) is played at.
  double stepSpeed(int step) => at(step * stepMs + stepMs / 2);

  /// The time map of this curve over a clip's source range.
  SpeedMap map(int inMs, int outMs) => SpeedMap._(this, inMs, outMs);

  void validate() {
    if (points.isEmpty || points.length > maxPoints) {
      throw const FormatException('Invalid speed curve point count.');
    }
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (p.ms < 0 ||
          !p.speed.isFinite ||
          p.speed < minSpeed - 1e-9 ||
          p.speed > maxSpeed + 1e-9 ||
          (i > 0 && p.ms - points[i - 1].ms < minGapMs)) {
        throw const FormatException('Invalid speed curve point.');
      }
    }
  }

  /// A copy with the point at [index] moved to [ms] / [speed] (clamped to legal values and neighbours).
  SpeedCurve movePoint(int index, {int? ms, double? speed}) {
    final next = [...points];
    final low = index == 0 ? 0 : next[index - 1].ms + minGapMs;
    final high = index == next.length - 1
        ? 1 << 40
        : next[index + 1].ms - minGapMs;
    final newMs = (ms ?? next[index].ms).clamp(low, high < low ? low : high);
    final newSpeed = (speed ?? next[index].speed)
        .clamp(minSpeed, maxSpeed)
        .toDouble();
    next[index] = SpeedPoint(newMs, _tidy(newSpeed));
    return SpeedCurve(List.unmodifiable(next), smooth: smooth);
  }

  /// A copy with a new point at [ms] on the curve's current value (or [speed]); null when it is too
  /// close to a neighbour or the curve already has [maxPoints].
  SpeedCurve? addPoint(int ms, {double? speed}) {
    if (points.length >= maxPoints) return null;
    for (final p in points) {
      if ((p.ms - ms).abs() < minGapMs) return null;
    }
    final next = [
      ...points,
      SpeedPoint(
        ms,
        _tidy(
          (speed ?? at(ms.toDouble())).clamp(minSpeed, maxSpeed).toDouble(),
        ),
      ),
    ]..sort((a, b) => a.ms.compareTo(b.ms));
    return SpeedCurve(List.unmodifiable(next), smooth: smooth);
  }

  /// A copy without the point at [index]; null when it is the last one left.
  SpeedCurve? removePoint(int index) {
    if (points.length <= 1) return null;
    final next = [...points]..removeAt(index);
    return SpeedCurve(List.unmodifiable(next), smooth: smooth);
  }

  SpeedCurve withSmooth(bool value) => SpeedCurve(points, smooth: value);

  /// Speeds are shown and stored to two decimals, which keeps JSON short and numbers readable.
  static double _tidy(double v) => (v * 100).roundToDouble() / 100;

  Map<String, Object?> toJson() => {
    'points': [for (final p in points) p.toJson()],
    if (!smooth) 'smooth': false,
  };

  factory SpeedCurve.fromJson(Map json) {
    final raw = json['points'];
    if (raw is! List) throw const FormatException('Invalid speed curve.');
    final curve = SpeedCurve([
      for (final e in raw)
        SpeedPoint((e['ms'] as num).toInt(), (e['speed'] as num).toDouble()),
    ], smooth: json['smooth'] != false);
    curve.validate();
    return curve;
  }

  @override
  bool operator ==(Object other) =>
      other is SpeedCurve &&
      other.smooth == smooth &&
      other.points.length == points.length &&
      Iterable<int>.generate(points.length)
          .every((i) => other.points[i] == points[i]);
  @override
  int get hashCode => Object.hash(smooth, Object.hashAll(points));
}

/// How a speed curve maps one clip's source range onto the timeline and back.
class SpeedMap {
  SpeedMap._(SpeedCurve curve, this.inMs, this.outMs) {
    assert(outMs > inMs);
    final bounds = <int>[inMs];
    for (
      var g = (inMs ~/ SpeedCurve.stepMs + 1) * SpeedCurve.stepMs;
      g < outMs;
      g += SpeedCurve.stepMs
    ) {
      bounds.add(g);
    }
    bounds.add(outMs);
    final pieces = bounds.length - 1;
    _startOffsetUs = List<int>.filled(pieces, 0);
    _speeds = List<double>.filled(pieces, 1);
    _cumUs = List<double>.filled(pieces + 1, 0);
    for (var k = 0; k < pieces; k++) {
      _startOffsetUs[k] = (bounds[k] - inMs) * 1000;
      _speeds[k] = curve.stepSpeed(bounds[k] ~/ SpeedCurve.stepMs);
      _cumUs[k + 1] =
          _cumUs[k] + (bounds[k + 1] - bounds[k]) * 1000.0 / _speeds[k];
    }
  }

  final int inMs, outMs;
  late final List<int> _startOffsetUs;
  late final List<double> _speeds;
  late final List<double> _cumUs;

  int get totalSourceUs => (outMs - inMs) * 1000;

  /// Timeline length of the whole range, in microseconds (floored, like constant speeds).
  int get durationUs => _cumUs.last.floor();

  /// Timeline time at which the footage [sourceOffsetUs] after the clip's in-point plays.
  int timelineUs(int sourceOffsetUs) {
    if (sourceOffsetUs <= 0) return 0;
    if (sourceOffsetUs >= totalSourceUs) return durationUs;
    final k = _pieceAtOffset(sourceOffsetUs);
    return (_cumUs[k] + (sourceOffsetUs - _startOffsetUs[k]) / _speeds[k])
        .floor();
  }

  /// Source time (microseconds after the in-point) playing [localTimelineUs] into the clip.
  double sourceUs(double localTimelineUs) {
    if (localTimelineUs <= 0) return 0;
    if (localTimelineUs >= _cumUs.last) return totalSourceUs.toDouble();
    var low = 0, high = _speeds.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (_cumUs[mid] <= localTimelineUs) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return _startOffsetUs[low] + (localTimelineUs - _cumUs[low]) * _speeds[low];
  }

  /// The speed the footage plays at, [sourceOffsetUs] after the in-point.
  double speedAt(int sourceOffsetUs) =>
      _speeds[_pieceAtOffset(sourceOffsetUs.clamp(0, totalSourceUs - 1))];

  int _pieceAtOffset(int offsetUs) {
    var low = 0, high = _startOffsetUs.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (_startOffsetUs[mid] <= offsetUs) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }
}

/// Ready-made curves, shaped to a clip's source range.
class SpeedCurvePreset {
  const SpeedCurvePreset(this.id, this.label, this.shape);
  final String id, label;

  /// (share of the clip 0..1, speed).
  final List<(double, double)> shape;

  /// The curve for a clip using source [inMs]..[outMs], or null when the clip is too short to hold it.
  SpeedCurve? forRange(int inMs, int outMs) {
    final length = outMs - inMs;
    if (length < SpeedCurve.minGapMs * (shape.length + 1)) return null;
    final points = <SpeedPoint>[];
    for (final (share, speed) in shape) {
      var ms = inMs + (length * share).round();
      if (points.isNotEmpty && ms - points.last.ms < SpeedCurve.minGapMs) {
        ms = points.last.ms + SpeedCurve.minGapMs;
      }
      points.add(SpeedPoint(ms, speed));
    }
    // Keep the last point inside the range even after spacing nudges.
    if (points.last.ms > outMs) return null;
    return SpeedCurve(List.unmodifiable(points));
  }
}

const speedCurvePresets = <SpeedCurvePreset>[
  SpeedCurvePreset('hero', 'Hero time', [
    (0, 1),
    (.3, 1),
    (.42, .2),
    (.58, .2),
    (.7, 1),
    (1, 1),
  ]),
  SpeedCurvePreset('bullet', 'Bullet', [
    (0, 2.5),
    (.25, 1),
    (.4, .12),
    (.6, .12),
    (.75, 1),
    (1, 2.5),
  ]),
  SpeedCurvePreset('montage', 'Montage', [
    (0, 1),
    (.2, 3.5),
    (.4, .5),
    (.6, 3.5),
    (.8, .5),
    (1, 2),
  ]),
  SpeedCurvePreset('flashIn', 'Flash in', [(0, 6), (.3, 1), (1, 1)]),
  SpeedCurvePreset('flashOut', 'Flash out', [(0, 1), (.7, 1), (1, 6)]),
  SpeedCurvePreset('speedUp', 'Speed up', [(0, 1), (1, 4)]),
  SpeedCurvePreset('slowDown', 'Slow down', [(0, 1), (1, .25)]),
  SpeedCurvePreset('pulse', 'Pulse', [
    (0, 1),
    (.2, 1),
    (.3, 3),
    (.45, .3),
    (.6, 3),
    (.75, 1),
    (1, 1),
  ]),
];
