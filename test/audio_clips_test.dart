import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/audio_layout.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/audio_track.dart';
import 'package:piko/ui/timeline.dart';

import 'support/timeline_host.dart';

import 'audio_test.dart' show withAudio, music;
import 'audio_fades_test.dart' show fadeProject;
import 'legacy_project.dart';

PikoProject multiple() {
  final base = withAudio();
  return base.copyWith(
    audioClips: [
      base.audio!.copyWith(
        id: 'a',
        startMs: 0,
        sourceInMs: 500,
        sourceOutMs: 3500,
      ),
      base.audio!.copyWith(
        id: 'b',
        startMs: 1000,
        sourceInMs: 1000,
        sourceOutMs: 4000,
        volume: .8,
      ),
    ],
    voiceClips: [
      base.audio!.copyWith(
        id: 'take',
        startMs: 500,
        sourceInMs: 0,
        sourceOutMs: 2000,
      ),
    ],
  );
}

void main() {
  test('schemas 1 through 8 migrate single placements deterministically without losing edits', () {
    final base = fadeProject();
    for (var version = 1; version <= 8; version++) {
      final json = legacyJson(base, version);
      final a = PikoProject.fromJson(json), b = PikoProject.fromJson(json);
      expect(a.audioClips.length, version >= 2 ? 1 : 0);
      expect(a.voiceClips.length, version >= 3 ? 1 : 0);
      expect(a.toJson(), b.toJson());
      if (version >= 2) {
        expect(a.audio!.id, 'legacy-audio');
        expect(a.audio!.sourceOutMs, base.audio!.sourceOutMs);
        expect(a.audio!.fadeOutMs, 2000);
      }
      if (version >= 3) expect(a.voice!.id, 'legacy-voice');
      expect(a.clips.single.toJson(), base.clips.single.toJson());
      expect(a.toJson()['schemaVersion'], 17);
      expect(PikoProject.fromJson(a.toJson()).toJson(), a.toJson());
    }
  });
  test('canonical lists require stable identities and retain every placement on round trip', () {
    final p = multiple();
    expect(PikoProject.fromJson(p.toJson()).toJson(), p.toJson());
    expect(() => p.audioClips.add(p.audio!), throwsUnsupportedError);
    expect(
      () => p.copyWith(audioClips: [p.audio!, p.audio!]),
      throwsFormatException,
    );
    final missing = p.toJson()
      ..['audioClips'] = [p.audio!.toJson()..remove('id')];
    expect(() => PikoProject.fromJson(missing), throwsFormatException);
    expect(
      () => p.copyWith(
        audio: p.audio!.copyWith(
          envelope: const AudioEnvelope(
            sourceInMs: 0,
            sourceOutMs: 1000,
            fadeInMs: 900,
            fadeOutMs: 900,
          ),
        ),
      ),
      throwsFormatException,
    );
  });
  test('append, targeted updates, removal, undo, redo and reopening preserve other clips', () async {
    final dir = await Directory.systemTemp.createTemp('piko-audio-clips-');
    final e = EditorController(withAudio(), ProjectRepository(dir));
    try {
      final added = e.addAudio(music, startMs: 1000);
      final take = e.addVoice(music, 500);
      e.addVoice(music, 4000);
      expect(e.project.assets.where((a) => a.id == music.id).length, 1);
      expect(e.project.audioClips.map((c) => c.id).toSet().length, 2);
      e.updateSound(false, added.copyWith(volume: .2));
      expect(e.project.audio!.volume, .4);
      expect(e.project.audioClips.last.volume, .2);
      e.moveSound(true, take.id, 2000);
      expect(e.project.voiceClips.last.startMs, 4000);
      e.removeSound(false, added.id);
      expect(e.project.audioClips.length, 1);
      expect(() => e.updateSound(false, added), throwsArgumentError);
      e.undo();
      expect(e.project.audioClips.last.volume, .2);
      e.redo();
      expect(e.project.audioClips.length, 1);
      e.undo();
      await e.flush();
      final saved = (await e.repository.load()).projects.single;
      expect(saved.toJson(), e.project.toJson());
      expect(saved.voiceClips.map((c) => c.startMs), [2000, 4000]);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });
  test('splitting inside a fade retains the source envelope; only range or fade changes retime it', () async {
    final dir = await Directory.systemTemp.createTemp('piko-audio-split-');
    final p = withAudio();
    final original = p.audio!.copyWith(
      startMs: 1000,
      sourceInMs: 500,
      sourceOutMs: 4500,
      fadeInMs: 2000,
      fadeOutMs: 1000,
    );
    final e = EditorController(
      p.copyWith(audio: original),
      ProjectRepository(dir),
    );
    try {
      expect(e.splitSound(false, original.id, 1050), false);
      expect(e.splitSound(false, original.id, 1500), true);
      final right = e.project.audioClips.last;
      expect(
        e.project.audioClips.map(
          (c) => [c.sourceInMs, c.sourceOutMs, c.startMs],
        ),
        [
          [500, 1000, 1000],
          [1000, 4500, 1500],
        ],
      );
      final envelope = right.envelope!;
      expect(envelope.gainAt(1000), .25);
      expect(e.project.audio!.envelope!.toJson(), envelope.toJson());
      expect(envelope.gainAt(999), closeTo(envelope.gainAt(1000), .001));
      expect(e.splitSound(false, right.id, 2500), true);
      final last = e.project.audioClips.last;
      e.moveSound(false, last.id, 4000);
      e.updateSound(false, e.project.audioClips.last.copyWith(volume: .2));
      expect(e.project.audioClips.last.envelope, same(envelope));
      e.updateSound(false, e.project.audio!.copyWith(sourceOutMs: 950));
      expect(e.project.audio!.envelope, isNull);
      expect(e.project.audioClips.last.envelope, same(envelope));
      e.undo();
      expect(e.project.audio!.envelope, same(envelope));
      e.updateSound(false, e.project.audio!.copyWith(fadeInMs: 100));
      expect(e.project.audio!.envelope, isNull);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });
  test('video cutoff preserves every sound source and native payload includes all identities', () {
    final p = multiple();
    final shortened = p.copyWith(
      clips: [
        p.clips.single.copyWith(sourceOutMs: p.clips.single.sourceInMs + 1200),
      ],
    );
    expect(
      shortened.audioClips.last.audibleDurationMs(shortened.durationMs),
      200,
    );
    expect(shortened.audioClips.last.sourceOutMs, 4000);
    final payload = NativeMedia().projectPayload(shortened);
    expect((payload['audioClips'] as List).length, 2);
    expect((payload['voiceClips'] as List).length, 1);
    final last = (payload['audioClips'] as List).last as Map;
    expect(last['id'], 'b');
    expect(last['path'], music.path);
    expect(last['volume'], .8);
  });
  test('timeline rows expose overlaps and invisible clips while packing adjacent items together', () {
    final a = multiple().audio!;
    final clips = [
      a,
      a.copyWith(id: 'b', startMs: 1000),
      a.copyWith(id: 'c', startMs: 3000),
      a.copyWith(id: 'outside-a', startMs: 9000),
      a.copyWith(id: 'outside-b', startMs: 10000),
    ];
    final rows = audioRows(clips, 8000);
    expect(rows.map((r) => r.map((c) => c.id).toList()), [
      ['a', 'c'],
      ['b'],
      ['outside-a'],
      ['outside-b'],
    ]);
    expect(clips.length, 5);
  });
  testWidgets('each overlapping tile edits and moves its own identity', (
    tester,
  ) async {
    String? edited, moved;
    int? position;
    await tester.pumpWidget(
      timelineHost(
        multiple(),
        selection: TimelineSelection.sound,
        selectedId: 'b',
        onSelectSound: (voice, id) => edited = id,
        onMoveAudio: (voice, id, ms) {
          moved = id;
          position = ms;
        },
      ),
    );
    final second = find.byKey(const ValueKey('sound-tile-music-b'));
    await tester.tap(second);
    expect(edited, 'b');
    await tester.drag(second, const Offset(55, 0));
    await tester.pumpAndSettle();
    expect(moved, 'b');
    // The other clip owns 0..3000 on this track: preview and drop both
    // settle at its end instead of jumping there only after release.
    expect(position, 3000);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'clip action menu removes the chosen placement and offers a split at the playhead',
    (tester) async {
      String? removed, split;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioTrackPanel(
              project: multiple(),
              enabled: true,
              positionMs: 2000,
              onImport: () {},
              onEdit: (_) {},
              onRemove: (c) => removed = c.id,
              onSplit: (c) => split = c.id,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Music clip 2 actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Split at playhead'));
      await tester.pumpAndSettle();
      expect(split, 'b');
      await tester.tap(find.byTooltip('Music clip 2 actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove clip'));
      await tester.pumpAndSettle();
      expect(removed, 'b');
      expect(tester.takeException(), isNull);
    },
  );
}
