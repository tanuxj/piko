import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import '../domain/title_path.dart';
import 'theme.dart';

enum CanvasMode { none, pose, title, crop }

/// The box a title of [w] x [h] fills once bent by [curve] (see TitleCurve.kt): the arc's chord by its rise.
(double, double) titleBoxSize(double w, double h, double curve) {
  if (curve == 0 || w <= 0 || h <= 0) return (w, h);
  final a = min(1.0, curve.abs()) * pi;
  final r = max(w / a, h * .6);
  final outer = r + h / 2, inner = r - h / 2;
  return (2 * outer * sin(a / 2), outer - inner * cos(a / 2));
}

enum CropEdge { left, right, top, bottom }

/// Direct manipulation over the preview. The video itself is rendered by the
/// native player; this layer turns drags and pinches into edits and draws only
/// the guides that matter for the current tool.
class CanvasLayer extends StatefulWidget {
  const CanvasLayer({
    super.key,
    required this.mode,
    this.onPoseChange,
    this.onTitleMove,
    this.onCropEdge,
    this.onGestureStart,
    this.onGestureEnd,
    this.title,
    this.crop,
    this.pose,
    this.hint,
  });
  final CanvasMode mode;

  /// Normalised translation (frame width/height = 2) and zoom multiplier.
  final void Function(double dx, double dy, double zoomFactor)? onPoseChange;
  final void Function(double dx, double dy)? onTitleMove;
  final void Function(CropEdge edge, double fractionDelta)? onCropEdge;
  final VoidCallback? onGestureStart, onGestureEnd;
  final ClipTitle? title;
  final ClipTransform? crop;
  final MotionPose? pose;
  final String? hint;

  @override
  State<CanvasLayer> createState() => _CanvasLayerState();
}

class _CanvasLayerState extends State<CanvasLayer> {
  double _lastScale = 1;
  Offset _lastFocal = Offset.zero;
  CropEdge? _edge;

  @override
  Widget build(BuildContext context) {
    if (widget.mode == CanvasMode.none) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (widget.mode == CanvasMode.crop)
              _crop(w, h)
            else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: (d) {
                  _lastScale = 1;
                  _lastFocal = d.localFocalPoint;
                  widget.onGestureStart?.call();
                },
                onScaleUpdate: (d) {
                  final delta = d.localFocalPoint - _lastFocal;
                  _lastFocal = d.localFocalPoint;
                  final factor = d.scale / _lastScale;
                  _lastScale = d.scale;
                  if (widget.mode == CanvasMode.pose) {
                    widget.onPoseChange?.call(
                      2 * delta.dx / w,
                      2 * delta.dy / h,
                      factor,
                    );
                  } else {
                    widget.onTitleMove?.call(
                      2 * delta.dx / w,
                      2 * delta.dy / h,
                    );
                  }
                },
                onScaleEnd: (_) => widget.onGestureEnd?.call(),
                child: CustomPaint(
                  painter: _GuidePainter(
                    mode: widget.mode,
                    title: widget.title,
                  ),
                ),
              ),
            if (widget.hint != null)
              Positioned(
                left: 0,
                right: 0,
                top: 6,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        widget.hint!,
                        style: const TextStyle(fontSize: 11, color: pikoText),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _crop(double w, double h) {
    final t = widget.crop ?? const ClipTransform();
    final rect = Rect.fromLTRB(
      t.left * w,
      t.top * h,
      w - t.right * w,
      h - t.bottom * h,
    );
    Widget handle(CropEdge edge, Rect area) => Positioned.fromRect(
      rect: area,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) {
          _edge = edge;
          widget.onGestureStart?.call();
        },
        onPanUpdate: (d) {
          final delta = switch (edge) {
            CropEdge.left => d.delta.dx / w,
            CropEdge.right => -d.delta.dx / w,
            CropEdge.top => d.delta.dy / h,
            CropEdge.bottom => -d.delta.dy / h,
          };
          widget.onCropEdge?.call(edge, delta);
        },
        onPanEnd: (_) {
          _edge = null;
          widget.onGestureEnd?.call();
        },
        child: Center(
          child: Container(
            width: edge == CropEdge.left || edge == CropEdge.right ? 6 : 32,
            height: edge == CropEdge.left || edge == CropEdge.right ? 32 : 6,
            decoration: BoxDecoration(
              color: pikoLime,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    );
    const grab = 44.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _CropPainter(rect, active: _edge != null),
          ),
        ),
        handle(
          CropEdge.left,
          Rect.fromLTWH(
            rect.left - grab / 2,
            rect.center.dy - grab,
            grab,
            grab * 2,
          ),
        ),
        handle(
          CropEdge.right,
          Rect.fromLTWH(
            rect.right - grab / 2,
            rect.center.dy - grab,
            grab,
            grab * 2,
          ),
        ),
        handle(
          CropEdge.top,
          Rect.fromLTWH(
            rect.center.dx - grab,
            rect.top - grab / 2,
            grab * 2,
            grab,
          ),
        ),
        handle(
          CropEdge.bottom,
          Rect.fromLTWH(
            rect.center.dx - grab,
            rect.bottom - grab / 2,
            grab * 2,
            grab,
          ),
        ),
      ],
    );
  }
}

/// The title's box in pixels on a canvas of [size], estimated from its size, letters and curve (the
/// renderer measures the real text). The guide draws it, and tracking uses it to place the text. On a
/// drawn path it is the path's box plus half the text's height all round (TitlePath.kt), the text
/// shrunk as the renderer does when the path is shorter than it.
(double, double) titleGuideBox(ClipTitle title, Size size) {
  final scale = size.height / 1920;
  final lines = title.text.split('\n');
  // Letters drawn bigger or smaller on their own count for their size.
  var longest = 1.0, at = 0;
  for (final l in lines) {
    var len = 0.0;
    for (var i = 0; i < l.length; i++) {
      len += runAt(title.runs, at + i).scale;
    }
    longest = max(longest, len);
    at += l.length + 1;
  }
  final straightW = min(size.width * .94, longest * title.size * .55 * scale + 28);
  final straightH = lines.length * title.size * 1.25 * scale + 16;
  final path = title.look.path;
  if (path != null) {
    final line = titlePathCurve(path, size.width, size.height);
    final k = min(1.0, polylineLength(line) / max(1.0, straightW));
    final (l, t, r, b) = polylineBounds(line);
    final pad = straightH * k / 2 + 2;
    return (r - l + 2 * pad, b - t + 2 * pad);
  }
  final (bw, bh) = titleBoxSize(straightW, straightH, title.look.curve);
  return (max(bw, 56.0), max(bh, 34.0));
}

class _GuidePainter extends CustomPainter {
  _GuidePainter({required this.mode, this.title});
  final CanvasMode mode;
  final ClipTitle? title;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = pikoLime
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    if (mode == CanvasMode.title && title != null) {
      // Approximate the title box from its size and text length.
      final (w, h) = titleGuideBox(title!, size);
      // Like the renderer: the text's own point (x, y) of its box sits at (x, y) * 0.9 of the frame.
      final c = Offset(
        size.width / 2 + title!.x * .9 * size.width / 2 - title!.x * w / 2,
        size.height / 2 + title!.y * .9 * size.height / 2 - title!.y * h / 2,
      );
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: w, height: h),
        const Radius.circular(6),
      );
      canvas.drawRRect(r, line);
      final path = title!.look.path;
      if (path != null) {
        // The path the text runs along, moved with the box (its middle is the box's middle).
        final curve = titlePathCurve(path, size.width, size.height);
        final (l, t, rr, b) = polylineBounds(curve);
        final shift = c - Offset((l + rr) / 2, (t + b) / 2);
        final drawn = Path();
        for (var i = 0; i < curve.length; i++) {
          final p = Offset(curve[i].$1, curve[i].$2) + shift;
          i == 0 ? drawn.moveTo(p.dx, p.dy) : drawn.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(
          drawn,
          Paint()
            ..color = pikoLime.withValues(alpha: .7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      for (final p in [
        r.outerRect.topLeft,
        r.outerRect.topRight,
        r.outerRect.bottomLeft,
        r.outerRect.bottomRight,
      ]) {
        canvas.drawCircle(p, 4, Paint()..color = pikoLime);
      }
    } else if (mode == CanvasMode.pose) {
      final p = Paint()
        ..color = Colors.white24
        ..strokeWidth = 1;
      canvas
        ..drawLine(
          Offset(size.width / 2, 0),
          Offset(size.width / 2, size.height),
          p,
        )
        ..drawLine(
          Offset(0, size.height / 2),
          Offset(size.width, size.height / 2),
          p,
        );
      canvas.drawRect(Offset.zero & size, line);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.mode != mode || old.title != title;
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.rect, {required this.active});
  final Rect rect;
  final bool active;
  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()..color = Colors.black.withValues(alpha: .6);
    canvas
      ..drawRect(Rect.fromLTRB(0, 0, size.width, rect.top), shade)
      ..drawRect(Rect.fromLTRB(0, rect.bottom, size.width, size.height), shade)
      ..drawRect(Rect.fromLTRB(0, rect.top, rect.left, rect.bottom), shade)
      ..drawRect(
        Rect.fromLTRB(rect.right, rect.top, size.width, rect.bottom),
        shade,
      );
    final line = Paint()
      ..color = pikoLime
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(rect, line);
    final grid = Paint()
      ..color = Colors.white38
      ..strokeWidth = .8;
    for (var i = 1; i < 3; i++) {
      canvas
        ..drawLine(
          Offset(rect.left + rect.width * i / 3, rect.top),
          Offset(rect.left + rect.width * i / 3, rect.bottom),
          grid,
        )
        ..drawLine(
          Offset(rect.left, rect.top + rect.height * i / 3),
          Offset(rect.right, rect.top + rect.height * i / 3),
          grid,
        );
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.rect != rect || old.active != active;
}
