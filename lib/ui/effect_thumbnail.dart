import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'studio_components.dart';

/// Same-source visual samples; the selected effect is previewed by Media3.
class PikoEffectThumbnail extends StatelessWidget {
  const PikoEffectThumbnail({super.key, required this.kind, this.path});
  final String kind;
  final String? path;
  @override
  Widget build(BuildContext context) {
    Widget image = PikoThumbnail(path: path);
    if (kind == 'Blur') {
      image = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
        child: image,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        if (kind == 'Vignette')
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: .8,
                colors: [Colors.transparent, Colors.black87],
                stops: [.25, 1],
              ),
            ),
          ),
        if (kind == 'Grain') const CustomPaint(painter: _GrainSample()),
      ],
    );
  }
}

class _GrainSample extends CustomPainter {
  const _GrainSample();
  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(7);
    final paint = Paint();
    for (var i = 0; i < 700; i++) {
      paint.color = (random.nextBool() ? Colors.white : Colors.black)
          .withValues(alpha: .25);
      canvas.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        .65,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GrainSample old) => false;
}
