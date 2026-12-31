import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';

import 'project_test.dart' show fixtureProject;

MediaAsset photo(String id, {int w = 1200, int h = 800, String ext = 'png'}) =>
    MediaAsset(
      id: id,
      name: '$id.$ext',
      path: '/owned/$id.$ext',
      durationMs: MediaAsset.maxImageDurationMs,
      width: w,
      height: h,
      kind: MediaKind.image,
    );

EditorController make() => EditorController(
  fixtureProject(),
  ProjectRepository(Directory.systemTemp.createTempSync('piko_photos')),
);

void main() {
  test('file names are told apart: pictures versus videos', () {
    for (final n in ['a.jpg', 'a.JPEG', 'x.png', 'y.WebP', 'z.heic', 'b.bmp']) {
      expect(isPhotoName(n), isTrue, reason: n);
    }
    for (final n in ['a.mp4', 'clip.mov', 'noext', 'a.gif', '.', 'png']) {
      expect(isPhotoName(n), isFalse, reason: n);
    }
  });

  test('a photo added to the timeline is shown for four seconds', () {
    final editor = make();
    final before = editor.project.clips.length;
    editor.addAssets([photo('p1')]);
    final clip = editor.project.clips.last;
    expect(editor.project.clips.length, before + 1);
    expect(clip.sourceInMs, 0);
    expect(clip.sourceOutMs, EditorController.photoDefaultMs);
    editor.project.validate();
  });

  group('a photo as an overlay', () {
    test('it is placed for four seconds and the project stays valid', () {
      final editor = make();
      final layer = editor.addOverlay(photo('p1'), 1000);
      expect(layer.durationMs, EditorController.photoDefaultMs);
      expect(layer.startMs, 1000);
      editor.project.validate();
      final back = PikoProject.fromJson(editor.project.toJson());
      expect(back.assetOfOverlay(back.overlays.single).kind, MediaKind.image);
      back.validate();
    });

    test('it can be lengthened up to the ten second limit but not past it', () {
      final editor = make();
      final layer = editor.addOverlay(photo('p1'), 0);
      expect(editor.updateOverlay(layer.copyWith(sourceOutMs: 9000)), isTrue);
      editor.project.validate();
      expect(
        () => editor.project
            .copyWith(overlays: [layer.copyWith(sourceOutMs: 11000)])
            .validate(),
        throwsFormatException,
      );
    });

    test('a sound is not accepted as an overlay', () {
      final editor = make();
      final sound = MediaAsset(
        id: 's',
        name: 's.m4a',
        path: '/owned/s.m4a',
        durationMs: 3000,
        width: 0,
        height: 0,
        kind: MediaKind.audio,
      );
      expect(() => editor.addOverlay(sound, 0), throwsArgumentError);
    });
  });

  test('Ken Burns on a photo clip stays inside the four seconds shown', () {
    final editor = make();
    editor.addAssets([photo('p1')]);
    final clip = editor.project.clips.last;
    editor.applyMotionPreset(clip.id, 'kenBurns');
    final anim = editor.project.clips.last.anim;
    expect(anim.animated('scale'), isTrue);
    for (final track in anim.tracks.values) {
      expect(track.first.ms, clip.sourceInMs);
      expect(track.last.ms, clip.sourceOutMs);
    }
    editor.project.validate();
    // Lengthening the photo afterwards keeps the move valid.
    expect(
      anim.valueAt('scale', clip.sourceOutMs.toDouble(), 1),
      closeTo(1.3, .001),
    );
  });
}
