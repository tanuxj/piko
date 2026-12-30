import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/grade_panel.dart';

import 'package:piko/data/project_repository.dart';

import 'transitions_test.dart' show transitionProject;

void main() {
  test(
    'flat HSL curves are left out of the JSON and a set one round-trips',
    () {
      expect(
        const ClipGrade().toJson().keys.where(
          (k) => k.startsWith('hue') || k == 'lumSat',
        ),
        isEmpty,
      );
      const dip = [CurvePoint(0, .5), CurvePoint(.33, 0), CurvePoint(1, .5)];
      final g = const ClipGrade().copyWith(
        hueSat: dip,
        lumSat: const [CurvePoint(0, .5), CurvePoint(1, 0)],
      );
      expect(g.toJson().keys, containsAll(['hueSat', 'lumSat']));
      expect(g.toJson().containsKey('hueHue'), isFalse);
      final back = ClipGrade.fromJson(g.toJson());
      expect(back.hueSat, dip);
      expect(back.hueHue, flatCurve);
      expect(back.isDefault, isFalse);
      // An HSL curve alone makes the clip's grade non-default, so it is saved and rendered.
      expect(const ClipGrade().copyWith(hueLum: dip).isDefault, isFalse);
    },
  );

  test('HSL curves are validated like the others', () {
    expect(
      () =>
          const ClipGrade(hueSat: [CurvePoint(0, 2), CurvePoint(1, .5)])
              .validate(),
      throwsFormatException,
    );
    expect(
      () => const ClipGrade(lumSat: [CurvePoint(0, .5)]).validate(),
      throwsFormatException,
    );
    const ClipGrade(
      hueHue: [CurvePoint(0, .6), CurvePoint(.5, .5), CurvePoint(1, .6)],
    ).validate();
  });

  testWidgets(
    'the HSL tab edits each curve, ties the hue ends together and resets to flat',
    (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('piko_hsl'),
      ))!;
      addTearDown(() => dir.delete(recursive: true));
      final editor = EditorController(
        transitionProject(),
        ProjectRepository(dir),
      );
      Widget host() => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GradePanel(
              key: UniqueKey(),
              editor: editor,
              clip: editor.project.clips.first,
            ),
          ),
        ),
      );
      await tester.pumpWidget(host());
      await tester.tap(find.text('HSL'));
      await tester.pump();
      for (final label in [
        'Hue vs Sat',
        'Hue vs Hue',
        'Hue vs Lum',
        'Lum vs Sat',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      // Drag the left end of Hue vs Sat up: the right end follows so red does not jump.
      final editorBox = tester.getRect(find.byType(CurveEditor));
      await tester.dragFrom(
        Offset(editorBox.left + 1, editorBox.center.dy),
        const Offset(0, -40),
      );
      await tester.pump();
      final g = editor.project.clips.first.grade;
      expect(g.hueSat.first.y, g.hueSat.last.y);
      expect(g.hueSat.first.y, greaterThan(.5));
      expect(g.hueHue, flatCurve);
      // Another tab keeps its own curve.
      await tester.pumpWidget(host());
      await tester.tap(find.text('HSL'));
      await tester.pump();
      await tester.tap(find.text('Lum vs Sat'));
      await tester.pump();
      expect(find.byType(CurveEditor), findsOneWidget);
      // A double tap restores the flat line.
      await tester.pumpWidget(host());
      await tester.tap(find.text('HSL'));
      await tester.pump();
      expect(isFlatCurve(editor.project.clips.first.grade.hueSat), isFalse);
      final spot = tester.getCenter(find.byType(CurveEditor));
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 500));
      expect(isFlatCurve(editor.project.clips.first.grade.hueSat), isTrue);
    },
  );
}
