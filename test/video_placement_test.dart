import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/video_placement.dart';
import 'package:piko/domain/beats.dart';
import 'package:piko/ai/edit_plan.dart';
import 'package:piko/ui/timeline.dart';

import 'project_test.dart' show fixtureProject;
import 'support/timeline_host.dart';

PikoProject placementProject() {
  final p = fixtureProject();
  return p.copyWith(
    clips: [
      for (final id in ['a', 'b', 'c'])
        p.clips.first.copyWith(id: id, sourceInMs: 0, sourceOutMs: 2000),
    ],
  );
}

PikoProject moved(PikoProject p, String id, int start) {
  final result = VideoPlacement.move(p, id, start);
  return p.copyWith(clips: result.clips, transitions: result.transitions);
}

void main() {
  test(
    'bulk transitions and AI edits skip gaps while keeping touching joins',
    () async {
      final dir = Directory.systemTemp.createTempSync('piko-gap-joins-');
      final p = moved(placementProject(), 'b', 3000);
      final editor = EditorController(p, ProjectRepository(dir));
      try {
        editor.updateTransition('a', 'b', 400);
        expect(editor.canUndo, isFalse);
        final result = EditPlanExecutor.apply(
          p,
          EditPlan(
            summary: 'Transitions',
            ops: const [
              TransitionsOp(durationMs: 400),
              IntroOp(text: 'Hello', joinKind: TransitionKind.dissolve),
            ],
          ),
        );
        expect(result.clips[1].gapBeforeMs, 1000);
        expect(result.transitionAfter('a'), isNull);
        expect(result.transitionAfter('b')?.durationMs, 400);
        expect(result.clips.first.title?.text, 'Hello');
      } finally {
        editor.dispose();
        dir.deleteSync(recursive: true);
      }
    },
  );
  test('speed ramps keep the gap on the first piece only', () async {
    final dir = Directory.systemTemp.createTempSync('piko-gap-ramp-');
    final editor = EditorController(
      moved(placementProject(), 'b', 3000),
      ProjectRepository(dir),
    );
    try {
      expect(editor.applySpeedRamp('b', speedRamps.first), isTrue);
      expect(
        editor.project.clips.where((c) => c.gapBeforeMs != 0).map((c) => c.id),
        ['b'],
      );
      expect(editor.project.startOf('b'), 3000);
      await editor.flush();
    } finally {
      editor.dispose();
      dir.deleteSync(recursive: true);
    }
  });

  test(
    'beat sync preserves empty time instead of counting it as source footage',
    () async {
      final dir = Directory.systemTemp.createTempSync('piko-gap-beat-');
      final editor = EditorController(
        moved(placementProject(), 'b', 3000),
        ProjectRepository(dir),
      );
      try {
        expect(
          editor.syncCutsToBeats(
            const BeatGrid(
              bpm: 120,
              beatsMs: [0, 3100, 5100, 7000],
              confidence: 1,
            ),
          ),
          2,
        );
        expect(editor.project.clips.map((c) => c.gapBeforeMs), [0, 1000, 0]);
        expect(editor.project.timeline.startsMs, [0, 3100, 5100]);
        await editor.flush();
      } finally {
        editor.dispose();
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'brand intro keeps a leading gap without creating a transition across it',
    () async {
      final dir = Directory.systemTemp.createTempSync('piko-gap-brand-');
      final editor = EditorController(
        moved(placementProject(), 'a', 1000),
        ProjectRepository(dir),
      );
      try {
        editor.applyBrandKit(
          const BrandKit(name: 'QA', introText: 'Hello'),
          intro: const MediaAsset(
            id: 'brand-intro-qa',
            name: 'intro',
            path: '/owned/intro.png',
            durationMs: 10000,
            width: 1920,
            height: 1080,
            kind: MediaKind.image,
          ),
        );
        expect(editor.project.clips[1].gapBeforeMs, 1000);
        expect(editor.project.transitions, isEmpty);
        await editor.flush();
      } finally {
        editor.dispose();
        dir.deleteSync(recursive: true);
      }
    },
  );
  test(
    'moving creates real spaces, pushes collisions, and preserves media',
    () {
      final p = placementProject();
      final next = moved(p, 'b', 3000);
      expect(next.timeline.startsMs, [0, 3000, 5000]);
      expect(next.clips.map((c) => c.gapBeforeMs), [0, 1000, 0]);
      expect(next.durationMs, 7000);
      expect(next.assets, p.assets);
      expect(next.clips.map((c) => c.assetId), p.clips.map((c) => c.assetId));
      expect(p.timeline.startsMs, [0, 2000, 4000]);
    },
  );

  test(
    'a leading gap and an existing empty slot keep other clips at their time',
    () {
      final spaced = moved(placementProject(), 'c', 7000);
      final next = moved(spaced, 'a', 1000);
      expect(next.timeline.startsMs, [1000, 3000, 7000]);
      expect(next.clips.map((c) => c.gapBeforeMs), [1000, 0, 2000]);
      final closed = moved(next, 'c', 5000);
      expect(closed.timeline.startsMs, [1000, 3000, 5000]);
    },
  );

  test(
    'reordering by placement keeps the vacated space and avoids overlaps',
    () {
      final next = moved(placementProject(), 'a', 4500);
      expect(next.clips.map((c) => c.id), ['b', 'c', 'a']);
      expect(next.timeline.startsMs, [2000, 4000, 6000]);
      expect(next.durationMs, 8000);
    },
  );

  test('only transitions separated by the move are removed', () {
    final base = placementProject();
    final p = base.copyWith(
      transitions: const [
        VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: 500),
        VideoTransition(fromClipId: 'b', toClipId: 'c', durationMs: 500),
      ],
    );
    final next = moved(p, 'a', 5000);
    expect(next.clips.map((c) => c.id), ['b', 'c', 'a']);
    expect(next.transitions.map((t) => t.fromClipId), ['b']);
    expect(next.timeline.startsMs, [1500, 3000, 5000]);
    expect(next.timeline.overlapsMs, [0, 500, 0]);
  });

  test('gap precision stays valid with fractional speed durations', () {
    var p = placementProject();
    p = p.copyWith(
      clips: [
        p.clips[0].copyWith(speed: ClipSpeed.oneAndHalf),
        ...p.clips.skip(1),
      ],
    );
    final next = moved(p, 'b', 2400);
    expect(next.timeline.startsUs[1], greaterThanOrEqualTo(2400000));
    expect(next.timeline.startsUs[1], lessThan(2401000));
    expect(next.clips.every((c) => c.gapBeforeMs >= 0), isTrue);
  });

  test('schema 17 persists gaps, old projects default to no gap, invalid gaps reject', () {
    final p = moved(placementProject(), 'b', 3000);
    final restored = PikoProject.fromJson(p.toJson());
    expect(restored.toJson()['schemaVersion'], 17);
    expect(restored.timeline.startsMs, p.timeline.startsMs);
    final old = placementProject().toJson()..['schemaVersion'] = 16;
    expect(
      PikoProject.fromJson(old).clips.every((c) => c.gapBeforeMs == 0),
      isTrue,
    );
    for (final gap in [-1, TimelineClip.maxGapMs + 1]) {
      expect(
        () => p.copyWith(clips: [p.clips.first.copyWith(gapBeforeMs: gap)]),
        throwsFormatException,
      );
    }
    expect(
      () => p.copyWith(
        transitions: const [
          VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: 100),
        ],
      ),
      throwsFormatException,
    );
  });

  test(
    'placement is one saved undo step, split/duplicate do not copy the gap',
    () async {
      final dir = Directory.systemTemp.createTempSync('piko-placement-');
      final editor = EditorController(
        placementProject(),
        ProjectRepository(dir),
      );
      try {
        editor.placeClip('b', 3000);
        await editor.flush();
        expect(editor.project.startOf('b'), 3000);
        editor.undo();
        expect(editor.project.startOf('b'), 2000);
        expect(editor.canUndo, isFalse);
        editor.redo();
        expect(editor.split(4000), isTrue);
        expect(editor.project.clips.map((c) => c.gapBeforeMs), [0, 1000, 0, 0]);
        editor.duplicateSelected();
        expect(editor.project.clips.where((c) => c.gapBeforeMs > 0).length, 1);
        editor.placeClip(
          editor.selectedId!,
          editor.project.startOf(editor.selectedId!),
        );
        await editor.flush();
      } finally {
        editor.dispose();
        dir.deleteSync(recursive: true);
      }
    },
  );

  testWidgets(
    'selected video moves horizontally, stages a ghost, and commits once',
    (tester) async {
      final drops = <(String, int)>[];
      await tester.pumpWidget(
        timelineHost(
          placementProject(),
          selection: TimelineSelection.clip,
          selectedId: 'a',
          snapping: false,
          onMoveVideo: (id, start) => drops.add((id, start)),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('clip-a'))),
      );
      await gesture.moveBy(const Offset(55, 0));
      await tester.pump();
      expect(drops, isEmpty);
      expect(find.byKey(const ValueKey('lift-ghost')), findsOneWidget);
      await gesture.up();
      await tester.pump();
      expect(drops.single.$1, 'a');
      expect(drops.single.$2, closeTo(1000, 30));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'holding an unselected video moves it and cancellation commits nothing',
    (tester) async {
      final drops = <int>[];
      await tester.pumpWidget(
        timelineHost(
          placementProject(),
          snapping: false,
          onMoveVideo: (_, start) => drops.add(start),
        ),
      );
      var gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('clip-a'))),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(55, 0));
      await tester.pump();
      await gesture.cancel();
      await tester.pump();
      expect(drops, isEmpty);
      gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('clip-a'))),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(55, 0));
      await gesture.up();
      await tester.pump();
      expect(drops.single, closeTo(1000, 30));
    },
  );

  testWidgets(
    'gaps are visible and have no transition button across empty time',
    (tester) async {
      final p = moved(placementProject(), 'b', 3000);
      await tester.pumpWidget(timelineHost(p));
      expect(find.byKey(const ValueKey('video-gap-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('transition-a')), findsNothing);
      expect(find.text('Gap · 1.0s'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('holding a video at the edge scrolls time under the finger', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final drops = <int>[];
    final p = fixtureProject();
    await tester.pumpWidget(
      timelineHost(
        p,
        snapping: false,
        onMoveVideo: (_, start) => drops.add(start),
      ),
    );
    final gesture = await tester.startGesture(const Offset(130, 50));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(const Offset(305, 50));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    expect(drops.single, greaterThan(175 / 55 * 1000));
    expect(tester.takeException(), isNull);
  });
}
