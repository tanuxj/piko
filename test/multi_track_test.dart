import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/timeline.dart';

import 'project_test.dart' show fixtureProject;
import 'support/timeline_host.dart';

MediaAsset video(String id, int ms) => MediaAsset(
  id: id,
  name: '$id.mp4',
  path: '/owned/$id.mp4',
  durationMs: ms,
  width: 1920,
  height: 1080,
);

MediaAsset sound(String id, int ms) => MediaAsset(
  id: id,
  name: '$id.m4a',
  path: '/owned/$id.m4a',
  durationMs: ms,
  width: 0,
  height: 0,
  kind: MediaKind.audio,
);

/// An 8 s project (one clip) ready to take layers and sounds.
PikoProject base() => fixtureProject();

void main() {
  group('track placement rules', () {
    test('a clip that fits where it was dropped stays there', () {
      expect(
        freeStart(
          others: const [(0, 1000), (3000, 4000)],
          desired: 1500,
          durationMs: 1000,
          maxStart: 9000,
        ),
        1500,
      );
    });

    test('a blocked drop lands flush against the nearest neighbour', () {
      // Wanted 800..1800 but 0..1000 is taken: nearest is just after it (1000).
      expect(
        freeStart(
          others: const [(0, 1000), (3000, 4000)],
          desired: 800,
          durationMs: 1000,
          maxStart: 9000,
        ),
        1000,
      );
      // Wanted 2500..3500 collides with 3000..4000: it fits before it (2000) or after (4000).
      expect(
        freeStart(
          others: const [(0, 1000), (3000, 4000)],
          desired: 2500,
          durationMs: 1000,
          maxStart: 9000,
        ),
        2000,
      );
    });

    test('no gap long enough means no room', () {
      expect(
        freeStart(
          others: const [(0, 1000), (1500, 9000)],
          desired: 600,
          durationMs: 1000,
          maxStart: 500,
        ),
        isNull,
      );
      expect(
        freeStart(others: const [], desired: 0, durationMs: 0, maxStart: 9),
        isNull,
      );
    });

    test('compacting closes the gaps but keeps the order', () {
      expect(compactTracks([3, 0, 3, 1]), [2, 0, 2, 1]);
      expect(compactTracks([]), isEmpty);
    });

    test('placeOnTracks tries the preferred track, then the others, then the nearest spot', () {
      const busy = [(0, 5000)];
      final spans = [busy, <TrackSpan>[], <TrackSpan>[]];
      final other = placeOnTracks(
        spansPerTrack: spans,
        limit: 3,
        desired: 1000,
        durationMs: 1000,
        maxStart: 9000,
      );
      expect((other!.start, other.track), (1000, 1));
      final full = [busy, busy];
      final near = placeOnTracks(
        spansPerTrack: full,
        limit: 2,
        desired: 1000,
        durationMs: 1000,
        maxStart: 9000,
      );
      expect((near!.start, near.track), (5000, 0));
      expect(
        placeOnTracks(
          spansPerTrack: [
            [(0, 9000)],
          ],
          limit: 1,
          desired: 0,
          durationMs: 1000,
          maxStart: 4000,
        ),
        isNull,
      );
    });
  });

  group('video layers on tracks', () {
    late Directory dir;
    late EditorController editor;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko-tracks-');
      editor = EditorController(base(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    test(
      'layers that overlap in time stack on higher tracks, others share one',
      () {
        editor.addOverlay(video('a', 3000), 0);
        editor.addOverlay(video('b', 3000), 1000); // overlaps a -> track 1
        editor.addOverlay(video('c', 2000), 4000); // free on track 0
        final byAsset = {for (final o in editor.project.overlays) o.assetId: o};
        expect(byAsset['a']!.track, 0);
        expect(byAsset['b']!.track, 1);
        expect(byAsset['c']!.track, 0);
        expect(editor.project.overlayTrackCount, 2);
        expect(editor.project.overlaysOn(0).map((o) => o.assetId), ['a', 'c']);
      },
    );

    test(
      'moving to another track keeps the time; an emptied track closes up',
      () {
        final a = editor.addOverlay(video('a', 3000), 0);
        final b = editor.addOverlay(video('b', 3000), 1000);
        expect(editor.moveOverlay(b.id, track: 0, startMs: 4000), isTrue);
        expect(editor.project.overlayById(b.id)!.track, 0);
        expect(editor.project.overlayById(b.id)!.startMs, 4000);
        expect(editor.project.overlayTrackCount, 1);
        expect(editor.project.overlayById(a.id)!.track, 0);
      },
    );

    test('dropping on a busy spot slides to the nearest free one; a full track refuses', () {
      editor.addOverlay(video('a', 3000), 0);
      final b = editor.addOverlay(video('b', 3000), 1000);
      // b wants track 0 at 1000, but a holds 0..3000 -> lands at 3000.
      expect(editor.moveOverlay(b.id, track: 0, startMs: 1000), isTrue);
      expect(editor.project.overlayById(b.id)!.startMs, 3000);
      // A layer as long as the project leaves no gap anywhere on its track.
      final wide = editor.addOverlay(video('wide', 8000), 0);
      final c = editor.addOverlay(video('c', 2000), 0);
      expect(
        editor.moveOverlay(c.id, track: wide.track, startMs: 100),
        isFalse,
      );
    });

    test('updating a layer onto its neighbour is ignored', () {
      final a = editor.addOverlay(video('a', 3000), 0);
      editor.addOverlay(video('b', 3000), 4000);
      expect(editor.updateOverlay(a.copyWith(startMs: 2500)), isFalse);
      expect(editor.project.overlayById(a.id)!.startMs, 0);
      expect(editor.updateOverlay(a.copyWith(opacity: .5)), isTrue);
    });

    test(
      'splitting cuts the layer in two and splits its animation across the cut',
      () {
        final a = editor.addOverlay(video('a', 4000), 1000);
        editor.updateOverlay(
          a.copyWith(
            animation: const OverlayAnimation(
              enter: OverlayEffect.fade,
              exit: OverlayEffect.zoom,
            ),
          ),
        );
        final right = editor.splitOverlay(a.id, 3000)!;
        final left = editor.project.overlayById(a.id)!;
        expect(left.endMs, 3000);
        expect(right.startMs, 3000);
        expect(right.sourceInMs, 2000);
        expect(right.endMs, 5000);
        expect(right.track, left.track);
        expect(left.animation.enter, OverlayEffect.fade);
        expect(left.animation.exit, OverlayEffect.none);
        expect(right.animation.enter, OverlayEffect.none);
        expect(right.animation.exit, OverlayEffect.zoom);
        expect(
          editor.splitOverlay(a.id, 1050),
          isNull,
          reason: 'too close to the edge',
        );
        editor.undo();
        expect(editor.project.overlays, hasLength(1));
      },
    );

    test('a copy goes straight after the layer, or onto another track when that is busy', () {
      final a = editor.addOverlay(video('a', 2000), 0);
      final copy = editor.duplicateOverlay(a.id)!;
      expect((copy.startMs, copy.track), (2000, 0));
      editor.addOverlay(video('b', 2000), 5000);
      final again = editor.duplicateOverlay(copy.id)!;
      // 4000..6000 collides with b (5000..7000): the copy goes to the next track instead.
      expect((again.startMs, again.track), (4000, 1));
    });

    test('removing the only layer of a track closes the empty row', () {
      final a = editor.addOverlay(video('a', 3000), 0);
      final b = editor.addOverlay(video('b', 3000), 1000);
      editor.removeOverlay(a.id);
      expect(editor.project.overlayById(b.id)!.track, 0);
      editor.undo();
      expect(editor.project.overlayById(b.id)!.track, 1);
    });

    test('there are at most four video tracks', () {
      // Layers as long as the project leave no gap on any track.
      for (var i = 0; i < maxOverlayTracks; i++) {
        editor.addOverlay(video('v$i', 8000), 0);
      }
      expect(editor.project.overlayTrackCount, maxOverlayTracks);
      expect(
        () => editor.addOverlay(video('extra', 8000), 0),
        throwsArgumentError,
      );
    });

    test('tracks survive a save and reload, and old single-overlay files still open', () {
      final a = editor.addOverlay(video('a', 3000), 0);
      editor.addOverlay(video('b', 3000), 1000);
      final restored = PikoProject.fromJson(editor.project.toJson());
      expect(restored.toJson(), editor.project.toJson());
      expect(restored.overlays.map((o) => o.track), [0, 1]);

      // Schema 15 kept one layer under 'overlay'.
      final old = editor.project.toJson();
      old['schemaVersion'] = 15;
      old['overlay'] = (old['overlays'] as List).first;
      old.remove('overlays');
      (old['overlay'] as Map).remove('id');
      (old['overlay'] as Map).remove('track');
      final opened = PikoProject.fromJson(old);
      expect(opened.overlays, hasLength(1));
      expect(opened.overlay!.assetId, a.assetId);
      expect(opened.overlay!.track, 0);
    });

    test('a layer slides only as far as its neighbours allow', () {
      final a = editor.addOverlay(video('a', 2000), 0);
      final b = editor.addOverlay(video('b', 2000), 3000);
      final c = editor.addOverlay(video('c', 2000), 6000);
      final room = OverlayRoom.of(
        editor.project.overlayById(b.id)!,
        editor.project.overlays,
      );
      expect(room.earliestStartMs, a.endMs);
      expect(room.latestEndMs, c.startMs);
      expect(
        OverlayRoom.of(
          editor.project.overlayById(c.id)!,
          editor.project.overlays,
        ).latestEndMs,
        isNull,
      );
    });
  });

  group('sound on tracks', () {
    late Directory dir;
    late EditorController editor;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko-sound-tracks-');
      editor = EditorController(base(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    test('overlapping sounds land on their own tracks', () {
      final a = editor.addAudio(sound('m1', 4000), startMs: 0);
      final b = editor.addAudio(sound('m2', 4000), startMs: 2000);
      final c = editor.addAudio(sound('m3', 1000), startMs: 5000);
      expect((a.track, b.track, c.track), (0, 1, 0));
    });

    test('moving a sound to another track and across to the voice lane', () {
      final a = editor.addAudio(sound('m1', 3000), startMs: 0);
      final b = editor.addAudio(sound('m2', 3000), startMs: 0); // track 1
      expect(editor.moveSoundTo(false, b.id, startMs: 4000, track: 0), isTrue);
      expect(editor.project.audioClips.map((c) => c.track), [
        0,
        0,
      ], reason: 'the empty row closed up');
      // Into the voice lane, first track.
      expect(
        editor.moveSoundTo(false, a.id, startMs: 0, track: 0, toVoice: true),
        isTrue,
      );
      expect(editor.project.voiceClips.map((c) => c.id), [a.id]);
      expect(editor.project.audioClips.map((c) => c.id), [b.id]);
      editor.undo();
      expect(editor.project.voiceClips, isEmpty);
      expect(editor.project.audioClips, hasLength(2));
    });

    test('a blocked drop slides to free space; a full track refuses', () {
      editor.addAudio(sound('m1', 3000), startMs: 0);
      final b = editor.addAudio(sound('m2', 2000), startMs: 0); // track 1
      expect(editor.moveSoundTo(false, b.id, startMs: 1000, track: 0), isTrue);
      expect(
        editor.project.audioClips.firstWhere((c) => c.id == b.id).startMs,
        3000,
      );
      final wide = editor.addAudio(sound('wide', 8000), startMs: 0);
      final c = editor.addAudio(sound('m3', 2000), startMs: 0);
      expect(
        editor.moveSoundTo(false, c.id, startMs: 100, track: wide.track),
        isFalse,
      );
    });

    test('duplicates, splits and tracks round-trip through JSON', () {
      final a = editor.addAudio(sound('m1', 3000), startMs: 0);
      editor.addAudio(sound('m2', 3000), startMs: 1000);
      editor.duplicateSound(false, a.id);
      expect(editor.splitSound(false, a.id, 1500), isTrue);
      final restored = PikoProject.fromJson(editor.project.toJson());
      expect(restored.toJson(), editor.project.toJson());
      for (final lane in [restored.audioClips]) {
        for (var t = 0; t < maxSoundTracks; t++) {
          final row = lane.where((c) => c.track == t).toList()
            ..sort((x, y) => x.startMs.compareTo(y.startMs));
          for (var i = 1; i < row.length; i++) {
            expect(
              row[i].startMs,
              greaterThanOrEqualTo(row[i - 1].endMs),
              reason: 'track $t overlaps',
            );
          }
        }
      }
    });

    test('files saved before tracks put each overlapping sound on the row it was drawn on', () {
      final project = base().copyWith(
        assets: [...base().assets, sound('m1', 3000), sound('m2', 3000)],
        audioClips: const [
          AudioClip(
            id: 'one',
            assetId: 'm1',
            sourceInMs: 0,
            sourceOutMs: 3000,
            startMs: 0,
          ),
          AudioClip(
            id: 'two',
            assetId: 'm2',
            sourceInMs: 0,
            sourceOutMs: 3000,
            startMs: 1000,
          ),
        ],
      );
      final json = project.toJson()..['schemaVersion'] = 15;
      for (final c in json['audioClips'] as List) {
        (c as Map).remove('track');
      }
      final opened = PikoProject.fromJson(json);
      expect(
        {for (final c in opened.audioClips) c.id: c.track},
        {'one': 0, 'two': 1},
      );
    });
  });

  group(
    'the timeline shows tracks and lets a clip be carried between them',
    () {
      PikoProject stacked() {
        final p = base().copyWith(
          assets: [
            ...base().assets,
            video('a', 3000),
            video('b', 3000),
            sound('m1', 3000),
            sound('m2', 3000),
          ],
          overlays: const [
            VideoOverlay(
              id: 'oa',
              assetId: 'a',
              sourceInMs: 0,
              sourceOutMs: 3000,
              startMs: 0,
              track: 0,
              width: .3,
            ),
            VideoOverlay(
              id: 'ob',
              assetId: 'b',
              sourceInMs: 0,
              sourceOutMs: 3000,
              startMs: 1000,
              track: 1,
              width: .3,
            ),
          ],
          audioClips: const [
            AudioClip(
              id: 's1',
              assetId: 'm1',
              sourceInMs: 0,
              sourceOutMs: 3000,
              startMs: 0,
              track: 0,
            ),
            AudioClip(
              id: 's2',
              assetId: 'm2',
              sourceInMs: 0,
              sourceOutMs: 3000,
              startMs: 500,
              track: 1,
            ),
          ],
        );
        return p;
      }

      testWidgets('rows are labelled V3, V2, V1 and A1, A2', (tester) async {
        await tester.pumpWidget(timelineHost(stacked()));
        for (final label in ['V3', 'V2', 'V1', 'A1', 'A2']) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        expect(find.text('V4'), findsNothing);
        // Highest layer first, main video below the layers.
        expect(
          tester.getTopLeft(find.text('V3')).dy,
          lessThan(tester.getTopLeft(find.text('V2')).dy),
        );
        expect(
          tester.getTopLeft(find.text('V2')).dy,
          lessThan(tester.getTopLeft(find.text('V1')).dy),
        );
        expect(
          tester.getTopLeft(find.text('V1')).dy,
          lessThan(tester.getTopLeft(find.text('A1')).dy),
        );
      });

      testWidgets('the timeline reports the height it needs', (tester) async {
        final plain = ProjectTimeline.heightFor(base());
        final full = ProjectTimeline.heightFor(stacked());
        expect(full, greaterThan(plain + 30 * 2 + 42 * 2 - 1));
      });

      testWidgets(
        'holding a layer and moving it up one row drops it on the next track',
        (tester) async {
          (String, int, int)? moved;
          await tester.pumpWidget(
            timelineHost(
              stacked(),
              onMoveOverlay: (id, start, track) => moved = (id, start, track),
            ),
          );
          final tile = find.byKey(const ValueKey('overlay-tile-oa'));
          final gesture = await tester.startGesture(tester.getCenter(tile));
          await tester.pump(const Duration(milliseconds: 700));
          expect(
            find.text('New track'),
            findsOneWidget,
            reason: 'an empty row to drop on appears while carrying',
          );
          await gesture.moveBy(const Offset(0, -30));
          await tester.pump();
          await gesture.up();
          await tester.pump();
          expect(moved, isNotNull);
          expect(moved!.$1, 'oa');
          expect(moved!.$3, 1);
          expect(find.text('New track'), findsNothing);
        },
      );

      testWidgets('carrying a layer above every track offers a new one', (
        tester,
      ) async {
        (String, int, int)? moved;
        await tester.pumpWidget(
          timelineHost(
            stacked(),
            onMoveOverlay: (id, start, track) => moved = (id, start, track),
          ),
        );
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('overlay-tile-ob'))),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await gesture.moveBy(const Offset(0, -34));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(moved!.$1, 'ob');
        expect(
          moved!.$3,
          2,
          reason: 'one above the highest track is a new track',
        );
      });

      testWidgets('carrying a layer sideways changes its start time', (
        tester,
      ) async {
        (String, int, int)? moved;
        await tester.pumpWidget(
          timelineHost(
            stacked(),
            snapping: false,
            onMoveOverlay: (id, start, track) => moved = (id, start, track),
          ),
        );
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('overlay-tile-ob'))),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await gesture.moveBy(const Offset(55, 0)); // one second at 55 px/s
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(moved!.$1, 'ob');
        expect(moved!.$3, 1);
        expect(moved!.$2, closeTo(2000, 60));
      });

      testWidgets(
        'a music clip carried into the voice rows reports the lane and track',
        (tester) async {
          (bool, String, int, bool, int)? moved;
          await tester.pumpWidget(
            timelineHost(
              stacked(),
              snapping: false,
              onMoveSoundTo: (voice, id, start, toVoice, track) =>
                  moved = (voice, id, start, toVoice, track),
            ),
          );
          final tile = find.byKey(const ValueKey('sound-tile-music-s2'));
          final gesture = await tester.startGesture(tester.getCenter(tile));
          await tester.pump(const Duration(milliseconds: 700));
          // Rows below A2: a new music track, then a new voice track (42 px each).
          await gesture.moveBy(const Offset(0, 84));
          await tester.pump();
          await gesture.up();
          await tester.pump();
          expect(moved, isNotNull);
          expect(moved!.$2, 's2');
          expect(moved!.$4, isTrue, reason: 'it ended in the voice lane');
          expect(moved!.$5, 0);
        },
      );

      testWidgets(
        'a short press still just selects, and quick drags still slide',
        (tester) async {
          var selected = '';
          var moved = false;
          await tester.pumpWidget(
            timelineHost(
              stacked(),
              onSelectOverlay: (id) => selected = id,
              onMoveOverlay: (_, _, _) => moved = true,
            ),
          );
          await tester.tap(find.byKey(const ValueKey('overlay-tile-oa')));
          await tester.pump(const Duration(milliseconds: 400));
          expect(selected, 'oa');
          expect(moved, isFalse);
        },
      );
    },
  );
}
