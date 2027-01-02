import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/timeline.dart' show TimelineSelection;

import 'support/timeline_host.dart';

const _audio = MediaAsset(
  id: 'extracted',
  name: 'walk (audio).m4a',
  path: '/media/extracted.m4a',
  durationMs: 10000,
  width: 0,
  height: 0,
  kind: MediaKind.audio,
);

const _song = MediaAsset(
  id: 'song',
  name: 'song.m4a',
  path: '/media/song.m4a',
  durationMs: 60000,
  width: 0,
  height: 0,
  kind: MediaKind.audio,
);

/// Two clips of one 10 s video: a (1000..4000) and b (5000..9000).
PikoProject twoClips() =>
    PikoProject.create('Links', ProjectFrame.landscape).copyWith(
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
        TimelineClip(
          id: 'a',
          assetId: 'v',
          sourceInMs: 1000,
          sourceOutMs: 4000,
        ),
        TimelineClip(
          id: 'b',
          assetId: 'v',
          sourceInMs: 5000,
          sourceOutMs: 9000,
        ),
      ],
    );

void main() {
  late Directory dir;
  late EditorController editor;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_links');
    editor = EditorController(twoClips(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  TimelineClip clip(String id) =>
      editor.project.clips.firstWhere((c) => c.id == id);
  List<AudioClip> soundsOf(String clipId) => [
    for (final s in editor.project.audioClips)
      if (s.link?.clipId == clipId) s,
  ];
  AudioClip soundOf(String clipId) => soundsOf(clipId).single;
  void expectFollows(String clipId) {
    final s = soundOf(clipId);
    final c = clip(clipId);
    expect(
      (s.sourceInMs, s.sourceOutMs, s.startMs),
      (c.sourceInMs, c.sourceOutMs, editor.project.startOf(clipId)),
      reason: 'the sound of $clipId',
    );
  }

  group('the link', () {
    test('Extract audio links the sound, and it travels through JSON', () {
      final s = editor.extractAudio('b', _audio);
      expect(s.link, const AudioLink('b', 'v'));
      final json = s.toJson();
      expect(json['link'], {'clip': 'b', 'asset': 'v'});
      expect(AudioClip.fromJson(json).link, s.link);
      expect(
        AudioClip.fromJson(Map.of(json)..remove('link')).link,
        isNull,
        reason: 'older projects have no links',
      );
      expect(AudioLink.fromJson({'clip': '', 'asset': 'v'}), isNull);
      editor.project.validate();
    });

    test('the sound follows trims and moves of its clip', () {
      editor.extractAudio('b', _audio);
      expectFollows('b');
      editor.trim('b', 6000, 8500);
      expectFollows('b');
      expect(soundOf('b').startMs, 3000);
      // Trimming the clip before it ripples b, and its sound, to the left.
      editor.trim('a', 2000, 4000);
      expectFollows('b');
      expect(soundOf('b').startMs, 2000);
      editor.moveClipTo('b', 0);
      expectFollows('b');
      expect(soundOf('b').startMs, 0);
      editor.undo();
      expectFollows('b');
      editor.project.validate();
    });

    test('a split clip keeps its sound in both halves', () {
      editor.extractAudio('b', _audio);
      editor.select('b');
      expect(editor.split(5000), isTrue);
      final right = editor.project.clips.last;
      expectFollows('b');
      expectFollows(right.id);
      expect(soundOf('b').sourceOutMs, soundOf(right.id).sourceInMs);
      expect(soundOf('b').track, soundOf(right.id).track);
      editor.undo();
      expect(editor.project.audioClips.length, 1);
    });

    test('a duplicated clip brings a copy of its sound; deleting a clip deletes its sound', () {
      editor.extractAudio('a', _audio);
      editor.select('a');
      editor.duplicateSelected();
      final copy = editor.project.clips[1];
      expect(copy.muted, isTrue);
      expectFollows('a');
      expectFollows(copy.id);
      editor.select(copy.id);
      editor.removeSelected();
      expect(soundsOf(copy.id), isEmpty);
      expect(editor.removeClips({'a'}), 1);
      expect(editor.project.audioClips, isEmpty);
      editor.undo();
      expectFollows('a');
    });

    test('the link rests while the clip plays at another speed', () {
      editor.extractAudio('a', _audio);
      final before = soundOf('a');
      editor.updateSpeed('a', ClipSpeed.twice);
      expect(linkedPlacement(editor.project, soundOf('a')), isNull);
      // b moved left as a got shorter; a's sound stays put.
      expect(soundOf('a').startMs, before.startMs);
      editor.trim('a', 1500, 4000);
      expect(soundOf('a').sourceInMs, before.sourceInMs);
      editor.updateSpeed('a', ClipSpeed.normal);
      expectFollows('a');
    });

    test('Unlink lets the sound go its own way', () {
      editor.extractAudio('b', _audio);
      editor.unlinkSound(soundOf('b').id);
      final s = editor.project.audioClips.single;
      expect(s.link, isNull);
      editor.trim('a', 2000, 4000);
      expect(editor.project.audioClips.single.startMs, s.startMs);
      editor.undo();
      editor.undo();
      expect(soundOf('b').link, isNotNull);
    });

    test('Restore sound removes the sound taken out, in one step', () {
      editor.extractAudio('a', _audio);
      expect(editor.restoreClipSound('a'), 1);
      expect(clip('a').muted, isFalse);
      expect(editor.project.audioClips, isEmpty);
      editor.undo();
      expect(clip('a').muted, isTrue);
      expect(soundsOf('a').length, 1);
    });

    test('splitting or duplicating the sound itself gives free sounds', () {
      editor.extractAudio('a', _audio);
      final id = soundOf('a').id;
      editor.duplicateSound(false, id);
      expect(editor.project.audioClips.where((s) => s.link == null).length, 1);
      editor.undo();
      expect(editor.splitSound(false, id, 1500), isTrue);
      expect(editor.project.audioClips.length, 2);
      expect(editor.project.audioClips.every((s) => s.link == null), isTrue);
    });

    test('a followed sound finds a free row when its own is taken', () {
      editor.extractAudio('b', _audio);
      final row = soundOf('b').track;
      // A song sits on that row from 0 to 2.5 s; moving b to the start must not stack on it.
      editor.addAudio(_song);
      final song = editor.project.audioClips.firstWhere(
        (s) => s.id != soundOf('b').id,
      );
      editor.updateSound(
        false,
        song.copyWith(startMs: 0, sourceInMs: 0, sourceOutMs: 2500, track: row),
      );
      editor.moveClipTo('b', 0);
      expectFollows('b');
      expect(soundOf('b').track, isNot(row));
    });
  });

  group('on the timeline', () {
    testWidgets(
      'linked clip and sound show a link; the sound has no trim handles',
      (tester) async {
        final sound = editor.extractAudio('b', _audio);
        await tester.pumpWidget(
          timelineHost(
            editor.project,
            selection: TimelineSelection.sound,
            selectedId: sound.id,
            onTrimAudio: (_, _) {},
          ),
        );
        expect(find.byKey(const ValueKey('clip-link-b')), findsOneWidget);
        expect(find.byKey(const ValueKey('clip-link-a')), findsNothing);
        expect(find.byKey(ValueKey('sound-link-${sound.id}')), findsOneWidget);
        expect(
          find.byKey(ValueKey('trim-start-music-${sound.id}')),
          findsNothing,
        );

        editor.unlinkSound(sound.id);
        await tester.pumpWidget(
          timelineHost(
            editor.project,
            selection: TimelineSelection.sound,
            selectedId: sound.id,
            onTrimAudio: (_, _) {},
          ),
        );
        expect(find.byKey(ValueKey('sound-link-${sound.id}')), findsNothing);
        expect(
          find.byKey(ValueKey('trim-start-music-${sound.id}')),
          findsOneWidget,
        );
      },
    );
  });
}
