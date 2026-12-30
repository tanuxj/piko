import 'dart:math';

import '../media/waveforms.dart';

/// Beats found in a piece of music, as milliseconds from the start of the file.
class BeatGrid {
  const BeatGrid({
    required this.bpm,
    required this.beatsMs,
    required this.confidence,
  });
  final double bpm;
  final List<int> beatsMs;

  /// 0..1: how regular the pulse is. Below ~0.25 the music has no clear beat.
  final double confidence;
  bool get usable => beatsMs.length >= 4 && confidence >= .25;

  /// The beat closest to [ms], or null with no beats.
  int? nearest(int ms) {
    if (beatsMs.isEmpty) return null;
    var best = beatsMs.first;
    for (final b in beatsMs) {
      if ((b - ms).abs() < (best - ms).abs()) best = b;
    }
    return best;
  }

  /// Same grid with the music moved later (positive) or earlier on the timeline.
  BeatGrid shifted(int offsetMs) => BeatGrid(
    bpm: bpm,
    beatsMs: [for (final b in beatsMs) b + offsetMs],
    confidence: confidence,
  );

  /// Nudge every beat by [deltaMs]: manual correction for a grid that is a hair off.
  BeatGrid nudged(int deltaMs) => shifted(deltaMs);
}

class BeatDetector {
  static const minBpm = 60.0, maxBpm = 180.0;

  /// Estimates tempo and beat positions from loudness peaks (the app's own
  /// waveform extraction), so no extra native audio code is needed.
  ///
  /// Onset strength is the rise in loudness between neighbouring bins. The
  /// tempo is the lag (within [minBpm]..[maxBpm]) at which that signal best
  /// repeats; beats are then placed on that period at the phase that lines up
  /// with the strongest onsets.
  static BeatGrid detect(WaveformData wave) {
    final binMs = wave.binUs / 1000;
    final n = wave.peaks.length;
    if (n < 40 || binMs <= 0) {
      return const BeatGrid(bpm: 0, beatsMs: [], confidence: 0);
    }
    final onset = List<double>.filled(n, 0);
    for (var i = 1; i < n; i++) {
      onset[i] = max(0, wave.peaks[i] - wave.peaks[i - 1]);
    }
    final mean = onset.fold(0.0, (a, b) => a + b) / n;
    final energy = onset.fold(0.0, (a, b) => a + (b - mean) * (b - mean));
    if (energy < 1e-9) {
      return const BeatGrid(bpm: 0, beatsMs: [], confidence: 0);
    }
    final minLag = max(1, (60000 / maxBpm / binMs).round());
    final maxLag = min(n ~/ 2, (60000 / minBpm / binMs).round());
    if (maxLag <= minLag) {
      return const BeatGrid(bpm: 0, beatsMs: [], confidence: 0);
    }
    var bestLag = minLag;
    var bestScore = double.negativeInfinity;
    for (var lag = minLag; lag <= maxLag; lag++) {
      var sum = 0.0;
      for (var i = lag; i < n; i++) {
        sum += (onset[i] - mean) * (onset[i - lag] - mean);
      }
      final score = sum / energy;
      if (score > bestScore) {
        bestScore = score;
        bestLag = lag;
      }
    }
    // A pulse also repeats at every multiple of its period, so the best lag can
    // be 2x the real one. Walk down to the shortest lag that is still strong.
    double scoreAt(int lag) {
      var sum = 0.0;
      for (var i = lag; i < n; i++) {
        sum += (onset[i] - mean) * (onset[i - lag] - mean);
      }
      return sum / energy;
    }

    while (bestLag ~/ 2 >= minLag) {
      final half = bestLag ~/ 2;
      var candidate = half;
      var candidateScore = scoreAt(half);
      for (final l in [half - 1, half + 1]) {
        if (l >= minLag && scoreAt(l) > candidateScore) {
          candidate = l;
          candidateScore = scoreAt(l);
        }
      }
      if (candidateScore >= .6 * bestScore && candidateScore > 0) {
        bestLag = candidate;
        bestScore = max(bestScore, candidateScore);
      } else {
        break;
      }
    }
    // Real tempos are not a whole number of bins: refine the period in small
    // fractional steps, scoring each (period, phase) by the onset energy under it.
    var bestPeriodBins = bestLag.toDouble();
    var bestPhase = 0.0;
    var bestHit = -1.0;
    for (var p = bestLag - 1.0; p <= bestLag + 1.0; p += .05) {
      if (p < minLag) continue;
      for (var phase = 0.0; phase < p; phase += 1) {
        var hit = 0.0;
        for (var t = phase; t < n; t += p) {
          final i = t.round();
          if (i < n) hit += onset[i];
        }
        if (hit > bestHit) {
          bestHit = hit;
          bestPhase = phase;
          bestPeriodBins = p;
        }
      }
    }
    final period = bestPeriodBins * binMs;
    final beats = <int>[];
    for (var t = bestPhase * binMs; t < n * binMs; t += period) {
      beats.add(t.round());
    }
    return BeatGrid(
      bpm: double.parse((60000 / period).toStringAsFixed(1)),
      beatsMs: beats,
      confidence: bestScore.clamp(0.0, 1.0),
    );
  }
}

/// Moves cut points onto beats while keeping the total length.
class BeatSync {
  /// Given cumulative cut times ([cuts], ms, ascending, excluding 0 and the
  /// end), returns the same number of cuts moved to the nearest beat within
  /// [toleranceMs], never closer than [minGapMs] to a neighbour, and never
  /// reordered. Cuts with no beat in range stay where they are.
  static List<int> snapCuts(
    List<int> cuts,
    BeatGrid grid, {
    required int totalMs,
    int toleranceMs = 350,
    int minGapMs = 400,
  }) {
    if (!grid.usable) return List.of(cuts);
    final out = <int>[];
    var previous = 0;
    for (var i = 0; i < cuts.length; i++) {
      final beat = grid.nearest(cuts[i]);
      var target = beat != null && (beat - cuts[i]).abs() <= toleranceMs
          ? beat
          : cuts[i];
      final next = i + 1 < cuts.length ? cuts[i + 1] : totalMs;
      target = target
          .clamp(previous + minGapMs, max(previous + minGapMs, next - minGapMs))
          .toInt();
      out.add(target);
      previous = target;
    }
    return out;
  }
}
