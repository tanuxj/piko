import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/motion_track.dart';
import 'theme.dart';

/// The box to follow, on the preview: drag inside it to move it, drag its corner to size it. While
/// [busy], it only shows. Changes are reported as they happen (the box is cheap to redraw).
class TrackBoxGuide extends StatefulWidget {
  const TrackBoxGuide({
    super.key,
    required this.box,
    required this.onChanged,
    this.busy = false,
  });
  final TrackBox box;
  final ValueChanged<TrackBox> onChanged;
  final bool busy;

  /// How near the corner (px) counts as grabbing it.
  static const corner = 30.0;

  @override
  State<TrackBoxGuide> createState() => _TrackBoxGuideState();
}

class _TrackBoxGuideState extends State<TrackBoxGuide> {
  /// True while the corner is held, false while the box is held, null otherwise.
  bool? _sizing;
  Offset? _down;

  /// The box when the finger went down; moves are measured from there so none of the drag is lost.
  TrackBox? _from;

  void _follow(Offset finger, Size size) {
    final b = _from, down = _down;
    if (b == null || down == null) return;
    switch (_sizing) {
      case true:
        widget.onChanged(
          b
              .copyWith(
                w: 2 * (finger.dx / size.width - b.x).abs(),
                h: 2 * (finger.dy / size.height - b.y).abs(),
              )
              .clamped(),
        );
      case false:
        widget.onChanged(
          b
              .copyWith(
                x: b.x + (finger.dx - down.dx) / size.width,
                y: b.y + (finger.dy - down.dy) / size.height,
              )
              .clamped(),
        );
      case null:
        break;
    }
  }

  Rect _rect(TrackBox b, Size s) => Rect.fromCenter(
    center: Offset(b.x * s.width, b.y * s.height),
    width: b.w * s.width,
    height: b.h * s.height,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final rect = _rect(widget.box, size);
      return GestureDetector(
        key: const ValueKey('track-guide'),
        behavior: HitTestBehavior.opaque,
        onPanDown: widget.busy ? null : (d) => _down = d.localPosition,
        onPanStart: widget.busy
            ? null
            : (d) {
                final at = _down ?? d.localPosition;
                _down = at;
                _from = widget.box;
                // The middle of even a small box moves it; the corner only sizes it near its edge.
                final middle = rect.deflate(
                  math.min(16.0, rect.shortestSide / 4),
                );
                if (middle.contains(at)) {
                  _sizing = false;
                } else if ((at - rect.bottomRight).distance <=
                    TrackBoxGuide.corner) {
                  _sizing = true;
                } else if (rect.inflate(12).contains(at)) {
                  _sizing = false;
                } else {
                  _sizing = null;
                }
                _follow(d.localPosition, size);
              },
        onPanUpdate: widget.busy ? null : (d) => _follow(d.localPosition, size),
        onPanEnd: (_) => _sizing = null,
        child: CustomPaint(
          painter: _BoxPainter(rect, widget.busy),
          child: const SizedBox.expand(),
        ),
      );
    },
  );
}

class _BoxPainter extends CustomPainter {
  _BoxPainter(this.rect, this.busy);
  final Rect rect;
  final bool busy;

  @override
  void paint(Canvas canvas, Size size) {
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(rect);
    canvas.drawPath(
      outside,
      Paint()..color = Colors.black.withValues(alpha: .35),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = pikoLime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final c = rect.center;
    final arm = math.min(10.0, rect.shortestSide / 4);
    final cross = Paint()
      ..color = pikoLime
      ..strokeWidth = 1.5;
    canvas
      ..drawLine(c - Offset(arm, 0), c + Offset(arm, 0), cross)
      ..drawLine(c - Offset(0, arm), c + Offset(0, arm), cross);
    if (!busy) {
      canvas
        ..drawCircle(rect.bottomRight, 9, Paint()..color = Colors.black54)
        ..drawCircle(rect.bottomRight, 7, Paint()..color = pikoLime);
    }
  }

  @override
  bool shouldRepaint(_BoxPainter old) => old.rect != rect || old.busy != busy;
}
