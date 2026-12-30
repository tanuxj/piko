import 'dart:math';

import 'visual_edits.dart';

enum BrandCorner {
  topLeft('Top left'),
  topRight('Top right'),
  bottomLeft('Bottom left'),
  bottomRight('Bottom right');

  const BrandCorner(this.label);
  final String label;
}

/// A logo watermark on the whole video. Optional in the project file.
class ProjectLogo {
  const ProjectLogo({
    required this.path,
    this.corner = BrandCorner.topRight,
    this.scale = .16,
    this.opacity = .9,
  });
  final String path;
  final BrandCorner corner;

  /// Logo width as a fraction of the frame width.
  final double scale, opacity;
  static const minScale = .05, maxScale = .4;

  void validate() {
    if (path.isEmpty ||
        !scale.isFinite ||
        scale < minScale ||
        scale > maxScale ||
        !opacity.isFinite ||
        opacity < .1 ||
        opacity > 1) {
      throw const FormatException('Invalid logo.');
    }
  }

  Map<String, Object?> toJson() => {
    'path': path,
    'corner': corner.name,
    'scale': scale,
    'opacity': opacity,
  };
  factory ProjectLogo.fromJson(Map<String, dynamic> json) => ProjectLogo(
    path: json['path'] as String,
    corner:
        BrandCorner.values.asNameMap()[json['corner']] ?? BrandCorner.topRight,
    scale: (json['scale'] as num?)?.toDouble() ?? .16,
    opacity: (json['opacity'] as num?)?.toDouble() ?? .9,
  );
}

/// Colours, fonts, logo and intro/outro cards a person wants on every video.
class BrandKit {
  const BrandKit({
    this.name = 'My brand',
    this.logoPath,
    this.primary = 0xFF1B1B1F,
    this.secondary = 0xFF6C6CF0,
    this.accent = 0xFFFFE066,
    this.headingFont = TitleFont.condensed,
    this.bodyFont = TitleFont.sans,
    this.introText = '',
    this.outroText = '',
    this.tagline = '',
    this.logoCorner = BrandCorner.topRight,
    this.logoScale = .16,
  });

  final String name, introText, outroText, tagline;
  final String? logoPath;
  final int primary, secondary, accent;
  final TitleFont headingFont, bodyFont;
  final BrandCorner logoCorner;
  final double logoScale;

  static const maxText = 60;
  static const introMs = 2000, outroMs = 2500;
  static const introPrefix = 'brand-intro-', outroPrefix = 'brand-outro-';

  bool get hasIntro => introText.trim().isNotEmpty;
  bool get hasOutro => outroText.trim().isNotEmpty;
  bool get hasLogo => logoPath != null;

  void validate() {
    bool badColor(int c) => c < 0 || c > 0xFFFFFFFF;
    if (name.trim().isEmpty ||
        name.length > 40 ||
        [
          introText,
          outroText,
          tagline,
        ].any((t) => t.length > maxText || t.split('\n').length > 2) ||
        [primary, secondary, accent].any(badColor) ||
        !logoScale.isFinite ||
        logoScale < ProjectLogo.minScale ||
        logoScale > ProjectLogo.maxScale ||
        (logoPath != null && logoPath!.isEmpty)) {
      throw const FormatException('Invalid brand kit.');
    }
  }

  BrandKit copyWith({
    String? name,
    String? logoPath,
    bool clearLogo = false,
    int? primary,
    int? secondary,
    int? accent,
    TitleFont? headingFont,
    TitleFont? bodyFont,
    String? introText,
    String? outroText,
    String? tagline,
    BrandCorner? logoCorner,
    double? logoScale,
  }) => BrandKit(
    name: name ?? this.name,
    logoPath: clearLogo ? null : logoPath ?? this.logoPath,
    primary: primary ?? this.primary,
    secondary: secondary ?? this.secondary,
    accent: accent ?? this.accent,
    headingFont: headingFont ?? this.headingFont,
    bodyFont: bodyFont ?? this.bodyFont,
    introText: introText ?? this.introText,
    outroText: outroText ?? this.outroText,
    tagline: tagline ?? this.tagline,
    logoCorner: logoCorner ?? this.logoCorner,
    logoScale: logoScale ?? this.logoScale,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'logoPath': logoPath,
    'primary': primary,
    'secondary': secondary,
    'accent': accent,
    'headingFont': headingFont.name,
    'bodyFont': bodyFont.name,
    'introText': introText,
    'outroText': outroText,
    'tagline': tagline,
    'logoCorner': logoCorner.name,
    'logoScale': logoScale,
  };

  factory BrandKit.fromJson(Map<String, dynamic> j) {
    const d = BrandKit();
    int c(String k, int fallback) => (j[k] as num?)?.toInt() ?? fallback;
    final kit = BrandKit(
      name: j['name'] as String? ?? d.name,
      logoPath: j['logoPath'] as String?,
      primary: c('primary', d.primary),
      secondary: c('secondary', d.secondary),
      accent: c('accent', d.accent),
      headingFont:
          TitleFont.values.asNameMap()[j['headingFont']] ?? d.headingFont,
      bodyFont: TitleFont.values.asNameMap()[j['bodyFont']] ?? d.bodyFont,
      introText: j['introText'] as String? ?? '',
      outroText: j['outroText'] as String? ?? '',
      tagline: j['tagline'] as String? ?? '',
      logoCorner:
          BrandCorner.values.asNameMap()[j['logoCorner']] ?? d.logoCorner,
      logoScale: (j['logoScale'] as num?)?.toDouble() ?? d.logoScale,
    );
    kit.validate();
    return kit;
  }

  /// White or near-black, whichever reads better on [background].
  static int onColor(int background) {
    double channel(int v) {
      final s = v / 255;
      return s <= .03928 ? s / 12.92 : pow((s + .055) / 1.055, 2.4).toDouble();
    }

    final r = channel((background >> 16) & 0xFF);
    final g = channel((background >> 8) & 0xFF);
    final b = channel(background & 0xFF);
    final luminance = .2126 * r + .7152 * g + .0722 * b;
    return luminance > .4 ? 0xFF101010 : 0xFFFFFFFF;
  }

  /// A clip title restyled in this brand: heading font, accent colour, and a
  /// primary-colour outline so it stays readable over any footage.
  ClipTitle styleTitle(ClipTitle title) => title.copyWith(
    look: title.look.copyWith(
      font: headingFont,
      colorArgb: accent,
      strokeWidth: max(title.look.strokeWidth, 2),
      strokeArgb: primary,
    ),
  );

  /// The title shown on an intro or outro card.
  ClipTitle cardTitle(String text, int durationMs) => ClipTitle(
    text: text.trim(),
    sourceInMs: 0,
    sourceOutMs: durationMs,
    size: 72,
    y: -.05,
    color: onColor(primary) == 0xFFFFFFFF ? TitleColor.white : TitleColor.black,
    bold: true,
    background: false,
    look: TitleLook(
      font: headingFont,
      weight: 800,
      colorArgb: onColor(primary),
      animIn: TitleAnimation.softReveal,
      animOut: TitleAnimation.fade,
      animInMs: 700,
      animOutMs: 400,
    ),
  );
}
