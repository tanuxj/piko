/// A flag on the timeline ruler: "cut here", "beat drop", "check colour". Positions are timeline milliseconds.
class TimelineMarker {
  const TimelineMarker({
    required this.id,
    required this.timeMs,
    this.label = '',
    this.colorArgb = 0xFFC5F582,
  });
  final String id;
  final int timeMs;
  final String label;
  final int colorArgb;

  static const maxLabel = 40;
  static const maxMarkers = 200;
  static const palette = <int>[
    0xFFC5F582,
    0xFFFF5A5F,
    0xFFFFDA69,
    0xFF5AA9FF,
    0xFFFF7AC6,
    0xFFB18CFF,
  ];

  void validate() {
    if (id.isEmpty ||
        timeMs < 0 ||
        timeMs > 86400000 ||
        label.length > maxLabel ||
        colorArgb < 0 ||
        colorArgb > 0xFFFFFFFF) {
      throw const FormatException('Invalid marker.');
    }
  }

  TimelineMarker copyWith({int? timeMs, String? label, int? colorArgb}) =>
      TimelineMarker(
        id: id,
        timeMs: timeMs ?? this.timeMs,
        label: label ?? this.label,
        colorArgb: colorArgb ?? this.colorArgb,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'timeMs': timeMs,
    if (label.isNotEmpty) 'label': label,
    if (colorArgb != 0xFFC5F582) 'color': colorArgb,
  };

  factory TimelineMarker.fromJson(Map<String, dynamic> j) => TimelineMarker(
    id: j['id'] as String,
    timeMs: j['timeMs'] as int,
    label: j['label'] as String? ?? '',
    colorArgb: j['color'] as int? ?? 0xFFC5F582,
  );
}

/// Marker list helpers; the list is always kept sorted by time.
class Markers {
  const Markers._();

  static List<TimelineMarker> sorted(Iterable<TimelineMarker> m) =>
      [...m]..sort((a, b) => a.timeMs.compareTo(b.timeMs));

  /// The marker strictly after [timeMs], or null.
  static TimelineMarker? next(List<TimelineMarker> m, int timeMs) =>
      sorted(m).where((x) => x.timeMs > timeMs).firstOrNull;

  /// The marker strictly before [timeMs], or null.
  static TimelineMarker? previous(List<TimelineMarker> m, int timeMs) =>
      sorted(m).where((x) => x.timeMs < timeMs).lastOrNull;

  /// A marker within [toleranceMs] of [timeMs], used so a second tap on the same spot removes instead of stacking.
  static TimelineMarker? near(
    List<TimelineMarker> m,
    int timeMs, {
    int toleranceMs = 120,
  }) {
    TimelineMarker? best;
    for (final x in m) {
      final d = (x.timeMs - timeMs).abs();
      if (d <= toleranceMs &&
          (best == null || d < (best.timeMs - timeMs).abs())) {
        best = x;
      }
    }
    return best;
  }
}
