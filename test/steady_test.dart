import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/steady_panel.dart';

import 'project_test.dart' show fixtureProject;

/// What the native analysis sends back for the fixture clip (source 1000..9000 ms).
Map<String, Object?> _native() => {
  'aspect': 1.7777777,
  'path': [
    for (var i = 0; i < 5; i++) [1000 + i * 33, .01 * i, -.004 * i, .2 * i],
  ],
  'zooms': {'light': 1.0312345, 'smooth': 1.071, 'steady': 1.2},
};

ClipSteady _made() =>
    ClipSteady.fromNative(_native(), fromMs: 1000, toMs: 9000);

void main() {
  group('the model', () {
    test('reads the native analysis and travels through JSON', () {
      final s = _made();
      expect(s.level, SteadyLevel.smooth);
      expect(s.path.length, 5);
      expect(s.path[2], (ms: 1066, x: .02, y: -.008, a: .4));
      expect(s.zoom, 1.071);
      final json = s.toJson();
      expect(json['aspect'], 1.77778);
      expect(json['zooms'], {'light': 1.0312, 'smooth': 1.071, 'steady': 1.2});
      final back = ClipSteady.fromJson(json)!;
      expect(back, s.copyWith());
      final clip = fixtureProject().clips.single;
      expect(clip.toJson().containsKey('steady'), isFalse);
      final keyed = clip.copyWith(steady: back);
      expect(TimelineClip.fromJson(keyed.toJson()).steady, back);
    });

    test('broken analyses are refused', () {
      for (final bad in <Map<String, Object?>>[
        {..._native(), 'path': [[0, 0, 0, 0]]},
        {
          ..._native(),
          'path': [
            [50, 0, 0, 0],
            [20, 0, 0, 0],
          ],
        },
        {
          ..._native(),
          'path': [
            [0, 0, 0, 0],
            [20, 99, 0, 0],
          ],
        },
        {..._native(), 'aspect': 0},
        {
          ..._native(),
          'zooms': {'light': 1.0, 'smooth': 1.4, 'steady': 1.2},
        },
        {
          ..._native(),
          'zooms': {'light': 1.0},
        },
      ]) {
        expect(
          () => ClipSteady.fromNative(bad, fromMs: 0, toMs: 100),
          throwsFormatException,
          reason: '$bad',
        );
      }
      expect(ClipSteady.fromJson('nope'), isNull);
    });

    test('the levels and limits are the renderer\'s', () {
      final native = File(
        'android/app/src/main/kotlin/app/piko/piko/Stabilizer.kt',
      ).readAsStringSync();
      for (final l in SteadyLevel.values) {
        expect(native, contains('${l.name.toUpperCase()}("${l.name}"'));
      }
      expect(native, contains('const val MAX_ZOOM = ${ClipSteady.maxZoom}'));
      expect(native, contains('const val MAX_MS = 120_000L'));
      expect(native, contains('const val STEP_MS = 25L'));
      expect(ClipSteady.maxMs, 120000);
      expect(ClipSteady.maxPoses, 4801);
    });

    test('knows when the clip reaches past what was measured', () {
      final s = _made();
      expect(s.stale(1000, 9000), isFalse);
      expect(s.stale(1040, 8960), isFalse);
      expect(s.stale(800, 9000), isTrue);
      expect(s.stale(1000, 9200), isTrue);
    });
  });

  group('editing', () {
    late Directory dir;
    late EditorController editor;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko_steady');
      editor = EditorController(fixtureProject(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    TimelineClip clip() => editor.project.clips.single;

    test('turning it on, changing the level and off are undo steps', () {
      editor.updateSteady('clip', _made());
      editor.updateSteady(
        'clip',
        clip().steady!.copyWith(level: SteadyLevel.steady),
      );
      expect(clip().steady!.zoom, 1.2);
      editor.undo();
      expect(clip().steady!.level, SteadyLevel.smooth);
      editor.updateSteady('clip', null);
      expect(clip().steady, isNull);
      editor.undo();
      expect(clip().steady, isNotNull);
      editor.project.validate();
    });

    test('split keeps it; reverse and replace drop it', () {
      editor.updateSteady('clip', _made());
      editor.select('clip');
      expect(editor.split(3000), isTrue);
      expect(editor.project.clips.every((c) => c.steady != null), isTrue);
      editor.undo();
      final reversed = editor.reverseClip(
        'clip',
        const MediaAsset(
          id: 'reversed',
          name: 'walk.mp4 (reversed)',
          path: '/media/reversed.mp4',
          durationMs: 8000,
          width: 1920,
          height: 1080,
        ),
      );
      expect(reversed.steady, isNull);
      editor.undo();
      final replaced = editor.replaceClipMedia(
        'clip',
        const MediaAsset(
          id: 'new',
          name: 'new.mp4',
          path: '/media/new.mp4',
          durationMs: 20000,
          width: 1280,
          height: 720,
        ),
      );
      expect(replaced.steady, isNull);
    });

    test('photos and very long clips are refused with a reason', () {
      expect(editor.steadyProblem(clip()), isNull);
      final photo = const MediaAsset(
        id: 'photo',
        name: 'p.jpg',
        path: '/media/p.jpg',
        durationMs: MediaAsset.maxImageDurationMs,
        width: 800,
        height: 600,
        kind: MediaKind.image,
      );
      final p = editor.project;
      final still = EditorController(
        p.copyWith(
          assets: [...p.assets, photo],
          clips: [clip().copyWith(assetId: 'photo', sourceInMs: 0)],
        ),
        ProjectRepository(dir),
      );
      addTearDown(still.dispose);
      expect(
        still.steadyProblem(still.project.clips.single),
        'Stabilize works on videos.',
      );
      final long = clip().copyWith(sourceInMs: 0, sourceOutMs: 121000);
      expect(editor.steadyProblem(long), contains('up to 120 seconds'));
    });

    test('the renderer gets it', () {
      editor.updateSteady('clip', _made());
      final sent =
          (NativeMedia().projectPayload(editor.project)['clips'] as List).single
              as Map;
      expect(sent['steady'], _made().toJson());
      editor.updateSteady('clip', null);
      final off =
          (NativeMedia().projectPayload(editor.project)['clips'] as List).single
              as Map;
      expect(off['steady'], isNull);
    });
  });

  group('panel', () {
    Widget host(Widget child) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );

    testWidgets('starts, shows progress with cancel, then offers levels', (
      tester,
    ) async {
      var starts = 0;
      var cancels = 0;
      final changes = <ClipSteady?>[];
      Widget panel(ClipSteady? s, double? p, {bool stale = false}) => host(
        SteadyPanel(
          steady: s,
          progress: p,
          stale: stale,
          onStart: () => starts++,
          onCancel: () => cancels++,
          onChanged: changes.add,
        ),
      );

      await tester.pumpWidget(panel(null, null));
      await tester.tap(find.byKey(const ValueKey('steady-start')));
      expect(starts, 1);

      await tester.pumpWidget(panel(null, .42));
      expect(find.text('Measuring the shake… 42%'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('steady-cancel')));
      expect(cancels, 1);

      await tester.pumpWidget(panel(_made(), null));
      expect(find.textContaining('Zooms in 7%'), findsOneWidget);
      expect(find.byKey(const ValueKey('steady-update')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('steady-steady')));
      expect(changes.single!.level, SteadyLevel.steady);
      await tester.pumpWidget(panel(changes.single, null));
      expect(find.textContaining('Almost like a tripod'), findsOneWidget);
      expect(find.textContaining('Zooms in 20%'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('steady-off')));
      expect(changes.last, isNull);

      await tester.pumpWidget(panel(_made(), null, stale: true));
      await tester.tap(find.byKey(const ValueKey('steady-update')));
      expect(starts, 2);
    });
  });
}
