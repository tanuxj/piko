import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;

// The fixture clip uses 1000..9000 ms of "walk.mp4", so the reversed copy is 8 s long.
const _reversed = MediaAsset(
  id: 'reversed',
  name: 'walk.mp4 (reversed)',
  path: '/media/reversed.mp4',
  durationMs: 8000,
  width: 1920,
  height: 1080,
);

void main() {
  late Directory dir;
  late EditorController editor;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_reverse');
    editor = EditorController(fixtureProject(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  test(
    'the clip moves onto the reversed copy and keeps its place and length',
    () {
      final before = editor.project.clips.single;
      final next = editor.reverseClip('clip', _reversed);
      final project = editor.project;
      expect(next.assetId, 'reversed');
      expect(next.sourceInMs, 0);
      expect(next.sourceOutMs, 8000);
      expect(project.durationMs, 8000);
      expect(project.startOf('clip'), 0);
      expect(
        project.assets.map((a) => a.id),
        containsAll(['asset', 'reversed']),
      );
      expect(next.transform, before.transform);
      expect(next.grade, before.grade);
      expect(next.afx, before.afx);
      project.validate();
    },
  );

  test('reversing is one undo step', () {
    editor.reverseClip('clip', _reversed);
    editor.undo();
    expect(editor.project.clips.single.assetId, 'asset');
    expect(editor.project.clips.single.sourceInMs, 1000);
    expect(editor.project.assets.map((a) => a.id), isNot(contains('reversed')));
    editor.redo();
    expect(editor.project.clips.single.assetId, 'reversed');
  });

  test(
    'a retimed clip, a photo or a very long clip is refused with a reason',
    () {
      final clip = editor.project.clips.single;
      expect(editor.reverseProblem(clip), isNull);
      expect(
        editor.reverseProblem(clip.copyWith(speed: ClipSpeed.half)),
        contains('speed'),
      );
      final long = clip.copyWith(
        sourceInMs: 0,
        sourceOutMs: EditorController.maxReverseMs + 1,
      );
      expect(editor.reverseProblem(long), contains('60 seconds'));
      expect(
        () => editor.reverseClip('clip', _reversed.copyWith8000Image()),
        throwsArgumentError,
      );
    },
  );

  test(
    'a copy of the wrong length, or one already in the project, is refused',
    () {
      const short = MediaAsset(
        id: 'short',
        name: 's',
        path: '/s.mp4',
        durationMs: 3000,
        width: 1920,
        height: 1080,
      );
      expect(() => editor.reverseClip('clip', short), throwsArgumentError);
      const same = MediaAsset(
        id: 'asset',
        name: 's',
        path: '/s.mp4',
        durationMs: 8000,
        width: 1920,
        height: 1080,
      );
      expect(() => editor.reverseClip('clip', same), throwsArgumentError);
      expect(editor.project.clips.single.assetId, 'asset');
    },
  );

  test('a clip later on the timeline stays where it is', () {
    final base = editor.project;
    editor.dispose();
    editor = EditorController(
      base.copyWith(
        clips: [
          ...base.clips,
          const TimelineClip(
            id: 'second',
            assetId: 'asset',
            sourceInMs: 2000,
            sourceOutMs: 5000,
          ),
        ],
      ),
      ProjectRepository(dir),
    );
    const copy = MediaAsset(
      id: 'rev2',
      name: 'r',
      path: '/r.mp4',
      durationMs: 3000,
      width: 1920,
      height: 1080,
    );
    editor.reverseClip('second', copy);
    expect(editor.project.startOf('second'), 8000);
    expect(editor.project.clips.last.durationMs, 3000);
    expect(editor.project.clips.first.assetId, 'asset');
  });

  group('mirrored keyframes', () {
    test('times flip around the end of the used part and order is kept', () {
      final anim = const ClipAnim()
          .withKey('x', 1000, 0)
          .withKey('x', 4000, .5)
          .withKey('x', 9000, 1);
      final mirrored = anim.mirrored(9000);
      final keys = mirrored.keys('x');
      expect(keys.map((k) => k.ms), [0, 5000, 8000]);
      expect(keys.map((k) => k.value), [1, .5, 0]);
    });

    test('mirroring twice around the same point restores the animation', () {
      final anim = const ClipAnim()
          .withKey('x', 1000, 0, interp: Interp.easeIn)
          .withKey('x', 4000, .5, interp: Interp.easeOut)
          .withKey('x', 9000, 1, interp: Interp.linear);
      final back = anim.mirrored(9000).mirrored(9000);
      expect(
        back.keys('x').map((k) => (k.ms, k.value)),
        anim.keys('x').map((k) => (k.ms, k.value)),
      );
    });

    test('a slow start becomes a slow end and curves flip', () {
      final anim = const ClipAnim()
          .withKey('x', 0, 0, interp: Interp.easeIn)
          .withKey('x', 1000, 1);
      final first = anim.mirrored(1000).keys('x').first;
      expect(first.interp, Interp.easeOut);
      final bezier = const ClipAnim()
          .withTrack('x', [
            const Keyframe(0, 0, interp: Interp.bezier, bz: [.1, .2, .3, .4]),
            const Keyframe(1000, 1),
          ])
          .mirrored(1000)
          .keys('x')
          .first;
      expect(bezier.interp, Interp.bezier);
      expect(bezier.bz, [.7, .6, .9, .8].map((e) => closeTo(e, 1e-9)).toList());
    });

    test('keys past the pivot are dropped and an empty track disappears', () {
      final anim = const ClipAnim().withKey('x', 5000, .3);
      expect(anim.mirrored(2000).isEmpty, isTrue);
      expect(anim.mirrored(6000).keys('x').single.ms, 1000);
    });

    test('the reversed clip carries mirrored animation', () {
      final base = editor.project;
      editor.dispose();
      editor = EditorController(
        base.copyWith(
          clips: [
            base.clips.single.copyWith(
              anim: const ClipAnim()
                  .withKey('x', 1000, 0)
                  .withKey('x', 9000, 1),
            ),
          ],
        ),
        ProjectRepository(dir),
      );
      final next = editor.reverseClip('clip', _reversed);
      expect(next.anim.keys('x').map((k) => (k.ms, k.value)), [
        (0, 1.0),
        (8000, 0.0),
      ]);
    });
  });
}

extension on MediaAsset {
  MediaAsset copyWith8000Image() => const MediaAsset(
    id: 'still',
    name: 'still.png',
    path: '/still.png',
    durationMs: 8000,
    width: 100,
    height: 100,
    kind: MediaKind.image,
  );
}
