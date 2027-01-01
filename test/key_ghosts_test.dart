import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/key_graph.dart';
import 'package:piko/ui/keyframe_panel.dart';

import 'editing_panels_test.dart' show controller;

void main() {
  group('ghostRange', () {
    const scale = AnimProp('scale', 'Scale', .1, 4, 1, '×');

    test('spans the values the curve reaches, with a margin', () {
      const anim = ClipAnim({
        'scale': [Keyframe(0, 1), Keyframe(1000, 2)],
      });
      final r = ghostRange(anim, scale, 1, 0, 1000);
      expect(r.lo, lessThan(1));
      expect(r.lo, greaterThan(.8));
      expect(r.hi, greaterThan(2));
      expect(r.hi, lessThan(2.2));
    });

    test('a flat curve sits in the middle instead of on an edge', () {
      const anim = ClipAnim({
        'scale': [Keyframe(0, 1.5)],
      });
      final r = ghostRange(anim, scale, 1, 0, 1000);
      expect((r.lo + r.hi) / 2, closeTo(1.5, 1e-9));
      expect(r.hi - r.lo, greaterThan(0));
    });

    test('only the visible window counts', () {
      const anim = ClipAnim({
        'scale': [Keyframe(0, 1), Keyframe(1000, 1), Keyframe(2000, 4)],
      });
      final r = ghostRange(anim, scale, 1, 0, 1000);
      expect(
        r.hi,
        lessThan(1.5),
        reason: 'the rise to 4 is outside the window',
      );
    });
  });

  testWidgets(
    'other animated properties show behind the graph and can be opened',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final clip = editor.project.clips.first;
      final start = clip.sourceInMs;
      editor.updateAnim(
        clip.id,
        ClipAnim({
          'x': [Keyframe(start, -.5), Keyframe(start + 800, .5)],
          'scale': [Keyframe(start, 1), Keyframe(start + 800, 2)],
          'opacity': [Keyframe(start + 400, 1)],
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KeyframePanel(
                editor: editor,
                clip: editor.project.clips.first,
                sourceMs: start + 200,
                autoKey: ValueNotifier(false),
                onSeekSource: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Editing X: scale and opacity are drawn behind it, each with a colour.
      KeyGraph graph() => tester.widget<KeyGraph>(find.byType(KeyGraph));
      expect(graph().prop.id, 'x');
      expect(graph().ghosts.map((g) => g.prop.id), ['scale', 'opacity']);
      expect(graph().ghosts.map((g) => g.color).toSet().length, 2);
      expect(find.byKey(const ValueKey('key-ghost-scale')), findsOneWidget);

      // A name in the colour key opens that property.
      await tester.ensureVisible(find.byKey(const ValueKey('key-ghost-scale')));
      await tester.tap(find.byKey(const ValueKey('key-ghost-scale')));
      await tester.pumpAndSettle();
      expect(graph().prop.id, 'scale');
      expect(graph().ghosts.map((g) => g.prop.id), ['x', 'opacity']);

      // They can be hidden.
      await tester.tap(find.byKey(const ValueKey('key-ghosts')));
      await tester.pumpAndSettle();
      expect(graph().ghosts, isEmpty);
      expect(find.text('Show other curves'), findsOneWidget);
      expect(find.byKey(const ValueKey('key-ghost-x')), findsNothing);
    },
  );

  testWidgets('with one animated property there is no colour key', (
    tester,
  ) async {
    final editor =
        await tester.runAsync(() => controller(tester)) as EditorController;
    final clip = editor.project.clips.first;
    editor.updateAnim(
      clip.id,
      ClipAnim({
        'x': [Keyframe(clip.sourceInMs, 0)],
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: KeyframePanel(
              editor: editor,
              clip: editor.project.clips.first,
              sourceMs: clip.sourceInMs,
              autoKey: ValueNotifier(false),
              onSeekSource: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<KeyGraph>(find.byType(KeyGraph)).ghosts, isEmpty);
    expect(find.byKey(const ValueKey('key-ghosts')), findsNothing);
  });
}
