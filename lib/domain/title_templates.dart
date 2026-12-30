import 'visual_edits.dart';

/// A ready-made title: size, colour, weight, box and a full look, applied in one tap.
class TitleTemplate {
  const TitleTemplate(
    this.id,
    this.name, {
    this.size = 54,
    this.color = TitleColor.white,
    this.bold = true,
    this.background = false,
    this.look = const TitleLook(),
  });
  final String id, name;
  final double size;
  final TitleColor color;
  final bool bold, background;
  final TitleLook look;

  /// Keeps the words, timing and position; replaces how the title looks and moves. An imported font survives.
  ClipTitle applyTo(ClipTitle t) => t.copyWith(
    size: size,
    color: color,
    bold: bold,
    background: background,
    look: look.copyWith(
      fontFile: t.look.fontFile,
      fontName: t.look.fontName,
      clearFontFile: t.look.fontFile == null,
    ),
  );
}

const titleTemplates = <TitleTemplate>[
  TitleTemplate(
    'clean',
    'Clean',
    size: 56,
    look: TitleLook(
      animIn: TitleAnimation.fade,
      animOut: TitleAnimation.fade,
      shadow: .5,
    ),
  ),
  TitleTemplate(
    'bar',
    'Lower third',
    size: 40,
    background: true,
    look: TitleLook(
      font: TitleFont.medium,
      animIn: TitleAnimation.slideRight,
      animOut: TitleAnimation.fade,
      boxArgb: 0xCC101820,
    ),
  ),
  TitleTemplate(
    'pop',
    'Outline pop',
    size: 70,
    look: TitleLook(
      font: TitleFont.condensed,
      weight: 900,
      colorArgb: 0xFFFFDA69,
      strokeWidth: 5,
      strokeArgb: 0xFF101010,
      stroke2Width: 4,
      stroke2Argb: 0xFFFFFFFF,
      animIn: TitleAnimation.bounce,
      easing: TitleEasing.overshoot,
    ),
  ),
  TitleTemplate(
    'gold',
    'Gold gradient',
    size: 66,
    look: TitleLook(
      font: TitleFont.serif,
      weight: 800,
      colorArgb: 0xFFFFE27A,
      gradientArgb: 0xFFB8741A,
      gradientAngle: 90,
      strokeWidth: 2,
      strokeArgb: 0xFF3A2208,
      shadow: .6,
      animIn: TitleAnimation.softReveal,
    ),
  ),
  TitleTemplate(
    'neon',
    'Neon',
    size: 62,
    look: TitleLook(
      font: TitleFont.medium,
      colorArgb: 0xFFFFFFFF,
      glow: .8,
      glowArgb: 0xFFFF3DCB,
      letterSpacing: .08,
      animIn: TitleAnimation.fade,
      animOut: TitleAnimation.fade,
    ),
  ),
  TitleTemplate(
    'cyan',
    'Cyber glow',
    size: 62,
    look: TitleLook(
      font: TitleFont.mono,
      colorArgb: 0xFFB8FFF4,
      glow: .9,
      glowArgb: 0xFF00E5FF,
      animIn: TitleAnimation.typewriter,
    ),
  ),
  TitleTemplate(
    'sunset',
    'Sunset',
    size: 68,
    look: TitleLook(
      font: TitleFont.sans,
      weight: 800,
      colorArgb: 0xFFFF5F6D,
      gradientArgb: 0xFFFFC371,
      gradientAngle: 0,
      shadow: .4,
      animIn: TitleAnimation.slideUp,
    ),
  ),
  TitleTemplate(
    'hand',
    'Handwritten',
    size: 64,
    bold: false,
    look: TitleLook(
      font: TitleFont.script,
      colorArgb: 0xFFFFFFFF,
      shadow: .5,
      animIn: TitleAnimation.wipe,
    ),
  ),
  TitleTemplate(
    'impact',
    'Impact',
    size: 84,
    look: TitleLook(
      font: TitleFont.condensed,
      weight: 900,
      strokeWidth: 6,
      strokeArgb: 0xFF000000,
      letterSpacing: .04,
      animIn: TitleAnimation.scale,
      easing: TitleEasing.overshoot,
    ),
  ),
  TitleTemplate(
    'kinetic',
    'Kinetic words',
    size: 60,
    look: TitleLook(
      font: TitleFont.medium,
      weight: 800,
      colorArgb: 0xFFC5F582,
      strokeWidth: 3,
      animIn: TitleAnimation.kinetic,
    ),
  ),
  TitleTemplate(
    'letters',
    'Letter by letter',
    size: 58,
    look: TitleLook(
      letterSpacing: .06,
      shadow: .5,
      animIn: TitleAnimation.letterByLetter,
    ),
  ),
  TitleTemplate(
    'mono',
    'Subtitle',
    size: 36,
    background: true,
    bold: false,
    look: TitleLook(boxArgb: 0xB8000000, animIn: TitleAnimation.fade),
  ),
];
