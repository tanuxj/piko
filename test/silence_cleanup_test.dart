import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/silence.dart';
import 'package:piko/media/waveforms.dart';

import 'transitions_test.dart' show transitionProject;

/// 100 ms bins; [loud] is a list of [startMs, endMs) spans with peak 0.5.
WaveformData wave(int durationMs, List<List<int>> loud) {
  final bins = (durationMs + 99) ~/ 100;
  return WaveformData(
    durationUs: durationMs * 1000,
    binUs: 100000,
    peaks: [
      for (var i = 0; i < bins; i++)
        loud.any((r) => i * 100 >= r[0] && i * 100 < r[1]) ? .5 : .001,
    ],
  );
}

void main() {
  group('SilenceFinder', () {
    test('keeps speech with padding and drops long gaps', () {
      final w = wave(10000, [
        [0, 1000],
        [4000, 5000],
      ]);
      final keeps = SilenceFinder.keepRanges(
        w,
        sourceInMs: 0,
        sourceOutMs: 10000,
      );
      expect(keeps, [
        const SourceRange(0, 1120),
        const SourceRange(3880, 5120),
      ]);
    });
    test('short gaps stay and padding merges neighbours', () {
      final w = wave(6000, [
        [0, 1000],
        [1300, 2300],
      ]);
      expect(SilenceFinder.keepRanges(w, sourceInMs: 0, sourceOutMs: 6000), [
        const SourceRange(0, 2420),
      ]);
    });
    test('respects the clip trim and reports nothing-to-do and all-silent', () {
      final w = wave(10000, [
        [2000, 3000],
      ]);
      final keeps = SilenceFinder.keepRanges(
        w,
        sourceInMs: 2000,
        sourceOutMs: 3000,
      );
      expect(keeps, [const SourceRange(2000, 3000)]);
      expect(
        SilenceFinder.keepRanges(
          wave(5000, []),
          sourceInMs: 0,
          sourceOutMs: 5000,
        ),
        isEmpty,
      );
      expect(
        () => SilenceFinder.keepRanges(
          w,
          sourceInMs: 0,
          sourceOutMs: 100,
          thresholdDb: 3,
        ),
        throwsArgumentError,
      );
    });
  });

  group('keepOnly', () {
    late EditorController c;
    setUp(() {
      c = EditorController(
        transitionProject(),
        ProjectRepository(Directory.systemTemp),
      );
    });
    test(
      'splits one clip into pieces, preserves ids/transitions, and undoes',
      () {
        final first = c.project.clips.first;
        final tr = c.project.transitions;
        final ok = c.keepOnly(first.id, [
          const SourceRange(1000, 2000),
          const SourceRange(2500, 4000),
        ]);
        expect(ok, isTrue);
        expect(c.project.clips.length, transitionProject().clips.length + 1);
        expect(c.project.clips.first.id, first.id);
        expect(c.project.clips[1].sourceInMs, 2500);
        for (final t in c.project.transitions) {
          final i = c.project.clips.indexWhere((x) => x.id == t.fromClipId);
          expect(c.project.clips[i + 1].id, t.toClipId);
        }
        expect(c.project.transitions.length, tr.length);
        c.undo();
        expect(c.project.clips.first.sourceOutMs, first.sourceOutMs);
      },
    );
    test('rejects overlapping, out-of-range, tiny and no-op ranges', () {
      final id = c.project.clips.first.id;
      final out = c.project.clips.first.sourceOutMs;
      expect(c.keepOnly(id, const []), isFalse);
      expect(c.keepOnly(id, [SourceRange(1000, out)]), isFalse);
      expect(c.keepOnly(id, [const SourceRange(1000, 1050)]), isFalse);
      expect(
        c.keepOnly(id, [
          const SourceRange(1000, 1900),
          const SourceRange(1800, 2500),
        ]),
        isFalse,
      );
      expect(c.keepOnly(id, [SourceRange(1000, out + 1)]), isFalse);
      expect(c.canUndo, isFalse);
    });
  });

  test(
    'pruneUnusedMedia drops unreferenced assets and only their own files',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko_prune');
      addTearDown(() => dir.delete(recursive: true));
      final repo = ProjectRepository(dir);
      final base = transitionProject();
      final folder = repo.directoryFor(base.id)..createSync(recursive: true);
      final stray = File('${folder.path}/stray.mp4')..writeAsStringSync('x');
      final outside = File('${dir.path}/outside.mp4')..writeAsStringSync('x');
      final orphan = MediaAsset(
        id: 'orphan',
        name: 'o',
        path: stray.path,
        durationMs: 1000,
        width: 10,
        height: 10,
      );
      final foreign = MediaAsset(
        id: 'foreign',
        name: 'f',
        path: outside.path,
        durationMs: 1000,
        width: 10,
        height: 10,
      );
      final project = base.copyWith(assets: [...base.assets, orphan, foreign]);
      expect(project.unusedAssets.map((a) => a.id), ['orphan', 'foreign']);
      final pruned = await repo.pruneUnusedMedia(project);
      expect(pruned.assets.length, base.assets.length);
      expect(stray.existsSync(), isFalse);
      expect(outside.existsSync(), isTrue);
      expect(
        (await repo.load()).projects.single.assets.length,
        base.assets.length,
      );
      expect(identical(await repo.pruneUnusedMedia(pruned), pruned), isTrue);
    },
  );
}
