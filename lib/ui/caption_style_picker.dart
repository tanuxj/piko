import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/caption_styles.dart';
import '../domain/captions.dart';
import '../domain/title_style.dart';
import 'theme.dart';

/// Caption looks as small cards, a word-effect picker and highlight colours.
class CaptionStylePicker extends StatelessWidget {
  const CaptionStylePicker({super.key, required this.editor});
  final EditorController editor;

  @override
  Widget build(BuildContext context) {
    final style = editor.project.captions.style;
    final wordMode =
        style.mode == CaptionMode.karaoke ||
        style.mode == CaptionMode.spotlight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Looks', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: sp8),
        SizedBox(
          height: 96,
          child: ListView.separated(
            key: const Key('caption-presets'),
            scrollDirection: Axis.horizontal,
            itemCount: captionPresets.length,
            separatorBuilder: (_, _) => const SizedBox(width: sp8),
            itemBuilder: (_, i) {
              final p = captionPresets[i];
              return _PresetCard(
                preset: p,
                selected: style.preset == p.id,
                onTap: () => editor.updateCaptionStyle(p.applyTo(style)),
              );
            },
          ),
        ),
        const SizedBox(height: sp12),
        const Text(
          'Word effect',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const Text(
          'Uses the time each word is said. Typed captions spread their words evenly.',
          style: TextStyle(color: pikoMuted, fontSize: 12),
        ),
        const SizedBox(height: sp8),
        Wrap(
          spacing: sp8,
          runSpacing: sp4,
          children: [
            for (final m in CaptionMode.values)
              ChoiceChip(
                key: Key('caption-mode-${m.name}'),
                label: Text(m.label),
                selected: style.mode == m,
                onSelected: (_) => editor.updateCaptionStyle(
                  style.copyWith(mode: m, clearPreset: true),
                ),
              ),
          ],
        ),
        if (wordMode) ...[
          const SizedBox(height: sp8),
          const Text('Highlight colour'),
          const SizedBox(height: sp8),
          Wrap(
            spacing: sp8,
            runSpacing: sp8,
            children: [
              for (final (name, argb) in highlightColors)
                Semantics(
                  label: '$name highlight',
                  button: true,
                  selected: style.highlightArgb == argb,
                  child: GestureDetector(
                    key: Key('caption-highlight-$name'),
                    onTap: () => editor.updateCaptionStyle(
                      style.copyWith(highlightArgb: argb, clearPreset: true),
                    ),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(argb),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: style.highlightArgb == argb
                              ? pikoText
                              : pikoBorder,
                          width: style.highlightArgb == argb ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });
  final CaptionPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '${preset.label} caption look',
    child: GestureDetector(
      key: Key('caption-preset-${preset.id}'),
      onTap: onTap,
      child: Container(
        width: 104,
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
        decoration: BoxDecoration(
          color: pikoElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? pikoLime : pikoBorder,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: MediaQuery.withNoTextScaling(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: CaptionSample(preset: preset),
                  ),
                ),
              ),
            ),
            Text(
              preset.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: selected ? pikoLime : pikoMuted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A rough on-screen picture of a caption look. The real thing is drawn by the video engine.
class CaptionSample extends StatelessWidget {
  const CaptionSample({super.key, required this.preset});
  final CaptionPreset preset;

  @override
  Widget build(BuildContext context) {
    final look = preset.look;
    final base = Color(look.colorArgb ?? preset.color.argb);
    final pop = preset.mode == CaptionMode.pop;
    final size = pop ? 19.0 : 14.0;
    final weight = FontWeight
        .values[((look.weight ?? (preset.bold ? 700 : 400)) ~/ 100) - 1];
    final family = switch (look.font) {
      TitleFont.serif => 'serif',
      TitleFont.mono => 'monospace',
      TitleFont.script => 'cursive',
      _ => null,
    };
    TextStyle style(Color color) => TextStyle(
      fontSize: size,
      fontWeight: weight,
      fontFamily: family,
      letterSpacing: look.letterSpacing * size,
      color: color,
      shadows: [
        if (look.shadow > 0)
          Shadow(
            blurRadius: 3 + 6 * look.shadow,
            offset: const Offset(0, 1.5),
            color: Color.fromARGB((200 * look.shadow).round(), 0, 0, 0),
          ),
        if (look.glow > 0)
          Shadow(blurRadius: 14 * look.glow + 2, color: Color(look.glowArgb)),
      ],
    );
    Widget word(String t, Color color, {double opacity = 1}) {
      Widget w = Text(t, style: style(color.withValues(alpha: opacity)));
      if (look.strokeWidth > 0 && opacity > 0) {
        w = Stack(
          children: [
            Text(
              t,
              style: style(color).copyWith(
                shadows: const [],
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = look.strokeWidth * .9
                  ..strokeJoin = StrokeJoin.round
                  ..color = Color(look.strokeArgb),
              ),
            ),
            w,
          ],
        );
      }
      return w;
    }

    final hi = Color(preset.highlightArgb);
    final words = switch (preset.mode) {
      CaptionMode.line => [word('Hello', base), word(' you', base)],
      CaptionMode.karaoke => [word('Hello', hi), word(' you', base)],
      CaptionMode.spotlight => [word('Hello', base), word(' you', hi)],
      CaptionMode.build => [
        word('Hello', base),
        word(' you', base, opacity: .25),
      ],
      CaptionMode.pop => [word('Hello', base)],
    };
    final box = look.boxArgb != null
        ? Color(look.boxArgb!)
        : preset.background
        ? const Color(0xB8000000)
        : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: box == null
          ? null
          : BoxDecoration(color: box, borderRadius: BorderRadius.circular(4)),
      child: Row(mainAxisSize: MainAxisSize.min, children: words),
    );
  }
}
