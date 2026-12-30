import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../media/waveforms.dart';

class AudioWaveform extends StatelessWidget {
  const AudioWaveform({
    super.key,
    required this.entry,
    required this.sourceInMs,
    required this.durationMs,
    required this.color,
    this.visibleFrom = 0,
    this.visibleTo,
  });
  final WaveformEntry? entry;
  final int sourceInMs, durationMs;
  final Color color;
  final double visibleFrom;
  final double? visibleTo;
  @override
  Widget build(BuildContext context) {
    final data = entry?.data;
    if (data == null) {
      return Center(
        child: Text(
          entry?.unavailable == true
              ? 'Waveform unavailable'
              : 'Preparing waveform',
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: TextStyle(fontSize: 8, color: color.withValues(alpha: .65)),
        ),
      );
    }
    return Semantics(
      label: 'Source audio waveform',
      child: RepaintBoundary(
        child: CustomPaint(
          painter: AudioWaveformPainter(
            data,
            sourceInMs,
            durationMs,
            color,
            visibleFrom: visibleFrom,
            visibleTo: visibleTo,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class AudioWaveformPainter extends CustomPainter {
  AudioWaveformPainter(
    this.data,
    this.sourceInMs,
    this.durationMs,
    this.color, {
    this.visibleFrom = 0,
    this.visibleTo,
  });
  final WaveformData data;
  final int sourceInMs, durationMs;
  final Color color;
  final double visibleFrom;
  final double? visibleTo;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final middle = size.height / 2;
    canvas.drawLine(
      Offset(0, middle),
      Offset(size.width, middle),
      Paint()..color = color.withValues(alpha: .2),
    );
    final paint = Paint()..color = color;
    final bars = max(1, (size.width / 3).floor());
    final first = (max(0, visibleFrom) / size.width * bars).floor().clamp(
      0,
      bars,
    );
    final last = (min(size.width, visibleTo ?? size.width) / size.width * bars)
        .ceil()
        .clamp(0, bars);
    final normalization = max(.05, data.maximum);
    for (var i = first; i < last; i++) {
      final from = sourceInMs * 1000 + (durationMs * 1000 * i / bars).floor();
      final to =
          sourceInMs * 1000 + (durationMs * 1000 * (i + 1) / bars).ceil();
      final peak = data.peakBetween(from, to) / normalization;
      if (peak <= 0) continue;
      final half = max(.5, peak * (middle - 1));
      final x = size.width * i / bars;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            x,
            middle - half,
            max(1, size.width / bars - 1),
            half * 2,
          ),
          const Radius.circular(.7),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(AudioWaveformPainter old) =>
      !identical(old.data, data) ||
      old.sourceInMs != sourceInMs ||
      old.durationMs != durationMs ||
      old.color != color ||
      old.visibleFrom != visibleFrom ||
      old.visibleTo != visibleTo;
}
