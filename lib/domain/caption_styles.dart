import 'captions.dart';
import 'visual_edits.dart';

/// A ready-made caption look: type, outline, box, and how the words appear.
class CaptionPreset {
  const CaptionPreset({
    required this.id,
    required this.label,
    required this.size,
    this.color = TitleColor.white,
    this.bold = true,
    this.background = false,
    this.mode = CaptionMode.line,
    this.highlightArgb = CaptionStyle.defaultHighlight,
    this.look = const TitleLook(),
  });
  final String id, label;
  final double size;
  final TitleColor color;
  final bool bold, background;
  final CaptionMode mode;
  final int highlightArgb;
  final TitleLook look;

  /// This look with the caption position the user already chose.
  CaptionStyle applyTo(CaptionStyle current) => CaptionStyle(
    size: size,
    color: color,
    bold: bold,
    background: background,
    y: current.y,
    mode: mode,
    highlightArgb: highlightArgb,
    look: look,
    preset: id,
  );
}

/// Colours offered for the highlighted word.
const highlightColors = <(String, int)>[
  ('Yellow', 0xFFFFDA69),
  ('Lime', 0xFF7CFF6B),
  ('Cyan', 0xFF4DE3FF),
  ('Pink', 0xFFFF5FA2),
  ('Orange', 0xFFFF9A3D),
  ('White', 0xFFFFFFFF),
];

const captionPresets = <CaptionPreset>[
  CaptionPreset(id: 'classic', label: 'Classic', size: 44, background: true),
  CaptionPreset(
    id: 'creator',
    label: 'Creator',
    size: 56,
    mode: CaptionMode.karaoke,
    look: TitleLook(weight: 900, strokeWidth: 7, shadow: .4),
  ),
  CaptionPreset(
    id: 'spotlight',
    label: 'Spotlight',
    size: 54,
    mode: CaptionMode.spotlight,
    highlightArgb: 0xFF7CFF6B,
    look: TitleLook(weight: 800, strokeWidth: 6, shadow: .3),
  ),
  CaptionPreset(
    id: 'pop',
    label: 'Word pop',
    size: 84,
    mode: CaptionMode.pop,
    look: TitleLook(
      weight: 900,
      strokeWidth: 9,
      shadow: .4,
      animIn: TitleAnimation.scale,
      animInMs: 160,
      easing: TitleEasing.overshoot,
    ),
  ),
  CaptionPreset(
    id: 'build',
    label: 'Build up',
    size: 52,
    mode: CaptionMode.build,
    look: TitleLook(weight: 700, strokeWidth: 4, shadow: .5),
  ),
  CaptionPreset(
    id: 'highlighter',
    label: 'Highlighter',
    size: 48,
    color: TitleColor.black,
    background: true,
    look: TitleLook(weight: 800, boxArgb: 0xFFFFDA69),
  ),
  CaptionPreset(
    id: 'neon',
    label: 'Neon',
    size: 54,
    look: TitleLook(
      weight: 800,
      glow: .8,
      glowArgb: 0xFF00E5FF,
      strokeWidth: 1,
      strokeArgb: 0xFF00B8D4,
    ),
  ),
  CaptionPreset(
    id: 'podcast',
    label: 'Podcast',
    size: 42,
    background: true,
    look: TitleLook(font: TitleFont.medium, weight: 600, boxArgb: 0xE6141414),
  ),
  CaptionPreset(
    id: 'minimal',
    label: 'Minimal',
    size: 38,
    bold: false,
    look: TitleLook(weight: 500, shadow: .6),
  ),
  CaptionPreset(
    id: 'documentary',
    label: 'Documentary',
    size: 40,
    bold: false,
    look: TitleLook(font: TitleFont.serif, weight: 400, shadow: .5),
  ),
  CaptionPreset(
    id: 'cinematic',
    label: 'Cinematic',
    size: 42,
    bold: false,
    look: TitleLook(
      font: TitleFont.condensed,
      weight: 300,
      letterSpacing: .18,
      shadow: .4,
      animIn: TitleAnimation.fade,
      animOut: TitleAnimation.fade,
      animInMs: 250,
      animOutMs: 250,
    ),
  ),
];

CaptionPreset? captionPresetFor(String? id) {
  for (final p in captionPresets) {
    if (p.id == id) return p;
  }
  return null;
}
