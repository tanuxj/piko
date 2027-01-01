import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/adjustment_sheet.dart';
import 'package:piko/ui/key_graph.dart';

import 'transitions_test.dart' show transitionProject;

void main() {
  const layer = AdjustmentLayer(
    id: 'a',
    startMs: 1000,
    endMs: 5000,
    fadeMs: 500,
    exposure: .5,
  );

  test('gate matches the native curve at the same times', () {
    // The same numbers are asserted in AdjustmentsTest.kt.
    expect(layer.gate(999), 0);
    expect(layer.gate(5000), 0);
    expect(layer.gate(3000), 1);
    expect(layer.gate(1250), closeTo(.5, 1e-9));
    expect(layer.gate(4750), closeTo(.5, 1e-9));
    expect(layer.copyWith(fadeMs: 0).gate(1000), 1);
    final short = const AdjustmentLayer(
      id: 's',
      startMs: 0,
      endMs: 400,
      fadeMs: 5000,
    );
    expect(short.gate(200), 1);
  });

  test(
    'layers validate, round-trip, and stay out of projects that have none',
    () {
      layer.validate();
      expect(AdjustmentLayer.fromJson(layer.toJson()).toJson(), layer.toJson());
      for (final bad in [
        layer.copyWith(endMs: 500),
        layer.copyWith(exposure: 5),
        layer.copyWith(contrast: 2),
        layer.copyWith(fadeMs: 99999),
        layer.copyWith(vignette: 2),
        layer.copyWith(startMs: -1),
      ]) {
        expect(bad.validate, throwsFormatException);
      }
      expect(transitionProject().toJson().containsKey('adjustments'), isFalse);
      final p = transitionProject().copyWith(
        adjustments: [layer.copyWith(endMs: 4000)],
      );
      expect(PikoProject.fromJson(p.toJson()).adjustments.single.exposure, .5);
      expect(
        () => transitionProject().copyWith(adjustments: [layer, layer]),
        throwsFormatException,
        reason: 'duplicate ids',
      );
    },
  );

  test('every preset is valid and changes the picture', () {
    for (final p in adjustmentPresets) {
      final l = p.applyTo(layer.copyWith(exposure: 0));
      l.validate();
      expect(l.isNeutral, isFalse, reason: p.name);
    }
  });

  group('controller', () {
    Future<EditorController> make() async {
      final dir = await Directory.systemTemp.createTemp('piko_adj');
      addTearDown(() => dir.delete(recursive: true));
      return EditorController(transitionProject(), ProjectRepository(dir));
    }

    test('add, edit, remove, and undo', () async {
      final editor = await make();
      final total = editor.project.durationMs;
      final l = editor.addAdjustment(
        total - 500,
        lengthMs: 3000,
        preset: adjustmentPresets.first,
      )!;
      expect(
        l.endMs,
        lessThanOrEqualTo(total),
        reason: 'clamped to the timeline',
      );
      expect(l.name, adjustmentPresets.first.name);
      editor.updateAdjustment(l.copyWith(exposure: -.4, name: ''));
      expect(editor.project.adjustments.single.exposure, -.4);
      editor.updateAdjustment(l.copyWith(exposure: 9)); // invalid, ignored
      expect(editor.project.adjustments.single.exposure, -.4);
      editor.removeAdjustment(l.id);
      expect(editor.project.adjustments, isEmpty);
      editor.undo();
      expect(editor.project.adjustments, hasLength(1));
    });

    test('there is a cap on layers', () async {
      final editor = await make();
      for (var i = 0; i < AdjustmentLayer.maxLayers; i++) {
        expect(editor.addAdjustment(0), isNotNull);
      }
      expect(editor.addAdjustment(0), isNull);
    });
  });

  testWidgets(
    'sheet adds a layer, applies a preset and edits a value at 320dp',
    (tester) async {
      tester.view.physicalSize = const Size(320, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('piko_adj2'),
      ))!;
      addTearDown(() => dir.delete(recursive: true));
      final editor = EditorController(
        transitionProject(),
        ProjectRepository(dir),
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 1600),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdjustmentSheet(editor: editor, playheadMs: 1200),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Tap Add'), findsOneWidget);
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(editor.project.adjustments.single.startMs, 1200);
      await tester.scrollUntilVisible(
        find.text('Noir'),
        80,
        scrollable: find.byType(Scrollable).at(2),
      );
      await Scrollable.ensureVisible(
        tester.element(find.text('Noir')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Noir'));
      await tester.pump();
      expect(editor.project.adjustments.single.saturation, -1);
      final slider = find.byType(Slider).at(3); // Exposure
      await tester.drag(slider, const Offset(60, 0));
      await tester.pump();
      expect(editor.project.adjustments.single.exposure, isNot(-.1));
      expect(
        editor.project.adjustments.single.name,
        '',
        reason: 'a manual tweak is no longer the preset',
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Delete layer'));
      await tester.pump();
      expect(editor.project.adjustments, isEmpty);
    },
  );

  group('adjustment layer keyframes', () {
    test('keys are counted from the layer start and round-trip', () {
      const keyed = AdjustmentLayer(
        id: 'k',
        startMs: 1000,
        endMs: 5000,
        keys: ClipAnim({
          'vignette': [Keyframe(0, 0), Keyframe(2000, .8)],
        }),
      );
      keyed.validate();
      expect(keyed.isNeutral, isFalse);
      expect(keyed.valuesAt(2000)['vignette'], closeTo(.4, 1e-9));
      expect(keyed.valuesAt(2000)['color.contrast'], 0);
      final back = AdjustmentLayer.fromJson(
        Map<String, dynamic>.from(keyed.toJson()),
      );
      expect(back.keys, keyed.keys);
      // Moving the layer moves its animation with it.
      expect(
        keyed.copyWith(startMs: 3000, endMs: 7000).valuesAt(4000)['vignette'],
        closeTo(.4, 1e-9),
      );
      expect(
        () => keyed
            .copyWith(
              keys: const ClipAnim({
                'x': [Keyframe(0, 0)],
              }),
            )
            .validate(),
        throwsFormatException,
      );
    });

    test('ranges match the native list', () {
      final kotlin = File(
        'android/app/src/main/kotlin/app/piko/piko/KeyTracks.kt',
      ).readAsStringSync();
      expect(kotlin, contains('"vignette" to (0f..1f)'));
      final v = adjustAnimProps.firstWhere((p) => p.id == 'vignette');
      expect((v.min, v.max), (0.0, 1.0));
    });

    testWidgets('the ◆ keys a setting, and the slider then edits that key', (
      tester,
    ) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('piko_adjk'),
      ))!;
      addTearDown(() => dir.delete(recursive: true));
      final editor = EditorController(
        transitionProject(),
        ProjectRepository(dir),
      );
      final layer = editor.addAdjustment(1000, lengthMs: 4000)!;
      final position = ValueNotifier(1500);
      final seeks = <int>[];
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdjustmentSheet(
                editor: editor,
                playheadMs: 1500,
                position: position,
                onSeek: (ms) {
                  seeks.add(ms);
                  position.value = ms;
                },
              ),
            ),
          ),
        ),
      );
      AdjustmentLayer now() =>
          editor.project.adjustments.firstWhere((a) => a.id == layer.id);
      await tester.tap(find.byKey(const ValueKey('adj-key-vignette')));
      await tester.pump();
      expect(now().keys.keys('vignette').single.ms, 500);
      expect(find.byType(KeyGraph), findsOneWidget);
      // Later in the layer the slider writes a second key, not the static value.
      position.value = 3500;
      await tester.pump();
      await tester.drag(
        find.descendant(
          of: find.byKey(const ValueKey('adj-vignette')),
          matching: find.byType(Slider),
        ),
        const Offset(120, 0),
      );
      await tester.pump();
      final keys = now().keys.keys('vignette');
      expect(keys.map((k) => k.ms), [500, 2500]);
      expect(keys.last.value, greaterThan(0));
      expect(now().vignette, 0);
      // The ◆ on a key removes it.
      await tester.tap(find.byKey(const ValueKey('adj-key-vignette')));
      await tester.pump();
      expect(now().keys.keys('vignette').map((k) => k.ms), [500]);
      expect(tester.takeException(), isNull);
    });
  });
}
