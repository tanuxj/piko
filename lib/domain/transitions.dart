import 'dart:math';

/// Settings a transition can expose. The panel builds its controls from the
/// kind's [TransitionKind.params], so a control only appears when it does something.
enum TransitionParam { direction, intensity, easing, color }

enum TransitionCategory {
  basic('Basic'),
  camera('Camera'),
  light('Light'),
  glitch('Glitch'),
  wipe('Wipes'),
  distort('Distort');

  const TransitionCategory(this.label);
  final String label;
}

enum TransitionEasing {
  auto('Auto'),
  linear('Linear'),
  easeIn('Ease in'),
  easeOut('Ease out'),
  easeInOut('Smooth');

  const TransitionEasing(this.label);
  final String label;
}

const _ease = {TransitionParam.easing};
const _easeInt = {TransitionParam.easing, TransitionParam.intensity};
const _easeDir = {TransitionParam.easing, TransitionParam.direction};

/// The transition registry: each kind has a category, the settings it honours
/// and a help line. Native playback and export evaluate the same definitions.
enum TransitionKind {
  dissolve(
    'Cross Dissolve',
    TransitionCategory.basic,
    _ease,
    'One clip gradually blends into the next. Their original sound blends too.',
  ),
  smoothDissolve(
    'Smooth Dissolve',
    TransitionCategory.basic,
    _ease,
    'A dissolve that eases in and out, so the blend is soft at both ends.',
  ),
  dipBlack(
    'Dip to Black',
    TransitionCategory.basic,
    _ease,
    'The first clip fades to black, then the next fades up from it.',
  ),
  fadeWhite(
    'Fade to White',
    TransitionCategory.basic,
    _ease,
    'The first clip fades to white, then the next fades up from it.',
  ),
  dipColor('Dip to Color', TransitionCategory.basic, {
    TransitionParam.easing,
    TransitionParam.color,
  }, 'Fades through a colour you choose.'),
  matchCut(
    'Match Cut',
    TransitionCategory.basic,
    _easeInt,
    'A hard cut with a quick zoom punch on both sides.',
  ),
  swipe(
    'Swipe',
    TransitionCategory.camera,
    _easeDir,
    'The top clip slides across to uncover or cover the other.',
  ),
  push(
    'Push',
    TransitionCategory.camera,
    _easeDir,
    'Both clips move together, the next one pushing the first out of frame.',
  ),
  whipPan(
    'Whip Pan',
    TransitionCategory.camera,
    _easeDir,
    'A fast push with a sharp ease, like a quick camera whip.',
  ),
  zoom(
    'Zoom',
    TransitionCategory.camera,
    _easeInt,
    'Zooms through the first clip into the next while they blend.',
  ),
  zoomOut(
    'Zoom Out',
    TransitionCategory.camera,
    _easeInt,
    'The first clip shrinks away while the next settles in.',
  ),
  spin(
    'Spin',
    TransitionCategory.camera,
    _easeInt,
    'The clips rotate through each other while they blend.',
  ),
  shake(
    'Camera Shake',
    TransitionCategory.camera,
    _easeInt,
    'A handheld-style shake that peaks at the join.',
  ),
  filmBurn(
    'Film Burn',
    TransitionCategory.light,
    _easeInt,
    'A warm flash of light covers the join while the clips blend.',
  ),
  flash(
    'Exposure Flash',
    TransitionCategory.light,
    _easeInt,
    'A white flash peaks at the join, hiding a hard cut.',
  ),
  glitch(
    'Glitch',
    TransitionCategory.glitch,
    _easeInt,
    'Jittery shifts and colour flashes, then a hard cut to the next clip.',
  ),
  wipe(
    'Wipe',
    TransitionCategory.wipe,
    _easeDir,
    'A soft edge sweeps across the frame and reveals the next clip.',
  ),
  iris(
    'Iris',
    TransitionCategory.wipe,
    _ease,
    'The next clip opens from the centre as a growing circle.',
  ),
  clockWipe(
    'Clock Wipe',
    TransitionCategory.wipe,
    _ease,
    'A sweep like a clock hand uncovers the next clip.',
  ),
  blinds(
    'Blinds',
    TransitionCategory.wipe,
    _easeDir,
    'Eight strips open like window blinds onto the next clip.',
  ),
  blur(
    'Blur',
    TransitionCategory.distort,
    _easeInt,
    'Both clips blur towards the middle of the join, then sharpen into the next.',
  ),
  rgbSplit(
    'RGB Split',
    TransitionCategory.glitch,
    _easeInt,
    'Red and blue separate sideways, peaking at the join.',
  ),
  ripple(
    'Ripple',
    TransitionCategory.distort,
    _easeInt,
    'Rings of distortion spread out from the centre while the clips blend.',
  ),
  swirl(
    'Swirl',
    TransitionCategory.distort,
    _easeInt,
    'The picture twists around its centre while the clips blend.',
  ),
  lightLeak(
    'Light Leak',
    TransitionCategory.light,
    _easeInt,
    'A warm leak of light sweeps across the join while the clips blend.',
  );

  const TransitionKind(this.label, this.category, this.params, this.help);
  final String label, help;
  final TransitionCategory category;
  final Set<TransitionParam> params;

  /// Kinds that move along a chosen direction.
  bool get directional => params.contains(TransitionParam.direction);
}

enum TransitionDirection {
  left('Left'),
  right('Right'),
  up('Up'),
  down('Down');

  const TransitionDirection(this.label);
  final String label;
}

class VideoTransition {
  const VideoTransition({
    required this.fromClipId,
    required this.toClipId,
    required this.durationMs,
    this.kind = TransitionKind.dissolve,
    this.direction = TransitionDirection.left,
    this.intensity = 1,
    this.easing = TransitionEasing.auto,
    this.colorArgb,
  });
  final String fromClipId, toClipId;
  final int durationMs;
  final TransitionKind kind;
  final TransitionDirection direction;

  /// 0..1 strength of the movement or flash; 1 is the transition's full look.
  final double intensity;
  final TransitionEasing easing;

  /// ARGB for Dip to Color; null uses the default deep blue.
  final int? colorArgb;
  static const defaultColorArgb = 0xFF0B1E5B;
  static const maxDurationMs = 2000;

  VideoTransition copyWith({
    String? fromClipId,
    String? toClipId,
    int? durationMs,
    TransitionKind? kind,
    TransitionDirection? direction,
    double? intensity,
    TransitionEasing? easing,
    int? colorArgb,
  }) => VideoTransition(
    fromClipId: fromClipId ?? this.fromClipId,
    toClipId: toClipId ?? this.toClipId,
    durationMs: durationMs ?? this.durationMs,
    kind: kind ?? this.kind,
    direction: direction ?? this.direction,
    intensity: intensity ?? this.intensity,
    easing: easing ?? this.easing,
    colorArgb: colorArgb ?? this.colorArgb,
  );

  /// The default look stays out of the JSON so older projects are unchanged.
  Map<String, Object?> toJson() => {
    'fromClipId': fromClipId,
    'toClipId': toClipId,
    'durationMs': durationMs,
    if (kind != TransitionKind.dissolve) 'kind': kind.name,
    if (direction != TransitionDirection.left) 'direction': direction.name,
    if (intensity != 1) 'intensity': intensity,
    if (easing != TransitionEasing.auto) 'easing': easing.name,
    if (colorArgb != null) 'color': colorArgb,
  };
  factory VideoTransition.fromJson(Map<String, dynamic> json) =>
      VideoTransition(
        fromClipId: json['fromClipId'] as String,
        toClipId: json['toClipId'] as String,
        durationMs: json['durationMs'] as int,
        kind:
            TransitionKind.values.asNameMap()[json['kind']] ??
            TransitionKind.dissolve,
        direction:
            TransitionDirection.values.asNameMap()[json['direction']] ??
            TransitionDirection.left,
        intensity: ((json['intensity'] as num?)?.toDouble() ?? 1)
            .clamp(0, 1)
            .toDouble(),
        easing:
            TransitionEasing.values.asNameMap()[json['easing']] ??
            TransitionEasing.auto,
        colorArgb: json['color'] as int?,
      );
}

/// Fit incoming/outgoing overlaps together so a clip never needs three layers.
class TimelineLayout {
  TimelineLayout(
    List<int> durations,
    List<int> requested, {
    List<int>? preciseDurationsUs,
    List<int>? gapsBeforeMs,
  }) {
    if (durations.length != requested.length ||
        durations.any((d) => d <= 0) ||
        requested.any((d) => d < 0 || d > VideoTransition.maxDurationMs) ||
        (requested.isNotEmpty && requested.first != 0)) {
      throw const FormatException('Invalid transition timing.');
    }
    final precise =
        preciseDurationsUs ?? durations.map((d) => d * 1000).toList();
    if (precise.length != durations.length || precise.any((d) => d <= 0)) {
      throw const FormatException('Invalid precise clip timing.');
    }
    final gaps = gapsBeforeMs ?? List.filled(durations.length, 0);
    if (gaps.length != durations.length ||
        gaps.any((g) => g < 0 || g > 86400000)) {
      throw const FormatException('Invalid video gap.');
    }
    final capacities = precise.map((d) => d ~/ 1000).toList();
    final starts = <int>[];
    final overlaps = <int>[];
    for (var i = 0; i < durations.length; i++) {
      final overlap = i == 0 || gaps[i] > 0
          ? 0
          : min(requested[i], min(capacities[i - 1], capacities[i]));
      overlaps.add(overlap);
    }
    for (var i = 0; i < durations.length; i++) {
      final outgoing = i + 1 < overlaps.length ? overlaps[i + 1] : 0;
      final total = overlaps[i] + outgoing;
      if (total > capacities[i]) {
        final incoming = capacities[i] * overlaps[i] ~/ total;
        overlaps[i] = incoming;
        if (i + 1 < overlaps.length) overlaps[i + 1] = capacities[i] - incoming;
      }
    }
    var end = 0;
    for (var i = 0; i < durations.length; i++) {
      starts.add(end + gaps[i] * 1000 - overlaps[i] * 1000);
      end = starts.last + precise[i];
    }
    startsUs = List.unmodifiable(starts);
    startsMs = List.unmodifiable(starts.map((t) => (t + 500) ~/ 1000));
    overlapsMs = List.unmodifiable(overlaps);
    durationUs = end;
    durationMs = (end + 500) ~/ 1000;
  }
  late final List<int> startsMs, overlapsMs;
  late final List<int> startsUs;
  late final int durationUs;
  late final int durationMs;
  bool get hasDissolves => overlapsMs.any((v) => v > 0);
}
