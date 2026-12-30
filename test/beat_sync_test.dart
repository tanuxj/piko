import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/beats.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/waveforms.dart';
import 'package:piko/templates/template_catalog.dart';
import 'package:piko/templates/template_engine.dart';

/// 10 ms bins with a short click every [periodMs], starting at [phaseMs].
WaveformData clicks(
  int totalMs,
  int periodMs, {
  int phaseMs = 0,
  double noise = .02,
}) {
  final bins = totalMs ~/ 10;
  return WaveformData(
    durationUs: totalMs * 1000,
    binUs: 10000,
    peaks: [
      for (var i = 0; i < bins; i++)
        (i * 10 - phaseMs) >= 0 && (i * 10 - phaseMs) % periodMs < 30
            ? .9
            : noise,
    ],
  );
}

void main() {
  group('BeatDetector', () {
    test('finds tempo and phase of a steady pulse', () {
      for (final bpm in [90, 120, 140]) {
        final period = (60000 / bpm).round();
        final grid = BeatDetector.detect(clicks(20000, period, phaseMs: 120));
        expect(grid.bpm, closeTo(bpm, 3), reason: '$bpm');
        expect(grid.usable, isTrue);
        expect(grid.beatsMs.first, closeTo(120, 25));
        expect((grid.beatsMs[3] - grid.beatsMs[2]), closeTo(period, 20));
      }
    });
    test('silence and flat noise have no usable beat', () {
      final flat = WaveformData(
        durationUs: 10000000,
        binUs: 10000,
        peaks: List.filled(1000, .3),
      );
      expect(BeatDetector.detect(flat).usable, isFalse);
      final tiny = WaveformData(
        durationUs: 100000,
        binUs: 10000,
        peaks: List.filled(10, .5),
      );
      expect(BeatDetector.detect(tiny).usable, isFalse);
    });
    test('shifting and nudging move every beat', () {
      final g = BeatDetector.detect(clicks(8000, 500));
      expect(g.shifted(1000).beatsMs.first, g.beatsMs.first + 1000);
      expect(g.nudged(-20).nearest(g.beatsMs[2]), g.beatsMs[2] - 20);
    });
  });

  group('BeatSync.snapCuts', () {
    final grid = BeatGrid(
      bpm: 120,
      beatsMs: [for (var t = 0; t < 20000; t += 500) t],
      confidence: 1,
    );
    test('moves cuts to near beats, keeps far ones, never reorders', () {
      final out = BeatSync.snapCuts(
        [1130, 2490, 3250],
        grid,
        totalMs: 6000,
        toleranceMs: 200,
      );
      expect(out, [1000, 2500, 3250]);
      expect(out, orderedEquals([...out]..sort()));
    });
    test('keeps a minimum gap and ignores an unusable grid', () {
      final out = BeatSync.snapCuts(
        [1010, 1060],
        grid,
        totalMs: 4000,
        minGapMs: 400,
      );
      expect(out[1] - out[0], greaterThanOrEqualTo(400));
      final none = BeatGrid(bpm: 0, beatsMs: const [], confidence: 0);
      expect(BeatSync.snapCuts([1130], none, totalMs: 4000), [1130]);
    });
  });

  group('syncCutsToBeats', () {
    MediaAsset video() => MediaAsset(
      id: 'a',
      name: 'a.mp4',
      path: '/x/a.mp4',
      durationMs: 60000,
      width: 1920,
      height: 1080,
    );
    EditorController controller(String templateId) {
      final def = templateCatalog.firstWhere((t) => t.id == templateId);
      final p = TemplateEngine.instantiate(
        def,
        TemplateEngine.distribute([video()], def.slotCount),
      );
      return EditorController(p, ProjectRepository(Directory.systemTemp));
    }

    test('lines cuts up with the beat and is one undo step', () {
      final c = controller('photo-dump'); // 12 slots of 1000 ms, no transitions
      final before = c.project.clips
          .map((x) => x.sourceOutMs - x.sourceInMs)
          .toList();
      // 124 BPM (484 ms): cuts at 1000, 2000.. are off-grid by up to ~240 ms.
      final grid = BeatGrid(
        bpm: 124,
        beatsMs: [for (var i = 0; i < 80; i++) (i * 484)],
        confidence: 1,
      );
      final moved = c.syncCutsToBeats(grid);
      expect(moved, greaterThan(0));
      final starts = [for (final x in c.project.clips) c.project.startOf(x.id)];
      for (final s in starts.skip(1)) {
        expect(grid.nearest(s), isNotNull);
        expect(
          (grid.nearest(s)! - s).abs(),
          lessThanOrEqualTo(1),
          reason: 'cut at $s',
        );
      }
      c.undo();
      expect(
        c.project.clips.map((x) => x.sourceOutMs - x.sourceInMs).toList(),
        before,
      );
    });

    test('works with dissolves and refuses speed-changed clips', () {
      final c = controller('cinematic-travel-film');
      final grid = BeatGrid(
        bpm: 72,
        beatsMs: [for (var i = 0; i < 40; i++) i * 833],
        confidence: 1,
      );
      expect(c.syncCutsToBeats(grid), greaterThanOrEqualTo(0));
      c.project.validate();
      final d = controller('photo-dump');
      d.updateSpeed(d.project.clips.first.id, ClipSpeed.twice);
      expect(d.syncCutsToBeats(grid), -1);
      expect(
        d.syncCutsToBeats(BeatGrid(bpm: 0, beatsMs: const [], confidence: 0)),
        0,
      );
    });
  });
}
