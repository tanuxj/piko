import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'font_preview.dart';
import 'theme.dart';

/// A static resting view of the title's real fill, box, type and outlines.
/// Animation is previewed on the project itself after selecting the preset.
class PikoTitlePreview extends StatefulWidget {
  const PikoTitlePreview({super.key, required this.title});
  final ClipTitle title;
  @override
  State<PikoTitlePreview> createState() => _PikoTitlePreviewState();
}

class _PikoTitlePreviewState extends State<PikoTitlePreview> {
  late Future<String> _font = pikoPreviewFont(widget.title.look.font);
  @override
  void didUpdateWidget(PikoTitlePreview old) {
    super.didUpdateWidget(old);
    if (old.title.look.font != widget.title.look.font) {
      _font = pikoPreviewFont(widget.title.look.font);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.title, look = t.look;
    final color = Color(look.colorArgb ?? t.color.argb);
    return ColoredBox(
      color: pikoSecondary,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Center(
          child: FutureBuilder<String>(
            future: _font,
            builder: (_, face) {
              final style = TextStyle(
                fontFamily: face.data ?? look.font.family,
                fontSize: 26,
                fontWeight:
                    FontWeight.values[((look.weight ?? (t.bold ? 700 : 400)) ~/
                                100 -
                            1)
                        .clamp(0, 8)],
                letterSpacing: look.letterSpacing / 3,
                height: look.lineSpacing,
                color: color,
                shadows: [
                  if (look.shadow > 0)
                    Shadow(
                      color: Colors.black.withValues(alpha: look.shadow),
                      offset: const Offset(1, 2),
                      blurRadius: 3,
                    ),
                  if (look.glow > 0)
                    Shadow(
                      color: Color(look.glowArgb).withValues(alpha: look.glow),
                      blurRadius: 8,
                    ),
                ],
              );
              Text text(TextStyle s) => Text(
                t.text.isEmpty ? 'Your story' : t.text,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: s,
              );
              Widget fill = text(style);
              if (look.gradientArgb != null) {
                fill = ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (r) => LinearGradient(
                    colors: [color, Color(look.gradientArgb!)],
                    transform: GradientRotation(
                      look.gradientAngle * math.pi / 180,
                    ),
                  ).createShader(r),
                  child: fill,
                );
              }
              return FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  padding: EdgeInsets.all(t.background ? 6 : 0),
                  decoration: BoxDecoration(
                    color: t.background
                        ? Color(look.boxArgb ?? 0xAA000000)
                        : null,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (look.stroke2Width > 0)
                        text(
                          style.copyWith(
                            color: null,
                            foreground: Paint()
                              ..style = PaintingStyle.stroke
                              ..strokeWidth =
                                  (look.strokeWidth + look.stroke2Width) / 2
                              ..color = Color(look.stroke2Argb),
                          ),
                        ),
                      if (look.strokeWidth > 0)
                        text(
                          style.copyWith(
                            color: null,
                            foreground: Paint()
                              ..style = PaintingStyle.stroke
                              ..strokeWidth = look.strokeWidth / 2
                              ..color = Color(look.strokeArgb),
                          ),
                        ),
                      fill,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
