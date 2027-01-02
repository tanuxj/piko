import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/panels.dart' show MotionBlurRow, MotionPreset;

import 'project_test.dart' show fixtureProject;

void main() {
  group('the model', () {
    test('travels through JSON only when on', () {
      const plain = ClipTransform();
      expect(plain.blur, 0);
      expect(plain.toJson().containsKey('blur'), isFalse);
      final on = plain.copyWith(blur: .35);
      expect(on.toJson()['blur'], .35);
      expect(ClipTransform.fromJson(on.toJson()).blur, .35);
      // Projects saved before motion blur read as off.
      expect(ClipTransform.fromJson(plain.toJson()).blur, 0);
      // Other edits keep it.
      expect(on.copyWith(zoom: 1.4).blur, .35);
      expect(on.copyWith(removeMotion: true).blur, .35);
    });

    test('out-of-range amounts are refused', () {
      for (final bad in [-.1, 1.01, double.nan, double.infinity]) {
        expect(
          () => ClipTransform(blur: bad).validate(),
          throwsFormatException,
          reason: '$bad',
        );
      }
      const ClipTransform(blur: 1).validate();
    });

    test('only a moving pose counts as a move', () {
      final clip = fixtureProject().clips.single;
      expect(clip.poseMoves, isFalse);
      const key = [Keyframe(1000, 0), Keyframe(2000, .5)];
      for (final prop in ['x', 'y', 'scale', 'rotation']) {
        expect(
          clip.copyWith(anim: clip.anim.withTrack(prop, key)).poseMoves,
          isTrue,
          reason: prop,
        );
      }
      expect(
        clip.copyWith(anim: clip.anim.withTrack('opacity', key)).poseMoves,
        isFalse,
      );
      final moving = clip.copyWith(
        transform: clip.transform.copyWith(
          motion: MotionPreset.zoomIn.build(clip),
        ),
      );
      expect(moving.poseMoves, isTrue);
    });
  });

  group('editing', () {
    late Directory dir;
    late EditorController editor;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko_blur');
      editor = EditorController(fixtureProject(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    TimelineClip clip() => editor.project.clips.single;

    test('is an undo step, survives split and reaches the renderer', () {
      editor.updateTransform('clip', clip().transform.copyWith(blur: .5));
      expect(clip().transform.blur, .5);
      final sent =
          (NativeMedia().projectPayload(editor.project)['clips'] as List).single
              as Map;
      expect((sent['transform'] as Map)['blur'], .5);
      editor.select('clip');
      expect(editor.split(3000), isTrue);
      expect(editor.project.clips.every((c) => c.transform.blur == .5), isTrue);
      editor.undo();
      editor.undo();
      expect(clip().transform.blur, 0);
      final off =
          (NativeMedia().projectPayload(editor.project)['clips'] as List).single
              as Map;
      expect((off['transform'] as Map).containsKey('blur'), isFalse);
    });

    test('a new Motion preset keeps the amount', () {
      editor.updateTransform('clip', clip().transform.copyWith(blur: .4));
      editor.updateMotion('clip', MotionPreset.panLeft.build(clip()));
      expect(clip().transform.motion, isNotNull);
      expect(clip().transform.blur, .4);
      editor.updateMotion('clip', null);
      expect(clip().transform.blur, .4);
    });
  });

  group('panel row', () {
    late Directory dir;
    late EditorController editor;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko_blur_ui');
      editor = EditorController(fixtureProject(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    Widget host() => MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: ListenableBuilder(
            listenable: editor,
            builder: (_, _) => MotionBlurRow(
              editor: editor,
              clip: editor.project.clips.single,
            ),
          ),
        ),
      ),
    );

    testWidgets('sets the amount in whole percent and explains itself', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      expect(find.text('Off'), findsOneWidget);
      expect(find.textContaining('Key a move'), findsOneWidget);
      final slider = find.descendant(
        of: find.byKey(const ValueKey('motion-blur')),
        matching: find.byType(Slider),
      );
      // Tap 3/4 of the way along the track.
      final box = tester.getRect(slider);
      await tester.tapAt(Offset(box.left + box.width * .75, box.center.dy));
      await tester.pump();
      final blur = editor.project.clips.single.transform.blur;
      expect(blur, greaterThan(.6));
      expect(blur, lessThan(.9));
      expect((blur * 100).roundToDouble(), blur * 100);
      expect(find.text('${(blur * 100).round()}%'), findsOneWidget);

      final c = editor.project.clips.single;
      editor.updateAnim(
        c.id,
        c.anim.withTrack('x', const [Keyframe(1000, 0), Keyframe(2000, .5)]),
      );
      await tester.pump();
      expect(find.textContaining('like a camera shutter'), findsOneWidget);
    });
  });
}
