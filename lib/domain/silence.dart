import 'dart:math';

import '../media/waveforms.dart';

/// A span of a source clip, in source milliseconds.
class SourceRange {
  const SourceRange(this.startMs, this.endMs);
  final int startMs, endMs;
  int get durationMs => endMs - startMs;
  @override
  bool operator ==(Object other) =>
      other is SourceRange && other.startMs == startMs && other.endMs == endMs;
  @override
  int get hashCode => Object.hash(startMs, endMs);
  @override
  String toString() => '[$startMs,$endMs)';
}

/// Finds the spoken (loud) parts of a source range from its waveform peaks.
class SilenceFinder {
  static const minKeepMs = 100;

  /// Ranges to keep inside [sourceInMs, sourceOutMs).
  ///
  /// A bin is silent when its peak is below the dB threshold relative to full
  /// scale. Silences shorter than [minSilenceMs] stay; each kept range is
  /// widened by [paddingMs] so words are not clipped. Returns the whole range
  /// when nothing qualifies as removable silence.
  static List<SourceRange> keepRanges(
    WaveformData wave, {
    required int sourceInMs,
    required int sourceOutMs,
    double thresholdDb = -35,
    int minSilenceMs = 500,
    int paddingMs = 120,
  }) {
    if (sourceOutMs <= sourceInMs ||
        !thresholdDb.isFinite ||
        thresholdDb >= 0 ||
        minSilenceMs < 100 ||
        paddingMs < 0) {
      throw ArgumentError('Invalid silence settings.');
    }
    final limit = pow(10, thresholdDb / 20).toDouble();
    final binMs = max(1, wave.binUs ~/ 1000);
    // Loud runs, merged across short gaps.
    final loud = <SourceRange>[];
    int? runStart;
    var runEnd = sourceInMs;
    for (var t = sourceInMs; t < sourceOutMs; t += binMs) {
      final end = min(sourceOutMs, t + binMs);
      final isLoud = wave.peakBetween(t * 1000, end * 1000) >= limit;
      if (isLoud) {
        runStart ??= t;
        runEnd = end;
      } else if (runStart != null && t - runEnd >= minSilenceMs) {
        loud.add(SourceRange(runStart, runEnd));
        runStart = null;
      }
    }
    if (runStart != null) loud.add(SourceRange(runStart, runEnd));
    if (loud.isEmpty) return const [];
    // Pad, then merge anything the padding made touch.
    final padded = <SourceRange>[];
    for (final r in loud) {
      final s = max(sourceInMs, r.startMs - paddingMs);
      final e = min(sourceOutMs, r.endMs + paddingMs);
      if (padded.isNotEmpty && s <= padded.last.endMs) {
        padded[padded.length - 1] = SourceRange(
          padded.last.startMs,
          max(padded.last.endMs, e),
        );
      } else {
        padded.add(SourceRange(s, e));
      }
    }
    final kept = padded.where((r) => r.durationMs >= minKeepMs).toList();
    // Removing less than one minimum silence is not worth splitting a clip.
    final removed =
        (sourceOutMs - sourceInMs) -
        kept.fold<int>(0, (a, r) => a + r.durationMs);
    return removed < minSilenceMs
        ? [SourceRange(sourceInMs, sourceOutMs)]
        : kept;
  }
}
