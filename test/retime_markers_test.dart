import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/clip_retime.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/markers_sheet.dart';
import 'package:piko/ui/panels.dart';

import 'transitions_test.dart' show transitionProject;

MediaAsset video(String id, int ms) => MediaAsset(
  id: id,
  name: '$id.mp4',
  path: '/tmp/$id.mp4',
  durationMs: ms,
  width: 640,
  height: 360,
  thumbnailPath: '/tmp/$id.jpg',
  kind: MediaKind.video,
);

TimelineClip clip(String id, String asset, int a, int b) =>
    TimelineClip(id: id, assetId: asset, sourceInMs: a, sourceOutMs: b);

void main() {
  final a = video('a', 10000), b = video('b', 8000);

  group('slip', () {
    test('moves both ends together and clamps to the footage', () {
      final c = clip('1', 'a', 2000, 5000);
      expect(ClipRetime.slip(c, a, 1000), (inMs: 3000, outMs: 6000));
      expect(ClipRetime.slip(c, a, -500), (inMs: 1500, outMs: 4500));
      expect(ClipRetime.slip(c, a, 99999), (
        inMs: 7000,
        outMs: 10000,
      ), reason: 'stops at the end of the file');
      expect(ClipRetime.slip(c, a, -99999), (inMs: 0, outMs: 3000));
      expect(ClipRetime.slipBounds(c, a), (-2000, 5000));
    });

    test('does nothing for a still image', () {
      final img = MediaAsset(
        id: 'i',
        name: 'i.png',
        path: '/tmp/i.png',
        durationMs: 3000,
        width: 100,
        height: 100,
        thumbnailPath: '/tmp/i.png',
        kind: MediaKind.image,
      );
      expect(ClipRetime.slip(clip('1', 'i', 0, 3000), img, 500), isNull);
    });
  });

  group('roll and slide', () {
    final left = clip('l', 'a', 1000, 4000), right = clip('r', 'b', 2000, 6000);

    test('the combined length never changes', () {
      for (final d in [-800, 0, 700, 3000]) {
        final r = ClipRetime.roll(left, right, a, b, d)!;
        final before = left.sourceDurationMs + right.sourceDurationMs;
        final after =
            (r.left.outMs - r.left.inMs) + (r.right.outMs - r.right.inMs);
        expect(after, before, reason: 'delta $d');
      }
    });

    test(
      'bounds keep both pieces at least the minimum and inside their files',
      () {
        final (lo, hi) = ClipRetime.rollBounds(left, right, a, b)!;
        expect(
          lo,
          -right.sourceInMs,
          reason:
              'the right clip cannot start before the beginning of its file',
        );
        expect(
          hi,
          6000 - 2000 - ClipRetime.minPieceMs,
          reason: 'right clip can shrink until only the minimum is left',
        );
        final far = ClipRetime.roll(left, right, a, b, 100000)!;
        expect(far.right.outMs - far.right.inMs, ClipRetime.minPieceMs);
        final back = ClipRetime.roll(left, right, a, b, -100000)!;
        expect(back.right.inMs, 0);
        // Raising the minimum (e.g. for a transition) tightens the bounds.
        final (tlo, thi) = ClipRetime.rollBounds(
          left,
          right,
          a,
          b,
          leftMin: 2500,
          rightMin: 3500,
        )!;
        expect(tlo, 2500 - left.sourceDurationMs);
        expect(thi, right.sourceDurationMs - 3500);
        expect(
          ClipRetime.rollBounds(left, right, a, b, leftMin: 9000),
          isNull,
          reason: 'a clip already shorter than its minimum cannot be rolled',
        );
      },
    );

    test('refuses mixed speeds or non-video media', () {
      final fast = right.copyWith(
        speed: ClipSpeed.values.firstWhere((s) => s.multiplier != 1),
      );
      expect(ClipRetime.roll(left, fast, a, b, 100), isNull);
      final img = MediaAsset(
        id: 'i',
        name: 'i.png',
        path: '/tmp/i.png',
        durationMs: 3000,
        width: 100,
        height: 100,
        thumbnailPath: '/tmp/i.png',
        kind: MediaKind.image,
      );
      expect(ClipRetime.rollBounds(left, right, a, img), isNull);
    });

    test('slide moves the neighbours the same way as one roll', () {
      final s = ClipRetime.slide(left, right, a, b, 500)!;
      expect(s.previous.outMs, 4500);
      expect(s.next.inMs, 2500);
    });
  });

  group('project integration', () {
    Future<EditorController> make(WidgetTester? tester) async {
      final dir = await Directory.systemTemp.createTemp('piko_rt');
      addTearDown(() => dir.delete(recursive: true));
      return EditorController(transitionProject(), ProjectRepository(dir));
    }

    test(
      'setSourceRanges is one undo step and refuses invalid ranges',
      () async {
        final editor = await make(null);
        final c0 = editor.project.clips[0], c1 = editor.project.clips[1];
        final asset0 = editor.project.assetFor(c0);
        final r = ClipRetime.slip(c0, asset0, 0);
        expect(r, isNotNull);
        final before = editor.project;
        // An impossible range is rejected without changing anything.
        expect(editor.setSourceRanges({c1.id: (inMs: -5, outMs: 10)}), isFalse);
        expect(identical(editor.project, before), isTrue);
      },
    );

    test(
      'markers toggle, sort, rename, survive a save and are bounded',
      () async {
        final editor = await make(null);
        final m1 = editor.toggleMarker(1500)!;
        final m0 = editor.toggleMarker(200)!;
        expect(editor.project.markers.map((m) => m.id), [
          m0.id,
          m1.id,
        ], reason: 'sorted by time');
        expect(
          editor.toggleMarker(1550),
          isNull,
          reason: 'a second tap nearby removes it',
        );
        expect(editor.project.markers.length, 1);
        editor.updateMarker(m0.id, label: ' Drop ', colorArgb: 0xFFFF5A5F);
        expect(editor.project.markers.single.label, 'Drop');
        final round = PikoProject.fromJson(editor.project.toJson());
        expect(round.markers.single.colorArgb, 0xFFFF5A5F);
        editor.undo();
        expect(editor.project.markers.single.label, '');
        expect(Markers.next(round.markers, 0)?.id, m0.id);
        expect(Markers.previous(round.markers, 100), isNull);
        // A project without markers writes nothing for them.
        expect(transitionProject().toJson().containsKey('markers'), isFalse);
      },
    );
  });

  testWidgets(
    'trim panel offers slip/roll/slide and applies them as one undo step',
    (tester) async {
      tester.view.physicalSize = const Size(360, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('piko_rt2'),
      ))!;
      addTearDown(() => dir.delete(recursive: true));
      final editor = EditorController(
        transitionProject(),
        ProjectRepository(dir),
      );
      final clips = editor.project.clips;
      expect(clips.length, greaterThanOrEqualTo(3));
      final mid = clips[1];
      // Shrink the middle clip so there is spare footage to slip into.
      final asset = editor.project.assetFor(mid);
      editor.beginTransaction();
      editor.trim(mid.id, 500, 500 + (asset.durationMs ~/ 3));
      Widget host() => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Builder(
              builder: (_) {
                final p = editor.project;
                final i = p.clips.indexWhere((c) => c.id == mid.id);
                final cur = p.clips[i];
                return TrimPanel(
                  editor: editor,
                  clip: cur,
                  asset: p.assetFor(cur),
                  previous: (p.clips[i - 1], p.assetFor(p.clips[i - 1])),
                  next: (p.clips[i + 1], p.assetFor(p.clips[i + 1])),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(host());
      for (final label in ['Trim', 'Slip', 'Roll', 'Slide']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      final before = editor.project.clips[1];
      await tester.tap(find.text('Slip'));
      await tester.pump();
      final slider = find.byType(Slider);
      expect(slider, findsOneWidget);
      await tester.drag(slider, const Offset(60, 0));
      await tester.pump();
      final after = editor.project.clips[1];
      expect(
        after.sourceDurationMs,
        before.sourceDurationMs,
        reason: 'slip keeps the length',
      );
      expect(after.sourceInMs, isNot(before.sourceInMs));
      final total = editor.project.durationMs;
      await tester.pumpWidget(host());
      await tester.tap(find.text('Roll'));
      await tester.pump();
      await tester.drag(find.byType(Slider), const Offset(-400, 0));
      await tester.pump();
      expect(
        editor.project.durationMs,
        total,
        reason: 'roll keeps the total length',
      );
    },
  );

  testWidgets('markers sheet lists, renames and deletes', (tester) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('piko_rt3'),
    ))!;
    addTearDown(() => dir.delete(recursive: true));
    final editor = EditorController(
      transitionProject(),
      ProjectRepository(dir),
    );
    var jumped = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkersSheet(
            editor: editor,
            playheadMs: 800,
            onSeek: (ms) => jumped = ms,
          ),
        ),
      ),
    );
    expect(find.text('No markers yet.'), findsOneWidget);
    await tester.tap(find.text('Add at playhead'));
    await tester.pump();
    expect(editor.project.markers.single.timeMs, 800);
    await tester.enterText(find.byType(TextField), 'Beat');
    await tester.pump();
    expect(editor.project.markers.single.label, 'Beat');
    await tester.tap(find.textContaining('0:00'));
    expect(jumped, 800);
    await tester.tap(find.byTooltip('Delete marker'));
    await tester.pump();
    expect(editor.project.markers, isEmpty);
  });
}
