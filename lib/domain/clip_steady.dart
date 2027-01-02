import 'dart:convert';

/// How strongly a clip is steadied: how long a wobble the smoothing irons out. Stronger needs more zoom.
enum SteadyLevel {
  light('Light', 'Takes out the jitter, keeps your moves.'),
  smooth('Smooth', 'Smooths hand-held walking and panning.'),
  steady('Steady', 'Almost like a tripod. Needs the most zoom.');

  const SteadyLevel(this.label, this.hint);
  final String label, hint;

  static SteadyLevel? byId(Object? id) =>
      values.where((l) => l.name == id).firstOrNull;
}

/// The camera at a moment of the source: the first frame's centre sits ([x], [y]) from the frame's
/// centre (in widths of the frame, y down) and the picture has turned [a] degrees clockwise.
typedef SteadyPose = ({int ms, double x, double y, double a});

/// Stabilization of a clip. The camera path was measured once (native `Stabilizer.analyse`), from
/// [fromMs] to [toMs] of the source; the renderer smooths it at [level] and moves each frame onto the
/// smoothed path, zoomed in by [zooms]\[level] so the edges stay hidden.
class ClipSteady {
  const ClipSteady({
    required this.level,
    required this.aspect,
    required this.fromMs,
    required this.toMs,
    required this.path,
    required this.zooms,
  });

  static const maxMs = 120000;

  /// One pose per analysed frame: frames 25 ms or more apart, over at most [maxMs].
  static const maxPoses = maxMs ~/ 25 + 1;

  /// The most any level zooms in (the native limit).
  static const maxZoom = 1.3;

  final SteadyLevel level;

  /// Width over height of the analysed frames.
  final double aspect;
  final int fromMs, toMs;
  final List<SteadyPose> path;

  /// How far each level zooms in (1 = not at all).
  final Map<SteadyLevel, double> zooms;

  double get zoom => zooms[level] ?? 1;

  /// True when the clip uses footage outside the part that was measured.
  bool stale(int sourceInMs, int sourceOutMs) =>
      sourceInMs < fromMs - 50 || sourceOutMs > toMs + 50;

  ClipSteady copyWith({SteadyLevel? level}) => ClipSteady(
    level: level ?? this.level,
    aspect: aspect,
    fromMs: fromMs,
    toMs: toMs,
    path: path,
    zooms: zooms,
  );

  void validate() {
    bool bad(num v, num limit) => !v.isFinite || v.abs() > limit;
    if (!aspect.isFinite ||
        aspect < .1 ||
        aspect > 10 ||
        fromMs < 0 ||
        toMs <= fromMs ||
        path.length < 2 ||
        path.length > maxPoses ||
        zooms.length != SteadyLevel.values.length ||
        zooms.values.any((z) => !z.isFinite || z < 1 || z > maxZoom + 1e-6)) {
      throw const FormatException('Invalid stabilization.');
    }
    for (var i = 0; i < path.length; i++) {
      final p = path[i];
      if (p.ms < 0 ||
          (i > 0 && p.ms <= path[i - 1].ms) ||
          bad(p.x, 50) ||
          bad(p.y, 50) ||
          bad(p.a, 36000)) {
        throw const FormatException('Invalid stabilization.');
      }
    }
  }

  static double _round(double v, int places) =>
      double.parse(v.toStringAsFixed(places));

  Map<String, Object?> toJson() => {
    'level': level.name,
    'aspect': _round(aspect, 5),
    'from': fromMs,
    'to': toMs,
    'path': [
      for (final p in path)
        [p.ms, _round(p.x, 6), _round(p.y, 6), _round(p.a, 4)],
    ],
    'zooms': {for (final e in zooms.entries) e.key.name: _round(e.value, 4)},
  };

  static ClipSteady? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      final zooms = json['zooms'] as Map;
      final s = ClipSteady(
        level: SteadyLevel.byId(json['level']) ?? SteadyLevel.smooth,
        aspect: (json['aspect'] as num).toDouble(),
        fromMs: (json['from'] as num).toInt(),
        toMs: (json['to'] as num).toInt(),
        path: List.unmodifiable([
          for (final p in json['path'] as List)
            (
              ms: ((p as List)[0] as num).toInt(),
              x: (p[1] as num).toDouble(),
              y: (p[2] as num).toDouble(),
              a: (p[3] as num).toDouble(),
            ),
        ]),
        zooms: {
          for (final l in SteadyLevel.values)
            if (zooms[l.name] is num) l: (zooms[l.name] as num).toDouble(),
        },
      );
      s.validate();
      return s;
    } on Object {
      return null;
    }
  }

  /// What the native analysis returns, for the part [fromMs]..[toMs] of the source.
  static ClipSteady fromNative(
    Object? raw, {
    required int fromMs,
    required int toMs,
    SteadyLevel level = SteadyLevel.smooth,
  }) {
    final m = raw is Map ? raw : const {};
    final s = fromJson({
      'level': level.name,
      'aspect': m['aspect'],
      'from': fromMs,
      'to': toMs,
      'path': m['path'],
      'zooms': m['zooms'],
    });
    if (s == null) throw const FormatException('Stabilizing gave no usable path.');
    return s;
  }

  @override
  bool operator ==(Object other) =>
      other is ClipSteady &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}
