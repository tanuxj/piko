enum ClipSpeed {
  half(1, '0.5×'),
  normal(2, '1×'),
  oneAndHalf(3, '1.5×'),
  twice(4, '2×');

  const ClipSpeed(this.halves, this.label);
  final int halves;
  final String label;
  double get multiplier => halves / 2;

  // Media3 floors the output duration to whole microseconds.
  int timelineUs(int sourceUs) => sourceUs * 2 ~/ halves;
  int sourceMsAt(int localTimelineUs) =>
      (localTimelineUs * halves + 1000) ~/ 2000;

  static ClipSpeed fromValue(dynamic value) {
    if (value is num && value.isFinite) {
      for (final speed in values) {
        if (speed.multiplier == value) return speed;
      }
    }
    throw const FormatException('Choose a supported clip speed.');
  }
}

/// A stepped speed change across one clip: each step covers a share of the source footage.
/// This is a run of constant-speed pieces, not a smooth curve, so the changes are visible cuts in speed.
class SpeedRamp {
  const SpeedRamp(this.id, this.label, this.steps);
  final String id, label;

  /// (share of the clip, speed). Shares add up to 1.
  final List<(double, ClipSpeed)> steps;

  /// Shortest piece the editor will make, in source milliseconds.
  static const minPieceMs = 300;

  /// Source boundaries for a clip spanning [inMs]..[outMs], or null when a piece would be too short.
  List<int>? bounds(int inMs, int outMs) {
    final total = outMs - inMs;
    final out = <int>[inMs];
    var acc = 0.0;
    for (final (i, step) in steps.indexed) {
      acc += step.$1;
      out.add(i == steps.length - 1 ? outMs : inMs + (total * acc).round());
    }
    for (var i = 0; i < out.length - 1; i++) {
      if (out[i + 1] - out[i] < minPieceMs) return null;
    }
    return out;
  }
}

const speedRamps = <SpeedRamp>[
  SpeedRamp('slowMoment', 'Slow moment', [
    (.35, ClipSpeed.normal),
    (.30, ClipSpeed.half),
    (.35, ClipSpeed.normal),
  ]),
  SpeedRamp('speedUp', 'Speed up', [
    (.40, ClipSpeed.normal),
    (.30, ClipSpeed.oneAndHalf),
    (.30, ClipSpeed.twice),
  ]),
  SpeedRamp('slowDown', 'Slow down', [
    (.30, ClipSpeed.twice),
    (.30, ClipSpeed.oneAndHalf),
    (.20, ClipSpeed.normal),
    (.20, ClipSpeed.half),
  ]),
  SpeedRamp('pulse', 'Pulse', [
    (.25, ClipSpeed.normal),
    (.15, ClipSpeed.twice),
    (.25, ClipSpeed.half),
    (.35, ClipSpeed.normal),
  ]),
];
