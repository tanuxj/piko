import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/stickers.dart';
import 'theme.dart';

/// Drag, pinch and twist a sticker on the preview. Changes show as an outline and are applied once on release.
class StickerGuide extends StatefulWidget {
  const StickerGuide({
    super.key,
    required this.sticker,
    required this.frameHeight,
    required this.onBegin,
    required this.onApply,
  });
  final Sticker sticker;

  /// The project's frame height in pixels; sticker sizes are pixels of that frame.
  final int frameHeight;
  final VoidCallback onBegin;
  final ValueChanged<Sticker> onApply;

  @override
  State<StickerGuide> createState() => _StickerGuideState();
}

class _StickerGuideState extends State<StickerGuide> {
  Sticker? _draft;
  double _lastScale = 1, _lastRotation = 0;

  @override
  void didUpdateWidget(StickerGuide old) {
    super.didUpdateWidget(old);
    if (old.sticker.id != widget.sticker.id) _draft = null;
  }

  /// Side of the outline as a fraction of the frame height.
  static double boxFraction(Sticker s, int frameHeight) =>
      (s.size * (s.label ? .9 : 1.25) / frameHeight).clamp(.04, 1.5);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final s = _draft ?? widget.sticker;
      final side = boxFraction(s, widget.frameHeight) * box.maxHeight;
      final width = s.label ? side * math.max(1.0, s.glyph.length * .62) : side;
      final c = Offset(
        box.maxWidth / 2 + s.x * box.maxWidth / 2,
        box.maxHeight / 2 + s.y * box.maxHeight / 2,
      );
      return GestureDetector(
        key: const ValueKey('sticker-guide'),
        behavior: HitTestBehavior.opaque,
        onScaleStart: (_) {
          _lastScale = 1;
          _lastRotation = 0;
          widget.onBegin();
          setState(() => _draft = widget.sticker);
        },
        onScaleUpdate: (d) {
          final cur = _draft;
          if (cur == null) return;
          final factor = d.scale / _lastScale;
          final twist = d.rotation - _lastRotation;
          _lastScale = d.scale;
          _lastRotation = d.rotation;
          var rot = cur.rotation + (twist * 180 / math.pi).round();
          rot = ((rot + 180) % 360) - 180;
          setState(
            () => _draft = cur.copyWith(
              x: (cur.x + 2 * d.focalPointDelta.dx / box.maxWidth)
                  .clamp(-1.0, 1.0)
                  .toDouble(),
              y: (cur.y + 2 * d.focalPointDelta.dy / box.maxHeight)
                  .clamp(-1.0, 1.0)
                  .toDouble(),
              size: (cur.size * factor)
                  .clamp(Sticker.minSize, Sticker.maxSize)
                  .toDouble(),
              rotation: d.pointerCount > 1 ? rot : cur.rotation,
            ),
          );
        },
        onScaleEnd: (_) {
          final result = _draft;
          setState(() => _draft = null);
          if (result != null) widget.onApply(result);
        },
        child: CustomPaint(
          painter: _OutlinePainter(c, width, side, s.rotation),
          child: const SizedBox.expand(),
        ),
      );
    },
  );
}

class _OutlinePainter extends CustomPainter {
  _OutlinePainter(this.center, this.w, this.h, this.degrees);
  final Offset center;
  final double w, h;
  final int degrees;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(degrees * math.pi / 180);
    final r = Rect.fromCenter(center: Offset.zero, width: w, height: h);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(6)),
      Paint()
        ..color = pikoLime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    for (final p in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
      canvas.drawCircle(p, 4, Paint()..color = pikoLime);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutlinePainter old) =>
      old.center != center ||
      old.w != w ||
      old.h != h ||
      old.degrees != degrees;
}
