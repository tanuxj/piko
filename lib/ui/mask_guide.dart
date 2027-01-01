import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

/// Maps a mask's box points to the guide's pixels and back. The mask lives in [frame] (the clip's picture on
/// the preview), which is turned [turn] degrees clockwise about its centre.
class PenMaskMap {
  PenMaskMap(this.mask, this.frame, [this.turn = 0]);
  final ClipMask mask;
  final Rect frame;
  final double turn;

  double get _aspect => frame.width / math.max(1e-6, frame.height);

  Offset toScreen(MaskPoint q) {
    final (fx, fy) = maskToFrame(
      q,
      x: mask.x,
      y: mask.y,
      w: mask.w,
      h: mask.h,
      rotation: mask.rotation,
      aspect: _aspect,
    );
    final lx = (fx - .5) * frame.width, ly = (fy - .5) * frame.height;
    final a = turn * math.pi / 180, s = math.sin(a), k = math.cos(a);
    return frame.center + Offset(k * lx - s * ly, s * lx + k * ly);
  }

  MaskPoint toMask(Offset screen) {
    final d = screen - frame.center;
    final a = -turn * math.pi / 180, s = math.sin(a), k = math.cos(a);
    final lx = k * d.dx - s * d.dy, ly = s * d.dx + k * d.dy;
    return frameToMask(
      lx / frame.width + .5,
      ly / frame.height + .5,
      x: mask.x,
      y: mask.y,
      w: mask.w,
      h: mask.h,
      rotation: mask.rotation,
      aspect: _aspect,
    );
  }
}

/// Where a point goes between points [i] and [i] + 1 (on the curve when the mask is smooth).
MaskPoint penMidpoint(List<MaskPoint> points, bool smooth, int i) {
  if (smooth && points.length >= 3) {
    return penOutline(points, true, perEdge: 2)[i * 2 + 1];
  }
  final a = points[i], b = points[(i + 1) % points.length];
  return MaskPoint((a.x + b.x) / 2, (a.y + b.y) / 2);
}

/// [m] with its box as keyframed at [ms] (the keys' own time base).
ClipMask maskAt(ClipMask m, ClipAnim keys, double ms) => keys.isEmpty
    ? m
    : m.copyWith(
        x: keys.valueAt('mask.x', ms, m.x),
        y: keys.valueAt('mask.y', ms, m.y),
        w: keys.valueAt('mask.w', ms, m.w),
        h: keys.valueAt('mask.h', ms, m.h),
        rotation: keys.valueAt('mask.rot', ms, m.rotation),
      );

MaskPoint _clamped(MaskPoint p) =>
    MaskPoint(p.x.clamp(-1.0, 1.0).toDouble(), p.y.clamp(-1.0, 1.0).toDouble());

/// Edits a pen mask's points on the preview: drag a dot to move it, tap a small + between dots to add one,
/// long-press a dot to remove it. Changes are applied when a finger lifts.
class PenMaskGuide extends StatefulWidget {
  const PenMaskGuide({
    super.key,
    required this.mask,
    required this.onBegin,
    required this.onApply,
    this.frame,
    this.turn = 0,
  });

  /// The mask as drawn now (its box at the playhead).
  final ClipMask mask;

  /// The clip's picture inside the guide; the whole guide when null.
  final Rect? frame;

  /// Clockwise turn of [frame], in degrees.
  final double turn;
  final VoidCallback onBegin;
  final ValueChanged<List<MaskPoint>> onApply;

  static const grab = 28.0;

  @override
  State<PenMaskGuide> createState() => _PenMaskGuideState();
}

class _PenMaskGuideState extends State<PenMaskGuide> {
  List<MaskPoint>? _draft;
  int? _dragging;
  Offset? _down;

  /// From the finger to the dot it holds, so the dot does not jump under the finger.
  Offset _grab = Offset.zero;

  List<MaskPoint> get _points => _draft ?? widget.mask.points;

  PenMaskMap _map(BoxConstraints box) => PenMaskMap(
    widget.mask,
    widget.frame ?? Offset.zero & Size(box.maxWidth, box.maxHeight),
    widget.turn,
  );

  int? _nearest(List<Offset> spots, Offset at) {
    int? best;
    var bestD = PenMaskGuide.grab;
    for (var i = 0; i < spots.length; i++) {
      final d = (spots[i] - at).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  void _commit(List<MaskPoint> points) {
    widget.onBegin();
    widget.onApply(points);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final map = _map(box);
      final points = _points;
      final dots = [for (final p in points) map.toScreen(p)];
      final canAdd = points.length < maxPenPoints;
      final mids = canAdd
          ? [
              for (var i = 0; i < points.length; i++)
                map.toScreen(penMidpoint(points, widget.mask.smooth, i)),
            ]
          : const <Offset>[];
      return GestureDetector(
        key: const ValueKey('pen-guide'),
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => _down = d.localPosition,
        onPanStart: (d) {
          final down = _down ?? d.localPosition;
          final i = _nearest(dots, down);
          if (i == null) return;
          widget.onBegin();
          _grab = dots[i] - down;
          // The finger has already moved past the drag threshold: the dot follows it from here.
          setState(() {
            _draft = [...points]
              ..[i] = _clamped(map.toMask(d.localPosition + _grab));
            _dragging = i;
          });
        },
        onPanUpdate: (d) {
          final i = _dragging, draft = _draft;
          if (i == null || draft == null) return;
          setState(
            () =>
                _draft = [...draft]
                  ..[i] = _clamped(map.toMask(d.localPosition + _grab)),
          );
        },
        onPanEnd: (_) {
          final draft = _draft;
          setState(() {
            _draft = null;
            _dragging = null;
          });
          if (draft != null) widget.onApply(draft);
        },
        onPanCancel: () => setState(() {
          _draft = null;
          _dragging = null;
        }),
        onTapUp: (d) {
          if (_nearest(dots, d.localPosition) != null) return;
          final i = _nearest(mids, d.localPosition);
          if (i == null) return;
          final at = _clamped(penMidpoint(points, widget.mask.smooth, i));
          _commit([...points]..insert(i + 1, at));
        },
        onLongPressStart: (d) {
          final i = _nearest(dots, d.localPosition);
          if (i == null || points.length <= 3) return;
          _commit([...points]..removeAt(i));
        },
        child: CustomPaint(
          painter: _PenPainter(
            outline: [
              for (final p in penOutline(
                points,
                widget.mask.smooth,
                perEdge: 16,
              ))
                map.toScreen(p),
            ],
            box: [
              for (final c in const [
                MaskPoint(-1, -1),
                MaskPoint(1, -1),
                MaskPoint(1, 1),
                MaskPoint(-1, 1),
              ])
                map.toScreen(c),
            ],
            dots: dots,
            mids: mids,
            active: _dragging,
          ),
          child: const SizedBox.expand(),
        ),
      );
    },
  );
}

class _PenPainter extends CustomPainter {
  _PenPainter({
    required this.outline,
    required this.box,
    required this.dots,
    required this.mids,
    required this.active,
  });
  final List<Offset> outline, box, dots, mids;
  final int? active;

  @override
  void paint(Canvas canvas, Size size) {
    Path closed(List<Offset> pts) => Path()..addPolygon(pts, true);
    canvas.drawPath(
      closed(box),
      Paint()
        ..color = Colors.white.withValues(alpha: .28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final shape = closed(outline);
    canvas
      ..drawPath(
        shape,
        Paint()
          ..color = Colors.black.withValues(alpha: .55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5,
      )
      ..drawPath(
        shape,
        Paint()
          ..color = pikoLime
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    for (final m in mids) {
      canvas
        ..drawCircle(m, 6, Paint()..color = Colors.black.withValues(alpha: .5))
        ..drawCircle(
          m,
          6,
          Paint()
            ..color = pikoLime.withValues(alpha: .8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      final plus = Paint()
        ..color = pikoLime
        ..strokeWidth = 1.4;
      canvas
        ..drawLine(m - const Offset(3, 0), m + const Offset(3, 0), plus)
        ..drawLine(m - const Offset(0, 3), m + const Offset(0, 3), plus);
    }
    for (var i = 0; i < dots.length; i++) {
      final r = i == active ? 10.0 : 7.0;
      canvas
        ..drawCircle(dots[i], r + 1.5, Paint()..color = Colors.black54)
        ..drawCircle(dots[i], r, Paint()..color = Colors.white)
        ..drawCircle(dots[i], r - 2.5, Paint()..color = pikoLime);
    }
  }

  @override
  bool shouldRepaint(_PenPainter old) =>
      old.active != active ||
      !_same(old.outline, outline) ||
      !_same(old.dots, dots) ||
      !_same(old.box, box);

  static bool _same(List<Offset> a, List<Offset> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
