import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/visual_sheets.dart';

import 'audio_test.dart' show withAudio;
import 'project_test.dart' show fixtureProject;
import 'legacy_project.dart';

const grade = ClipColor(exposure: 1, contrast: .3, saturation: -.6, warmth: .4);

Widget sheetHost(ValueChanged<ClipColor?> onResult) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () async => onResult(
          await showModalBottomSheet<ClipColor>(
            context: context,
            isScrollControlled: true,
            builder: (_) => const ColorSheet(initial: grade),
          ),
        ),
        child: const Text('Open color'),
      ),
    ),
  ),
);

void main() {
  test('schemas 1–4 migrate to neutral and preserve existing video and audio edits', () {
    final base = withAudio();
    final project = base.copyWith(
      voice: base.audio!.copyWith(volume: .8),
      clips: [
        base.clips.single.copyWith(
          transform: const ClipTransform(rotation: 90),
          title: const ClipTitle(
            text: 'Hello',
            sourceInMs: 1000,
            sourceOutMs: 5000,
          ),
        ),
      ],
    );
    for (var version = 1; version <= 4; version++) {
      final json = legacyJson(project, version);
      final clip = (json['clips'] as List).single as Map;
      clip.remove('color');
      if (version < 4) {
        clip.remove('title');
        clip.remove('transform');
      }
      final restored = PikoProject.fromJson(json);
      expect(restored.clips.single.color.toJson(), const ClipColor().toJson());
      expect(restored.durationMs, project.durationMs);
      expect(
        restored.audio?.toJson(),
        version == 1
            ? null
            : project.audio!.copyWith(id: 'legacy-audio').toJson(),
      );
      expect(
        restored.voice?.toJson(),
        version < 3
            ? null
            : project.voice!.copyWith(id: 'legacy-voice').toJson(),
      );
      if (version == 4) {
        expect(restored.clips.single.title!.text, 'Hello');
        expect(restored.clips.single.transform.rotation, 90);
      }
      expect(restored.toJson()['schemaVersion'], 17);
    }
    final edited = project.copyWith(
      clips: [project.clips.single.copyWith(color: grade)],
    );
    expect(PikoProject.fromJson(edited.toJson()).toJson(), edited.toJson());
    final nativeClip =
        (NativeMedia().projectPayload(edited)['clips'] as List).single as Map;
    expect(nativeClip['color'], grade.toJson());
    expect(nativeClip['transform'], project.clips.single.transform.toJson());
    expect(nativeClip['title'], project.clips.single.title!.toJson());
  });

  test('non-finite and out-of-range color values cannot enter a project', () {
    final project = fixtureProject();
    for (final color in [
      grade.copyWith(exposure: -2.01),
      grade.copyWith(exposure: 2.01),
      grade.copyWith(exposure: double.nan),
      grade.copyWith(contrast: 1.01),
      grade.copyWith(contrast: -1.01),
      grade.copyWith(saturation: double.infinity),
      grade.copyWith(saturation: -1.01),
      grade.copyWith(warmth: 1.01),
      grade.copyWith(warmth: double.negativeInfinity),
    ]) {
      expect(
        () => project.copyWith(
          clips: [project.clips.single.copyWith(color: color)],
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'color history, split, trim, reorder and save preserve other edits',
    () async {
      final directory = await Directory.systemTemp.createTemp('piko-color-');
      final repository = ProjectRepository(directory);
      final base = withAudio();
      final editor = EditorController(
        base.copyWith(
          clips: [
            base.clips.single.copyWith(
              transform: const ClipTransform(rotation: 90),
              title: const ClipTitle(
                text: 'Keep me',
                sourceInMs: 1000,
                sourceOutMs: 5000,
              ),
            ),
          ],
        ),
        repository,
      );
      try {
        editor.updateColor('clip', const ClipColor());
        expect(editor.canUndo, false);
        editor.updateColor('clip', grade);
        editor.updateColor('clip', grade.copyWith());
        editor.undo();
        expect(editor.project.clips.single.color.exposure, 0);
        expect(editor.canUndo, false);
        editor.redo();
        expect(editor.project.clips.single.color.toJson(), grade.toJson());
        expect(editor.split(3000), true);
        editor.trim(editor.selectedId!, 5000, 8000);
        editor.moveSelected(-1);
        expect(editor.project.clips.first.sourceInMs, 5000);
        for (final clip in editor.project.clips) {
          expect(clip.color.toJson(), grade.toJson());
          expect(clip.transform.rotation, 90);
          expect(clip.title!.text, 'Keep me');
        }
        editor.updateColor(editor.selectedId!, const ClipColor());
        editor.undo();
        await editor.flush();
        final saved = (await repository.load()).projects.single;
        expect(saved.toJson(), editor.project.toJson());
        expect(saved.assets.first.durationMs, 10000);
        expect(saved.audio!.toJson(), base.audio!.toJson());
        expect(saved.originalAudioVolume, base.originalAudioVolume);
      } finally {
        await editor.flush();
        editor.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  testWidgets('color sliders stage changes and Apply returns all four values', (
    tester,
  ) async {
    ClipColor? result;
    await tester.pumpWidget(sheetHost((value) => result = value));
    await tester.tap(find.text('Open color'));
    await tester.pumpAndSettle();
    final exposure = find.byType(Slider).first;
    await tester.tapAt(tester.getCenter(exposure) - const Offset(100, 0));
    await tester.pump();
    expect(result, isNull);
    await tester.ensureVisible(find.text('Apply color'));
    await tester.tap(find.text('Apply color'));
    await tester.pumpAndSettle();
    expect(result!.exposure, lessThan(grade.exposure));
    expect(result!.contrast, grade.contrast);
    expect(result!.saturation, grade.saturation);
    expect(result!.warmth, grade.warmth);
  });

  testWidgets(
    'Reset is staged, Cancel discards it, and Apply commits neutral',
    (tester) async {
      ClipColor? result;
      await tester.pumpWidget(sheetHost((value) => result = value));
      await tester.tap(find.text('Open color'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reset color'));
      await tester.tap(find.text('Reset color'));
      await tester.pump();
      expect(result, isNull);
      await tester.ensureVisible(find.byTooltip('Cancel changes'));
      await tester.tap(find.byTooltip('Cancel changes'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open color'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Slider>(find.byType(Slider).first).value,
        grade.exposure,
      );
      await tester.ensureVisible(find.text('Reset color'));
      await tester.tap(find.text('Reset color'));
      await tester.pump();
      await tester.ensureVisible(find.text('Apply color'));
      await tester.tap(find.text('Apply color'));
      await tester.pumpAndSettle();
      expect(result!.toJson(), const ClipColor().toJson());
    },
  );
}
