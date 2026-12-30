import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../domain/scopes.dart';
import 'kit.dart';
import 'theme.dart';

/// Waveform, RGB parade, vectorscope and histogram of the preview, refreshed while the panel is open.
class ScopesView extends StatefulWidget {
  const ScopesView({
    super.key,
    required this.read,
    this.interval = const Duration(milliseconds: 250),
  });
  final Future<ScopeData?> Function() read;
  final Duration interval;
  @override
  State<ScopesView> createState() => _ScopesViewState();
}

class _ScopesViewState extends State<ScopesView> {
  ScopeKind _kind = ScopeKind.waveform;
  ScopeData? _data;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tick();
    _timer = Timer.periodic(widget.interval, (_) => _tick());
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final next = await widget.read();
      if (mounted && next != null && next.seq != _data?.seq) {
        setState(() => _data = next);
      }
    } catch (_) {
      // Scopes are optional; keep the last frame.
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final k in ScopeKind.values)
              PickChip(
                label: k.label,
                selected: _kind == k,
                onTap: () => setState(() => _kind = k),
              ),
          ],
        ),
        const SizedBox(height: sp8),
        SizedBox(
          height: 150,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF0B0C0E),
              borderRadius: BorderRadius.circular(8),
            ),
            child: _data == null
                ? const Center(
                    child: Text(
                      'Play or scrub the preview to read it.',
                      style: TextStyle(color: pikoMuted, fontSize: 12),
                    ),
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CustomPaint(
                      painter: ScopePainter(_data!, _kind),
                      size: Size.infinite,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class ScopePainter extends CustomPainter {
  ScopePainter(this.data, this.kind);
  final ScopeData data;
  final ScopeKind kind;

  static const _red = Color(0xFFFF5A5A),
      _green = Color(0xFF5AE67A),
      _blue = Color(0xFF5A9BFF);

  @override
  void paint(Canvas canvas, Size size) {
    switch (kind) {
      case ScopeKind.waveform:
        _plane(
          canvas,
          size,
          data.wave,
          data.waveCols,
          data.waveRows,
          const Color(0xFFE8E8E8),
          Rect.fromLTWH(0, 0, size.width, size.height),
        );
        _levelLines(canvas, size, Rect.fromLTWH(0, 0, size.width, size.height));
      case ScopeKind.parade:
        final w = size.width / 3;
        final plane = data.paradeCols * data.waveRows;
        for (var c = 0; c < 3; c++) {
          final rect = Rect.fromLTWH(c * w, 0, w - 2, size.height);
          _plane(
            canvas,
            size,
            Uint8List.sublistView(data.parade, c * plane, (c + 1) * plane),
            data.paradeCols,
            data.waveRows,
            [_red, _green, _blue][c],
            rect,
          );
          _levelLines(canvas, size, rect);
        }
      case ScopeKind.vectorscope:
        _vector(canvas, size);
      case ScopeKind.histogram:
        _histogram(canvas, size);
    }
  }

  void _plane(
    Canvas canvas,
    Size size,
    List<int> v,
    int cols,
    int rows,
    Color tint,
    Rect rect,
  ) {
    final cw = rect.width / cols, ch = rect.height / rows;
    final paint = Paint();
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        final a = v[y * cols + x];
        if (a == 0) continue;
        paint.color = tint.withValues(alpha: a / 255 * .95);
        canvas.drawRect(
          Rect.fromLTWH(
            rect.left + x * cw,
            rect.top + y * ch,
            cw + .5,
            ch + .5,
          ),
          paint,
        );
      }
    }
  }

  void _levelLines(Canvas canvas, Size size, Rect rect) {
    final line = Paint()
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = 1;
    for (final f in [0.0, .25, .5, .75, 1.0]) {
      final y = rect.top + rect.height * (1 - f);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), line);
    }
  }

  void _vector(Canvas canvas, Size size) {
    final side = min(size.width, size.height);
    final left = (size.width - side) / 2;
    final n = data.vectorSize;
    final cell = side / n;
    final paint = Paint();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final a = data.vector[y * n + x];
        if (a == 0) continue;
        paint.color = const Color(0xFFD9F27A).withValues(alpha: a / 255);
        canvas.drawRect(
          Rect.fromLTWH(left + x * cell, y * cell, cell + .5, cell + .5),
          paint,
        );
      }
    }
    final centre = Offset(left + side / 2, side / 2);
    final ring = Paint()
      ..color = const Color(0x44FFFFFF)
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(centre, side * .5, ring);
    canvas.drawCircle(centre, side * .25, ring);
    canvas.drawLine(
      Offset(left, centre.dy),
      Offset(left + side, centre.dy),
      ring,
    );
    canvas.drawLine(Offset(centre.dx, 0), Offset(centre.dx, side), ring);
    // Skin-tone line: about 123 degrees counter-clockwise from +Cb (the I-line of a vectorscope).
    final a = 123 * pi / 180;
    canvas.drawLine(
      centre,
      centre + Offset(cos(a), -sin(a)) * (side * .46),
      Paint()
        ..color = const Color(0x99FFB070)
        ..strokeWidth = 1.2,
    );
  }

  void _histogram(Canvas canvas, Size size) {
    final n = data.histBins;
    final bw = size.width / n;
    final colors = [const Color(0xFFE8E8E8), _red, _green, _blue];
    for (var c = 3; c >= 0; c--) {
      final p = Paint()
        ..color = colors[c].withValues(alpha: c == 0 ? .55 : .45);
      for (var i = 0; i < n; i++) {
        final v = data.hist[c * n + i] / 255;
        if (v == 0) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            i * bw,
            size.height * (1 - v),
            bw + .5,
            size.height * v,
          ),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(ScopePainter old) =>
      old.data.seq != data.seq || old.kind != kind;
}
