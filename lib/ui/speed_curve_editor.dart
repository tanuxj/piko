import 'dart:math';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

/// A graph of a clip's speed curve: footage time across, speed up the side (a log scale, so 0.5x and 2x
/// sit the same distance from 1x). Drag a point to change it, tap empty space to add one.
/// Changes are shown live while dragging and handed to [onChanged] once the finger lifts.
class SpeedCurveEditor extends StatefulWidget {
  const SpeedCurveEditor({
    super.key,
    required this.clip,
    required this.onChanged,
    this.playheadSourceMs,
  });

  /// A clip that has a speed curve.
  final TimelineClip clip;
  final int? playheadSourceMs;
  final ValueChanged<SpeedCurve> onChanged;

  @override
  State<SpeedCurveEditor> createState() => _SpeedCurveEditorState();
}

class _SpeedCurveEditorState extends State<SpeedCurveEditor> {
  static const _height = 176.0;
  static const _pad = EdgeInsets.fromLTRB(34, 12, 14, 14);
  static const _grab = 30.0;
  static const _guides = [.25, .5, 1.0, 2.0, 4.0];

  SpeedCurve? _draft;
  int? _selected;
  int? _dragging;

  SpeedCurve get _curve => _draft ?? widget.clip.speedCurve!;

  @override
  void didUpdateWidget(SpeedCurveEditor old) {
    super.didUpdateWidget(old);
    if (_dragging == null && widget.clip.speedCurve != old.clip.speedCurve) {
      _draft = null;
    }
    final count = _curve.points.length;
    if (_selected != null && _selected! >= count) _selected = count - 1;
  }

  // ---- coordinates -------------------------------------------------------

  double _plotWidth(double width) => width - _pad.left - _pad.right;
  double get _plotHeight => _height - _pad.top - _pad.bottom;

  double _xOfMs(num ms, double width) {
    final span = widget.clip.sourceOutMs - widget.clip.sourceInMs;
    return _pad.left + (ms - widget.clip.sourceInMs) / span * _plotWidth(width);
  }

  int _msOfX(double x, double width) {
    final span = widget.clip.sourceOutMs - widget.clip.sourceInMs;
    return (widget.clip.sourceInMs + (x - _pad.left) / _plotWidth(width) * span)
        .round();
  }

  static final _logRange = log(SpeedCurve.maxSpeed / SpeedCurve.minSpeed);

  double _yOfSpeed(double speed) =>
      _pad.top +
      _plotHeight * (1 - log(speed / SpeedCurve.minSpeed) / _logRange);

  double _speedOfY(double y) {
    final t = 1 - (y - _pad.top) / _plotHeight;
    final speed = SpeedCurve.minSpeed * exp(t.clamp(0.0, 1.0) * _logRange);
    // A pull towards 1x, the speed people most often want to return to.
    if ((_yOfSpeed(1) - y).abs() < 7) return 1;
    return (speed * 100).roundToDouble() / 100;
  }

  bool _visible(SpeedPoint p) =>
      p.ms >= widget.clip.sourceInMs && p.ms <= widget.clip.sourceOutMs;

  int? _hit(Offset at, double width) {
    int? best;
    var bestDistance = _grab;
    final points = _curve.points;
    for (var i = 0; i < points.length; i++) {
      if (!_visible(points[i])) continue;
      final d =
          (Offset(_xOfMs(points[i].ms, width), _yOfSpeed(points[i].speed)) - at)
              .distance;
      if (d <= bestDistance) {
        best = i;
        bestDistance = d;
      }
    }
    return best;
  }

  // ---- gestures ----------------------------------------------------------

  void _start(Offset at, double width) {
    final hit = _hit(at, width);
    if (hit == null) return;
    setState(() {
      _selected = hit;
      _dragging = hit;
    });
  }

  void _move(Offset at, double width) {
    final index = _dragging;
    if (index == null) return;
    setState(() {
      _draft = _curve.movePoint(
        index,
        ms: _msOfX(at.dx, width),
        speed: _speedOfY(at.dy),
      );
    });
  }

  void _end() {
    if (_dragging == null) return;
    final draft = _draft;
    setState(() => _dragging = null);
    if (draft != null && draft != widget.clip.speedCurve) {
      widget.onChanged(draft);
    }
  }

  void _tap(Offset at, double width) {
    final hit = _hit(at, width);
    if (hit != null) {
      setState(() => _selected = hit);
      return;
    }
    final ms = _msOfX(at.dx, width);
    if (ms < widget.clip.sourceInMs || ms > widget.clip.sourceOutMs) return;
    final next = _curve.addPoint(ms, speed: _speedOfY(at.dy));
    if (next == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Too close to another point, or the curve is full.'),
        ),
      );
      return;
    }
    setState(() {
      _draft = next;
      _selected = next.points.indexWhere((p) => p.ms == ms);
    });
    widget.onChanged(next);
  }

  void _removeSelected() {
    final index = _selected;
    if (index == null) return;
    final next = _curve.removePoint(index);
    if (next == null) return;
    setState(() {
      _draft = next;
      _selected = null;
    });
    widget.onChanged(next);
  }

  void _setSmooth(bool smooth) {
    final next = _curve.withSmooth(smooth);
    setState(() => _draft = next);
    widget.onChanged(next);
  }

  // ---- build -------------------------------------------------------------

  String _seconds(int ms) => '${(ms / 1000).toStringAsFixed(2)} s';

  @override
  Widget build(BuildContext context) {
    final curve = _curve;
    final clip = widget.clip.copyWith(speedCurve: curve);
    final selected = _selected != null && _selected! < curve.points.length
        ? curve.points[_selected!]
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Pick the point under the finger where it went down, not where the drag slop was passed.
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (d) => _tap(d.localPosition, width),
              onPanStart: (d) => _start(d.localPosition, width),
              onPanUpdate: (d) => _move(d.localPosition, width),
              onPanEnd: (_) => _end(),
              onPanCancel: _end,
              child: SizedBox(
                key: const ValueKey('speed-curve-graph'),
                height: _height,
                width: width,
                child: CustomPaint(
                  painter: _CurvePainter(
                    curve: curve,
                    clip: widget.clip,
                    selected: _selected,
                    playheadMs: widget.playheadSourceMs,
                    xOf: (ms) => _xOfMs(ms, width),
                    yOf: _yOfSpeed,
                    guides: _guides,
                    plot: Rect.fromLTRB(
                      _pad.left,
                      _pad.top,
                      width - _pad.right,
                      _height - _pad.bottom,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              selected == null
                  ? 'Tap the graph to add a point'
                  : '${selected.speed.toStringAsFixed(2)}× at ${_seconds(selected.ms - widget.clip.sourceInMs)} into the footage',
              key: const ValueKey('speed-curve-readout'),
              style: const TextStyle(fontSize: 12, color: pikoMuted),
            ),
            if (selected != null && curve.points.length > 1)
              TextButton.icon(
                key: const ValueKey('speed-curve-delete'),
                onPressed: _removeSelected,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete point'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              key: const ValueKey('speed-curve-smooth'),
              label: const Text('Smooth'),
              selected: curve.smooth,
              onSelected: (_) => _setSmooth(true),
            ),
            ChoiceChip(
              key: const ValueKey('speed-curve-straight'),
              label: const Text('Straight'),
              selected: !curve.smooth,
              onSelected: (_) => _setSmooth(false),
            ),
            Text(
              '${_seconds(widget.clip.durationMs)} → ${_seconds(clip.durationMs)}',
              key: const ValueKey('speed-curve-length'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: pikoLime,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.curve,
    required this.clip,
    required this.selected,
    required this.playheadMs,
    required this.xOf,
    required this.yOf,
    required this.guides,
    required this.plot,
  });

  final SpeedCurve curve;
  final TimelineClip clip;
  final int? selected;
  final int? playheadMs;
  final double Function(num ms) xOf;
  final double Function(double speed) yOf;
  final List<double> guides;
  final Rect plot;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()
      ..color = pikoMuted.withValues(alpha: .25)
      ..strokeWidth = 1;
    final one = Paint()
      ..color = pikoMuted.withValues(alpha: .6)
      ..strokeWidth = 1.2;
    for (final g in guides) {
      final y = yOf(g);
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        g == 1 ? one : guide,
      );
      final label = TextPainter(
        text: TextSpan(
          text: g == g.roundToDouble() ? '${g.round()}×' : '$g×',
          style: const TextStyle(fontSize: 10, color: pikoMuted),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(plot.left - label.width - 4, y - label.height / 2),
      );
    }

    // The curve, sampled across the clip's footage.
    final path = Path();
    final step = max(2.0, plot.width / 160);
    var first = true;
    for (var x = plot.left; x <= plot.right + .01; x += step) {
      final ms =
          clip.sourceInMs +
          (x - plot.left) / plot.width * (clip.sourceOutMs - clip.sourceInMs);
      final y = yOf(curve.at(ms));
      if (first) {
        path.moveTo(x, y);
        first = false;
      } else {
        path.lineTo(x, y);
      }
    }
    // Shade the area between the curve and 1x: above is faster, below is slower.
    final fill = Path.from(path)
      ..lineTo(plot.right, yOf(1))
      ..lineTo(plot.left, yOf(1))
      ..close();
    canvas.drawPath(fill, Paint()..color = pikoLime.withValues(alpha: .14));
    canvas.drawPath(
      path,
      Paint()
        ..color = pikoLime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );

    final head = playheadMs;
    if (head != null && head >= clip.sourceInMs && head <= clip.sourceOutMs) {
      final x = xOf(head);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = pikoText.withValues(alpha: .7)
          ..strokeWidth = 1.5,
      );
    }

    for (var i = 0; i < curve.points.length; i++) {
      final p = curve.points[i];
      if (p.ms < clip.sourceInMs || p.ms > clip.sourceOutMs) continue;
      final centre = Offset(xOf(p.ms), yOf(p.speed));
      final isSelected = i == selected;
      canvas.drawCircle(
        centre,
        isSelected ? 9 : 6.5,
        Paint()..color = isSelected ? pikoLime : pikoElevated,
      );
      canvas.drawCircle(
        centre,
        isSelected ? 9 : 6.5,
        Paint()
          ..color = pikoLime
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.curve != curve ||
      old.selected != selected ||
      old.playheadMs != playheadMs ||
      old.clip.sourceInMs != clip.sourceInMs ||
      old.clip.sourceOutMs != clip.sourceOutMs;
}
