import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/pick_bar.dart';

import 'support/timeline_host.dart';

/// Five clips: a, b, c (videos), p (a photo), d (a video after a 500 ms gap); a dissolve joins a and b.
PikoProject fiveClips() =>
    PikoProject.create('Picks', ProjectFrame.landscape).copyWith(
      assets: const [
        MediaAsset(
          id: 'v',
          name: 'walk.mp4',
          path: '/media/walk.mp4',
          durationMs: 10000,
          width: 1920,
          height: 1080,
        ),
        MediaAsset(
          id: 'ph',
          name: 'sun.jpg',
          path: '/media/sun.jpg',
          durationMs: MediaAsset.maxImageDurationMs,
          width: 800,
          height: 600,
          kind: MediaKind.image,
        ),
      ],
      clips: const [
        TimelineClip(id: 'a', assetId: 'v', sourceInMs: 0, sourceOutMs: 2000),
        TimelineClip(
          id: 'b',
          assetId: 'v',
          sourceInMs: 2000,
          sourceOutMs: 4000,
        ),
        TimelineClip(
          id: 'c',
          assetId: 'v',
          sourceInMs: 4000,
          sourceOutMs: 6000,
        ),
        TimelineClip(id: 'p', assetId: 'ph', sourceInMs: 0, sourceOutMs: 3000),
        TimelineClip(
          id: 'd',
          assetId: 'v',
          sourceInMs: 6000,
          sourceOutMs: 8000,
          gapBeforeMs: 500,
        ),
      ],
      transitions: const [
        VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: 400),
      ],
    );

void main() {
  late Directory dir;
  late EditorController editor;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_picks');
    editor = EditorController(fiveClips(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  List<String> ids() => [for (final c in editor.project.clips) c.id];
  TimelineClip clip(String id) =>
      editor.project.clips.firstWhere((c) => c.id == id);

  group('the editor', () {
    test(
      'moves the picks as one block to the nearest cut, in one undo step',
      () {
        // Near the end: a and b go last, still joined by their dissolve.
        expect(editor.moveClips({'b', 'a'}, 10900), isTrue);
        expect(ids(), ['c', 'p', 'd', 'a', 'b']);
        expect(editor.project.transitions.single.fromClipId, 'a');
        expect(
          clip('d').gapBeforeMs,
          500,
          reason: 'clips left behind keep gaps',
        );
        editor.undo();
        expect(ids(), ['a', 'b', 'c', 'p', 'd']);

        // Near the start: the block closes up, and d's gap goes inside it.
        expect(editor.moveClips({'d', 'c'}, 300), isTrue);
        expect(ids(), ['c', 'd', 'a', 'b', 'p']);
        expect(clip('d').gapBeforeMs, 0);
        expect(editor.project.transitions.single.toClipId, 'b');
        editor.undo();

        // To the cut before p (5.6 s): a leaves b, so their dissolve goes.
        expect(editor.moveClips({'a'}, 5500), isTrue);
        expect(ids(), ['b', 'c', 'a', 'p', 'd']);
        expect(editor.project.transitions, isEmpty);
        editor.undo();

        // Already there, all clips, or nothing picked: no change.
        expect(editor.moveClips({'b'}, 1600), isFalse);
        expect(editor.moveClips(ids(), 0), isFalse);
        expect(editor.moveClips(const [], 0), isFalse);
        expect(ids(), ['a', 'b', 'c', 'p', 'd']);
      },
    );

    test('orders picks as on the timeline and ignores unknown ids', () {
      expect(editor.inTimelineOrder({'d', 'a', 'zz', 'c'}), ['a', 'c', 'd']);
    });

    test('deletes the picked clips in one undo step', () {
      editor.select('b');
      expect(editor.removeClips({'b', 'p'}), 2);
      expect(ids(), ['a', 'c', 'd']);
      // The dissolve went with b; the selection moved to a clip that is still there.
      expect(editor.project.transitions, isEmpty);
      expect(editor.selectedId, 'c');
      editor.undo();
      expect(ids(), ['a', 'b', 'c', 'p', 'd']);
      expect(editor.project.transitions.single.toClipId, 'b');
      expect(editor.removeClips({'nope'}), 0);
    });

    test('duplicates as one block after the last pick, with the joins between them', () {
      final copies = editor.duplicateClips({'b', 'a'});
      expect(copies.length, 2);
      expect(ids(), ['a', 'b', copies[0], copies[1], 'c', 'p', 'd']);
      expect(clip(copies[0]).sourceInMs, 0);
      expect(clip(copies[1]).sourceInMs, 2000);
      final joins = editor.project.transitions;
      expect(joins.length, 2);
      expect(
        joins.any((t) => t.fromClipId == copies[0] && t.toClipId == copies[1]),
        isTrue,
      );
      editor.undo();
      expect(ids(), ['a', 'b', 'c', 'p', 'd']);
      // A picked clip after a gap is copied without the gap, straight after it.
      final one = editor.duplicateClips({'d'});
      expect(ids().last, one.single);
      expect(clip(one.single).gapBeforeMs, 0);
      editor.project.validate();
    });

    test('mutes and unmutes videos only', () {
      expect(editor.setClipsMuted({'a', 'c', 'p'}, true), 2);
      expect(clip('a').muted && clip('c').muted, isTrue);
      expect(clip('p').muted, isFalse);
      expect(editor.setClipsMuted({'a', 'c'}, true), 0);
      editor.undo();
      expect(clip('a').muted || clip('c').muted, isFalse);
    });

    test(
      'gives videos one speed and ends their curves; photos keep their length',
      () {
        final photoMs = clip('p').durationMs;
        expect(editor.setClipsSpeed({'a', 'b', 'p'}, ClipSpeed.twice), 2);
        expect(clip('a').speed, ClipSpeed.twice);
        expect(clip('a').durationMs, 1000);
        expect(clip('p').durationMs, photoMs);
        expect(editor.setClipsSpeed({'a', 'b'}, ClipSpeed.twice), 0);
        editor.undo();
        expect(clip('b').speed, ClipSpeed.normal);
      },
    );

    test('match look copies the first pick\u2019s filter, colour, effects and grade', () {
      final lut = const ClipGrade(tint: .2).withLut('/luts/warm.cube', 'Warm');
      final base = fiveClips();
      // b has the look; c had its own effect keys and keyed grade, which give way.
      editor.dispose();
      editor = EditorController(
        base.copyWith(
          clips: [
            for (final c in base.clips)
              if (c.id == 'b')
                c.copyWith(
                  fx: const ClipFx(look: FilterLook.mono, grain: .3),
                  color: const ClipColor(exposure: .4),
                  grade: lut,
                  stack: const [EffectInstance('bloom')],
                )
              else if (c.id == 'c')
                c.copyWith(
                  stack: const [EffectInstance('vhs')],
                  anim: const ClipAnim({
                    'fx0.a': [Keyframe(4000, .1), Keyframe(5000, .9)],
                    'x': [Keyframe(4000, 0), Keyframe(5000, .5)],
                  }),
                )
              else
                c,
          ],
        ),
        ProjectRepository(dir),
      );
      expect(editor.matchLook('b', {'b', 'c', 'p'}), 2);
      for (final id in ['c', 'p']) {
        final c = clip(id);
        expect(c.fx.look, FilterLook.mono, reason: id);
        expect(c.fx.grain, .3);
        expect(c.color.exposure, .4);
        expect(c.grade.lut, '/luts/warm.cube');
        expect(c.grade.tint, .2);
        expect(c.stack.single.id, 'bloom');
      }
      expect(clip('c').anim.animated('fx0.a'), isFalse);
      expect(clip('c').anim.animated('x'), isTrue);
      expect(editor.matchLook('b', {'b', 'c', 'p'}), 0);
      editor.undo();
      expect(clip('c').fx.look, FilterLook.none);
      expect(clip('b').fx.look, FilterLook.mono);
    });

    test('a group needs neighbours with no gap between them', () {
      expect(editor.groupRun({'b', 'a', 'c'}), (0, 3));
      expect(editor.groupRun({'c', 'p'}), (2, 2));
      expect(editor.groupRun({'a', 'c'}), isNull);
      expect(editor.groupRun({'p', 'd'}), isNull);
      expect(editor.groupRun({'a'}), isNull);
    });
  });

  group('on screen', () {
    testWidgets('the timeline shows picks and reports taps', (tester) async {
      final taps = <String>[];
      await tester.pumpWidget(
        timelineHost(
          editor.project,
          picked: {'a', 'c'},
          onSelectClip: taps.add,
        ),
      );
      for (final id in ['a', 'b', 'c', 'p', 'd']) {
        expect(find.byKey(ValueKey('pick-$id')), findsOneWidget, reason: id);
      }
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pick-a')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pick-b')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('clip-b')));
      expect(taps, ['b']);
      // Not picking: no ticks.
      await tester.pumpWidget(timelineHost(editor.project));
      expect(find.byKey(const ValueKey('pick-a')), findsNothing);
    });

    testWidgets('the bar enables what fits the picks', (tester) async {
      final calls = <String>[];
      Widget bar(int count, {bool group = false, bool muted = false}) =>
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: PickBar(
                  count: count,
                  total: 5,
                  allMuted: muted,
                  canGroup: group,
                  enabled: true,
                  onAll: () => calls.add('all'),
                  onDone: () => calls.add('done'),
                  onDelete: () => calls.add('delete'),
                  onDuplicate: () => calls.add('duplicate'),
                  onMove: () => calls.add('move'),
                  onMute: () => calls.add('mute'),
                  onSpeed: () => calls.add('speed'),
                  onMatchLook: () => calls.add('look'),
                  onGroup: () => calls.add('group'),
                ),
              ),
            ),
          );
      await tester.pumpWidget(bar(0));
      expect(find.text('Tap clips to pick them'), findsOneWidget);
      for (final k in [
        'duplicate',
        'move',
        'speed',
        'mute',
        'look',
        'group',
        'delete',
      ]) {
        await tester.tap(find.byKey(ValueKey('pick-$k')), warnIfMissed: false);
      }
      expect(calls, isEmpty);

      await tester.pumpWidget(bar(1));
      expect(find.text('1 of 5 picked · tap to add or remove'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('pick-look')),
        warnIfMissed: false,
      );
      await tester.tap(find.byKey(const ValueKey('pick-mute')));
      expect(calls, ['mute']);
      // The button mutes: its icon is the crossed-out speaker.
      expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

      calls.clear();
      await tester.pumpWidget(bar(3, group: true, muted: true));
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      for (final k in ['move', 'look', 'all', 'done']) {
        await tester.tap(find.byKey(ValueKey('pick-$k')));
      }
      await tester.drag(find.byType(ListView), const Offset(-400, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-group')));
      await tester.tap(find.byKey(const ValueKey('pick-delete')));
      expect(calls, ['move', 'look', 'all', 'done', 'group', 'delete']);

      // With every clip picked there is nowhere to move them.
      calls.clear();
      await tester.pumpWidget(bar(5));
      await tester.tap(
        find.byKey(const ValueKey('pick-move')),
        warnIfMissed: false,
      );
      expect(calls, isEmpty);
    });

    testWidgets('speed is asked once for all picks', (tester) async {
      ClipSpeed? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  chosen = await showPickSpeed(context, photos: 1),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Photos keep their length'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pick-speed-half')));
      await tester.pumpAndSettle();
      expect(chosen, ClipSpeed.half);
    });
  });
}
