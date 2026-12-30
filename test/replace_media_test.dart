import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;

MediaAsset _video(String id, int durationMs) => MediaAsset(
  id: id,
  name: '$id.mp4',
  path: '/media/$id.mp4',
  durationMs: durationMs,
  width: 1280,
  height: 720,
);

const _photo = MediaAsset(
  id: 'photo',
  name: 'p.jpg',
  path: '/media/p.jpg',
  durationMs: MediaAsset.maxImageDurationMs,
  width: 800,
  height: 600,
  kind: MediaKind.image,
);

/// Replace media: new footage goes into a clip's slot and everything else about the clip stays.
void main() {
  late Directory dir;
  late EditorController editor;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_replace');
    editor = EditorController(fixtureProject(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  test('a longer video fills the slot from its start, same length', () {
    final before = editor.project.clips.single; // 1000..9000 = 8 s
    final next = editor.replaceClipMedia('clip', _video('new', 20000));
    expect(next.assetId, 'new');
    expect(next.sourceInMs, 0);
    expect(next.sourceOutMs, 8000);
    expect(editor.project.durationMs, 8000);
    expect(next.transform, before.transform);
    expect(next.grade, before.grade);
    expect(next.fx, before.fx);
    editor.project.validate();
  });

  test('a shorter video shortens the clip to what it has', () {
    final next = editor.replaceClipMedia('clip', _video('short', 3000));
    expect(next.sourceOutMs, 3000);
    expect(editor.project.durationMs, 3000);
  });

  test('a clip keeps its place and the clips after it follow', () {
    final base = editor.project;
    editor.dispose();
    editor = EditorController(
      base.copyWith(
        clips: [
          ...base.clips,
          const TimelineClip(
            id: 'second',
            assetId: 'asset',
            sourceInMs: 0,
            sourceOutMs: 2000,
          ),
        ],
      ),
      ProjectRepository(dir),
    );
    editor.replaceClipMedia('clip', _video('short', 3000));
    expect(editor.project.startOf('clip'), 0);
    expect(editor.project.startOf('second'), 3000);
    expect(editor.project.clips.last.assetId, 'asset');
  });

  test('replacing is one undo step', () {
    editor.replaceClipMedia('clip', _video('new', 9000));
    editor.undo();
    final clip = editor.project.clips.single;
    expect(clip.assetId, 'asset');
    expect(clip.sourceInMs, 1000);
    expect(editor.project.assets.map((a) => a.id), isNot(contains('new')));
  });

  test('a photo cannot replace a video, a video cannot replace a photo', () {
    expect(
      () => editor.replaceClipMedia('clip', _photo),
      throwsA(isA<ArgumentError>()),
    );
    editor.replaceClipMedia('clip', _video('v', 5000));
    final base = editor.project;
    editor.dispose();
    editor = EditorController(
      base.copyWith(
        assets: [...base.assets, _photo.copyWithId('still')],
        clips: [
          const TimelineClip(
            id: 'photoclip',
            assetId: 'still',
            sourceInMs: 0,
            sourceOutMs: 3000,
          ),
        ],
      ),
      ProjectRepository(dir),
    );
    expect(
      () => editor.replaceClipMedia('photoclip', _video('v2', 5000)),
      throwsA(isA<ArgumentError>()),
    );
    final next = editor.replaceClipMedia('photoclip', _photo);
    expect(next.assetId, 'photo');
    expect(next.sourceOutMs, 3000);
  });

  test('an asset already in the project or a tiny file is refused', () {
    expect(
      () => editor.replaceClipMedia('clip', _video('asset', 9000)),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => editor.replaceClipMedia('clip', _video('blip', 50)),
      throwsA(isA<ArgumentError>()),
    );
    expect(editor.project.clips.single.assetId, 'asset');
  });

  test('keyframes follow the clip start instead of the old source time', () {
    final base = editor.project;
    editor.dispose();
    editor = EditorController(
      base.copyWith(
        clips: [
          base.clips.single.copyWith(
            anim: const ClipAnim().withKey('x', 1000, 0).withKey('x', 5000, 1),
          ),
        ],
      ),
      ProjectRepository(dir),
    );
    final next = editor.replaceClipMedia('clip', _video('new', 9000));
    expect(next.anim.keys('x').map((k) => (k.ms, k.value)), [
      (0, 0.0),
      (4000, 1.0),
    ]);
  });

  group('shifted keyframes', () {
    test('moving later keeps every key and its value', () {
      final anim = const ClipAnim().withKey('x', 0, 0).withKey('x', 1000, 1);
      expect(anim.shifted(500).keys('x').map((k) => k.ms), [500, 1500]);
    });

    test('keys that fall before 0 leave a key at 0 with the value there', () {
      final anim = const ClipAnim()
          .withKey('x', 0, 0)
          .withKey('x', 1000, 1)
          .withKey('x', 3000, 0);
      // Linear-ish between the first two keys: at 500 the value is between 0 and 1.
      final moved = anim.shifted(-500).keys('x');
      expect(moved.first.ms, 0);
      expect(moved.first.value, greaterThan(0));
      expect(moved.first.value, lessThan(1));
      expect(moved.map((k) => k.ms), [0, 500, 2500]);
    });

    test(
      'everything before 0 collapses to one key and no shift is a no-op',
      () {
        final anim = const ClipAnim()
            .withKey('x', 100, .2)
            .withKey('x', 200, .8);
        final moved = anim.shifted(-1000);
        expect(moved.keys('x').single.ms, 0);
        expect(moved.keys('x').single.value, .8);
        expect(identical(anim.shifted(0), anim), isTrue);
      },
    );
  });
}

extension on MediaAsset {
  MediaAsset copyWithId(String id) => MediaAsset(
    id: id,
    name: name,
    path: path,
    durationMs: durationMs,
    width: width,
    height: height,
    kind: kind,
  );
}
