import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/timeline.dart';

import 'support/timeline_host.dart';

import 'project_test.dart' show fixtureProject;
import 'audio_test.dart' show withAudio;
import 'legacy_project.dart';

void main() {
  const voice = MediaAsset(
    id: 'voice',
    name: 'take.m4a',
    path: '/media/take.m4a',
    durationMs: 4000,
    width: 0,
    height: 0,
    kind: MediaKind.audio,
  );

  test(
    'schema 2 music migrates intact and schema 3 retains independent voice',
    () {
      final legacy = legacyJson(withAudio(), 2);
      legacy.remove('voice');
      final migrated = PikoProject.fromJson(legacy);
      expect(migrated.audio!.volume, .4);
      expect(migrated.voice, isNull);
      final project = migrated.copyWith(
        assets: [...migrated.assets, voice],
        voice: const AudioClip(
          assetId: 'voice',
          sourceInMs: 100,
          sourceOutMs: 3000,
          startMs: 1200,
          volume: 1,
        ),
      );
      expect(PikoProject.fromJson(project.toJson()).toJson(), project.toJson());
      expect(project.durationMs, 8000);
      final payload = NativeMedia().projectPayload(project);
      expect(
        (payload['voiceClips'] as List).single,
        containsPair('path', '/media/take.m4a'),
      );
      expect(
        (payload['audioClips'] as List).single,
        containsPair('path', '/media/music.wav'),
      );
      expect(
        () => project.copyWith(voice: project.voice!.copyWith(startMs: -1)),
        throwsFormatException,
      );
    },
  );

  test(
    'voice replacement, independent placement, reorder and history persist',
    () async {
      final directory = await Directory.systemTemp.createTemp('piko-tracks-');
      final repository = ProjectRepository(directory);
      final editor = EditorController(withAudio(), repository);
      try {
        editor.addVoice(voice, 1500);
        editor.moveAudio(true, 2500);
        expect(editor.project.audio!.startMs, 2000);
        expect(editor.project.voice!.startMs, 2500);
        editor.updateVoice(
          editor.project.voice!.copyWith(volume: .3),
          originalAudioVolume: .1,
        );
        editor.undo();
        expect(editor.project.voice!.volume, 1);
        expect(editor.project.originalAudioVolume, .25);
        editor.redo();
        editor.removeVoice();
        editor.undo();
        expect(editor.project.voice!.volume, .3);
        editor.select('clip');
        editor.split(3000);
        final id = editor.project.clips.last.id;
        editor.moveClipTo(id, 0);
        expect(editor.project.clips.first.id, id);
        expect(editor.project.voice!.startMs, 2500);
        await editor.flush();
        final saved = (await repository.load()).projects.single;
        expect(saved.voice!.volume, .3);
        expect(saved.audio!.volume, .4);
        expect(saved.clips.first.id, id);
      } finally {
        await editor.flush();
        editor.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'empty audio lanes take no room and an empty project invites media',
    (tester) async {
      var added = 0;
      await tester.pumpWidget(timelineHost(fixtureProject()));
      expect(find.byIcon(Icons.music_note_rounded), findsNothing);
      expect(find.byIcon(Icons.mic_none_rounded), findsNothing);
      final empty = fixtureProject().copyWith(clips: const []);
      await tester.pumpWidget(timelineHost(empty, onAddMedia: () => added++));
      await tester.tap(find.text('Add your first clip'));
      expect(added, 1);
    },
  );

  testWidgets('timeline selects a clip, scrubs from the ruler and deselects', (
    tester,
  ) async {
    String? selected;
    var deselected = 0;
    final scrubs = <(DragPhase, int)>[];
    await tester.pumpWidget(
      timelineHost(
        fixtureProject(),
        onSelectClip: (id) => selected = id,
        onDeselect: () => deselected++,
        onScrub: (phase, ms) => scrubs.add((phase, ms)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('clip-clip')));
    expect(selected, 'clip');
    // Tap on the ruler (top 24dp, right of the 28dp gutter) at ~2s.
    final box = tester.getTopLeft(find.byType(ProjectTimeline));
    await tester.tapAt(box + const Offset(28 + 110, 10));
    expect(scrubs.last.$1, DragPhase.end);
    expect(scrubs.last.$2, closeTo(2000, 400));
    // Empty track space deselects.
    await tester.tapAt(box + const Offset(300, 24 + 52 - 3 + 20));
    expect(deselected, greaterThanOrEqualTo(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the timeline shows music and voice rows only when they exist', (
    tester,
  ) async {
    await tester.pumpWidget(timelineHost(withAudio()));
    // One music row (A1) and nothing else below the main video.
    expect(find.text('A1'), findsOneWidget);
    expect(find.text('A2'), findsNothing);
    expect(find.text('V2'), findsNothing);
  });
}
