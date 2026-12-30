import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/audio_track.dart';

import 'project_test.dart' show fixtureProject;
import 'legacy_project.dart';

const music = MediaAsset(
  id: 'music',
  name: 'music.wav',
  path: '/media/music.wav',
  durationMs: 12000,
  width: 0,
  height: 0,
  kind: MediaKind.audio,
);
const audio = AudioClip(
  assetId: 'music',
  sourceInMs: 500,
  sourceOutMs: 11500,
  startMs: 2000,
  volume: .4,
);

PikoProject withAudio() => fixtureProject().copyWith(
  assets: [...fixtureProject().assets, music],
  audio: audio,
  originalAudioVolume: .25,
);

void main() {
  test(
    'version 1 migrates without changing video timing or original sound',
    () {
      final legacy = legacyJson(fixtureProject(), 1);
      legacy.remove('audio');
      legacy.remove('originalAudioVolume');
      for (final asset in legacy['assets'] as List) {
        (asset as Map).remove('kind');
      }
      final migrated = PikoProject.fromJson(legacy);
      expect(migrated.audio, isNull);
      expect(migrated.originalAudioVolume, 1);
      expect(migrated.assets.single.kind, MediaKind.video);
      expect(migrated.durationMs, 8000);
      expect(migrated.clips.single.sourceInMs, 1000);
      expect(migrated.toJson()['schemaVersion'], 17);
    },
  );

  test('audio and mix round-trip; effective audio stops at video end', () {
    final project = withAudio();
    expect(PikoProject.fromJson(project.toJson()).toJson(), project.toJson());
    expect(project.durationMs, 8000);
    expect(project.audio!.audibleDurationMs(project.durationMs), 6000);
    final outside = project.copyWith(audio: audio.copyWith(startMs: 9000));
    expect(outside.audio!.audibleDurationMs(outside.durationMs), 0);
    expect(outside.audio!.sourceOutMs, 11500);
  });

  test('invalid media kinds, bounds, placement and gains are rejected', () {
    final project = withAudio();
    for (final clip in [
      audio.copyWith(sourceInMs: -1),
      audio.copyWith(sourceOutMs: 13000),
      audio.copyWith(sourceOutMs: 500),
      audio.copyWith(startMs: -1),
      audio.copyWith(volume: double.nan),
      audio.copyWith(volume: 1.1),
      const AudioClip(assetId: 'asset', sourceInMs: 0, sourceOutMs: 1000),
    ]) {
      expect(() => project.copyWith(audio: clip), throwsFormatException);
    }
    for (final gain in [-.1, 1.1, double.infinity]) {
      expect(
        () => project.copyWith(originalAudioVolume: gain),
        throwsFormatException,
      );
    }
    expect(
      () => project.copyWith(
        clips: const [
          TimelineClip(
            id: 'bad',
            assetId: 'music',
            sourceInMs: 0,
            sourceOutMs: 1000,
          ),
        ],
      ),
      throwsFormatException,
    );
  });

  test('native payload keeps independent audio source range and gain', () {
    final payload = NativeMedia().projectPayload(withAudio());
    expect(payload['originalAudioVolume'], .25);
    final sound = (payload['audioClips'] as List).single;
    expect(sound, containsPair('path', '/media/music.wav'));
    expect(sound, containsPair('startMs', 2000));
    expect(sound, containsPair('sourceInMs', 500));
    expect(sound, containsPair('sourceOutMs', 11500));
    expect(sound, containsPair('volume', .4));
  });

  test(
    'audio edit, replacement and removal undo, redo and persist together',
    () async {
      final directory = await Directory.systemTemp.createTemp('piko-audio-');
      final repository = ProjectRepository(directory);
      final editor = EditorController(fixtureProject(), repository);
      try {
        editor.addAudio(music);
        editor.updateAudio(audio.copyWith(id: editor.project.audio!.id), .25);
        editor.undo();
        expect(editor.project.audio!.sourceInMs, 0);
        expect(editor.project.originalAudioVolume, 1);
        editor.redo();
        expect(editor.project.audio!.startMs, 2000);
        expect(editor.project.originalAudioVolume, .25);
        editor.removeAudio();
        expect(editor.project.audio, isNull);
        editor.undo();
        expect(editor.project.audio!.assetId, 'music');
        const replacement = MediaAsset(
          id: 'replacement',
          name: 'voice.wav',
          path: '/media/voice.wav',
          durationMs: 2000,
          width: 0,
          height: 0,
          kind: MediaKind.audio,
        );
        editor.addAudio(replacement);
        expect(editor.project.assets.length, 3);
        editor.undo();
        expect(editor.project.audio!.assetId, 'music');
        editor.redo();
        await editor.flush();
        final reopened = (await repository.load()).projects.single;
        expect(reopened.audioClips.map((c) => c.assetId), [
          'music',
          'replacement',
        ]);
        expect(reopened.originalAudioVolume, .25);
        expect(reopened.durationMs, 8000);
        expect(reopened.assets.length, 3);
      } finally {
        await editor.flush();
        editor.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'shortening or removing video keeps audio reversible and original intact',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'piko-audio-trim-',
      );
      final editor = EditorController(
        withAudio(),
        ProjectRepository(directory),
      );
      try {
        editor.trim('clip', 1000, 2000);
        expect(
          editor.project.audio!.audibleDurationMs(editor.project.durationMs),
          0,
        );
        expect(editor.project.audio!.sourceOutMs, 11500);
        editor.undo();
        expect(
          editor.project.audio!.audibleDurationMs(editor.project.durationMs),
          6000,
        );
        editor.removeSelected();
        expect(editor.project.durationMs, 0);
        expect(editor.project.audioAsset!.durationMs, 12000);
        editor.undo();
        expect(editor.project.durationMs, 8000);
      } finally {
        await editor.flush();
        editor.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'sound mix stages changes and returns one explicit apply result',
    (tester) async {
      AudioMixResult? result;
      final project = withAudio();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showModalBottomSheet<AudioMixResult>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => AudioMixSheet(project: project),
                  );
                },
                child: const Text('Open mix'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open mix'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mute Original video sound'));
      await tester.tap(find.byTooltip('Mute Added audio'));
      expect(project.originalAudioVolume, .25);
      expect(project.audio!.volume, .4);
      expect(result, isNull);
      await tester.ensureVisible(find.text('Apply sound mix'));
      await tester.tap(find.text('Apply sound mix'));
      await tester.pumpAndSettle();
      expect(result!.originalVolume, 0);
      expect(result!.audio!.volume, 0);
      expect(result!.audio!.startMs, 2000);
    },
  );
}
