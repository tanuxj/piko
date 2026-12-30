import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/audio_track.dart';

import 'audio_test.dart' show withAudio;
import 'legacy_project.dart';

PikoProject fadeProject() {
  final base = withAudio();
  return base.copyWith(
    audio: base.audio!.copyWith(fadeInMs: 1000, fadeOutMs: 2000),
    voice: base.audio!.copyWith(volume: .8, fadeInMs: 500, fadeOutMs: 1000),
    clips: [base.clips.single.copyWith(color: const ClipColor(warmth: .3))],
  );
}

Widget sheetHost(PikoProject project, ValueChanged<AudioMixResult?> onResult) =>
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => onResult(
              await showModalBottomSheet<AudioMixResult>(
                context: context,
                isScrollControlled: true,
                builder: (_) => AudioMixSheet(project: project),
              ),
            ),
            child: const Text('Open fades'),
          ),
        ),
      ),
    );

void main() {
  test('schema 1–5 audio migrates without fades; schema 6 preserves independent ramps', () {
    final project = fadeProject();
    for (var version = 1; version <= 5; version++) {
      final json = legacyJson(project, version);
      for (final track in ['audio', 'voice']) {
        final audio = json[track] as Map;
        audio.remove('fadeInMs');
        audio.remove('fadeOutMs');
      }
      final restored = PikoProject.fromJson(json);
      if (version > 1) {
        expect(restored.audio!.fadeInMs, 0);
        expect(restored.audio!.fadeOutMs, 0);
        expect(restored.audio!.volume, project.audio!.volume);
      }
      if (version >= 3) {
        expect(restored.voice!.fadeInMs, 0);
        expect(restored.voice!.fadeOutMs, 0);
        expect(restored.voice!.volume, .8);
      }
      expect(restored.durationMs, project.durationMs);
    }
    final restored = PikoProject.fromJson(project.toJson());
    expect(restored.toJson(), project.toJson());
    expect(restored.toJson()['schemaVersion'], 17);
    final payload = NativeMedia().projectPayload(restored);
    expect(
      (payload['audioClips'] as List).single,
      containsPair('fadeOutMs', 2000),
    );
    expect(
      (payload['voiceClips'] as List).single,
      containsPair('fadeInMs', 500),
    );
    expect(restored.clips.single.color.warmth, .3);
  });

  test('invalid fades are rejected on music and voice', () {
    final project = fadeProject();
    for (final value in [-1, 10001]) {
      expect(
        () => project.copyWith(audio: project.audio!.copyWith(fadeInMs: value)),
        throwsFormatException,
      );
      expect(
        () =>
            project.copyWith(voice: project.voice!.copyWith(fadeOutMs: value)),
        throwsFormatException,
      );
    }
    final shortAssets = project.assets
        .map(
          (a) => a.kind == MediaKind.audio
              ? MediaAsset(
                  id: a.id,
                  name: a.name,
                  path: a.path,
                  durationMs: 1000,
                  width: 0,
                  height: 0,
                  kind: MediaKind.audio,
                )
              : a,
        )
        .toList();
    expect(
      () => project.copyWith(
        assets: shortAssets,
        audio: project.audio!.copyWith(
          sourceInMs: 0,
          sourceOutMs: 1000,
          fadeInMs: 0,
          fadeOutMs: 1001,
        ),
        removeVoice: true,
      ),
      throwsFormatException,
    );
  });

  test('fades fit audible duration proportionally without overlap or lost requests', () {
    for (final example in [
      [6000, 1000, 2000, 1000, 2000],
      [2000, 3000, 1000, 1500, 500],
      [1001, 1000, 1000, 500, 501],
      [1000, 0, 3000, 0, 1000],
      [1000, 3000, 0, 1000, 0],
      [0, 1000, 2000, 0, 0],
      [0, 0, 0, 0, 0],
      [1, 1000, 1000, 0, 1],
    ]) {
      final fitted = AudioFadeTimes.fit(example[0], example[1], example[2]);
      expect([fitted.fadeInMs, fitted.fadeOutMs], example.sublist(3));
    }
    final audio = fadeProject().audio!;
    final tiny = audio.effectiveFades(2500);
    expect([tiny.fadeInMs, tiny.fadeOutMs], [166, 334]);
    expect(audio.fadeInMs, 1000);
    expect(audio.fadeOutMs, 2000);
    expect(() => AudioFadeTimes.fit(-1, 0, 0), throwsFormatException);
  });

  test('independent fades survive moves, trims, reset, replace, history and reopening', () async {
    final directory = await Directory.systemTemp.createTemp('piko-fades-');
    final repository = ProjectRepository(directory);
    final editor = EditorController(fadeProject(), repository);
    try {
      editor.updateAudio(
        editor.project.audio!,
        editor.project.originalAudioVolume,
      );
      expect(editor.canUndo, false);
      editor.updateVoice(
        editor.project.voice!.copyWith(fadeInMs: 800, fadeOutMs: 1200),
      );
      expect(editor.project.audio!.fadeOutMs, 2000);
      editor.moveAudio(true, 3000);
      expect(editor.project.voice!.fadeInMs, 800);
      editor.trim('clip', 1000, 2000);
      expect(
        editor.project.audio!
            .effectiveFades(editor.project.durationMs)
            .fadeInMs,
        0,
      );
      expect(editor.project.audio!.fadeInMs, 1000);
      editor.undo();
      editor.updateAudio(
        editor.project.audio!.copyWith(sourceInMs: 1000, sourceOutMs: 1500),
        .25,
      );
      expect(
        editor.project.audio!
            .effectiveFades(editor.project.durationMs)
            .fadeOutMs,
        334,
      );
      editor.undo();
      editor.updateAudio(
        editor.project.audio!.copyWith(fadeInMs: 0, fadeOutMs: 0),
        .25,
      );
      editor.undo();
      editor.redo();
      expect(editor.project.audio!.fadeOutMs, 0);
      editor.undo();
      final asset = editor.project.audioAsset!;
      editor.addAudio(
        MediaAsset(
          id: 'replacement',
          name: asset.name,
          path: asset.path,
          durationMs: asset.durationMs,
          width: 0,
          height: 0,
          kind: MediaKind.audio,
        ),
      );
      expect(editor.project.audioClips.last.fadeInMs, 0);
      editor.undo();
      await editor.flush();
      final saved = (await repository.load()).projects.single;
      expect(saved.toJson(), editor.project.toJson());
      expect(saved.audio!.fadeOutMs, 2000);
      expect(saved.voice!.fadeOutMs, 1200);
      expect(saved.voice!.startMs, 3000);
      expect(saved.originalAudioVolume, .25);
      expect(saved.clips.single.color.warmth, .3);
    } finally {
      await editor.flush();
      editor.dispose();
      await directory.delete(recursive: true);
    }
  });

  testWidgets(
    'fade changes are staged and trim keeps requested durations until Apply',
    (tester) async {
      final project = fadeProject();
      AudioMixResult? result;
      await tester.pumpWidget(sheetHost(project, (value) => result = value));
      await tester.tap(find.text('Open fades'));
      await tester.pumpAndSettle();
      final slider = find.byKey(const ValueKey('audio-Fade in'));
      await tester.ensureVisible(slider);
      await tester.tapAt(tester.getCenter(slider));
      await tester.pumpAndSettle();
      expect(project.audio!.fadeInMs, 1000);
      expect(result, isNull);
      await tester.ensureVisible(find.byType(RangeSlider));
      tester.widget<RangeSlider>(find.byType(RangeSlider)).onChanged!(
        const RangeValues(1000, 1500),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply sound mix'));
      await tester.tap(find.text('Apply sound mix'));
      await tester.pumpAndSettle();
      expect(result!.audio!.fadeInMs, 5000);
      expect(result!.audio!.fadeOutMs, 2000);
      expect(result!.audio!.sourceOutMs, 1500);
      expect(result!.audio!.volume, .4);
      expect(result!.originalVolume, .25);
    },
  );

  testWidgets(
    'voice fade Reset is staged, Cancel discards, Apply returns neutral',
    (tester) async {
      final project = fadeProject();
      AudioMixResult? result;
      await tester.pumpWidget(
        sheetHost(
          project.copyWith(audio: project.voice),
          (value) => result = value,
        ),
      );
      await tester.tap(find.text('Open fades'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reset fades'));
      await tester.tap(find.text('Reset fades'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.ensureVisible(find.byTooltip('Cancel changes'));
      await tester.tap(find.byTooltip('Cancel changes'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open fades'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('audio-Fade in')))
            .value,
        500,
      );
      await tester.ensureVisible(find.text('Reset fades'));
      await tester.tap(find.text('Reset fades'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply sound mix'));
      await tester.tap(find.text('Apply sound mix'));
      await tester.pumpAndSettle();
      expect(result!.audio!.fadeInMs, 0);
      expect(result!.audio!.fadeOutMs, 0);
      expect(project.audio!.fadeInMs, 1000);
      expect(project.voice!.fadeInMs, 500);
    },
  );
}
