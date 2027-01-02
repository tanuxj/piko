import 'keyframes.dart';
import 'motion.dart';
import 'text_runs.dart';
import 'title_style.dart';
export 'clip_fx.dart';
export 'clip_grade.dart';
export 'effect_stack.dart';
export 'keyframes.dart';
export 'motion_presets.dart';
export 'motion.dart';
export 'title_style.dart';
export 'text_runs.dart';

/// Static adjustments to source footage; all zeros preserve its color.
class ClipColor {
  const ClipColor({
    this.exposure = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.warmth = 0,
  });
  final double exposure, contrast, saturation, warmth;

  void validate() {
    if (!exposure.isFinite ||
        exposure < -2 ||
        exposure > 2 ||
        [
          contrast,
          saturation,
          warmth,
        ].any((v) => !v.isFinite || v < -1 || v > 1)) {
      throw const FormatException('Invalid clip color adjustments.');
    }
  }

  ClipColor copyWith({
    double? exposure,
    double? contrast,
    double? saturation,
    double? warmth,
  }) => ClipColor(
    exposure: exposure ?? this.exposure,
    contrast: contrast ?? this.contrast,
    saturation: saturation ?? this.saturation,
    warmth: warmth ?? this.warmth,
  );
  Map<String, Object?> toJson() => {
    'exposure': exposure,
    'contrast': contrast,
    'saturation': saturation,
    'warmth': warmth,
  };
  factory ClipColor.fromJson(Map<String, dynamic> json) => ClipColor(
    exposure: (json['exposure'] as num).toDouble(),
    contrast: (json['contrast'] as num).toDouble(),
    saturation: (json['saturation'] as num).toDouble(),
    warmth: (json['warmth'] as num).toDouble(),
  );
}

class ClipTransform {
  const ClipTransform({
    this.rotation = 0,
    this.zoom = 1,
    this.x = 0,
    this.y = 0,
    this.left = 0,
    this.right = 0,
    this.top = 0,
    this.bottom = 0,
    this.flipHorizontal = false,
    this.motion,
    this.blur = 0,
  });
  final int rotation;
  final double zoom, x, y, left, right, top, bottom;
  final bool flipHorizontal;
  final ClipMotion? motion;

  /// Motion blur, 0..1: moving frames are averaged over a shutter of up to 1/15 s (1 = two frames at 30 fps).
  /// Only a moving pose (keyed position, scale or turn, or a Motion preset) blurs.
  final double blur;
  MotionPose poseAt(int sourceMs) =>
      motion?.at(sourceMs) ?? MotionPose(zoom: zoom, x: x, y: y);

  void validate([int? sourceDurationMs]) {
    if (![0, 90, 180, 270].contains(rotation) ||
        !zoom.isFinite ||
        zoom < .5 ||
        zoom > 3 ||
        [x, y].any((v) => !v.isFinite || v < -1 || v > 1) ||
        [
          left,
          right,
          top,
          bottom,
        ].any((v) => !v.isFinite || v < 0 || v > .45) ||
        !blur.isFinite ||
        blur < 0 ||
        blur > 1) {
      throw const FormatException('Invalid clip transform.');
    }
    motion?.validate(sourceDurationMs);
  }

  ClipTransform copyWith({
    int? rotation,
    double? zoom,
    double? x,
    double? y,
    double? left,
    double? right,
    double? top,
    double? bottom,
    bool? flipHorizontal,
    ClipMotion? motion,
    bool removeMotion = false,
    double? blur,
  }) => ClipTransform(
    rotation: rotation ?? this.rotation,
    zoom: zoom ?? this.zoom,
    x: x ?? this.x,
    y: y ?? this.y,
    left: left ?? this.left,
    right: right ?? this.right,
    top: top ?? this.top,
    bottom: bottom ?? this.bottom,
    flipHorizontal: flipHorizontal ?? this.flipHorizontal,
    motion: removeMotion ? null : motion ?? this.motion,
    blur: blur ?? this.blur,
  );

  Map<String, Object?> toJson() => {
    'rotation': rotation,
    'zoom': zoom,
    'x': x,
    'y': y,
    'left': left,
    'right': right,
    'top': top,
    'bottom': bottom,
    'flipHorizontal': flipHorizontal,
    'motion': motion?.toJson(),
    if (blur > 0) 'blur': blur,
  };
  factory ClipTransform.fromJson(Map<String, dynamic> json) => ClipTransform(
    rotation: json['rotation'] as int,
    zoom: (json['zoom'] as num).toDouble(),
    x: (json['x'] as num).toDouble(),
    y: (json['y'] as num).toDouble(),
    left: (json['left'] as num).toDouble(),
    right: (json['right'] as num).toDouble(),
    top: (json['top'] as num).toDouble(),
    bottom: (json['bottom'] as num).toDouble(),
    flipHorizontal: json['flipHorizontal'] as bool,
    motion: json['motion'] == null
        ? null
        : ClipMotion.fromJson(Map<String, dynamic>.from(json['motion'] as Map)),
    blur: (json['blur'] as num?)?.toDouble() ?? 0,
  );
}

enum TitleColor {
  white('White', 0xFFFFFFFF),
  yellow('Yellow', 0xFFFFDA69),
  black('Black', 0xFF101010);

  const TitleColor(this.label, this.argb);
  final String label;
  final int argb;
}

/// Source times make title timing reversible across trims, splits and moves.
class ClipTitle {
  const ClipTitle({
    required this.text,
    required this.sourceInMs,
    required this.sourceOutMs,
    this.size = 54,
    this.x = 0,
    this.y = .7,
    this.color = TitleColor.white,
    this.bold = true,
    this.background = true,
    this.look = const TitleLook(),
    this.keys = const ClipAnim(),
    this.runs = const [],
  });
  final String text;

  /// Letters with their own colour, weight, slant, underline or size, in order and apart.
  final List<TextRun> runs;

  /// Keyframes for x, y, scale, rotation and opacity, timed in the clip's source ms like clip
  /// keyframes, so trims, splits and speed changes keep them on the same footage.
  final ClipAnim keys;
  final int sourceInMs, sourceOutMs;
  final double size, x, y;
  final TitleColor color;
  final bool bold, background;
  final TitleLook look;

  void validate(int sourceDurationMs) {
    if (text.trim().isEmpty ||
        text.length > 120 ||
        text.split('\n').length > 3 ||
        sourceInMs < 0 ||
        sourceOutMs <= sourceInMs ||
        sourceOutMs > sourceDurationMs ||
        !size.isFinite ||
        size < 24 ||
        size > 108 ||
        [x, y].any((v) => !v.isFinite || v < -1 || v > 1)) {
      throw const FormatException('Invalid title text, timing, or style.');
    }
    look.validate();
    keys.validateItem();
    validateRuns(runs, text.length);
  }

  ClipTitle copyWith({
    String? text,
    int? sourceInMs,
    int? sourceOutMs,
    double? size,
    double? x,
    double? y,
    TitleColor? color,
    bool? bold,
    bool? background,
    TitleLook? look,
    ClipAnim? keys,
    List<TextRun>? runs,
  }) => ClipTitle(
    text: text ?? this.text,
    sourceInMs: sourceInMs ?? this.sourceInMs,
    sourceOutMs: sourceOutMs ?? this.sourceOutMs,
    size: size ?? this.size,
    x: x ?? this.x,
    y: y ?? this.y,
    color: color ?? this.color,
    bold: bold ?? this.bold,
    background: background ?? this.background,
    look: look ?? this.look,
    keys: keys ?? this.keys,
    // New text moves the letter styles with it, unless the caller worked them out.
    runs:
        runs ??
        (text != null && text != this.text
            ? remapRuns(this.text, text, this.runs)
            : this.runs),
  );
  Map<String, Object?> toJson() => {
    'text': text,
    'sourceInMs': sourceInMs,
    'sourceOutMs': sourceOutMs,
    'size': size,
    'x': x,
    'y': y,
    'color': color.name,
    'bold': bold,
    'background': background,
    'look': look.toJson(),
    if (!keys.isEmpty) 'keys': keys.toJson(),
    if (runs.isNotEmpty) 'runs': [for (final r in runs) r.toJson()],
  };
  factory ClipTitle.fromJson(Map<String, dynamic> json) => ClipTitle(
    text: json['text'] as String,
    sourceInMs: json['sourceInMs'] as int,
    sourceOutMs: json['sourceOutMs'] as int,
    size: (json['size'] as num).toDouble(),
    x: (json['x'] as num).toDouble(),
    y: (json['y'] as num).toDouble(),
    color: TitleColor.values.byName(json['color'] as String),
    bold: json['bold'] as bool,
    background: json['background'] as bool,
    look: TitleLook.fromJson(
      json['look'] == null
          ? null
          : Map<String, dynamic>.from(json['look'] as Map),
    ),
    keys: ClipAnim.fromJson(json['keys']),
    runs: [
      for (final r in (json['runs'] as List?) ?? const [])
        TextRun.fromJson(r as Map),
    ],
  );
}
