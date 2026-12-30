import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/motion_sheet.dart';

import 'transitions_test.dart' show transitionProject;
import 'legacy_project.dart';

const motion = ClipMotion(
  sourceInMs: 1000,
  sourceOutMs: 7000,
  start: MotionPose(zoom: .8, x: -.3, y: .2),
  end: MotionPose(zoom: 1.4, x: .3, y: -.2),
);

Widget host(TimelineClip clip, ValueChanged<MotionEdit?> result) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () async => result(
          await showModalBottomSheet<MotionEdit>(
            context: context,
            isScrollControlled: true,
            builder: (_) => MotionSheet(clip: clip),
          ),
        ),
        child: const Text('Open motion'),
      ),
    ),
  ),
);

void main() {
  test('schemas 1–7 stay static; schema 8 preserves keyframes, audio and transitions', () {
    final base = transitionProject();
    for (var version = 1; version <= 7; version++) {
      final json = legacyJson(base, version);
      for (final clip in json['clips'] as List) {
        (clip['transform'] as Map).remove('motion');
      }
      final restored = PikoProject.fromJson(json);
      expect(restored.clips.every((c) => c.transform.motion == null), isTrue);
    }
    final edited = base.copyWith(
      clips: [
        base.clips.first.copyWith(
          transform: const ClipTransform(motion: motion),
        ),
        ...base.clips.skip(1),
      ],
    );
    expect(PikoProject.fromJson(edited.toJson()).toJson(), edited.toJson());
    final payload =
        (NativeMedia().projectPayload(edited)['clips'] as List).first as Map;
    expect(payload['transform']['motion'], motion.toJson());
    expect(edited.audio!.toJson(), base.audio!.toJson());
    expect(edited.voice!.toJson(), base.voice!.toJson());
    expect(edited.durationMs, base.durationMs);
  });

  test('source interpolation holds endpoints and remains continuous through a trim', () {
    expect(motion.at(0), motion.start);
    expect(motion.at(9000), motion.end);
    final middle = motion.at(4000);
    expect(middle.zoom, closeTo(1.1, .00001));
    expect(middle.x, closeTo(0, .00001));
    expect(middle.y, closeTo(0, .00001));
    expect(
      const ClipTransform(zoom: 1.3, x: .2).poseAt(4000),
      const MotionPose(zoom: 1.3, x: .2),
    );
  });

  test(
    'invalid motion poses and out-of-source timing cannot enter a project',
    () {
      final base = transitionProject();
      for (final invalid in [
        motion.copyWith(sourceInMs: -1),
        motion.copyWith(sourceOutMs: 10001),
        motion.copyWith(sourceOutMs: 1000),
        motion.copyWith(start: const MotionPose(zoom: double.nan)),
        motion.copyWith(end: const MotionPose(zoom: 3.1)),
        motion.copyWith(end: const MotionPose(x: -1.1)),
        motion.copyWith(end: const MotionPose(y: double.infinity)),
      ]) {
        expect(
          () => base.copyWith(
            clips: [
              base.clips.first.copyWith(
                transform: ClipTransform(motion: invalid),
              ),
              ...base.clips.skip(1),
            ],
          ),
          throwsFormatException,
        );
      }
    },
  );

  test('animation is one undoable edit; split, trim, reorder and reopening retain its source curve', () async {
    final directory = await Directory.systemTemp.createTemp('piko-motion-');
    final repository = ProjectRepository(directory);
    final editor = EditorController(transitionProject(), repository);
    try {
      editor.updateMotion('a', motion);
      final edited = editor.project;
      editor.updateMotion('a', ClipMotion.fromJson(motion.toJson()));
      expect(identical(editor.project, edited), isTrue);
      expect(editor.split(1500), isTrue);
      final right = editor.selected!;
      expect(editor.project.clips.first.transform.motion, motion);
      expect(right.transform.motion, motion);
      expect(right.transform.poseAt(right.sourceInMs), motion.at(2500));
      editor.trim(right.id, 2800, 3900);
      expect(editor.selected!.transform.poseAt(2800), motion.at(2800));
      editor.moveClipTo(right.id, 0);
      expect(editor.selected!.transform.motion, motion);
      editor.updateMotion(right.id, null);
      expect(editor.selected!.transform.motion, isNull);
      expect(editor.selected!.transform.zoom, motion.start.zoom);
      editor.undo();
      expect(editor.selected!.transform.motion, motion);
      editor.redo();
      expect(editor.selected!.transform.motion, isNull);
      editor.undo();
      await editor.flush();
      expect(
        (await repository.load()).projects.single.toJson(),
        editor.project.toJson(),
      );
      expect(editor.project.audio!.fadeOutMs, 2000);
    } finally {
      await editor.flush();
      editor.dispose();
      await directory.delete(recursive: true);
    }
  });

  testWidgets(
    'End controls are independent of Start and Apply commits the staged result',
    (tester) async {
      final clip = transitionProject().clips.first;
      MotionEdit? result;
      await tester.pumpWidget(host(clip, (v) => result = v));
      await tester.tap(find.text('Open motion'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('End view'));
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('motion-Zoom'))),
      );
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(clip.transform.motion, isNull);
      await tester.ensureVisible(find.text('Apply animation'));
      await tester.tap(find.text('Apply animation'));
      await tester.pumpAndSettle();
      expect(result!.motion!.start.zoom, 1);
      expect(result!.motion!.end.zoom, closeTo(1.75, .03));
      expect(result!.motion!.sourceInMs, clip.sourceInMs);
      expect(result!.motion!.sourceOutMs, clip.sourceOutMs);
    },
  );

  testWidgets(
    'existing off-trim keyframes survive Apply; Reset and Cancel remain staged',
    (tester) async {
      final clip = transitionProject().clips.first.copyWith(
        transform: const ClipTransform(motion: motion),
      );
      MotionEdit? result;
      await tester.pumpWidget(host(clip, (v) => result = v));
      await tester.tap(find.text('Open motion'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply animation'));
      await tester.tap(find.text('Apply animation'));
      await tester.pumpAndSettle();
      expect(result!.motion, motion);
      result = null;
      await tester.tap(find.text('Open motion'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reset motion'));
      await tester.tap(find.text('Reset motion'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.ensureVisible(find.byTooltip('Cancel motion changes'));
      await tester.tap(find.byTooltip('Cancel motion changes'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(clip.transform.motion, motion);
      await tester.tap(find.text('Open motion'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Remove animation'));
      await tester.tap(find.text('Remove animation'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.motion, isNull);
    },
  );
}
