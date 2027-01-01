import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/slideshow_sheet.dart';
import 'package:material_ui/material_ui.dart';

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

    test('Replace swaps in a picture and keeps the layer length', () {
      final editor = make();
      final layer = editor.addOverlay(photo('p1'), 1000);
      editor.updateOverlay(layer.copyWith(sourceOutMs: 2500));
      expect(editor.replaceOverlayAsset(layer.id, photo('p2', w: 800)), isTrue);
      final next = editor.project.overlays.single;
      expect(next.id, layer.id);
      expect(next.assetId, 'p2');
      expect(next.startMs, 1000);
      expect(next.durationMs, 2500);
      editor.project.validate();
    });

    test('Replace puts a video over a picture layer, and refuses sound', () {
      final editor = make();
      final layer = editor.addOverlay(photo('p1'), 0);
      final video = MediaAsset(
        id: 'v9',
        name: 'v9.mp4',
        path: '/owned/v9.mp4',
        durationMs: 6000,
        width: 1920,
        height: 1080,
        kind: MediaKind.video,
      );
      expect(editor.replaceOverlayAsset(layer.id, video), isTrue);
      final next = editor.project.overlays.single;
      expect(editor.project.assetOfOverlay(next).kind, MediaKind.video);
      expect(next.durationMs, lessThanOrEqualTo(6000));
      editor.project.validate();
      final sound = MediaAsset(
        id: 's2',
        name: 's2.m4a',
        path: '/owned/s2.m4a',
        durationMs: 3000,
        width: 0,
        height: 0,
        kind: MediaKind.audio,
      );
      expect(editor.replaceOverlayAsset(layer.id, sound), isFalse);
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

  group('slideshow', () {
    EditorController withPhotos(int n) {
      final editor = make();
      editor.addAssets([for (var i = 0; i < n; i++) photo('s$i')]);
      return editor;
    }

    test('nothing to do with fewer than two neighbouring photos', () {
      final editor = make();
      expect(editor.slideshowPhotoCount, 0);
      expect(editor.applySlideshow(), 0);
      editor.addAssets([photo('one')]);
      // The fixture's video, then one photo: still no run of two.
      expect(editor.slideshowPhotoCount, 0);
      expect(editor.applySlideshow(), 0);
      expect(editor.project.transitions, isEmpty);
    });

    test('joins each pair, moves every photo, and undoes in one step', () {
      final editor = withPhotos(3);
      final before = editor.project;
      expect(editor.slideshowPhotoCount, 3);
      final n = editor.applySlideshow(
        kind: TransitionKind.push,
        transitionMs: 800,
      );
      expect(n, 3);
      final project = editor.project;
      final photos = project.clips.sublist(project.clips.length - 3);
      expect(project.transitions.length, 2);
      expect(project.transitions.map((t) => t.kind).toSet(), {
        TransitionKind.push,
      });
      expect(project.transitions.map((t) => t.fromClipId), [
        photos[0].id,
        photos[1].id,
      ]);
      for (final clip in photos) {
        expect(clip.anim.animated('scale'), isTrue);
      }
      project.validate();
      // The moves differ from photo to photo.
      expect(photos[0].anim == photos[1].anim, isFalse);
      editor.undo();
      final restored = editor.project.toJson(), original = before.toJson();
      expect(restored['clips'], original['clips']);
      expect(restored['transitions'], original['transitions']);
    });

    test('moves can be left off, a length of zero adds no transitions', () {
      final editor = withPhotos(2);
      editor.applySlideshow(moves: false, transitionMs: 0);
      expect(editor.project.transitions, isEmpty);
      expect(editor.project.clips.every((c) => c.anim.isEmpty), isTrue);
    });

    test('running it again replaces the old joins instead of stacking', () {
      final editor = withPhotos(2);
      editor.applySlideshow(kind: TransitionKind.dissolve);
      editor.applySlideshow(kind: TransitionKind.zoom, transitionMs: 400);
      final t = editor.project.transitions.single;
      expect(t.kind, TransitionKind.zoom);
      expect(t.durationMs, 400);
      editor.project.validate();
    });

    test('a too-long transition is refused', () {
      final editor = withPhotos(2);
      expect(
        () => editor.applySlideshow(transitionMs: 5000),
        throwsArgumentError,
      );
    });

    test('a video between two photos breaks them into separate runs', () {
      final editor = make();
      editor.addAssets([photo('a'), photo('b')]);
      expect(editor.slideshowPhotoCount, 2);
      // Move the fixture's video between the two photos.
      editor.moveClipTo(editor.project.clips.first.id, 1);
      expect(editor.slideshowPhotoCount, 0);
      expect(editor.applySlideshow(), 0);
    });
  });

  testWidgets('the slideshow sheet returns the chosen style, speed and moves', (
    tester,
  ) async {
    SlideshowRequest? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => got = await showModalBottomSheet(
                context: context,
                builder: (_) => const SlideshowSheet(photos: 3),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 photos'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('slideshow-style-zoom')));
    await tester.tap(find.byKey(const ValueKey('slideshow-length-1200')));
    await tester.tap(find.byKey(const ValueKey('slideshow-moves')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('slideshow-apply')));
    await tester.pumpAndSettle();
    expect(got?.kind, TransitionKind.zoom);
    expect(got?.transitionMs, 1200);
    expect(got?.moves, isFalse);
  });

  group('fill frame', () {
    test('a 4:3 photo in a 16:9 frame fills at 4/3 and toggles back', () {
      final editor = make();
      editor.addAssets([photo('p', w: 800, h: 600)]);
      final id = editor.project.clips.last.id;
      final frame = editor.project.frame.width / editor.project.frame.height;
      expect(editor.fillZoomOf(id), closeTo(frame / (800 / 600), .0001));
      expect(editor.toggleFillFrame(id), isTrue);
      expect(
        editor.project.clips.last.transform.zoom,
        closeTo(editor.fillZoomOf(id), .0001),
      );
      editor.project.validate();
      expect(editor.toggleFillFrame(id), isFalse);
      expect(editor.project.clips.last.transform.zoom, 1);
    });

    test('a very tall photo is capped at the 3x the transform allows', () {
      final editor = make();
      editor.addAssets([photo('t', w: 300, h: 1200)]);
      final id = editor.project.clips.last.id;
      expect(editor.fillZoomOf(id), 3);
      editor.toggleFillFrame(id);
      editor.project.validate();
    });

    test('a photo that already matches the frame needs no zoom', () {
      final editor = make();
      final frame = editor.project.frame;
      editor.addAssets([photo('m', w: frame.width, h: frame.height)]);
      expect(
        editor.fillZoomOf(editor.project.clips.last.id),
        closeTo(1, .0001),
      );
    });

    test('a turned clip uses its turned shape', () {
      final editor = make();
      editor.addAssets([photo('r', w: 600, h: 800)]);
      final clip = editor.project.clips.last;
      editor.updateTransform(clip.id, clip.transform.copyWith(rotation: 90));
      final frame = editor.project.frame.width / editor.project.frame.height;
      // Turned 90 degrees a 600x800 photo is 800x600 on screen.
      expect(editor.fillZoomOf(clip.id), closeTo(frame / (800 / 600), .0001));
    });

    test('fill is one undo step', () {
      final editor = make();
      editor.addAssets([photo('u', w: 800, h: 600)]);
      final id = editor.project.clips.last.id;
      editor.toggleFillFrame(id);
      editor.undo();
      expect(editor.project.clips.last.transform.zoom, 1);
    });
  });
}
