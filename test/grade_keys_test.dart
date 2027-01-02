import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/look_preset.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/grade_panel.dart';
import 'package:piko/ui/kit.dart';

import 'project_test.dart' show fixtureProject;

const _warm = ClipGrade(tint: .3, vibrance: .2);
const _cold = ClipGrade(tint: -.4, shadows: -.1);
const _crushed = ClipGrade(shadows: -.5);

void main() {
  group('grade keys', () {
    test('travel through JSON and are left out when there are none', () {
      final clip = fixtureProject().clips.single;
      expect(clip.toJson().containsKey('gradeKeys'), isFalse);
      final keyed = clip.copyWith(
        gradeKeys: const [GradeKey(1000, _warm), GradeKey(4000, _cold)],
      );
      final json = keyed.toJson();
      expect(json['gradeKeys'], [
        {'ms': 1000, 'grade': _warm.toJson()},
        {'ms': 4000, 'grade': _cold.toJson()},
      ]);
      expect(TimelineClip.fromJson(json).gradeKeys, keyed.gradeKeys);
    });

    test('must rise in time, number at most 8 and hold valid grades', () {
      validateGradeKeys(const [GradeKey(0, _warm), GradeKey(10, _cold)]);
      for (final bad in [
        const [GradeKey(500, _warm), GradeKey(500, _cold)],
        const [GradeKey(500, _warm), GradeKey(100, _cold)],
        const [GradeKey(-1, _warm)],
        [for (var i = 0; i <= maxGradeKeys; i++) GradeKey(i * 100, _warm)],
        const [GradeKey(0, ClipGrade(tint: 2))],
      ]) {
        expect(() => validateGradeKeys(bad), throwsFormatException);
      }
      final project = fixtureProject();
      expect(
        () => project
            .copyWith(
              clips: [
                project.clips.single.copyWith(
                  gradeKeys: const [GradeKey(9, _warm), GradeKey(3, _cold)],
                ),
              ],
            )
            .validate(),
        throwsFormatException,
      );
    });

    test('a key at the same moment is replaced, a new one goes in order', () {
      var keys = withGradeKey(const [], 2000, _warm);
      keys = withGradeKey(keys, 500, _cold);
      expect(keys.map((k) => k.ms), [500, 2000]);
      // Within a frame of a key is that key; it keeps its time.
      keys = withGradeKey(keys, 2000 + gradeKeyReach, _crushed);
      expect(keys.map((k) => (k.ms, k.grade)), [
        (500, _cold),
        (2000, _crushed),
      ]);
      final full = [
        for (var i = 0; i < maxGradeKeys; i++) GradeKey(i * 100, _warm),
      ];
      expect(() => withGradeKey(full, 5000, _cold), throwsArgumentError);
      expect(withGradeKey(full, 300, _cold)[3].grade, _cold);
    });

    test('the panel edits the key at the playhead, else the nearest', () {
      const keys = [GradeKey(1000, _warm), GradeKey(3000, _cold)];
      expect(gradeKeyIndexAt(keys, 3010), 1);
      expect(gradeKeyIndexAt(keys, 2000), isNull);
      expect(gradeNearest(keys, 0), _warm);
      expect(gradeNearest(keys, 1900), _warm);
      expect(gradeNearest(keys, 2000), _warm, reason: 'a tie goes earlier');
      expect(gradeNearest(keys, 2100), _cold);
      expect(gradeNearest(keys, 9000), _cold);
    });

    test('the blend matches the native one', () {
      final native = File(
        'android/app/src/main/kotlin/app/piko/piko/GradeKeys.kt',
      ).readAsStringSync();
      expect(native, contains('const val MAX = $maxGradeKeys'));
      expect(native, contains('t * t * (3 - 2 * t)'));
      const keys = [
        GradeKey(1000, _warm),
        GradeKey(2000, _cold),
        GradeKey(4000, _crushed),
      ];
      // The same cases as GradeKeysTest.kt.
      expect(gradeSegment(keys, 0), (0, 0, 0.0));
      expect(gradeSegment(keys, 9000), (2, 2, 0.0));
      expect(gradeSegment(keys, 1500), (0, 1, .5));
      expect(gradeSegment(keys, 1250).$3, closeTo(.15625, 1e-9));
      expect(gradeSegment(keys, 2000), (1, 2, 0.0));
      expect(gradeSegment(keys, 3500).$3, closeTo(.84375, 1e-9));
    });

    test('reversing plays them backwards; moving the source shifts them', () {
      const keys = [
        GradeKey(1000, _warm),
        GradeKey(3000, _cold),
        GradeKey(9500, _crushed),
      ];
      expect(mirroredGradeKeys(keys, 9000).map((k) => (k.ms, k.grade)), [
        (6000, _cold),
        (8000, _warm),
      ]);
      expect(shiftedGradeKeys(keys, -2000).map((k) => (k.ms, k.grade)), [
        (0, _warm),
        (1000, _cold),
        (7500, _crushed),
      ], reason: 'the key pushed before the start moves to 0');
      expect(
        shiftedGradeKeys(keys, -3000).map((k) => k.ms),
        [0, 6500],
        reason: 'a key already at 0 stays the only one there',
      );
    });
  });

  group('editing', () {
    late Directory dir;
    late EditorController editor;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko_grade_keys');
      editor = EditorController(fixtureProject(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    TimelineClip clip() => editor.project.clips.single;

    test('keys replace the grade, which follows the first key', () {
      editor.updateGrade('clip', _crushed);
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(5000, _cold),
      ]);
      expect(clip().grade, _warm);
      expect(clip().gradeKeys.length, 2);
      editor.undo();
      expect(clip().gradeKeys, isEmpty);
      expect(clip().grade, _crushed);
    });

    test('with no keys left the chosen look stays', () {
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(5000, _cold),
      ]);
      editor.updateGradeKeys('clip', const [], rest: _cold);
      expect(clip().gradeKeys, isEmpty);
      expect(clip().grade, _cold);
    });

    test('one grade for the whole clip ends the keys', () {
      editor.updateGradeKeys('clip', const [GradeKey(2000, _warm)]);
      editor.updateGrade('clip', const ClipGrade());
      expect(clip().gradeKeys, isEmpty);
      expect(clip().grade.isDefault, isTrue);
    });

    test('splitting keeps the keys on both halves', () {
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(8000, _cold),
      ]);
      editor.select('clip');
      expect(editor.split(4000), isTrue);
      for (final half in editor.project.clips) {
        expect(half.gradeKeys.map((k) => k.ms), [2000, 8000]);
      }
    });

    test('reverse mirrors them and replace shifts them with the source', () {
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(8000, _cold),
      ]);
      // The clip uses 1000..9000 ms of its footage.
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
      expect(reversed.gradeKeys.map((k) => (k.ms, k.grade)), [
        (1000, _cold),
        (7000, _warm),
      ]);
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
      expect(replaced.gradeKeys.map((k) => k.ms), [1000, 7000]);
      editor.project.validate();
    });

    test('a saved look takes the place of the keys', () {
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(8000, _cold),
      ]);
      final look = LookPreset(id: 'l', name: 'Crushed', grade: _crushed);
      expect(editor.applyLook('clip', look), 1);
      expect(clip().gradeKeys, isEmpty);
      expect(clip().grade.toJson(), _crushed.toJson());
    });

    test('the renderer gets the keys', () {
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(8000, _cold),
      ]);
      final sent =
          (NativeMedia().projectPayload(editor.project)['clips'] as List).single
              as Map;
      expect(sent['gradeKeys'], [
        {'ms': 2000, 'grade': _warm.toJson()},
        {'ms': 8000, 'grade': _cold.toJson()},
      ]);
      editor.updateGrade('clip', _warm);
      final plain =
          (NativeMedia().projectPayload(editor.project)['clips'] as List).single
              as Map;
      expect(plain['gradeKeys'], isNull);
    });
  });

  group('panel', () {
    late Directory dir;
    late EditorController editor;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko_grade_keys_ui');
      editor = EditorController(fixtureProject(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    TimelineClip clip() => editor.project.clips.single;
    final seeks = <int>[];

    Widget panel(int at) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GradePanel(
            editor: editor,
            clip: clip(),
            sourceMs: at,
            onSeekSource: seeks.add,
          ),
        ),
      ),
    );

    Future<void> dragTint(WidgetTester tester, double dx, int at) async {
      await tester.tap(find.text('Light'));
      await tester.pumpWidget(panel(at));
      final slider = find.descendant(
        of: find.ancestor(
          of: find.text('Tint'),
          matching: find.byType(LabeledSlider),
        ),
        matching: find.byType(Slider),
      );
      await tester.drag(slider, Offset(dx, 0));
      await tester.pumpWidget(panel(at));
    }

    testWidgets('◆ keys the look, and a change elsewhere adds a key there', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      seeks.clear();
      editor.updateGrade('clip', _warm);
      await tester.pumpWidget(panel(2000));
      expect(find.textContaining('Tap ◆ to key this look'), findsOneWidget);
      expect(find.byKey(const ValueKey('grade-keys-clear')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('grade-key')));
      await tester.pumpWidget(panel(2000));
      expect(clip().gradeKeys, const [GradeKey(2000, _warm)]);
      expect(find.text('Changes set the look at this key.'), findsOneWidget);

      // Later in the clip the panel starts from the nearest look, and a change keys it here.
      await tester.pumpWidget(panel(6000));
      expect(find.textContaining('Changes add a key here'), findsOneWidget);
      await dragTint(tester, -2000, 6000);
      final keys = clip().gradeKeys;
      expect(keys.map((k) => k.ms), [2000, 6000]);
      expect(keys.first.grade, _warm, reason: 'the first look is untouched');
      expect(keys.last.grade.tint, -1);
      expect(keys.last.grade.vibrance, _warm.vibrance);
      expect(clip().grade, _warm, reason: 'the resting grade follows key 1');

      // Tapping a key on the strip moves the playhead there.
      final strip = find.byKey(const ValueKey('grade-key-strip'));
      final x = tester
          .widget<LookKeyStrip>(strip)
          .xOf(6000, tester.getSize(strip).width);
      await tester.tapAt(tester.getTopLeft(strip) + Offset(x + 5, 16));
      // Away from every key, nothing.
      await tester.tapAt(tester.getTopLeft(strip) + Offset(x - 60, 16));
      expect(seeks, [6000]);
    });

    testWidgets('the filled ◆ removes a key and the last one leaves its look', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(6000, _cold),
      ]);
      await tester.pumpWidget(panel(2000));
      expect(find.byIcon(Icons.diamond_rounded), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('grade-key')));
      await tester.pumpWidget(panel(2000));
      expect(clip().gradeKeys.map((k) => k.ms), [6000]);
      expect(clip().grade, _cold);

      await tester.pumpWidget(panel(6000));
      await tester.tap(find.byKey(const ValueKey('grade-key')));
      await tester.pumpWidget(panel(6000));
      expect(clip().gradeKeys, isEmpty);
      expect(clip().grade, _cold);
    });

    testWidgets('keep just this look ends the keys with the look shown', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      editor.updateGradeKeys('clip', const [
        GradeKey(2000, _warm),
        GradeKey(6000, _cold),
      ]);
      await tester.pumpWidget(panel(5500));
      await tester.tap(find.byKey(const ValueKey('grade-keys-clear')));
      await tester.pumpWidget(panel(5500));
      expect(clip().gradeKeys, isEmpty);
      expect(clip().grade, _cold);
    });

    testWidgets('a ninth look is refused with a note', (tester) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      editor.updateGradeKeys('clip', [
        for (var i = 0; i < maxGradeKeys; i++) GradeKey(1000 + i * 500, _warm),
      ]);
      await tester.pumpWidget(panel(8900));
      await tester.tap(find.byKey(const ValueKey('grade-key')));
      await tester.pumpWidget(panel(8900));
      expect(clip().gradeKeys.length, maxGradeKeys);
      expect(find.textContaining('up to $maxGradeKeys looks'), findsOneWidget);
    });
  });
}
