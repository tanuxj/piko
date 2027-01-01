import 'dart:math';

import 'keyframes.dart';

/// A look applied to everything underneath it for a stretch of the timeline. Mirrors Adjustments.kt.
class AdjustmentLayer {
  const AdjustmentLayer({
    required this.id,
    required this.startMs,
    required this.endMs,
    this.fadeMs = 400,
    this.exposure = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.warmth = 0,
    this.vignette = 0,
    this.name = '',
    this.keys = const ClipAnim(),
  });

  final String id, name;
  final int startMs, endMs, fadeMs;

  /// Stops of exposure, -2..2.
  final double exposure;

  /// -1..1 each.
  final double contrast, saturation, warmth;

  /// 0..1.
  final double vignette;

  /// Keyframes (color.exposure/contrast/saturation/warmth and vignette), in ms from [startMs],
  /// so they move with the layer.
  final ClipAnim keys;

  /// The settings at [ms] on the timeline, keyframes applied, in [adjustAnimProps] order.
  Map<String, double> valuesAt(int ms) {
    final local = (ms - startMs).toDouble();
    return {
      for (final (id, v) in [
        ('color.exposure', exposure),
        ('color.contrast', contrast),
        ('color.saturation', saturation),
        ('color.warmth', warmth),
        ('vignette', vignette),
      ])
        id: keys.valueAt(id, local, v),
    };
  }

  /// [copyWith] for one setting by its keyframe id.
  AdjustmentLayer withValue(String id, double v) => switch (id) {
    'color.exposure' => copyWith(exposure: v),
    'color.contrast' => copyWith(contrast: v),
    'color.saturation' => copyWith(saturation: v),
    'color.warmth' => copyWith(warmth: v),
    'vignette' => copyWith(vignette: v),
    _ => this,
  };

  static const maxLayers = 20;
  int get durationMs => endMs - startMs;
  bool get isNeutral =>
      keys.isEmpty &&
      exposure == 0 &&
      contrast == 0 &&
      saturation == 0 &&
      warmth == 0 &&
      vignette == 0;

  void validate() {
    bool unit(double v) => v.isFinite && v >= -1 && v <= 1;
    if (id.isEmpty ||
        startMs < 0 ||
        endMs <= startMs ||
        durationMs > 86400000 ||
        fadeMs < 0 ||
        fadeMs > 5000 ||
        name.length > 30 ||
        !exposure.isFinite ||
        exposure < -2 ||
        exposure > 2 ||
        !unit(contrast) ||
        !unit(saturation) ||
        !unit(warmth) ||
        !vignette.isFinite ||
        vignette < 0 ||
        vignette > 1) {
      throw const FormatException('Invalid adjustment layer.');
    }
    final ids = adjustAnimProps.map((p) => p.id).toSet();
    if (keys.tracks.keys.any((k) => !ids.contains(k))) {
      throw const FormatException('Unknown animated property.');
    }
    keys.validate();
  }

  /// 0 outside the layer, easing in and out over [fadeMs] (never more than half the length each). Same curve as the native side.
  double gate(int ms) {
    if (ms < startMs || ms >= endMs) return 0;
    final ramp = min(fadeMs, durationMs ~/ 2);
    if (ramp <= 0) return 1;
    final up = min(1.0, (ms - startMs) / ramp);
    final down = min(1.0, (endMs - ms) / ramp);
    final t = max(0.0, min(up, down));
    return t * t * (3 - 2 * t);
  }

  AdjustmentLayer copyWith({
    int? startMs,
    int? endMs,
    int? fadeMs,
    double? exposure,
    double? contrast,
    double? saturation,
    double? warmth,
    double? vignette,
    String? name,
    ClipAnim? keys,
  }) => AdjustmentLayer(
    id: id,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    fadeMs: fadeMs ?? this.fadeMs,
    exposure: exposure ?? this.exposure,
    contrast: contrast ?? this.contrast,
    saturation: saturation ?? this.saturation,
    warmth: warmth ?? this.warmth,
    vignette: vignette ?? this.vignette,
    name: name ?? this.name,
    keys: keys ?? this.keys,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'startMs': startMs,
    'endMs': endMs,
    'fadeMs': fadeMs,
    if (exposure != 0) 'exposure': exposure,
    if (contrast != 0) 'contrast': contrast,
    if (saturation != 0) 'saturation': saturation,
    if (warmth != 0) 'warmth': warmth,
    if (vignette != 0) 'vignette': vignette,
    if (name.isNotEmpty) 'name': name,
    if (!keys.isEmpty) 'keys': keys.toJson(),
  };

  factory AdjustmentLayer.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num?)?.toDouble() ?? 0;
    return AdjustmentLayer(
      id: j['id'] as String,
      startMs: j['startMs'] as int,
      endMs: j['endMs'] as int,
      fadeMs: j['fadeMs'] as int? ?? 400,
      exposure: d('exposure'),
      contrast: d('contrast'),
      saturation: d('saturation'),
      warmth: d('warmth'),
      vignette: d('vignette'),
      name: j['name'] as String? ?? '',
      keys: ClipAnim.fromJson(j['keys']),
    );
  }
}

/// One-tap looks for a new adjustment layer.
class AdjustmentPreset {
  const AdjustmentPreset(
    this.name, {
    this.exposure = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.warmth = 0,
    this.vignette = 0,
  });
  final String name;
  final double exposure, contrast, saturation, warmth, vignette;

  AdjustmentLayer applyTo(AdjustmentLayer l) => l.copyWith(
    exposure: exposure,
    contrast: contrast,
    saturation: saturation,
    warmth: warmth,
    vignette: vignette,
    name: name,
  );
}

const adjustmentPresets = <AdjustmentPreset>[
  AdjustmentPreset(
    'Warm glow',
    exposure: .15,
    contrast: .1,
    saturation: .12,
    warmth: .5,
    vignette: .2,
  ),
  AdjustmentPreset(
    'Cool night',
    exposure: -.2,
    contrast: .15,
    saturation: -.1,
    warmth: -.55,
    vignette: .3,
  ),
  AdjustmentPreset('Faded', exposure: .2, contrast: -.3, saturation: -.35),
  AdjustmentPreset('Punchy', contrast: .35, saturation: .4),
  AdjustmentPreset(
    'Noir',
    exposure: -.1,
    contrast: .45,
    saturation: -1,
    vignette: .45,
  ),
  AdjustmentPreset(
    'Dream',
    exposure: .35,
    contrast: -.15,
    saturation: .15,
    warmth: .2,
    vignette: .1,
  ),
];
