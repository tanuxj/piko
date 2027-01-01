import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/keyframes.dart';
import 'theme.dart';

/// The value range the graph shows for [prop]: the curve and its keys with some air around them,
/// never narrower than a small slice of the property's own range. Pure so it can be tested.
({double lo, double hi}) keyGraphView(
  ClipAnim anim,
  AnimProp prop,
  double fallback,
  int inMs,
  int outMs,
) {
  var lo = fallback, hi = fallback;
  void take(double v) {
    lo = min(lo, v);
    hi = max(hi, v);
  }

  for (final k in anim.keys(prop.id)) {
    take(k.value);
  }
  if (anim.animated(prop.id)) {
    for (var i = 0; i <= 48; i++) {
      take(anim.valueAt(prop.id, inMs + (outMs - inMs) * i / 48, fallback));
    }
  }
  final minSpan = (prop.max - prop.min) * .12;
  var span = hi - lo;
  if (span < minSpan) {
    final mid = (lo + hi) / 2;
    lo = mid - minSpan / 2;
    hi = mid + minSpan / 2;
    span = minSpan;
  }
  final pad = span * .14;
  return (lo: lo - pad, hi: hi + pad);
}

/// A value-over-time graph of one animated property, like a curve editor. Drag a point to change
/// its time and value together, drag the Bézier handles of the selected key to shape the ease,
/// tap to select a point or to move the playhead, press and hold to add a point on the curve.
/// Another animated property, drawn faintly behind the one being edited so timings can be
/// lined up. Each is scaled to its own values, so properties in different units share one graph.
class KeyGhost {
  const KeyGhost(this.prop, this.fallback, this.color);
  final AnimProp prop;
  final double fallback;
  final Color color;

  @override
  bool operator ==(Object other) =>
      other is KeyGhost &&
      other.prop.id == prop.id &&
      other.fallback == fallback &&
      other.color == color;

  @override
  int get hashCode => Object.hash(prop.id, fallback, color);
}

/// Colours for [KeyGhost] curves, picked in order.
const keyGhostColors = [
  Color(0xFF4FC3F7),
  Color(0xFFF06292),
  Color(0xFFFFB74D),
  Color(0xFFBA68C8),
  Color(0xFF4DB6AC),
  Color(0xFFE57373),
];

/// The lowest and highest value [prop] reaches between [inMs] and [outMs], padded so a flat or
/// nearly flat curve sits in the middle rather than on an edge.
({double lo, double hi}) ghostRange(
  ClipAnim anim,
  AnimProp prop,
  double fallback,
  int inMs,
  int outMs, {
  int steps = 140,
}) {
  var lo = double.infinity, hi = double.negativeInfinity;
  final range = max(1, outMs - inMs);
  for (var i = 0; i <= steps; i++) {
    final v = anim.valueAt(prop.id, inMs + range * i / steps, fallback);
    lo = min(lo, v);
    hi = max(hi, v);
  }
  final span = hi - lo;
  final minSpan = (prop.max - prop.min) * .02;
  if (span < minSpan) {
    final mid = (lo + hi) / 2;
    return (lo: mid - minSpan * 5, hi: mid + minSpan * 5);
  }
  return (lo: lo - span * .12, hi: hi + span * .12);
}

class KeyGraph extends StatefulWidget {
  const KeyGraph({
    super.key,
    required this.anim,
    required this.prop,
    required this.fallback,
    required this.inMs,
    required this.outMs,
    required this.sourceMs,
    required this.selected,
    required this.format,
    required this.onSeek,
    required this.onSelect,
    required this.onMove,
    required this.onAdd,
    required this.onBezier,
    this.originMs,
    this.marked = const {},
    this.ghosts = const [],
  });
  final ClipAnim anim;
  final AnimProp prop;

  /// Other animated properties drawn faintly behind [prop].
  final List<KeyGhost> ghosts;

  /// Keys picked for a group edit (drawn like the selected key).
  final Set<int> marked;

  /// The value shown while the property has no keys.
  final double fallback;
  final int inMs, outMs, sourceMs;
  final int? selected;
  final String Function(double value) format;
  final ValueChanged<int> onSeek;
  final ValueChanged<int?> onSelect;
  final void Function(int index, int ms, double value) onMove;
  final void Function(int ms, double value) onAdd;
  final void Function(int index, List<double> handles) onBezier;

  /// Time shown as 0 in the labels. Defaults to [inMs]; a zoomed view passes the item's start so
  /// labels keep counting from it.
  final int? originMs;

  static const height = 176.0;
  @override
  State<KeyGraph> createState() => _KeyGraphState();
}

enum _Grab { none, key, handle1, handle2 }

class _GraphGrab extends EagerGestureRecognizer {
  bool Function(Offset global) shouldGrab = (_) => false;
  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (shouldGrab(event.position)) super.addAllowedPointer(event);
  }
}

class _KeyGraphState extends State<KeyGraph> {
  static const _l = 44.0, _r = 12.0, _t = 12.0, _b = 22.0, _reach = 28.0;

  _Grab _grab = _Grab.none;
  int _grabIndex = -1;
  ({double lo, double hi})? _frozen;
  int? _pointer;
  Offset? _down;
  bool _moved = false;
  Timer? _hold;

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  ({double lo, double hi}) get _view =>
      _frozen ??
      keyGraphView(
        widget.anim,
        widget.prop,
        widget.fallback,
        widget.inMs,
        widget.outMs,
      );

  Rect _plot(Size s) => Rect.fromLTRB(_l, _t, s.width - _r, s.height - _b);
  int get _range => max(1, widget.outMs - widget.inMs);

  double _x(Size s, int ms) {
    final p = _plot(s);
    return p.left + (ms - widget.inMs) / _range * p.width;
  }

  double _y(Size s, double v) {
    final p = _plot(s), view = _view;
    return p.bottom - (v - view.lo) / (view.hi - view.lo) * p.height;
  }

  int _ms(Size s, double x) {
    final p = _plot(s);
    return (widget.inMs + ((x - p.left) / p.width).clamp(0.0, 1.0) * _range)
        .round();
  }

  double _value(Size s, double y) {
    final p = _plot(s), view = _view;
    final v = view.lo + (p.bottom - y) / p.height * (view.hi - view.lo);
    return v.clamp(widget.prop.min, widget.prop.max).toDouble();
  }

  /// The handles of the selected key's custom curve, as points on the graph, or null.
  (Offset, Offset)? _handles(Size s) {
    final i = widget.selected;
    final keys = widget.anim.keys(widget.prop.id);
    if (i == null || i < 0 || i >= keys.length - 1) return null;
    final a = keys[i], b = keys[i + 1];
    if (a.interp != Interp.bezier) return null;
    final bz = a.bz ?? const <double>[.42, 0, .58, 1];
    Offset at(double fx, double fy) => Offset(
      _x(s, a.ms) + fx * (_x(s, b.ms) - _x(s, a.ms)),
      _y(s, a.value + fy * (b.value - a.value)),
    );
    return (at(bz[0], bz[1]), at(bz[2], bz[3]));
  }

  ({_Grab kind, int index}) _hit(Size s, Offset p) {
    final hs = _handles(s);
    if (hs != null) {
      final d1 = (hs.$1 - p).distance, d2 = (hs.$2 - p).distance;
      if (min(d1, d2) < _reach) {
        return (
          kind: d1 <= d2 ? _Grab.handle1 : _Grab.handle2,
          index: widget.selected!,
        );
      }
    }
    final keys = widget.anim.keys(widget.prop.id);
    var best = -1;
    var d = _reach;
    for (var i = 0; i < keys.length; i++) {
      // A zoomed view hides keys outside it; they cannot be grabbed.
      if (keys[i].ms < widget.inMs || keys[i].ms > widget.outMs) continue;
      final dd = (Offset(_x(s, keys[i].ms), _y(s, keys[i].value)) - p).distance;
      if (dd < d) {
        d = dd;
        best = i;
      }
    }
    return best < 0
        ? (kind: _Grab.none, index: -1)
        : (kind: _Grab.key, index: best);
  }

  Size get _size => (context.findRenderObject() as RenderBox).size;

  void _down0(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _down = e.localPosition;
    _moved = false;
    final s = _size;
    final hit = _hit(s, e.localPosition);
    _grab = hit.kind;
    _grabIndex = hit.index;
    if (_grab == _Grab.key) {
      _frozen = _view;
      widget.onSelect(_grabIndex);
      widget.onSeek(widget.anim.keys(widget.prop.id)[_grabIndex].ms);
    } else if (_grab != _Grab.none) {
      _frozen = _view;
    } else {
      _hold = Timer(const Duration(milliseconds: 500), () {
        if (_pointer == null || _moved || !mounted) return;
        final ms = _ms(s, _down!.dx);
        final v = widget.anim.valueAt(
          widget.prop.id,
          ms.toDouble(),
          widget.fallback,
        );
        widget.onAdd(ms, v.clamp(widget.prop.min, widget.prop.max).toDouble());
        _pointer = null;
      });
    }
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if (!_moved && (e.localPosition - _down!).distance > 10) {
      _moved = true;
      _hold?.cancel();
    }
    if (_grab == _Grab.none) return;
    final s = _size;
    final keys = widget.anim.keys(widget.prop.id);
    final i = _grabIndex;
    if (i < 0 || i >= keys.length) return;
    if (_grab == _Grab.key) {
      final lo = i == 0 ? widget.inMs : keys[i - 1].ms + 20;
      final hi = i == keys.length - 1 ? widget.outMs : keys[i + 1].ms - 20;
      final ms = _ms(s, e.localPosition.dx).clamp(lo, max(lo, hi)).toInt();
      final v = double.parse(_value(s, e.localPosition.dy).toStringAsFixed(3));
      widget.onMove(i, ms, v);
    } else {
      final a = keys[i], b = keys[i + 1];
      final bz = [
        ...(a.bz ?? const <double>[.42, 0, .58, 1]),
      ];
      final h = _grab == _Grab.handle1 ? 0 : 2;
      final dx = _x(s, b.ms) - _x(s, a.ms);
      if (dx > 1) {
        bz[h] = double.parse(
          ((e.localPosition.dx - _x(s, a.ms)) / dx)
              .clamp(0.0, 1.0)
              .toStringAsFixed(3),
        );
      }
      final dv = b.value - a.value;
      if (dv.abs() > 1e-9) {
        final view = _view;
        final value =
            view.lo +
            (_plot(s).bottom - e.localPosition.dy) /
                _plot(s).height *
                (view.hi - view.lo);
        bz[h + 1] = double.parse(
          ((value - a.value) / dv).clamp(-.4, 1.4).toStringAsFixed(3),
        );
      }
      widget.onBezier(i, bz);
    }
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _hold?.cancel();
    final wasGrab = _grab;
    final tap = e is PointerUpEvent && !_moved;
    _pointer = null;
    _grab = _Grab.none;
    if (wasGrab == _Grab.key && _moved) {
      final keys = widget.anim.keys(widget.prop.id);
      if (_grabIndex < keys.length) widget.onSeek(keys[_grabIndex].ms);
    }
    if (wasGrab != _Grab.none) {
      setState(() => _frozen = null);
    } else if (tap) {
      widget.onSelect(null);
      widget.onSeek(_ms(_size, e.localPosition.dx));
    }
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _GraphGrab: GestureRecognizerFactoryWithHandlers<_GraphGrab>(
          () => _GraphGrab(),
          (g) => g.shouldGrab = (global) {
            final box = context.findRenderObject() as RenderBox;
            return _hit(box.size, box.globalToLocal(global)).kind != _Grab.none;
          },
        ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down0,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: SizedBox(
          height: KeyGraph.height,
          width: double.infinity,
          child: CustomPaint(
            painter: _GraphPainter(
              anim: widget.anim,
              prop: widget.prop,
              fallback: widget.fallback,
              inMs: widget.inMs,
              outMs: widget.outMs,
              sourceMs: widget.sourceMs,
              selected: widget.selected,
              marked: widget.marked,
              view: _view,
              format: widget.format,
              originMs: widget.originMs ?? widget.inMs,
              ghosts: widget.ghosts,
            ),
          ),
        ),
      ),
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.anim,
    required this.prop,
    required this.fallback,
    required this.inMs,
    required this.outMs,
    required this.sourceMs,
    required this.selected,
    required this.view,
    required this.format,
    required this.originMs,
    this.marked = const {},
    this.ghosts = const [],
  });
  final Set<int> marked;
  final List<KeyGhost> ghosts;
  final int originMs;
  final ClipAnim anim;
  final AnimProp prop;
  final double fallback;
  final int inMs, outMs, sourceMs;
  final int? selected;
  final ({double lo, double hi}) view;
  final String Function(double) format;

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    Color color = pikoFaint,
    TextAlign align = TextAlign.left,
    double size = 10,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: color, fontSize: size),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align) {
      TextAlign.right => at.dx - tp.width,
      TextAlign.center => at.dx - tp.width / 2,
      _ => at.dx,
    };
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size s) {
    final plot = Rect.fromLTRB(
      _KeyGraphState._l,
      _KeyGraphState._t,
      s.width - _KeyGraphState._r,
      s.height - _KeyGraphState._b,
    );
    final range = max(1, outMs - inMs);
    double xOf(num ms) => plot.left + (ms - inMs) / range * plot.width;
    double yOf(double v) =>
        plot.bottom - (v - view.lo) / (view.hi - view.lo) * plot.height;

    canvas.drawRRect(
      RRect.fromRectAndRadius(plot, const Radius.circular(8)),
      Paint()..color = pikoElevated,
    );
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(plot, const Radius.circular(8)));

    final grid = Paint()
      ..color = pikoBorder
      ..strokeWidth = 1;
    // Value lines: four even divisions, labelled on the left.
    for (var i = 0; i <= 4; i++) {
      final v = view.lo + (view.hi - view.lo) * i / 4;
      final y = yOf(v);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
    }
    for (var i = 1; i < 4; i++) {
      final x = plot.left + plot.width * i / 4;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), grid);
    }
    // The property's resting value, dashed.
    if (fallback > view.lo && fallback < view.hi) {
      final y = yOf(fallback);
      for (var x = plot.left; x < plot.right; x += 10) {
        canvas.drawLine(
          Offset(x, y),
          Offset(min(x + 5, plot.right), y),
          Paint()
            ..color = pikoMuted
            ..strokeWidth = 1,
        );
      }
    }

    const steps = 140;
    // Other properties first, thin and faint, each on its own scale.
    for (final g in ghosts) {
      final gk = anim.keys(g.prop.id);
      if (gk.isEmpty) continue;
      final r = ghostRange(anim, g.prop, g.fallback, inMs, outMs);
      double gy(double v) =>
          plot.bottom - (v - r.lo) / (r.hi - r.lo) * plot.height;
      final ghost = Path();
      for (var i = 0; i <= steps; i++) {
        final ms = inMs + range * i / steps;
        final p = Offset(xOf(ms), gy(anim.valueAt(g.prop.id, ms, g.fallback)));
        i == 0 ? ghost.moveTo(p.dx, p.dy) : ghost.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        ghost,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round
          ..color = g.color.withValues(alpha: .6),
      );
      for (final k in gk) {
        if (k.ms < inMs || k.ms > outMs) continue;
        canvas.drawCircle(
          Offset(xOf(k.ms), gy(k.value)),
          3,
          Paint()..color = g.color.withValues(alpha: .8),
        );
      }
    }

    final keys = anim.keys(prop.id);
    // The curve itself, or a flat line while nothing is animated yet.
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final ms = inMs + range * i / steps;
      final p = Offset(xOf(ms), yOf(anim.valueAt(prop.id, ms, fallback)));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    final lime = keys.isEmpty ? pikoMuted : pikoLime;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = lime,
    );

    // Playhead.
    final px = xOf(sourceMs.clamp(inMs, outMs));
    canvas.drawLine(
      Offset(px, plot.top),
      Offset(px, plot.bottom),
      Paint()
        ..color = pikoText
        ..strokeWidth = 1.5,
    );
    final nowV = anim.valueAt(prop.id, sourceMs.toDouble(), fallback);
    canvas.drawCircle(Offset(px, yOf(nowV)), 4, Paint()..color = pikoText);

    // Bézier handles of the selected key.
    final sel = selected;
    if (sel != null && sel < keys.length - 1) {
      final a = keys[sel], b = keys[sel + 1];
      if (a.interp == Interp.bezier) {
        final bz = a.bz ?? const <double>[.42, 0, .58, 1];
        Offset at(double fx, double fy) => Offset(
          xOf(a.ms) + fx * (xOf(b.ms) - xOf(a.ms)),
          yOf(a.value + fy * (b.value - a.value)),
        );
        final pa = Offset(xOf(a.ms), yOf(a.value));
        final pb = Offset(xOf(b.ms), yOf(b.value));
        final h1 = at(bz[0], bz[1]), h2 = at(bz[2], bz[3]);
        final stem = Paint()
          ..color = pikoLime.withValues(alpha: .6)
          ..strokeWidth = 1.5;
        canvas.drawLine(pa, h1, stem);
        canvas.drawLine(pb, h2, stem);
        for (final h in [h1, h2]) {
          canvas.drawCircle(h, 8, Paint()..color = pikoBackground);
          canvas.drawCircle(
            h,
            8,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = pikoLime,
          );
        }
      }
    }
    canvas.restore();

    // Points sit above the clip so they stay visible at the edges.
    for (final (i, k) in keys.indexed) {
      if (k.ms < inMs || k.ms > outMs) continue;
      final c = Offset(xOf(k.ms), yOf(k.value));
      final isSel = i == sel || marked.contains(i);
      canvas.drawCircle(
        c,
        isSel ? 9 : 7,
        Paint()..color = isSel ? pikoLime : pikoText,
      );
      canvas.drawCircle(
        c,
        isSel ? 9 : 7,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = pikoBackground,
      );
      if (isSel) {
        final label = '${format(k.value)}  ${_secs(k.ms - originMs)}';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(
              color: pikoBackground,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final w = tp.width + 12;
        var x = (c.dx - w / 2).clamp(plot.left, plot.right - w).toDouble();
        final above = c.dy - 14 - 22 >= plot.top - 4;
        final y = above ? c.dy - 14 - 22 : c.dy + 14;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, w, 22),
          const Radius.circular(8),
        );
        canvas.drawRRect(rect, Paint()..color = pikoLime);
        tp.paint(canvas, Offset(x + 6, y + (22 - tp.height) / 2));
      }
    }

    for (var i = 0; i <= 4; i++) {
      final v = view.lo + (view.hi - view.lo) * i / 4;
      _text(
        canvas,
        format(v),
        Offset(plot.left - 6, yOf(v)),
        align: TextAlign.right,
      );
    }
    _text(canvas, _secs(inMs - originMs), Offset(plot.left, s.height - 8));
    _text(
      canvas,
      _secs(outMs - originMs),
      Offset(plot.right, s.height - 8),
      align: TextAlign.right,
    );
  }

  static String _secs(int ms) => '${(ms / 1000).toStringAsFixed(2)}s';

  @override
  bool shouldRepaint(_GraphPainter o) =>
      o.anim != anim ||
      o.prop != prop ||
      o.sourceMs != sourceMs ||
      o.selected != selected ||
      !setEquals(o.marked, marked) ||
      o.view != view ||
      o.fallback != fallback ||
      o.inMs != inMs ||
      o.outMs != outMs ||
      !listEquals(o.ghosts, ghosts);
}
