/// The effect registry: every id here has a GPU shader of the same name in
/// `ShaderLib.kt` (a test keeps the two lists in step).
enum FxCategory {
  blur('Blur'),
  cinematic('Cinematic'),
  stylized('Stylized'),
  distortion('Distortion'),
  camera('Camera'),
  lighting('Lighting'),
  utility('Utility');

  const FxCategory(this.label);
  final String label;
}

class EffectDef {
  const EffectDef(
    this.id,
    this.label,
    this.category,
    this.amountLabel, [
    this.p2Label,
  ]);
  final String id, label, amountLabel;
  final String? p2Label;
  final FxCategory category;
}

const effectDefs = <EffectDef>[
  EffectDef('pixelate', 'Pixelate', FxCategory.blur, 'Block size'),
  EffectDef(
    'directionalBlur',
    'Directional blur',
    FxCategory.blur,
    'Strength',
    'Angle',
  ),
  EffectDef('zoomBlur', 'Zoom blur', FxCategory.blur, 'Strength'),
  EffectDef(
    'tiltShift',
    'Tilt-shift',
    FxCategory.blur,
    'Strength',
    'Focus band',
  ),
  EffectDef(
    'denoise',
    'Noise reduction',
    FxCategory.blur,
    'Amount',
    'Detail kept',
  ),
  EffectDef('bloom', 'Bloom', FxCategory.cinematic, 'Intensity', 'Spread'),
  EffectDef('glow', 'Soft glow', FxCategory.cinematic, 'Intensity', 'Spread'),
  EffectDef(
    'halation',
    'Halation',
    FxCategory.cinematic,
    'Intensity',
    'Spread',
  ),
  EffectDef(
    'anamorphic',
    'Anamorphic streak',
    FxCategory.cinematic,
    'Intensity',
    'Length',
  ),
  EffectDef(
    'chromaticAberration',
    'Chromatic aberration',
    FxCategory.cinematic,
    'Strength',
  ),
  EffectDef(
    'filmFlicker',
    'Film flicker',
    FxCategory.cinematic,
    'Strength',
    'Speed',
  ),
  EffectDef(
    'filmDamage',
    'Film damage',
    FxCategory.cinematic,
    'Intensity',
    'Dust',
  ),
  EffectDef('letterbox', 'Letterbox', FxCategory.cinematic, 'Bar size'),
  EffectDef(
    'vhs',
    'VHS',
    FxCategory.stylized,
    'Intensity',
    'Tracking glitches',
  ),
  EffectDef('rgbSplit', 'RGB split', FxCategory.stylized, 'Distance', 'Angle'),
  // Stateful on the engine side (TrailFx): moving things leave copies that fade; still parts don't change.
  EffectDef('trail', 'Motion trail', FxCategory.stylized, 'Length', 'Glow'),
  EffectDef('posterize', 'Posterize', FxCategory.stylized, 'Strength'),
  EffectDef('duotone', 'Duotone', FxCategory.stylized, 'Strength', 'Colour'),
  EffectDef(
    'edges',
    'Edge detect',
    FxCategory.stylized,
    'Strength',
    'Sensitivity',
  ),
  EffectDef('sketch', 'Sketch', FxCategory.stylized, 'Strength', 'Line weight'),
  EffectDef('cartoon', 'Cartoon', FxCategory.stylized, 'Strength', 'Outline'),
  EffectDef(
    'digitalGlitch',
    'Digital glitch',
    FxCategory.stylized,
    'Intensity',
    'Speed',
  ),
  EffectDef('wave', 'Wave', FxCategory.distortion, 'Height', 'Frequency'),
  EffectDef('ripple', 'Ripple', FxCategory.distortion, 'Height', 'Frequency'),
  EffectDef('fisheye', 'Fisheye', FxCategory.distortion, 'Strength'),
  EffectDef('bulge', 'Bulge', FxCategory.distortion, 'Strength', 'Size'),
  EffectDef('twirl', 'Twirl', FxCategory.distortion, 'Strength', 'Size'),
  EffectDef(
    'mirror',
    'Mirror',
    FxCategory.distortion,
    'On',
    'Left-right / top-bottom',
  ),
  EffectDef(
    'kaleidoscope',
    'Kaleidoscope',
    FxCategory.distortion,
    'Mix',
    'Segments',
  ),
  EffectDef('stretch', 'Stretch', FxCategory.distortion, 'Strength'),
  EffectDef(
    'cameraShake',
    'Camera shake',
    FxCategory.camera,
    'Strength',
    'Speed',
  ),
  EffectDef('zoomPulse', 'Zoom pulse', FxCategory.camera, 'Depth', 'Rate'),
  EffectDef('strobe', 'Strobe', FxCategory.camera, 'Brightness', 'Rate'),
  EffectDef(
    'cameraFlash',
    'Camera flash',
    FxCategory.camera,
    'Brightness',
    'Rate',
  ),
  EffectDef('spotlight', 'Spotlight', FxCategory.lighting, 'Darkness', 'Size'),
  EffectDef(
    'lightSweep',
    'Light sweep',
    FxCategory.lighting,
    'Brightness',
    'Speed',
  ),
  EffectDef(
    'colorLight',
    'Colour light',
    FxCategory.lighting,
    'Strength',
    'Colour',
  ),
  EffectDef('invert', 'Invert', FxCategory.utility, 'Amount'),
  EffectDef(
    'solarize',
    'Solarize',
    FxCategory.stylized,
    'Strength',
    'Threshold',
  ),
  EffectDef(
    'halftone',
    'Halftone',
    FxCategory.stylized,
    'Strength',
    'Dot size',
  ),
  EffectDef('crt', 'Old TV', FxCategory.stylized, 'Strength', 'Scanlines'),
  EffectDef(
    'nightVision',
    'Night vision',
    FxCategory.stylized,
    'Strength',
    'Gain',
  ),
  EffectDef('thermal', 'Thermal', FxCategory.stylized, 'Strength'),
  EffectDef('emboss', 'Emboss', FxCategory.stylized, 'Strength', 'Depth'),
  EffectDef(
    'neonEdges',
    'Neon edges',
    FxCategory.stylized,
    'Strength',
    'Line weight',
  ),
  EffectDef(
    'crosshatch',
    'Crosshatch',
    FxCategory.stylized,
    'Strength',
    'Spacing',
  ),
  EffectDef(
    'colorSplash',
    'Colour splash',
    FxCategory.stylized,
    'Strength',
    'Colour kept',
  ),
  EffectDef(
    'watercolor',
    'Watercolour',
    FxCategory.stylized,
    'Strength',
    'Softness',
  ),
  EffectDef('pinch', 'Pinch', FxCategory.distortion, 'Strength', 'Size'),
  EffectDef('tile', 'Tile', FxCategory.distortion, 'Copies'),
  EffectDef(
    'frostedGlass',
    'Frosted glass',
    FxCategory.distortion,
    'Strength',
    'Grain',
  ),
  EffectDef('prism', 'Prism', FxCategory.distortion, 'Strength', 'Angle'),
  EffectDef(
    'lightLeak',
    'Light leak',
    FxCategory.lighting,
    'Intensity',
    'Speed',
  ),
  EffectDef(
    'lensFlare',
    'Lens flare',
    FxCategory.lighting,
    'Intensity',
    'Position',
  ),
  EffectDef(
    'rainbow',
    'Rainbow light',
    FxCategory.lighting,
    'Intensity',
    'Speed',
  ),
  EffectDef('dreamy', 'Dreamy', FxCategory.cinematic, 'Strength', 'Softness'),
  EffectDef('jelly', 'Jelly wobble', FxCategory.camera, 'Strength', 'Speed'),
  EffectDef('spinZoom', 'Spin zoom', FxCategory.camera, 'Strength', 'Speed'),
  EffectDef('sharpen', 'Sharpen', FxCategory.utility, 'Amount'),
];

EffectDef? effectDef(String? id) {
  for (final d in effectDefs) {
    if (d.id == id) return d;
  }
  return null;
}

/// One entry in a clip's effect stack. Order is render order.
class EffectInstance {
  const EffectInstance(
    this.id, {
    this.enabled = true,
    this.amount = .5,
    this.p2 = .5,
  });
  final String id;
  final bool enabled;
  final double amount, p2;
  static const maxPerClip = 8;

  EffectInstance copyWith({bool? enabled, double? amount, double? p2}) =>
      EffectInstance(
        id,
        enabled: enabled ?? this.enabled,
        amount: amount ?? this.amount,
        p2: p2 ?? this.p2,
      );

  void validate() {
    if (effectDef(id) == null ||
        !amount.isFinite ||
        !p2.isFinite ||
        amount < 0 ||
        amount > 1 ||
        p2 < 0 ||
        p2 > 1) {
      throw const FormatException('Invalid effect.');
    }
  }

  Map<String, Object?> toJson() => {
    'id': id,
    if (!enabled) 'on': false,
    'a': amount,
    'b': p2,
  };

  factory EffectInstance.fromJson(Map json) => EffectInstance(
    json['id'] as String,
    enabled: json['on'] as bool? ?? true,
    amount: (json['a'] as num?)?.toDouble() ?? .5,
    p2: (json['b'] as num?)?.toDouble() ?? .5,
  );

  @override
  bool operator ==(Object other) =>
      other is EffectInstance &&
      other.id == id &&
      other.enabled == enabled &&
      other.amount == amount &&
      other.p2 == p2;
  @override
  int get hashCode => Object.hash(id, enabled, amount, p2);
}

List<EffectInstance> effectStackFromJson(Object? json) {
  if (json is! List) return const [];
  return [
    for (final e in json)
      if (e is Map && effectDef(e['id'] as String?) != null)
        EffectInstance.fromJson(e),
  ];
}

void validateEffectStack(List<EffectInstance> stack) {
  if (stack.length > EffectInstance.maxPerClip) {
    throw const FormatException('Too many effects on one clip.');
  }
  for (final e in stack) {
    e.validate();
  }
}
