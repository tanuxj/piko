import 'dart:math';

import 'title_path.dart';

/// Android system font families, so every device has them and there is no
/// font download or licensing question. Each has a sensible fallback.
enum TitleFont {
  sans('Sans', 'sans-serif'),
  serif('Serif', 'serif'),
  mono('Mono', 'monospace'),
  script('Script', 'cursive'),
  condensed('Condensed', 'sans-serif-condensed'),
  medium('Medium', 'sans-serif-medium');

  const TitleFont(this.label, this.family);
  final String label, family;
}

enum TitleEasing {
  linear('Linear'),
  easeIn('Ease in'),
  easeOut('Ease out'),
  easeInOut('Ease in-out'),
  bounce('Bounce'),
  overshoot('Overshoot');

  const TitleEasing(this.label);
  final String label;

  /// Maps 0..1 progress to eased progress (may overshoot 1 briefly).
  double apply(double t) {
    final x = t.clamp(0.0, 1.0);
    switch (this) {
      case TitleEasing.linear:
        return x;
      case TitleEasing.easeIn:
        return x * x * x;
      case TitleEasing.easeOut:
        return 1 - pow(1 - x, 3).toDouble();
      case TitleEasing.easeInOut:
        return x < .5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3).toDouble() / 2;
      case TitleEasing.bounce:
        const n = 7.5625, d = 2.75;
        if (x < 1 / d) return n * x * x;
        if (x < 2 / d) {
          final y = x - 1.5 / d;
          return n * y * y + .75;
        }
        if (x < 2.5 / d) {
          final y = x - 2.25 / d;
          return n * y * y + .9375;
        }
        final y = x - 2.625 / d;
        return n * y * y + .984375;
      case TitleEasing.overshoot:
        const c1 = 1.70158, c3 = c1 + 1;
        return 1 +
            c3 * pow(x - 1, 3).toDouble() +
            c1 * pow(x - 1, 2).toDouble();
    }
  }
}

enum TitleAnimation {
  none('None'),
  fade('Fade'),
  slideUp('Slide up'),
  slideDown('Slide down'),
  slideLeft('Slide left'),
  slideRight('Slide right'),
  scale('Scale'),
  bounce('Bounce'),
  softReveal('Soft reveal'),
  tracking('Tracking'),
  typewriter('Typewriter'),
  wordByWord('Word by word'),
  letterByLetter('Letter by letter'),
  wipe('Wipe reveal'),
  kinetic('Kinetic');

  const TitleAnimation(this.label);
  final String label;

  /// Reveals text progressively instead of moving or fading it.
  bool get reveals =>
      this == typewriter ||
      this == wordByWord ||
      this == letterByLetter ||
      this == wipe ||
      this == kinetic;

  /// Animations that make no sense when a title leaves.
  bool get inOnly =>
      reveals || this == tracking || this == bounce || this == softReveal;
}

/// Look and motion of a title. Defaults reproduce the original plain title.
class TitleLook {
  const TitleLook({
    this.font = TitleFont.sans,
    this.weight,
    this.letterSpacing = 0,
    this.lineSpacing = 1,
    this.colorArgb,
    this.strokeWidth = 0,
    this.strokeArgb = 0xFF000000,
    this.shadow = 0,
    this.animIn = TitleAnimation.none,
    this.animOut = TitleAnimation.none,
    this.animInMs = 500,
    this.animOutMs = 400,
    this.easing = TitleEasing.easeOut,
    this.fontFile,
    this.fontName,
    this.gradientArgb,
    this.gradientAngle = 90,
    this.stroke2Width = 0,
    this.stroke2Argb = 0xFFFFFFFF,
    this.glow = 0,
    this.glowArgb = 0xFFFFFFFF,
    this.boxArgb,
    this.curve = 0,
    this.path,
  });
  final TitleFont font;

  /// Bends the text onto an arc: 1 arches up in a half circle, -1 bows down, 0 is straight.
  final double curve;

  /// A drawn path the text runs along: x, y pairs on the frame (0..1, y down), see title_path.dart.
  /// It wins over [curve].
  final List<double>? path;

  /// An imported .ttf/.otf inside the app's own storage; replaces [font] when set. [fontName] is only for display.
  final String? fontFile, fontName;

  /// Second fill colour: the text blends from [colorArgb] to this along [gradientAngle] (degrees, 90 = top to bottom).
  final int? gradientArgb;
  final double gradientAngle;

  /// A second, outer outline drawn around the first.
  final double stroke2Width;
  final int stroke2Argb;

  /// Soft coloured halo (0..1 strength).
  final double glow;
  final int glowArgb;

  /// Colour (with alpha) of the Background box; null keeps the default translucent black.
  final int? boxArgb;

  /// 100..900 in steps of 100; null keeps the bold flag in charge.
  final int? weight;
  final double letterSpacing, lineSpacing;

  /// Overrides the preset color, e.g. with a brand color.
  final int? colorArgb;
  final double strokeWidth;
  final int strokeArgb;
  final double shadow;
  final TitleAnimation animIn, animOut;
  final int animInMs, animOutMs;
  final TitleEasing easing;

  static const maxAnimMs = 3000;

  /// Imported fonts must be .ttf/.otf files.
  static bool isFontPath(String path) {
    final p = path.toLowerCase();
    return p.length < 600 && (p.endsWith('.ttf') || p.endsWith('.otf'));
  }

  /// True when the title needs the custom-drawn run: a gradient, a second outline or a glow.
  bool get hasFinish => gradientArgb != null || stroke2Width > 0 || glow > 0;

  bool get isDefault =>
      toJson().toString() == const TitleLook().toJson().toString();

  void validate() {
    if ((weight != null &&
            (weight! < 100 || weight! > 900 || weight! % 100 != 0)) ||
        !letterSpacing.isFinite ||
        letterSpacing < -.1 ||
        letterSpacing > .6 ||
        !lineSpacing.isFinite ||
        lineSpacing < .8 ||
        lineSpacing > 2 ||
        !strokeWidth.isFinite ||
        strokeWidth < 0 ||
        strokeWidth > 12 ||
        !shadow.isFinite ||
        shadow < 0 ||
        shadow > 1 ||
        animInMs < 0 ||
        animInMs > maxAnimMs ||
        animOutMs < 0 ||
        animOutMs > maxAnimMs ||
        (colorArgb != null && (colorArgb! < 0 || colorArgb! > 0xFFFFFFFF)) ||
        strokeArgb < 0 ||
        strokeArgb > 0xFFFFFFFF ||
        (fontFile != null && !isFontPath(fontFile!)) ||
        (gradientArgb != null &&
            (gradientArgb! < 0 || gradientArgb! > 0xFFFFFFFF)) ||
        !gradientAngle.isFinite ||
        gradientAngle < 0 ||
        gradientAngle > 360 ||
        !stroke2Width.isFinite ||
        stroke2Width < 0 ||
        stroke2Width > 12 ||
        stroke2Argb < 0 ||
        stroke2Argb > 0xFFFFFFFF ||
        !glow.isFinite ||
        glow < 0 ||
        glow > 1 ||
        glowArgb < 0 ||
        glowArgb > 0xFFFFFFFF ||
        (boxArgb != null && (boxArgb! < 0 || boxArgb! > 0xFFFFFFFF)) ||
        !curve.isFinite ||
        curve < -1 ||
        curve > 1 ||
        (path != null && !titlePathValid(path!))) {
      throw const FormatException('Invalid title style or animation.');
    }
  }

  TitleLook copyWith({
    TitleFont? font,
    int? weight,
    bool clearWeight = false,
    double? letterSpacing,
    double? lineSpacing,
    int? colorArgb,
    bool clearColor = false,
    double? strokeWidth,
    int? strokeArgb,
    double? shadow,
    TitleAnimation? animIn,
    TitleAnimation? animOut,
    int? animInMs,
    int? animOutMs,
    TitleEasing? easing,
    String? fontFile,
    String? fontName,
    bool clearFontFile = false,
    int? gradientArgb,
    bool clearGradient = false,
    double? gradientAngle,
    double? stroke2Width,
    int? stroke2Argb,
    double? glow,
    int? glowArgb,
    int? boxArgb,
    bool clearBox = false,
    double? curve,
    List<double>? path,
    bool clearPath = false,
  }) => TitleLook(
    font: font ?? this.font,
    weight: clearWeight ? null : weight ?? this.weight,
    letterSpacing: letterSpacing ?? this.letterSpacing,
    lineSpacing: lineSpacing ?? this.lineSpacing,
    colorArgb: clearColor ? null : colorArgb ?? this.colorArgb,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    strokeArgb: strokeArgb ?? this.strokeArgb,
    shadow: shadow ?? this.shadow,
    animIn: animIn ?? this.animIn,
    animOut: animOut ?? this.animOut,
    animInMs: animInMs ?? this.animInMs,
    animOutMs: animOutMs ?? this.animOutMs,
    easing: easing ?? this.easing,
    fontFile: clearFontFile ? null : fontFile ?? this.fontFile,
    fontName: clearFontFile ? null : fontName ?? this.fontName,
    gradientArgb: clearGradient ? null : gradientArgb ?? this.gradientArgb,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    stroke2Width: stroke2Width ?? this.stroke2Width,
    stroke2Argb: stroke2Argb ?? this.stroke2Argb,
    glow: glow ?? this.glow,
    glowArgb: glowArgb ?? this.glowArgb,
    boxArgb: clearBox ? null : boxArgb ?? this.boxArgb,
    curve: curve ?? this.curve,
    path: clearPath ? null : path ?? this.path,
  );

  Map<String, Object?> toJson() => {
    'font': font.name,
    'weight': weight,
    'letterSpacing': letterSpacing,
    'lineSpacing': lineSpacing,
    'colorArgb': colorArgb,
    'strokeWidth': strokeWidth,
    'strokeArgb': strokeArgb,
    'shadow': shadow,
    'animIn': animIn.name,
    'animOut': animOut.name,
    'animInMs': animInMs,
    'animOutMs': animOutMs,
    'easing': easing.name,
    // Newer fields are written only when used, so older projects stay byte-identical.
    if (fontFile != null) 'fontFile': fontFile,
    if (fontName != null) 'fontName': fontName,
    if (gradientArgb != null) 'gradientArgb': gradientArgb,
    if (gradientArgb != null && gradientAngle != 90)
      'gradientAngle': gradientAngle,
    if (stroke2Width > 0) ...{
      'stroke2Width': stroke2Width,
      'stroke2Argb': stroke2Argb,
    },
    if (glow > 0) ...{'glow': glow, 'glowArgb': glowArgb},
    if (boxArgb != null) 'boxArgb': boxArgb,
    if (curve != 0) 'curve': curve,
    if (path != null) 'path': path,
  };

  /// Missing or unknown keys fall back to defaults, so older projects open.
  factory TitleLook.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const TitleLook();
    T e<T extends Enum>(List<T> values, String key, T fallback) {
      final name = j[key];
      return values.where((v) => v.name == name).firstOrNull ?? fallback;
    }

    return TitleLook(
      font: e(TitleFont.values, 'font', TitleFont.sans),
      weight: j['weight'] as int?,
      letterSpacing: (j['letterSpacing'] as num?)?.toDouble() ?? 0,
      lineSpacing: (j['lineSpacing'] as num?)?.toDouble() ?? 1,
      colorArgb: j['colorArgb'] as int?,
      strokeWidth: (j['strokeWidth'] as num?)?.toDouble() ?? 0,
      strokeArgb: j['strokeArgb'] as int? ?? 0xFF000000,
      shadow: (j['shadow'] as num?)?.toDouble() ?? 0,
      animIn: e(TitleAnimation.values, 'animIn', TitleAnimation.none),
      animOut: e(TitleAnimation.values, 'animOut', TitleAnimation.none),
      animInMs: j['animInMs'] as int? ?? 500,
      animOutMs: j['animOutMs'] as int? ?? 400,
      easing: e(TitleEasing.values, 'easing', TitleEasing.easeOut),
      fontFile: j['fontFile'] as String?,
      fontName: j['fontName'] as String?,
      gradientArgb: j['gradientArgb'] as int?,
      gradientAngle: (j['gradientAngle'] as num?)?.toDouble() ?? 90,
      stroke2Width: (j['stroke2Width'] as num?)?.toDouble() ?? 0,
      stroke2Argb: j['stroke2Argb'] as int? ?? 0xFFFFFFFF,
      glow: (j['glow'] as num?)?.toDouble() ?? 0,
      glowArgb: j['glowArgb'] as int? ?? 0xFFFFFFFF,
      boxArgb: j['boxArgb'] as int?,
      curve: (j['curve'] as num?)?.toDouble() ?? 0,
      path: (j['path'] as List?)
          ?.map((v) => v is num ? v.toDouble() : double.nan)
          .toList(),
    );
  }
}

/// The visual state of a title at one moment: how opaque, how big, where, and
/// how much of the text has appeared. Mirrors the Kotlin implementation so the
/// preview in the app and the exported video agree.
class TitlePose {
  const TitlePose({
    this.alpha = 1,
    this.scale = 1,
    this.dx = 0,
    this.dy = 0,
    this.reveal = 1,
    this.tracking = 0,
  });
  final double alpha, scale, dx, dy;

  /// 0..1 share of letters (or words) shown; 1 = everything.
  final double reveal;

  /// Extra letter spacing in em, shrinking to 0 as the title settles.
  final double tracking;

  static TitlePose at(
    TitleLook look,
    int localMs,
    int totalMs, {
    int wordCount = 1,
  }) {
    if (totalMs <= 0 || localMs < 0 || localMs >= totalMs) {
      return const TitlePose(alpha: 0);
    }
    var pose = const TitlePose();
    final inMs = min(
      look.animInMs,
      totalMs ~/ 2 + (look.animOut == TitleAnimation.none ? totalMs ~/ 2 : 0),
    );
    if (look.animIn != TitleAnimation.none && inMs > 0 && localMs < inMs) {
      pose = _enter(
        look,
        look.easing.apply(localMs / inMs),
        localMs / inMs,
        wordCount,
      );
    }
    final outMs = min(look.animOutMs, totalMs - min(inMs, totalMs));
    if (look.animOut != TitleAnimation.none &&
        outMs > 0 &&
        localMs >= totalMs - outMs) {
      final t = look.easing.apply((localMs - (totalMs - outMs)) / outMs);
      pose = _leave(look.animOut, t, pose);
    }
    return pose;
  }

  static TitlePose _enter(TitleLook look, double e, double linear, int words) {
    switch (look.animIn) {
      case TitleAnimation.none:
        return const TitlePose();
      case TitleAnimation.fade:
        return TitlePose(alpha: e.clamp(0, 1));
      case TitleAnimation.slideUp:
        return TitlePose(alpha: e.clamp(0, 1), dy: (1 - e) * .12);
      case TitleAnimation.slideDown:
        return TitlePose(alpha: e.clamp(0, 1), dy: -(1 - e) * .12);
      case TitleAnimation.slideLeft:
        return TitlePose(alpha: e.clamp(0, 1), dx: (1 - e) * .25);
      case TitleAnimation.slideRight:
        return TitlePose(alpha: e.clamp(0, 1), dx: -(1 - e) * .25);
      case TitleAnimation.scale:
        return TitlePose(alpha: e.clamp(0, 1), scale: .6 + .4 * e);
      case TitleAnimation.bounce:
        return TitlePose(
          alpha: min(1, linear * 4),
          scale: .5 + .5 * TitleEasing.bounce.apply(linear),
        );
      case TitleAnimation.softReveal:
        return TitlePose(alpha: e.clamp(0, 1), scale: 1.18 - .18 * e);
      case TitleAnimation.tracking:
        return TitlePose(alpha: e.clamp(0, 1), tracking: (1 - e) * .35);
      case TitleAnimation.typewriter:
      case TitleAnimation.letterByLetter:
        return TitlePose(reveal: linear);
      case TitleAnimation.wipe:
        return TitlePose(reveal: e.clamp(0, 1));
      case TitleAnimation.wordByWord:
        return TitlePose(reveal: linear);
      case TitleAnimation.kinetic:
        final steps = max(1, words);
        final within = (linear * steps) % 1;
        return TitlePose(
          reveal: linear,
          scale: 1 + .1 * (1 - TitleEasing.bounce.apply(min(1, within * 2))),
        );
    }
  }

  static TitlePose _leave(TitleAnimation out, double t, TitlePose base) {
    final a = (1 - t).clamp(0.0, 1.0);
    switch (out) {
      case TitleAnimation.slideUp:
        return TitlePose(alpha: a, dy: -t * .12, reveal: base.reveal);
      case TitleAnimation.slideDown:
        return TitlePose(alpha: a, dy: t * .12, reveal: base.reveal);
      case TitleAnimation.slideLeft:
        return TitlePose(alpha: a, dx: -t * .25, reveal: base.reveal);
      case TitleAnimation.slideRight:
        return TitlePose(alpha: a, dx: t * .25, reveal: base.reveal);
      case TitleAnimation.scale:
        return TitlePose(alpha: a, scale: 1 - .3 * t, reveal: base.reveal);
      default:
        return TitlePose(alpha: a, reveal: base.reveal);
    }
  }

  /// How many of [count] units (letters or words) are shown at this progress.
  static int shown(double reveal, int count) =>
      reveal >= 1 ? count : (reveal * count).ceil().clamp(0, count);
}
