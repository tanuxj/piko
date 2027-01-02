import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';

import 'support/timeline_host.dart';

const _song = MediaAsset(
  id: 'song',
  name: 'song.m4a',
  path: '/media/song.m4a',
  durationMs: 3000,
  width: 0,
  height: 0,
  kind: MediaKind.audio,
);

/// Two clips, a song on music row 0 and one on row 1, a layer on track 0.
PikoProject base() =>
    PikoProject.create('Locks', ProjectFrame.landscape).copyWith(
      assets: const [
        MediaAsset(
          id: 'v',
          name: 'walk.mp4',
          path: '/media/walk.mp4',
          durationMs: 10000,
          width: 1920,
          height: 1080,
        ),
        _song,
      ],
      clips: const [
        TimelineClip(id: 'a', assetId: 'v', sourceInMs: 0, sourceOutMs: 4000),
        TimelineClip(
          id: 'b',
          assetId: 'v',
          sourceInMs: 4000,
          sourceOutMs: 8000,
        ),
      ],
      audioClips: const [
        AudioClip(id: 's0', assetId: 'song', sourceInMs: 0, sourceOutMs: 3000),
        AudioClip(
          id: 's1',
          assetId: 'song',
          sourceInMs: 0,
          sourceOutMs: 3000,
          track: 1,
        ),
      ],
      overlays: const [
        VideoOverlay(
          id: 'o',
          assetId: 'v',
          sourceInMs: 0,
          sourceOutMs: 2000,
          startMs: 1000,
        ),
      ],
    );

void main() {
  late Directory dir;
  late EditorController editor;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_locks');
    editor = EditorController(base(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  AudioClip sound(String id) =>
      editor.project.audioClips.firstWhere((s) => s.id == id);

  group('keys and labels', () {
    test('rows are named the way the timeline labels them', () {
      final p = editor.project.copyWith(
        voiceClips: const [
          AudioClip(
            id: 'v0',
            assetId: 'song',
            sourceInMs: 0,
            sourceOutMs: 3000,
          ),
        ],
      );
      expect(TrackLock.label(p, TrackLock.video), 'V1');
      expect(TrackLock.label(p, TrackLock.overlay(0)), 'V2');
      expect(TrackLock.label(p, TrackLock.sound(false, 1)), 'A2');
      expect(TrackLock.label(p, TrackLock.sound(true, 0)), 'A3');
      expect(TrackLock.valid('music:3'), isTrue);
      expect(TrackLock.valid('text'), isFalse);
    });

    test('locks are saved, and unknown ones are dropped on load', () {
      editor.toggleTrackLock(TrackLock.sound(false, 1));
      final json = editor.project.toJson();
      expect(json['lockedTracks'], ['music:1']);
      json['lockedTracks'] = ['music:1', 'text', 7];
      expect(PikoProject.fromJson(json).lockedTracks, {'music:1'});
      expect(
        base().toJson().containsKey('lockedTracks'),
        isFalse,
        reason: 'no locks, no key',
      );
    });
  });

  group('a locked row', () {
    test('refuses edits to what is on it, and says which row', () {
      expect(editor.toggleTrackLock(TrackLock.sound(false, 0)), isTrue);
      final before = editor.project;
      final refusals = editor.refusals;
      editor.updateSound(false, sound('s0').copyWith(volume: .2));
      expect(editor.project.audioClips, before.audioClips);
      expect(editor.refusals, refusals + 1);
      expect(editor.refusal, contains('A1 is locked'));
      // A move finds no room on a locked row.
      editor.moveSound(false, 's0', 2000);
      expect(sound('s0').startMs, 0);
      // Row 1 is free.
      editor.moveSound(false, 's1', 2000);
      expect(sound('s1').startMs, 2000);
    });

    test('V1 lock: clips stay, text on them can still change', () {
      editor.toggleTrackLock(TrackLock.video);
      final clips = editor.project.clips;
      editor.trim('a', 500, 4000);
      expect(editor.project.clips, clips);
      expect(editor.refusal, contains('V1 is locked'));
      editor.select('a');
      editor.updateTitle(
        'a',
        const ClipTitle(text: 'Hello', sourceInMs: 0, sourceOutMs: 2000),
      );
      expect(editor.project.clips.first.title?.text, 'Hello');
    });

    test('new sounds and layers skip locked rows', () {
      editor.toggleTrackLock(TrackLock.sound(false, 0));
      editor.toggleTrackLock(TrackLock.sound(false, 1));
      final added = editor.addAudio(_song, startMs: 5000);
      expect(added.track, 2, reason: 'rows 0 and 1 are free at 5 s but locked');
    });

    test('a linked sound still follows its clip onto a locked row', () {
      editor.toggleTrackLock(TrackLock.sound(false, 0));
      editor.toggleTrackLock(TrackLock.sound(false, 1));
      final s = editor.extractAudio(
        'b',
        const MediaAsset(
          id: 'x',
          name: 'b.m4a',
          path: '/media/x.m4a',
          durationMs: 10000,
          width: 0,
          height: 0,
          kind: MediaKind.audio,
        ),
      );
      expect(s.track, 2);
      editor.trim('a', 1000, 4000);
      expect(sound(s.id).startMs, 3000);
    });

    test('unlocking is one undo step; a row that empties loses its lock', () {
      editor.toggleTrackLock(TrackLock.overlay(0));
      expect(editor.project.lockedTracks, {'overlay:0'});
      editor.undo();
      expect(editor.project.lockedTracks, isEmpty);
      editor.redo();
      expect(editor.toggleTrackLock(TrackLock.overlay(0)), isFalse);
      expect(editor.project.lockedTracks, isEmpty);
      editor.toggleTrackLock(TrackLock.sound(false, 1));
      editor.removeSound(false, 's1');
      expect(editor.project.lockedTracks, {'music:1'}, reason: 'refused');
      editor.toggleTrackLock(TrackLock.sound(false, 1));
      editor.toggleTrackLock(TrackLock.sound(false, 0));
      editor.removeSound(false, 's1');
      expect(editor.project.lockedTracks, {'music:0'});
    });
  });

  test('a locked row keeps its lock when the rows close up', () {
    editor.toggleTrackLock(TrackLock.sound(false, 1));
    editor.removeSound(false, 's0');
    expect(sound('s1').track, 0);
    expect(editor.project.lockedTracks, {'music:0'});
    editor.undo();
    expect(editor.project.lockedTracks, {'music:1'});
  });

  group('on the timeline', () {
    testWidgets(
      'a locked row shows a lock, covers its clips and names itself',
      (tester) async {
        editor.toggleTrackLock(TrackLock.sound(false, 0));
        final tapped = <String>[];
        final locked = <String>[];
        String? selectedSound;
        await tester.pumpWidget(
          timelineHost(
            editor.project,
            onSelectSound: (_, id) => selectedSound = id,
            onToggleLock: tapped.add,
            onLockedTap: locked.add,
          ),
        );
        expect(find.byKey(const ValueKey('lock-music:0')), findsOneWidget);
        expect(find.byKey(const ValueKey('lock-music:1')), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey('sound-tile-music-s0')),
          warnIfMissed: false,
        );
        expect(selectedSound, isNull);
        expect(locked, ['A1']);
        await tester.tap(find.byKey(const ValueKey('sound-tile-music-s1')));
        expect(selectedSound, 's1');
        await tester.tap(find.byKey(const ValueKey('gutter-music:1')));
        expect(tapped, ['music:1']);
      },
    );
  });
}
