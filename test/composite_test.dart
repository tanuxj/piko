import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/composite_panel.dart';
import 'package:piko/ui/keyframe_panel.dart';

import 'editing_panels_test.dart' show controller, host;
import 'transitions_test.dart' show transitionProject;

void main() {
  group('mask and chroma key model', () {
    test('round trip, validation, and nothing is written when off', () {
      final plain = transitionProject().toJson().toString();
      expect(plain.contains('mask'), isFalse);
      expect(plain.contains("key"), isFalse);
      final base = transitionProject();
      final clip = base.clips.first.copyWith(
        mask: const ClipMask(shape: MaskShape.ellipse, w: 1.2, invert: true),
        key: const ChromaKey(color: ChromaKey.blue, similarity: .6),
      );
      final project = base.copyWith(clips: [clip, ...base.clips.skip(1)])
        ..validate();
      final back = PikoProject.fromJson(
        Map<String, dynamic>.from(project.toJson() as Map),
      );
      expect(back.clips.first.mask, clip.mask);
      expect(back.clips.first.key, clip.key);
      expect(back.clips[1].mask, isNull);
      expect(
        back.clips.first.copyWith(clearMask: true, clearKey: true).mask,
        isNull,
      );
      for (final bad in [
        const ClipMask(x: 2),
        const ClipMask(w: 0),
        const ClipMask(rotation: 300),
        const ClipMask(feather: -.1),
      ]) {
        expect(bad.validate, throwsFormatException);
      }
      expect(const ChromaKey(similarity: 2).validate, throwsFormatException);
    });

    test('names and ranges match the native engine', () {
      final kotlin = File(
        'android/app/src/main/kotlin/app/piko/piko/Compositing.kt',
      ).readAsStringSync();
      final tracks = File(
        'android/app/src/main/kotlin/app/piko/piko/KeyTracks.kt',
      ).readAsStringSync();
      for (final s in MaskShape.values) {
        expect(kotlin, contains('"${s.name}"'));
      }
      for (final k in [
        '"shape"',
        '"x"',
        '"y"',
        '"w"',
        '"h"',
        '"rot"',
        '"feather"',
        '"invert"',
        '"strength"',
        '"color"',
        '"sim"',
        '"smooth"',
        '"spill"',
      ]) {
        expect(kotlin, contains(k));
      }
      for (final id in maskAnimIds) {
        expect(tracks, contains('"$id"'));
      }
      for (final p in maskAnimProps) {
        expect(
          tracks,
          contains(
            '"${p.id}" to (${p.min == p.min.roundToDouble() ? '${p.min.round()}f' : '${p.min.toString().replaceFirst('0.', '.')}f'}..',
          ),
          reason: p.id,
        );
      }
    });

    test(
      'mask shape can be keyframed, and reaches the native payload',
      () async {
        final editor = await controller(null);
        final id = editor.project.clips.first.id;
        editor.updateMask(id, const ClipMask());
        editor.updateChromaKey(id, const ChromaKey());
        final clip = editor.project.clips.first;
        expect(
          animatablePropsFor(clip).map((p) => p.id),
          containsAll(maskAnimIds),
        );
        editor.updateAnim(
          id,
          const ClipAnim()
              .withKey('mask.x', clip.sourceInMs, .2)
              .withKey('mask.x', clip.sourceInMs + 500, .8),
        );
        expect(editor.project.clips.first.anim.keys('mask.x').length, 2);
        final payload = NativeMedia().projectPayload(editor.project);
        final first = (payload['clips'] as List).first as Map;
        expect(first['mask'], isNotNull);
        expect(first['key'], isNotNull);
        expect((payload['clips'] as List)[1]['mask'], isNull);
        editor.updateMask(id, null);
        expect(editor.project.clips.first.mask, isNull);
        expect(
          animatablePropsFor(editor.project.clips.first).map((p) => p.id),
          isNot(contains('mask.x')),
        );
      },
    );

    test('overlay carries its own mask and key', () {
      final base = transitionProject();
      final o = VideoOverlay(
        assetId: base.assets.first.id,
        sourceInMs: 0,
        sourceOutMs: 1000,
      ).copyWith(mask: const ClipMask(), key: const ChromaKey());
      final back = VideoOverlay.fromJson(Map<String, dynamic>.from(o.toJson()));
      expect(back, o);
      expect(back.copyWith(clearKey: true).key, isNull);
      expect(
        VideoOverlay(
          assetId: 'a',
          sourceInMs: 0,
          sourceOutMs: 1,
        ).toJson().containsKey('mask'),
        isFalse,
      );
    });
  });

  group('mask and key panels', () {
    testWidgets(
      'editing writes through one transaction and undoes in one step',
      (tester) async {
        tester.view.physicalSize = const Size(700, 2000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final id = editor.project.clips.first.id;
        editor.beginTransaction();
        await tester.pumpWidget(
          ListenableBuilder(
            listenable: editor,
            builder: (_, _) => host(
              Column(
                children: [
                  MaskEditor(
                    mask: editor.project.clips.first.mask,
                    onChanged: (m) => editor.updateMask(id, m),
                  ),
                  KeyEditor(
                    keyValue: editor.project.clips.first.key,
                    onChanged: (k) => editor.updateChromaKey(id, k),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.text('Ellipse'));
        await tester.pump();
        expect(editor.project.clips.first.mask?.shape, MaskShape.ellipse);
        await tester.tap(find.byKey(const ValueKey('mask-invert')));
        await tester.pump();
        expect(editor.project.clips.first.mask?.invert, isTrue);
        await tester.tap(find.text('Green screen'));
        await tester.pump();
        expect(editor.project.clips.first.key?.color, ChromaKey.green);
        await tester.tap(find.text('Blue screen'));
        await tester.pump();
        expect(editor.project.clips.first.key?.color, ChromaKey.blue);
        await tester.drag(
          find.byKey(const ValueKey('key-hue')),
          const Offset(30, 0),
        );
        await tester.pump();
        expect(editor.project.clips.first.key?.color, isNot(ChromaKey.blue));
        editor.commitTransaction();
        editor.undo();
        expect(editor.project.clips.first.mask, isNull);
        expect(editor.project.clips.first.key, isNull);
      },
    );

    testWidgets('both editors fit 320dp wide at 1.4x text in every state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final failures = <String>[];
      for (final shape in MaskShape.values) {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 900),
              textScaler: TextScaler.linear(1.4),
            ),
            child: host(
              Column(
                children: [
                  MaskEditor(
                    mask: ClipMask(shape: shape),
                    onChanged: (_) {},
                    hint: 'hint',
                  ),
                  KeyEditor(keyValue: const ChromaKey(), onChanged: (_) {}),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        final error = tester.takeException();
        if (error != null) {
          failures.add(
            '$shape: ${(error as FlutterError).toStringDeep().split('\n').where((l) => l.contains('.dart:') || l.contains('overflowed')).take(3).join(' | ')}',
          );
        }
        while (tester.takeException() != null) {}
      }
      expect(failures, isEmpty);
    });
  });

  group('colour selection (qualifier)', () {
    test('round trip, validation, native names and one-step undo', () async {
      final editor = await controller(null);
      final id = editor.project.clips.first.id;
      expect(transitionProject().toJson().toString().contains('qual'), isFalse);
      const q = ClipQualifier(hue: 220, width: 40, hueShift: 90, satGain: 1.4);
      editor.updateQualifier(id, q);
      final back = PikoProject.fromJson(
        Map<String, dynamic>.from(editor.project.toJson() as Map),
      );
      expect(back.clips.first.qual, q);
      expect(
        ((NativeMedia().projectPayload(editor.project)['clips'] as List)[0]
            as Map)['qual'],
        isNotNull,
      );
      editor.undo();
      expect(editor.project.clips.first.qual, isNull);
      for (final bad in [
        const ClipQualifier(hue: 400),
        const ClipQualifier(width: 1),
        const ClipQualifier(satGain: 3),
        const ClipQualifier(lumGain: 2),
      ]) {
        expect(bad.validate, throwsFormatException);
      }
      final kotlin = File(
        'android/app/src/main/kotlin/app/piko/piko/Compositing.kt',
      ).readAsStringSync();
      for (final k in [
        '"hue"',
        '"width"',
        '"soft"',
        '"floor"',
        '"shift"',
        '"sat"',
        '"lum"',
      ]) {
        expect(kotlin, contains(k));
      }
      expect(const ClipQualifier().isNeutral, isTrue);
    });

    testWidgets('picking a colour and shifting it edits the clip; fits 320dp', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(700, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final id = editor.project.clips.first.id;
      editor.beginTransaction();
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: editor,
          builder: (_, _) => host(
            QualifierEditor(
              qual: editor.project.clips.first.qual,
              onChanged: (q) => editor.updateQualifier(id, q),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Blue'));
      await tester.pump();
      expect(editor.project.clips.first.qual?.hue, 220);
      await tester.drag(find.byType(Slider).at(4), const Offset(60, 0));
      await tester.pump();
      expect(editor.project.clips.first.qual?.isNeutral, isFalse);
      editor.commitTransaction();
      editor.undo();
      expect(editor.project.clips.first.qual, isNull);

      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 900),
            textScaler: TextScaler.linear(1.4),
          ),
          child: host(
            QualifierEditor(qual: const ClipQualifier(), onChanged: (_) {}),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
