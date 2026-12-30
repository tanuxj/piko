class MotionPose {
  const MotionPose({this.zoom = 1, this.x = 0, this.y = 0});
  final double zoom, x, y;
  @override
  bool operator ==(Object other) =>
      other is MotionPose && other.zoom == zoom && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(zoom, x, y);

  void validate() {
    if (!zoom.isFinite ||
        zoom < .5 ||
        zoom > 3 ||
        [x, y].any((v) => !v.isFinite || v < -1 || v > 1)) {
      throw const FormatException('Invalid motion zoom or position.');
    }
  }

  MotionPose copyWith({double? zoom, double? x, double? y}) =>
      MotionPose(zoom: zoom ?? this.zoom, x: x ?? this.x, y: y ?? this.y);
  Map<String, Object?> toJson() => {'zoom': zoom, 'x': x, 'y': y};
  factory MotionPose.fromJson(Map<String, dynamic> json) => MotionPose(
    zoom: (json['zoom'] as num).toDouble(),
    x: (json['x'] as num).toDouble(),
    y: (json['y'] as num).toDouble(),
  );
}

/// Two source-anchored keyframes; trimmed/split footage samples the same curve.
class ClipMotion {
  const ClipMotion({
    required this.sourceInMs,
    required this.sourceOutMs,
    required this.start,
    required this.end,
  });
  final int sourceInMs, sourceOutMs;
  final MotionPose start, end;
  @override
  bool operator ==(Object other) =>
      other is ClipMotion &&
      other.sourceInMs == sourceInMs &&
      other.sourceOutMs == sourceOutMs &&
      other.start == start &&
      other.end == end;
  @override
  int get hashCode => Object.hash(sourceInMs, sourceOutMs, start, end);

  void validate([int? sourceDurationMs]) {
    if (sourceInMs < 0 ||
        sourceOutMs <= sourceInMs ||
        (sourceDurationMs != null && sourceOutMs > sourceDurationMs)) {
      throw const FormatException('Invalid animation timing.');
    }
    start.validate();
    end.validate();
  }

  MotionPose at(int sourceMs) {
    final t = ((sourceMs - sourceInMs) / (sourceOutMs - sourceInMs)).clamp(
      0.0,
      1.0,
    );
    return MotionPose(
      zoom: start.zoom + (end.zoom - start.zoom) * t,
      x: start.x + (end.x - start.x) * t,
      y: start.y + (end.y - start.y) * t,
    );
  }

  ClipMotion copyWith({
    int? sourceInMs,
    int? sourceOutMs,
    MotionPose? start,
    MotionPose? end,
  }) => ClipMotion(
    sourceInMs: sourceInMs ?? this.sourceInMs,
    sourceOutMs: sourceOutMs ?? this.sourceOutMs,
    start: start ?? this.start,
    end: end ?? this.end,
  );
  Map<String, Object?> toJson() => {
    'sourceInMs': sourceInMs,
    'sourceOutMs': sourceOutMs,
    'start': start.toJson(),
    'end': end.toJson(),
  };
  factory ClipMotion.fromJson(Map<String, dynamic> json) => ClipMotion(
    sourceInMs: json['sourceInMs'] as int,
    sourceOutMs: json['sourceOutMs'] as int,
    start: MotionPose.fromJson(Map<String, dynamic>.from(json['start'] as Map)),
    end: MotionPose.fromJson(Map<String, dynamic>.from(json['end'] as Map)),
  );
}
