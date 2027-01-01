import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/motion_track.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/title_path.dart';
import 'package:piko/ui/canvas_layer.dart';
import 'package:piko/ui/panels.dart';
import 'package:piko/ui/title_path_guide.dart';

import 'transitions_test.dart' show transitionProject;

const _wave = [.1, .6, .3, .4, .5, .6, .7, .4, .9, .6];

void main() {
  group('the path on the look', () {
    test('is written only when drawn, reads back, and can be cleared', () {
      const plain = TitleLook();
      expect(plain.toJson().containsKey('path'), isFalse);
      final drawn = plain.copyWith(path: _wave);
      expect(drawn.toJson()['path'], _wave);
      final back = TitleLook.fromJson(drawn.toJson());
      expect(back.path, _wave);
      expect(back.isDefault, isFalse);
      expect(back.copyWith(curve: .5).path, _wave);
      expect(back.copyWith(clearPath: true).path, isNull);
      expect(back.copyWith(clearPath: true).isDefault, isTrue);
    });

    test('a broken path is refused', () {
      for (final bad in [
        [.1, .2, .3],
        [.1, .2],
        [.1, .2, 1.3, .4],
        [.1, .2, double.nan, .4],
        List<double>.filled(2 * (titlePathMaxPoints + 1), .5),
      ]) {
        expect(
          () => TitleLook(path: bad).validate(),
          throwsFormatException,
          reason: '$bad',
        );
      }
      const TitleLook(path: _wave).validate();
      // Old or hand-made files with junk in the path open as broken, not as a crash.
      expect(
        TitleLook.fromJson({
          'path': [.1, 'x', .3, .4],
        }).path!.any((v) => v.isNaN),
        isTrue,
      );
    });

    test('the curve passes through every point (as TitlePath.kt)', () {
      final line = titlePathCurve(_wave, 1000, 500);
      expect(line.length, 4 * titlePathSteps + 1);
      for (var i = 0; i < 5; i++) {
        expect(line[i * titlePathSteps].$1, closeTo(_wave[i * 2] * 1000, 1e-9));
        expect(
          line[i * titlePathSteps].$2,
          closeTo(_wave[i * 2 + 1] * 500, 1e-9),
        );
      }
    });
  });

  group('a drawn stroke', () {
    test('is thinned to a few points that keep its shape', () {
      final stroke = [
        for (var i = 0; i <= 600; i++)
          (.1 + .8 * i / 600, .5 + .2 * math.sin(i / 600 * 2 * math.pi)),
      ];
      final path = titlePathFromStroke(stroke)!;
      expect(titlePathValid(path), isTrue);
      expect(path.length ~/ 2, lessThanOrEqualTo(titlePathMaxPoints));
      expect(path.length ~/ 2, greaterThan(4));
      expect([path[0], path[1]], [closeTo(.1, 1e-4), closeTo(.5, 1e-4)]);
      expect(path[path.length - 2], closeTo(.9, 1e-4));
      // Every kept point is on the drawn wave.
      for (var i = 0; i < path.length; i += 2) {
        final t = (path[i] - .1) / .8;
        expect(path[i + 1], closeTo(.5 + .2 * math.sin(t * 2 * math.pi), .01));
      }
    });

    test('a very wiggly stroke still fits the point budget', () {
      final stroke = [
        for (var i = 0; i <= 2000; i++)
          (.05 + .9 * i / 2000, .5 + .3 * math.sin(i / 2000 * 40 * math.pi)),
      ];
      final path = titlePathFromStroke(stroke)!;
      expect(path.length ~/ 2, lessThanOrEqualTo(titlePathMaxPoints));
    });

    test('a dab, or points off the frame, are handled', () {
      expect(titlePathFromStroke([(.5, .5), (.51, .5)]), isNull);
      expect(titlePathFromStroke([(.5, .5)]), isNull);
      final off = titlePathFromStroke([(-.2, .5), (.5, .5), (1.4, .5)])!;
      expect(off.first, 0);
      expect(off[off.length - 2], 1);
    });
  });

  group('placing', () {
    const frame = Size(1920, 1080);
    ClipTitle title({ClipAnim keys = const ClipAnim()}) => ClipTitle(
      text: 'ON THE ROAD',
      sourceInMs: 0,
      sourceOutMs: 3000,
      x: .7,
      y: -.6,
      keys: keys,
    );

    test('the guide box is the path\'s box plus half the text all round', () {
      final t = title().copyWith(look: const TitleLook(path: _wave));
      final (w, h) = titleGuideBox(t, frame);
      final (l, top, r, b) = polylineBounds(
        titlePathCurve(_wave, frame.width, frame.height),
      );
      // The path is longer than the text here, so the text keeps its size.
      final straightH = title().size * 1.25 * frame.height / 1920 + 16;
      expect(w, closeTo(r - l + straightH + 4, 1e-6));
      expect(h, closeTo(b - top + straightH + 4, 1e-6));
    });

    test('a short path shrinks the text in the box too', () {
      const short = [.45, .5, .5, .5];
      final t = title().copyWith(look: const TitleLook(path: short));
      final (_, h) = titleGuideBox(t, frame);
      expect(h, lessThan(title().size * 1.25 * frame.height / 1920 + 16));
    });

    test('the text lands where the path was drawn', () {
      final out = titleOnPath(title(), _wave, frame, 500);
      expect(out.look.path, _wave);
      final (w, h) = titleGuideBox(out, frame);
      final (cx, cy) = titleCentre(
        out.x,
        out.y,
        (w / frame.width, h / frame.height),
        1,
        0,
        frame.width / frame.height,
      );
      final (l, t, r, b) = polylineBounds(
        titlePathCurve(_wave, frame.width, frame.height),
      );
      expect(cx, closeTo((l + r) / frame.width - 1, 1e-9));
      expect(cy, closeTo((t + b) / frame.height - 1, 1e-9));
    });

    test('animated text gets a key where it is placed, keeping its turn', () {
      final keyed = title(
        keys: const ClipAnim({
          'x': [Keyframe(0, 0), Keyframe(2000, .5)],
          'rotation': [Keyframe(0, 20)],
        }),
      );
      final out = titleOnPath(keyed, _wave, frame, 1000);
      expect(out.keys.keys('x').map((k) => k.ms), [0, 1000, 2000]);
      final (w, h) = titleGuideBox(out, frame);
      final (cx, _) = titleCentre(
        out.keys.valueAt('x', 1000, out.x),
        out.y,
        (w / frame.width, h / frame.height),
        1,
        20,
        frame.width / frame.height,
      );
      final (l, _, r, _) = polylineBounds(
        titlePathCurve(_wave, frame.width, frame.height),
      );
      expect(cx, closeTo((l + r) / frame.width - 1, 1e-9));
    });
  });

  group('on screen', () {
    Future<EditorController> make(
      WidgetTester tester, {
      List<double>? path,
    }) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('piko_tp'),
      ))!;
      addTearDown(() => dir.delete(recursive: true));
      final editor = EditorController(
        transitionProject(),
        ProjectRepository(dir),
      );
      final clip = editor.project.clips.first;
      editor.updateTitle(
        clip.id,
        ClipTitle(
          text: 'Hello',
          sourceInMs: clip.sourceInMs,
          sourceOutMs: clip.sourceInMs + 1500,
          look: TitleLook(path: path),
        ),
      );
      return editor;
    }

    Widget host(EditorController editor, VoidCallback onDraw) => MediaQuery(
      data: const MediaQueryData(size: Size(360, 1600)),
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TextPanel(
              editor: editor,
              clip: editor.project.clips.first,
              initialTab: TextTab.style,
              onDrawPath: onDraw,
            ),
          ),
        ),
      ),
    );

    testWidgets('the Style tab offers drawing a path', (tester) async {
      final editor = await make(tester);
      var asked = 0;
      await tester.pumpWidget(host(editor, () => asked++));
      expect(find.byKey(const ValueKey('title-curve')), findsOneWidget);
      expect(find.byKey(const ValueKey('title-path-clear')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('title-path-draw')),
      );
      await tester.tap(find.byKey(const ValueKey('title-path-draw')));
      expect(asked, 1);
    });

    testWidgets('with a path, the curve gives way and it can be undone', (
      tester,
    ) async {
      final editor = await make(tester, path: _wave);
      await tester.pumpWidget(host(editor, () {}));
      expect(find.byKey(const ValueKey('title-curve')), findsNothing);
      expect(find.text('Redraw path'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('title-path-clear')),
      );
      await tester.tap(find.byKey(const ValueKey('title-path-clear')));
      expect(editor.project.clips.first.title!.look.path, isNull);
    });

    testWidgets('a finger stroke comes back as shares of the preview', (
      tester,
    ) async {
      List<(double, double)>? got;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 200,
              child: TitlePathDraw(onDone: (s) => got = s),
            ),
          ),
        ),
      );
      final box = tester.getTopLeft(
        find.byKey(const ValueKey('title-path-canvas')),
      );
      final g = await tester.startGesture(box + const Offset(40, 100));
      for (var i = 1; i <= 20; i++) {
        await g.moveTo(box + Offset(40 + 16.0 * i, 100 - 3.0 * i));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      expect(got, isNotNull);
      expect(got!.first.$1, closeTo(.1, .03));
      expect(got!.first.$2, closeTo(.5, .03));
      expect(got!.last.$1, closeTo(.9, .03));
      expect(got!.last.$2, closeTo(.2, .03));
      expect(titlePathFromStroke(got!), isNotNull);
    });
  });
}
