import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/kit.dart' show ChipStrip;
import 'package:piko/ui/panels.dart';
import 'package:piko/ui/speed_curve_editor.dart';

import 'transitions_test.dart' show transitionProject;

Future<EditorController> _controller() async {
  final dir = await Directory.systemTemp.createTemp('piko_curve_ui');
  addTearDown(() => dir.delete(recursive: true));
  final project = transitionProject(dissolve: false);
  // One clip of 6 s of footage keeps the maths easy: source 1000..7000.
  return EditorController(
    project.copyWith(
      clips: [
        project.clips.first.copyWith(sourceInMs: 1000, sourceOutMs: 7000),
      ],
    ),
    ProjectRepository(dir),
  );
}

Widget _host(EditorController editor) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: editor,
          builder: (context, _) => SpeedPanel(
            editor: editor,
            clip: editor.project.clips.first,
            onPlay: () {},
            playheadSourceMs: 3000,
          ),
        ),
      ),
    ),
  ),
);

TimelineClip _clip(EditorController e) => e.project.clips.first;

/// Taps a preset chip, scrolling the (lazy, horizontal) curve strip to it first.
Future<void> _preset(WidgetTester tester, String id) async {
  final chip = find.byKey(ValueKey('speed-curve-preset-$id'));
  await tester.scrollUntilVisible(
    chip,
    80,
    // The second chip strip on the panel holds the curves (the first holds the fixed speeds).
    scrollable: find
        .descendant(
          of: find.byType(ChipStrip).at(1),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pump();
}

void main() {
  testWidgets('a preset puts a curve on the clip and the graph appears', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final editor = await tester.runAsync(_controller) as EditorController;
    editor.beginTransaction();
    await tester.pumpWidget(_host(editor));
    expect(find.byKey(const ValueKey('speed-curve-graph')), findsNothing);

    final before = _clip(editor).durationMs;
    await _preset(tester, 'hero');
    final clip = _clip(editor);
    expect(clip.speedCurve, isNotNull);
    expect(clip.speed, ClipSpeed.normal);
    expect(clip.durationMs, greaterThan(before));
    expect(find.byKey(const ValueKey('speed-curve-graph')), findsOneWidget);
    expect(find.byKey(const ValueKey('speed-curve-length')), findsOneWidget);
    // The fixed-speed chips no longer claim to be selected.
    expect(
      tester
          .widgetList<ChoiceChip>(find.byType(ChoiceChip))
          .where((c) => c.selected && (c.label as Text).data == '1×'),
      isEmpty,
    );
  });

  testWidgets('tapping the graph adds a point, Delete removes it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final editor = await tester.runAsync(_controller) as EditorController;
    editor.beginTransaction();
    await tester.pumpWidget(_host(editor));
    await tester.tap(find.byKey(const ValueKey('speed-curve-custom')));
    await tester.pump();
    expect(_clip(editor).speedCurve!.points.length, 2);

    final graph = find.byKey(const ValueKey('speed-curve-graph'));
    final box = tester.getRect(graph);
    // Tap near the middle, well above the 1x line.
    await tester.tapAt(Offset(box.center.dx, box.top + 30));
    await tester.pump();
    var curve = _clip(editor).speedCurve!;
    expect(curve.points.length, 3);
    expect(curve.points[1].speed, greaterThan(1.5));
    expect(find.byKey(const ValueKey('speed-curve-delete')), findsOneWidget);
    expect(
      (tester.widget(
        find.byKey(const ValueKey('speed-curve-readout')),
      ) as Text).data,
      contains('×'),
    );

    await tester.tap(find.byKey(const ValueKey('speed-curve-delete')));
    await tester.pump();
    curve = _clip(editor).speedCurve!;
    expect(curve.points.length, 2);
  });

  testWidgets(
    'dragging a point changes its speed and time, saved when released',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final editor = await tester.runAsync(_controller) as EditorController;
      editor.beginTransaction();
      await tester.pumpWidget(_host(editor));
      await _preset(tester, 'speedUp');
      final first = _clip(editor).speedCurve!.points.last; // 4x at the end
      expect(first.speed, 4);

      final box = tester.getRect(
        find.byKey(const ValueKey('speed-curve-graph')),
      );
      // The last point sits at the right edge of the plot; drag it down to roughly 0.5x and a bit left.
      final start = Offset(box.right - 14, box.top + 12 + 0.30 * (176 - 26));
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(-40, 60));
      await gesture.moveBy(const Offset(-20, 20));
      await tester.pump();
      // Still being dragged: the project has not changed yet.
      expect(_clip(editor).speedCurve!.points.last.speed, 4);
      await gesture.up();
      await tester.pump();
      final moved = _clip(editor).speedCurve!.points.last;
      expect(moved.speed, lessThan(4));
      expect(moved.ms, lessThan(first.ms));
      editor.project.validate();
    },
  );

  testWidgets('smooth and straight, and removing the curve', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final editor = await tester.runAsync(_controller) as EditorController;
    editor.beginTransaction();
    await tester.pumpWidget(_host(editor));
    await _preset(tester, 'montage');
    expect(_clip(editor).speedCurve!.smooth, isTrue);
    await tester.tap(find.byKey(const ValueKey('speed-curve-straight')));
    await tester.pump();
    expect(_clip(editor).speedCurve!.smooth, isFalse);
    await tester.tap(find.byKey(const ValueKey('speed-curve-smooth')));
    await tester.pump();
    expect(_clip(editor).speedCurve!.smooth, isTrue);

    await tester.ensureVisible(
      find.byKey(const ValueKey('speed-curve-remove')),
    );
    await tester.tap(find.byKey(const ValueKey('speed-curve-remove')));
    await tester.pump();
    expect(_clip(editor).speedCurve, isNull);
    expect(find.byKey(const ValueKey('speed-curve-graph')), findsNothing);
  });

  testWidgets('a fixed speed after a curve clears it', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final editor = await tester.runAsync(_controller) as EditorController;
    editor.beginTransaction();
    await tester.pumpWidget(_host(editor));
    await _preset(tester, 'bullet');
    await tester.tap(find.text('2×').first);
    await tester.pump();
    expect(_clip(editor).speedCurve, isNull);
    expect(_clip(editor).speed, ClipSpeed.twice);
  });

  testWidgets('the editor shows the playhead and survives a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final editor = await tester.runAsync(_controller) as EditorController;
    editor.setSpeedCurve(
      editor.project.clips.first.id,
      const SpeedCurve([
        SpeedPoint(1000, 1),
        SpeedPoint(4000, .2),
        SpeedPoint(7000, 3),
      ]),
    );
    await tester.pumpWidget(_host(editor));
    expect(find.byType(SpeedCurveEditor), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
