import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../domain/item_keys.dart';
import '../domain/motion_track.dart';
import '../domain/project.dart';
import '../domain/title_path.dart';
import 'canvas_layer.dart';
import 'theme.dart';

/// [title] running along [path], placed so the text lands where the path was drawn: its box's middle (the
/// middle of the path's box) is worked back to the title's anchor with its size and turn at [sourceMs].
/// [frame] is the picture's size. Position keys get a key at [sourceMs] when they are animated; otherwise
/// the resting place moves.
ClipTitle titleOnPath(
  ClipTitle title,
  List<double> path,
  Size frame,
  int sourceMs,
) {
  final next = title.copyWith(look: title.look.copyWith(path: path));
  final (bw, bh) = titleGuideBox(next, frame);
  final (l, t, r, b) = polylineBounds(
    titlePathCurve(path, frame.width, frame.height),
  );
  final cx = (l + r) / frame.width - 1, cy = (t + b) / frame.height - 1;
  final at = sourceMs.toDouble();
  final (ax, ay) = titleAnchor(
    cx,
    cy,
    (bw / frame.width, bh / frame.height),
    title.keys.valueAt('scale', at, 1),
    title.keys.valueAt('rotation', at, 0),
    frame.width / frame.height,
  );
  return next.movedTo(
    ax.clamp(-1.0, 1.0).toDouble(),
    ay.clamp(-1.0, 1.0).toDouble(),
    sourceMs,
    false,
  );
}

/// Draw the path for a text with one finger on the preview. The stroke shows as it is drawn; when the
/// finger lifts, [onDone] gets its points as shares of the preview (y down).
class TitlePathDraw extends StatefulWidget {
  const TitlePathDraw({super.key, required this.onDone});
  final ValueChanged<List<(double, double)>> onDone;

  @override
  State<TitlePathDraw> createState() => _TitlePathDrawState();
}

class _TitlePathDrawState extends State<TitlePathDraw> {
  final _points = <Offset>[];
  Size _size = Size.zero;

  void _add(Offset p) {
    if (_points.isNotEmpty && (_points.last - p).distance < 2) return;
    setState(() => _points.add(p));
  }

  void _end() {
    if (_size.isEmpty || _points.isEmpty) return;
    final out = [
      for (final p in _points) (p.dx / _size.width, p.dy / _size.height),
    ];
    setState(_points.clear);
    widget.onDone(out);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _size = box.biggest;
      return GestureDetector(
        key: const ValueKey('title-path-canvas'),
        behavior: HitTestBehavior.opaque,
        // The path starts where the finger landed, not where the drag was noticed.
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: (d) {
          _points.clear();
          _add(d.localPosition);
        },
        onPanUpdate: (d) => _add(d.localPosition),
        onPanEnd: (_) => _end(),
        child: CustomPaint(
          size: box.biggest,
          painter: _StrokePainter(List.of(_points)),
        ),
      );
    },
  );
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.points);
  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: .25),
    );
    if (points.length < 2) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = pikoLime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(points.first, 6, Paint()..color = pikoLime);
    final last = points.last, before = points[math.max(0, points.length - 4)];
    final dir = last - before;
    if (dir.distance > 0) {
      // An arrowhead: the text reads from the start towards here.
      final u = dir / dir.distance;
      final n = Offset(-u.dy, u.dx);
      canvas.drawPath(
        Path()
          ..moveTo(last.dx + u.dx * 10, last.dy + u.dy * 10)
          ..lineTo(last.dx + n.dx * 7, last.dy + n.dy * 7)
          ..lineTo(last.dx - n.dx * 7, last.dy - n.dy * 7)
          ..close(),
        Paint()..color = pikoLime,
      );
    }
  }

  @override
  bool shouldRepaint(_StrokePainter old) => old.points.length != points.length;
}
