import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/grade_panel.dart';
import 'package:piko/ui/kit.dart' show ChipStrip;
import 'package:piko/ui/keyframe_panel.dart';
import 'package:piko/ui/panels.dart';

import 'transitions_test.dart' show transitionProject;

Future<EditorController> controller(WidgetTester? tester) async {
  final dir = await Directory.systemTemp.createTemp('piko_tx');
  addTearDown(() => dir.delete(recursive: true));
  return EditorController(transitionProject(), ProjectRepository(dir));
}

Widget host(Widget child) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  ),
);

void main() {
  group('editing transactions', () {
    test(
      'many live changes make exactly one undo step; Cancel restores',
      () async {
        final editor = await controller(null);
        final id = editor.project.clips.first.id;
        final original = editor.project;
        editor.beginTransaction();
        for (var i = 1; i <= 40; i++) {
          editor.updateColor(id, ClipColor(contrast: i / 100));
        }
        expect(
          editor.project.clips.first.color.contrast,
          .4,
          reason: 'preview follows live',
        );
        expect(editor.canUndo, isFalse, reason: 'nothing on the undo list yet');
        expect(editor.commitTransaction(), isTrue);
        expect(editor.canUndo, isTrue);
        editor.undo();
        expect(editor.project.clips.first.color.contrast, 0);
        expect(editor.canUndo, isFalse, reason: 'ONE step, not forty');
        expect(editor.project.clips.first.id, original.clips.first.id);

        editor.redo();
        editor.beginTransaction();
        editor.updateColor(id, const ClipColor(exposure: 1));
        editor.cancelTransaction();
        expect(
          editor.project.clips.first.color.contrast,
          .4,
          reason: 'back to before the tool opened',
        );
        expect(editor.project.clips.first.color.exposure, 0);
        expect(editor.inTransaction, isFalse);
      },
    );

    test('a transaction with no change adds nothing to history', () async {
      final editor = await controller(null);
      editor.beginTransaction();
      expect(editor.commitTransaction(), isFalse);
      expect(editor.canUndo, isFalse);
    });

    test('undo is ignored while a tool is open, and nested begin keeps the first base', () async {
      final editor = await controller(null);
      final id = editor.project.clips.first.id;
      editor.updateColor(id, const ClipColor(saturation: .2));
      editor.beginTransaction();
      editor.updateColor(id, const ClipColor(saturation: .8));
      editor
          .beginTransaction(); // a drag inside the tool must not reset the base
      editor.updateColor(id, const ClipColor(saturation: .9));
      editor.undo(); // ignored
      expect(editor.project.clips.first.color.saturation, .9);
      editor.cancelTransaction();
      expect(editor.project.clips.first.color.saturation, .2);
    });

    test(
      'transactions also cover motion, speed, text and transitions',
      () async {
        final editor = await controller(null);
        final clip = editor.project.clips.first;
        editor.beginTransaction();
        editor.updateSpeed(clip.id, ClipSpeed.twice);
        editor.updateMotion(
          clip.id,
          ClipMotion(
            sourceInMs: clip.sourceInMs,
            sourceOutMs: clip.sourceOutMs,
            start: const MotionPose(),
            end: const MotionPose(zoom: 1.4),
          ),
        );
        editor.commitTransaction();
        final now = editor.project.clips.first;
        expect(now.speed, ClipSpeed.twice);
        expect(now.transform.motion?.end.zoom, 1.4);
        editor.undo();
        expect(editor.project.clips.first.speed, clip.speed);
        expect(
          editor.project.clips.first.transform.motion,
          clip.transform.motion,
        );
      },
    );

    test(
      'duplicate and rename are single steps and rename is not undoable',
      () async {
        final editor = await controller(null);
        final count = editor.project.clips.length;
        editor.duplicateSelected();
        expect(editor.project.clips.length, count + 1);
        expect(editor.project.clips.map((c) => c.id).toSet().length, count + 1);
        editor.undo();
        expect(editor.project.clips.length, count);
        editor.rename('  New name ');
        expect(editor.project.name, 'New name');
        editor.duplicateSelected();
        editor.undo();
        expect(
          editor.project.name,
          'New name',
          reason: 'undo never reverts a rename',
        );
      },
    );
  });

  group('inline panels edit the live project', () {
    testWidgets('speed chips change the clip and show the new length', (
      tester,
    ) async {
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final clip = editor.project.clips.first;
      editor.beginTransaction();
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, set) => host(
            SpeedPanel(
              editor: editor,
              clip: editor.project.clips.first,
              onPlay: () {},
            ),
          ),
        ),
      );
      await tester.tap(find.text('2×'));
      expect(editor.project.clips.first.speed, ClipSpeed.twice);
      expect(editor.project.clips.first.durationMs, lessThan(clip.durationMs));
    });

    testWidgets(
      'motion presets set both views; unsupported easing is not offered',
      (tester) async {
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final end = ValueNotifier(false);
        var framed = 0;
        editor.beginTransaction();
        await tester.pumpWidget(
          host(
            MotionPanel(
              editor: editor,
              clip: editor.project.clips.first,
              end: end,
              onFrame: (_) => framed++,
              onPlay: () {},
            ),
          ),
        );
        await tester.tap(find.text('Zoom in'));
        final motion = editor.project.clips.first.transform.motion!;
        expect(motion.start.zoom, 1);
        expect(motion.end.zoom, greaterThan(1));
        expect(framed, 1);
        expect(
          find.text('Ease in'),
          findsNothing,
          reason: 'the renderer only does linear motion',
        );
        await tester.tap(find.text('End'));
        expect(end.value, isTrue);
      },
    );

    testWidgets(
      'transition panel only lists engine-supported kinds and shows duration',
      (tester) async {
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final from = editor.project.clips.first.id;
        var replays = 0;
        editor.beginTransaction();
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, set) => host(
              TransitionPanel(
                editor: editor,
                fromId: from,
                onReplay: () => replays++,
              ),
            ),
          ),
        );
        expect(
          find.text('Blur'),
          findsNothing,
          reason: 'no blur transition exists in the engine',
        );
        await tester.tap(find.text('Camera'));
        await tester.pump();
        await tester.tap(find.text('Push'));
        await tester.pump();
        expect(editor.project.transitionAfter(from)?.kind, TransitionKind.push);
        expect(replays, greaterThan(0));
        editor.cancelTransaction();
        expect(
          editor.project.transitionAfter(from)?.kind,
          isNot(TransitionKind.push),
        );
      },
    );

    testWidgets('text panel edits the title live', (tester) async {
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final clip = editor.project.clips.first;
      editor.beginTransaction();
      editor.updateTitle(
        clip.id,
        ClipTitle(
          text: 'Hello',
          sourceInMs: clip.sourceInMs,
          sourceOutMs: clip.sourceInMs + 1500,
        ),
      );
      await tester.pumpWidget(
        host(TextPanel(editor: editor, clip: editor.project.clips.first)),
      );
      await tester.enterText(find.byType(TextField), 'Hello Piko');
      expect(editor.project.clips.first.title?.text, 'Hello Piko');
      await tester.tap(find.text('Color'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Pink'));
      await tester.pump();
      expect(editor.project.clips.first.title?.look.colorArgb, 0xFFFF7AC6);
      // Font previews load faces asynchronously; let them finish before teardown.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
    });

    testWidgets(
      'adjust panel shows one slider at a time and can compare with the original',
      (tester) async {
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        editor.beginTransaction();
        editor.updateColor(
          editor.project.clips.first.id,
          const ClipColor(contrast: .4),
        );
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, set) => host(
              AdjustPanel(editor: editor, clip: editor.project.clips.first),
            ),
          ),
        );
        expect(find.byType(Slider), findsOneWidget);
        await tester.tap(find.text('Compare original'));
        await tester.pump();
        expect(editor.project.clips.first.color.contrast, 0);
        await tester.tap(find.text('Back to edit'));
        await tester.pump();
        expect(editor.project.clips.first.color.contrast, .4);
      },
    );
  });

  group('small phones', () {
    testWidgets(
      'every panel lays out at 320dp wide with large text and no overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final clip = editor.project.clips.first;
        editor.beginTransaction();
        editor.updateTitle(
          clip.id,
          ClipTitle(
            text: 'Hi',
            sourceInMs: clip.sourceInMs,
            sourceOutMs: clip.sourceInMs + 1500,
          ),
        );
        editor.updateMotion(clip.id, MotionPreset.zoomIn.build(clip));
        TimelineClip current() => editor.project.clips.first;
        final panels = <String, Widget Function()>{
          'speed': () =>
              SpeedPanel(editor: editor, clip: current(), onPlay: () {}),
          'motion': () => MotionPanel(
            editor: editor,
            clip: current(),
            end: ValueNotifier(false),
            onFrame: (_) {},
            onPlay: () {},
          ),
          'transform': () => TransformPanel(editor: editor, clip: current()),
          'crop': () => CropPanel(
            editor: editor,
            clip: current(),
            sourceAspect: 16 / 9,
            frameAspect: 9 / 16,
          ),
          'adjust': () => AdjustPanel(editor: editor, clip: current()),
          'filters': () =>
              FiltersPanel(editor: editor, clip: current(), thumbnail: null),
          'effects': () => FiltersPanel(
            editor: editor,
            clip: current(),
            thumbnail: null,
            startOnEffects: true,
          ),
          'transition': () =>
              TransitionPanel(editor: editor, fromId: clip.id, onReplay: () {}),
          'text': () => TextPanel(editor: editor, clip: current()),
          'mixer': () => MixerPanel(editor: editor),
          'keyframes': () => KeyframePanel(
            editor: editor,
            clip: current(),
            sourceMs: 200,
            autoKey: ValueNotifier(false),
            onSeekSource: (_) {},
          ),
          'grade': () => GradePanel(editor: editor, clip: current()),
          'trim': () => TrimPanel(
            editor: editor,
            clip: current(),
            asset: editor.project.assetFor(current()),
          ),
        };
        final failures = <String>[];
        for (final entry in panels.entries) {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 900),
                textScaler: TextScaler.linear(1.4),
              ),
              child: StatefulBuilder(builder: (_, _) => host(entry.value())),
            ),
          );
          await tester.pump();
          final error = tester.takeException();
          if (error != null) {
            failures.add(
              '${entry.key}: ${(error as FlutterError).toStringDeep().split(String.fromCharCode(10)).where((l) => l.contains('.dart:') || l.contains('creator') || l.contains('overflowed')).take(4).join(' | ')}',
            );
          }
          while (tester.takeException() != null) {}
        }
        expect(failures, isEmpty);
      },
    );
  });

  group('keyframe panel', () {
    testWidgets(
      'diamond adds and removes a key, value edits key the animated property, one undo step',
      (tester) async {
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final clip = editor.project.clips.first;
        var source = clip.sourceInMs + 100;
        final auto = ValueNotifier(false);
        editor.beginTransaction();
        Future<void> pump() async {
          await tester.pumpWidget(
            StatefulBuilder(
              builder: (context, set) => host(
                KeyframePanel(
                  editor: editor,
                  clip: editor.project.clips.first,
                  sourceMs: source,
                  autoKey: auto,
                  onSeekSource: (ms) => set(() => source = ms),
                ),
              ),
            ),
          );
          await tester.pump();
        }

        await pump();
        await tester.tap(find.byTooltip('Add keyframe'));
        await pump();
        expect(editor.project.clips.first.anim.keys('x').length, 1);
        expect(editor.project.clips.first.anim.keys('x').first.ms, source);

        source = clip.sourceInMs + 900;
        await pump();
        final slider = find.byType(Slider).first;
        await tester.drag(slider, const Offset(60, 0));
        await pump();
        final keys = editor.project.clips.first.anim.keys('x');
        expect(
          keys.length,
          2,
          reason: 'animated property keys at the playhead',
        );
        expect(keys.last.ms, source);
        expect(keys.last.value, isNot(keys.first.value));

        await tester.tap(find.byTooltip('Previous keyframe'));
        await pump();
        expect(source, keys.first.ms);
        await tester.tap(find.byTooltip('Remove keyframe'));
        await pump();
        expect(editor.project.clips.first.anim.keys('x').length, 1);

        expect(editor.commitTransaction(), isTrue);
        editor.undo();
        expect(
          editor.project.clips.first.anim.isEmpty,
          isTrue,
          reason: 'the whole session is one undo step',
        );
      },
    );

    testWidgets(
      'changing easing on a selected key and a motion preset both persist',
      (tester) async {
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final clip = editor.project.clips.first;
        editor.beginTransaction();
        editor.updateAnim(
          clip.id,
          const ClipAnim()
              .withKey('scale', clip.sourceInMs, 1)
              .withKey('scale', clip.sourceInMs + 800, 1.5),
        );
        await tester.pumpWidget(
          ListenableBuilder(
            listenable: editor,
            builder: (context, _) => host(
              KeyframePanel(
                editor: editor,
                clip: editor.project.clips.first,
                sourceMs: clip.sourceInMs,
                autoKey: ValueNotifier(false),
                onSeekSource: (_) {},
              ),
            ),
          ),
        );
        await tester.tap(find.text('Scale').first);
        await tester.pump();
        final easing = find.descendant(
          of: find.byType(ChipStrip).at(1),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('Bounce'),
          100,
          scrollable: easing,
        );
        await tester.drag(easing, const Offset(-120, 0));
        await tester.pump();
        await tester.tap(find.text('Bounce'));
        await tester.pump();
        expect(
          editor.project.clips.first.anim.keys('scale').first.interp,
          Interp.bounce,
        );
        await tester.scrollUntilVisible(
          find.text('Custom'),
          100,
          scrollable: easing,
        );
        await tester.drag(easing, const Offset(-120, 0));
        await tester.pump();
        await tester.tap(find.text('Custom'));
        await tester.pump();
        expect(editor.project.clips.first.anim.keys('scale').first.bz, [
          .42,
          0,
          .58,
          1,
        ]);

        editor.applyMotionPreset(clip.id, 'fadeIn');
        expect(editor.project.clips.first.anim.animated('opacity'), isTrue);
        expect(
          editor.project.clips.first.anim.animated('scale'),
          isTrue,
          reason: 'other tracks untouched',
        );
      },
    );

    test(
      'reordering or removing an effect carries its animation with it',
      () async {
        final editor = await controller(null);
        final id = editor.project.clips.first.id;
        editor.updateStack(id, const [
          EffectInstance('bloom'),
          EffectInstance('vhs'),
        ]);
        editor.updateAnim(
          id,
          const ClipAnim().withKey('fx0.a', 0, .1).withKey('fx0.a', 500, .9),
        );
        editor.updateStack(
          id,
          const [EffectInstance('vhs'), EffectInstance('bloom')],
          origin: [1, 0],
        );
        expect(editor.project.clips.first.anim.animated('fx1.a'), isTrue);
        expect(editor.project.clips.first.anim.animated('fx0.a'), isFalse);
        editor.updateStack(id, const [EffectInstance('vhs')], origin: [0]);
        expect(
          editor.project.clips.first.anim.isEmpty,
          isTrue,
          reason: 'the removed effect takes its keys with it',
        );
      },
    );
  });
}
