import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/grade_panel.dart';
import 'package:piko/ui/keyframe_panel.dart';

import 'editing_panels_test.dart' show controller;

void main() {
  test('the grade amount has the same range as the native list', () {
    final native = File(
      'android/app/src/main/kotlin/app/piko/piko/KeyTracks.kt',
    ).readAsStringSync();
    expect(native, contains('"grade.mix" to (0f..1f)'));
    final p = animPropFor('grade.mix')!;
    expect(p.label, 'Grade amount');
    expect((p.min, p.max, p.neutral), (0.0, 1.0, 1.0));
  });

  test('keys stay within 0 to 100 %', () {
    const ClipAnim({
      'grade.mix': [Keyframe(0, 0), Keyframe(1000, 1)],
    }).validate();
    expect(
      () => const ClipAnim({
        'grade.mix': [Keyframe(0, 1.5)],
      }).validate(),
      throwsFormatException,
    );
  });

  testWidgets('Keyframes lists the amount only for a graded clip', (
    tester,
  ) async {
    final editor =
        await tester.runAsync(() => controller(tester)) as EditorController;
    final id = editor.project.clips.first.id;
    List<String> ids() =>
        animatablePropsFor(editor.project.clips.first)
            .map((p) => p.id)
            .toList();
    expect(ids(), isNot(contains('grade.mix')));
    editor.updateGrade(id, const ClipGrade(shadows: .3));
    expect(ids(), contains('grade.mix'));
  });

  testWidgets('the Amount ◆ keys the grade at the playhead, then edits it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final editor =
        await tester.runAsync(() => controller(tester)) as EditorController;
    final id = editor.project.clips.first.id;
    final start = editor.project.clips.first.sourceInMs;
    Widget panel(int at) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GradePanel(
            editor: editor,
            clip: editor.project.clips.first,
            sourceMs: at,
          ),
        ),
      ),
    );

    // No grade: nothing to fade, so no Amount row.
    await tester.pumpWidget(panel(start + 100));
    expect(find.byKey(const ValueKey('grade-amount')), findsNothing);

    editor.updateGrade(id, const ClipGrade(shadows: .3, vibrance: .4));
    await tester.pumpWidget(panel(start + 100));
    expect(find.text('100%'), findsOneWidget);
    expect(find.textContaining('fade the grade in or out'), findsOneWidget);

    // ◆ at 100 ms keys the full grade there.
    await tester.tap(find.byKey(const ValueKey('grade-amount-key')));
    await tester.pumpWidget(panel(start + 100));
    var keys = editor.project.clips.first.anim.keys('grade.mix');
    expect(keys.map((k) => (k.ms, k.value)), [(start + 100, 1.0)]);
    expect(find.byIcon(Icons.diamond_rounded), findsOneWidget);

    // Later, dragging the slider to the left adds a key with less grade.
    await tester.pumpWidget(panel(start + 900));
    expect(find.textContaining('Animated'), findsOneWidget);
    final slider = find.descendant(
      of: find.byKey(const ValueKey('grade-amount')),
      matching: find.byType(Slider),
    );
    await tester.drag(slider, const Offset(-2000, 0));
    await tester.pumpWidget(panel(start + 900));
    keys = editor.project.clips.first.anim.keys('grade.mix');
    expect(keys.length, 2);
    expect(keys.last.ms, start + 900);
    expect(keys.last.value, 0);
    expect(find.text('0%'), findsOneWidget);

    // The filled ◆ removes the key under the playhead.
    await tester.tap(find.byKey(const ValueKey('grade-amount-key')));
    await tester.pumpWidget(panel(start + 900));
    expect(editor.project.clips.first.anim.keys('grade.mix').length, 1);
  });
}
