import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/visual_sheets.dart';

import 'transitions_test.dart' show transitionProject;

void main() {
  registryTests();
  test(
    'kinds round trip, default stays out of the JSON, unknown names fall back',
    () {
      const plain = VideoTransition(
        fromClipId: 'a',
        toClipId: 'b',
        durationMs: 500,
      );
      expect(plain.toJson().containsKey('kind'), isFalse);
      expect(plain.toJson().containsKey('direction'), isFalse);
      const push = VideoTransition(
        fromClipId: 'a',
        toClipId: 'b',
        durationMs: 500,
        kind: TransitionKind.push,
        direction: TransitionDirection.up,
      );
      final back = VideoTransition.fromJson(push.toJson());
      expect(back.kind, TransitionKind.push);
      expect(back.direction, TransitionDirection.up);
      final odd = VideoTransition.fromJson({
        ...push.toJson(),
        'kind': 'teleport',
        'direction': 'sideways',
      });
      expect(odd.kind, TransitionKind.dissolve);
      expect(odd.direction, TransitionDirection.left);
      expect(TransitionKind.values.where((k) => k.directional), [
        TransitionKind.swipe,
        TransitionKind.push,
        TransitionKind.whipPan,
        TransitionKind.wipe,
        TransitionKind.blinds,
      ]);
    },
  );

  test('payload carries kind and direction for the incoming clip only', () {
    final project = transitionProject().copyWith(
      transitions: const [
        VideoTransition(
          fromClipId: 'a',
          toClipId: 'b',
          durationMs: 1000,
          kind: TransitionKind.swipe,
          direction: TransitionDirection.right,
        ),
        VideoTransition(fromClipId: 'b', toClipId: 'c', durationMs: 1000),
      ],
    );
    final clips = NativeMedia().projectPayload(project)['clips'] as List;
    expect(clips.map((c) => (c as Map)['transitionKind']), [
      null,
      'swipe',
      'dissolve',
    ]);
    expect(clips.map((c) => (c as Map)['transitionDir']), [
      null,
      'right',
      'left',
    ]);
  });

  test(
    'controller stores a kind, keeps it through a split, and undoes it',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko-kinds-');
      final editor = EditorController(
        transitionProject(dissolve: false),
        ProjectRepository(dir),
      );
      try {
        editor.updateTransition(
          'a',
          'b',
          800,
          kind: TransitionKind.whipPan,
          direction: TransitionDirection.down,
        );
        expect(
          editor.project.transitionAfter('a')!.kind,
          TransitionKind.whipPan,
        );
        // Same duration but another kind is a real edit, not a no-op.
        editor.updateTransition('a', 'b', 800, kind: TransitionKind.zoom);
        expect(editor.project.transitionAfter('a')!.kind, TransitionKind.zoom);
        editor.select('b');
        expect(editor.split(3500), true);
        expect(editor.project.transitionAfter('a')!.kind, TransitionKind.zoom);
        editor.undo();
        editor.undo();
        expect(
          editor.project.transitionAfter('a')!.kind,
          TransitionKind.whipPan,
        );
      } finally {
        editor.dispose();
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    },
  );

  testWidgets('sheet offers every kind and a direction for moving kinds', (
    tester,
  ) async {
    TransitionChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await showModalBottomSheet<TransitionChoice>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => TransitionSheet(
                      project: transitionProject(dissolve: false),
                      fromClipId: 'a',
                    ),
                  ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    for (final k in TransitionKind.values) {
      expect(find.text(k.label), findsOneWidget, reason: k.name);
    }
    expect(find.text('Right'), findsNothing);
    await tester.ensureVisible(find.text('Push'));
    await tester.tap(find.text('Push'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Right'));
    await tester.tap(find.text('Right'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply transition'));
    await tester.tap(find.text('Apply transition'));
    await tester.pumpAndSettle();
    expect(result?.kind, TransitionKind.push);
    expect(result?.direction, TransitionDirection.right);
    expect(result!.durationMs, greaterThan(0));
  });
}

void registryTests() {
  group('transition registry', () {
    test('every kind has a category and only real settings', () {
      for (final k in TransitionKind.values) {
        expect(k.params, contains(TransitionParam.easing), reason: k.name);
        expect(k.label, isNotEmpty);
      }
      expect(TransitionKind.dipColor.params, contains(TransitionParam.color));
      expect(TransitionKind.swipe.directional, isTrue);
      expect(TransitionKind.spin.directional, isFalse);
      expect(TransitionKind.values.length, 25);
      for (final k in [TransitionKind.wipe, TransitionKind.blinds]) {
        expect(k.directional, isTrue, reason: k.name);
      }
      for (final k in [
        TransitionKind.iris,
        TransitionKind.clockWipe,
        TransitionKind.blur,
        TransitionKind.rgbSplit,
        TransitionKind.ripple,
        TransitionKind.swirl,
        TransitionKind.lightLeak,
      ]) {
        expect(k.directional, isFalse, reason: k.name);
      }
    });

    test('new settings round-trip and defaults stay out of the JSON', () {
      const plain = VideoTransition(
        fromClipId: 'a',
        toClipId: 'b',
        durationMs: 500,
      );
      expect(plain.toJson().keys, {'fromClipId', 'toClipId', 'durationMs'});
      final t = plain.copyWith(
        kind: TransitionKind.dipColor,
        intensity: .4,
        easing: TransitionEasing.easeIn,
        colorArgb: 0xFF112233,
      );
      final back = VideoTransition.fromJson(t.toJson());
      expect(back.kind, TransitionKind.dipColor);
      expect(back.intensity, .4);
      expect(back.easing, TransitionEasing.easeIn);
      expect(back.colorArgb, 0xFF112233);
    });
  });
}
