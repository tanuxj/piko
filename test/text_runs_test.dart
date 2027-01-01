import 'dart:convert';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/canvas_layer.dart' show titleBoxSize;
import 'package:piko/ui/kit.dart' show PickChip;
import 'package:piko/ui/panels.dart';

import 'transitions_test.dart' show transitionProject;

const red = 0xFFFF0000, blue = 0xFF0000FF;

TextRun r(int s, int e, {int? c, int? w, bool i = false, double z = 1}) =>
    TextRun(s, e, colorArgb: c, weight: w, italic: i, scale: z);

void main() {
  group('styleRuns', () {
    test('styling a range splits and joins runs', () {
      var runs = styleRuns(const [], 2, 5, (x) => x.copyWith(colorArgb: red));
      expect(runs, [r(2, 5, c: red)]);
      runs = styleRuns(runs, 4, 8, (x) => x.copyWith(weight: 800));
      expect(runs, [r(2, 4, c: red), r(4, 5, c: red, w: 800), r(5, 8, w: 800)]);
      // Making the rest red too joins nothing (different weights) but fills the gap.
      runs = styleRuns(runs, 0, 8, (x) => x.copyWith(colorArgb: red));
      expect(runs, [r(0, 4, c: red), r(4, 8, c: red, w: 800)]);
      // Clearing the middle leaves the ends.
      runs = styleRuns(runs, 3, 6, (_) => const TextRun(0, 1));
      expect(runs, [r(0, 3, c: red), r(6, 8, c: red, w: 800)]);
      expect(runAt(runs, 7).isBold, isTrue);
      expect(runAt(runs, 4).isPlain, isTrue);
    });

    test('an empty range changes nothing', () {
      final runs = [r(0, 2, c: red)];
      expect(styleRuns(runs, 3, 3, (x) => x.copyWith(italic: true)), runs);
    });
  });

  group('remapRuns', () {
    test('typing at the end of a styled word continues its style', () {
      expect(remapRuns('abcdef', 'abcXdef', [r(0, 3, c: red)]), [
        r(0, 4, c: red),
      ]);
    });

    test('typing before a styled word does not take its style', () {
      expect(remapRuns('abcdef', 'abcXdef', [r(3, 6, c: red)]), [
        r(4, 7, c: red),
      ]);
    });

    test('deleting inside a run shrinks it; deleting all of it removes it', () {
      expect(remapRuns('abcdef', 'abef', [r(1, 5, c: red)]), [r(1, 3, c: red)]);
      expect(remapRuns('ab RED cd', 'abcd', [r(3, 6, c: red)]), isEmpty);
    });

    test('typing over a styled word keeps its style', () {
      expect(remapRuns('ab RED cd', 'ab blue cd', [r(3, 6, c: red)]), [
        r(3, 7, c: red),
      ]);
    });

    test('replacing across two runs keeps them apart', () {
      expect(
        remapRuns('abcdef', 'aXdef', [r(0, 2, c: red), r(2, 4, c: blue)]),
        [r(0, 2, c: red), r(2, 3, c: blue)],
      );
      expect(remapRuns('abcdef', 'abXef', [r(4, 6, c: red)]), [
        r(3, 5, c: red),
      ]);
      expect(remapRuns('abcdef', 'abXef', [r(0, 2, c: red)]), [
        r(0, 2, c: red),
      ]);
    });

    test('runs stay valid for any edit', () {
      const before = 'Hello big world';
      final runs = [r(0, 5, c: red), r(6, 9, w: 800), r(10, 15, z: 1.5)];
      for (final after in [
        '',
        'H',
        'Hello',
        'Hello world',
        'Yo big world!',
        'Hello big world and more',
        'xxHello big world',
        'Hello\nbig world',
      ]) {
        final next = remapRuns(before, after, runs);
        validateRuns(next, after.length);
      }
    });
  });

  group('ClipTitle runs', () {
    const title = ClipTitle(
      text: 'Big sale today',
      sourceInMs: 0,
      sourceOutMs: 1000,
      runs: [
        TextRun(0, 3, colorArgb: red, weight: 800),
        TextRun(4, 8, italic: true, scale: 1.5),
      ],
    );

    test('JSON round trip, and only written when used', () {
      final back = ClipTitle.fromJson(
        jsonDecode(jsonEncode(title.toJson())) as Map<String, dynamic>,
      );
      expect(back.runs, title.runs);
      final plain = title.copyWith(runs: const []);
      expect(plain.toJson().containsKey('runs'), isFalse);
      expect(title.toJson()['runs'], [
        {'s': 0, 'e': 3, 'c': red, 'w': 800},
        {'s': 4, 'e': 8, 'i': true, 'z': 1.5},
      ]);
    });

    test('changing the text moves the styles with it', () {
      expect(title.copyWith(text: 'Big sale today!').runs, title.runs);
      // A comma typed right after a styled word takes its style, like any typed letter.
      expect(
        title.copyWith(text: 'Big sale, today').runs[1],
        const TextRun(4, 9, italic: true, scale: 1.5),
      );
      final longer = title.copyWith(text: 'Big summer sale today');
      longer.validate(1000);
      // Where the cursor was decides which s the new letters went after.
      expect(
        remapRuns(title.text, 'Big summer sale today', title.runs, at: 4),
        [
          r(0, 3, c: red, w: 800),
          const TextRun(11, 15, italic: true, scale: 1.5),
        ],
      );
      expect(remapRuns('Big sale', 'Big ssale', [r(4, 8, c: red)], at: 4), [
        r(5, 9, c: red),
      ]);
      expect(remapRuns('Big sale', 'Big ssale', [r(4, 8, c: red)], at: 5), [
        r(4, 9, c: red),
      ]);
    });

    test('bad runs are refused', () {
      for (final runs in [
        [r(0, 20)],
        [r(0, 4, c: red), r(3, 6, c: blue)],
        [r(5, 6, c: red), r(0, 2, c: red)],
        [r(0, 2, w: 750)],
        [r(0, 2, z: 3)],
        [for (var i = 0; i < 33; i++) r(i % 14, i % 14 + 1, c: red)],
      ]) {
        expect(
          () => title.copyWith(runs: runs).validate(1000),
          throwsFormatException,
          reason: '$runs',
        );
      }
    });

    test(
      'the placement box follows the bend (same maths as TitleCurve.kt)',
      () {
        expect(titleBoxSize(300, 40, 0), (300, 40));
        final (w, h) = titleBoxSize(314, 20, 1);
        // Half circle: radius 314 / pi, so the ends reach out by the outer radius and the rise is that radius.
        expect(w, closeTo(2 * (314 / 3.14159265 + 10), .1));
        expect(h, closeTo(314 / 3.14159265 + 10, .1));
        final (w2, h2) = titleBoxSize(314, 20, -.3);
        expect(w2, lessThan(314 + 20));
        expect(h2, greaterThan(20));
      },
    );

    test('text curve is saved only when bent and must be -1..1', () {
      expect(const TitleLook().toJson().containsKey('curve'), isFalse);
      const bent = TitleLook(curve: .4);
      expect(bent.toJson()['curve'], .4);
      expect(TitleLook.fromJson(bent.toJson()).curve, .4);
      expect(
        () => const TitleLook(curve: 1.2).validate(),
        throwsFormatException,
      );
      expect(const TitleLook(curve: -1).isDefault, isFalse);
    });
  });

  group('Text panel', () {
    Future<EditorController> titled(WidgetTester tester) async {
      late EditorController editor;
      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('piko_runs');
        addTearDown(() async {
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
        });
        editor = EditorController(transitionProject(), ProjectRepository(dir));
      });
      editor.updateTitle(
        'a',
        const ClipTitle(
          text: 'Big sale today',
          sourceInMs: 1000,
          sourceOutMs: 3000,
          bold: false,
        ),
      );
      return editor;
    }

    Widget panel(EditorController editor, {TextTab tab = TextTab.text}) =>
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: editor,
                builder: (_, _) => TextPanel(
                  editor: editor,
                  clip: editor.project.clips.first,
                  initialTab: tab,
                ),
              ),
            ),
          ),
        );

    ClipTitle title(EditorController e) => e.project.clips.first.title!;

    testWidgets(
      'select letters, make them bold and red, keep them while typing',
      (tester) async {
        final editor = await titled(tester);
        await tester.pumpWidget(panel(editor));
        expect(
          find.textContaining('Select letters in the box'),
          findsOneWidget,
        );
        final bold = tester.widget<PickChip>(
          find.byKey(const ValueKey('run-bold')),
        );
        expect(bold.onTap, isNull, reason: 'nothing selected yet');

        final field = find.byType(TextField).first;
        await tester.showKeyboard(field);
        tester.widget<TextField>(field).controller!.selection =
            const TextSelection(baseOffset: 0, extentOffset: 3);
        await tester.pump();
        expect(find.text('Style the 3 selected letters'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('run-bold')));
        await tester.pump();
        expect(title(editor).runs, [const TextRun(0, 3, weight: 800)]);
        // Tapping Bold again takes it off.
        await tester.tap(find.byKey(const ValueKey('run-bold')));
        await tester.pump();
        expect(title(editor).runs, isEmpty);
        await tester.tap(find.byKey(const ValueKey('run-bold')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('run-bigger')));
        await tester.pump();
        expect(title(editor).runs, [
          const TextRun(0, 3, weight: 800, scale: 1.25),
        ]);
        // The colours come after the buttons in the same sliding row.
        final yellow = find.byKey(const ValueKey('run-color-${0xFFFFDA69}'));
        await tester.scrollUntilVisible(
          yellow,
          80,
          scrollable: find
              .ancestor(
                of: find.byKey(const ValueKey('run-bold')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(yellow);
        await tester.pump();
        expect(title(editor).runs, [
          const TextRun(0, 3, weight: 800, scale: 1.25, colorArgb: 0xFFFFDA69),
        ]);

        // Typing elsewhere keeps the styled word where it is.
        await tester.enterText(field, 'Big sale today!');
        await tester.pump();
        expect(title(editor).text, 'Big sale today!');
        expect(title(editor).runs.single.start, 0);
        expect(title(editor).runs.single.end, 3);

        await tester.tap(find.byKey(const ValueKey('run-clear-all')));
        await tester.pump();
        expect(title(editor).runs, isEmpty);
        // Let the font picker's real font loading finish inside the test.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pumpAndSettle();
      },
    );

    testWidgets('the Curve slider bends the text and snaps straight', (
      tester,
    ) async {
      final editor = await titled(tester);
      await tester.pumpWidget(panel(editor, tab: TextTab.style));
      final slider = find.descendant(
        of: find.byKey(const ValueKey('title-curve')),
        matching: find.byType(Slider),
      );
      tester.widget<Slider>(slider).onChanged!(.456);
      await tester.pump();
      expect(title(editor).look.curve, .46);
      tester
          .widget<Slider>(
            find.descendant(
              of: find.byKey(const ValueKey('title-curve')),
              matching: find.byType(Slider),
            ),
          )
          .onChanged!(.02);
      await tester.pump();
      expect(title(editor).look.curve, 0);
    });

    testWidgets('the letter row fits 320 dp at 1.4x text', (tester) async {
      final editor = await titled(tester);
      addTearDown(tester.view.reset);
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      editor.updateTitle(
        'a',
        title(editor)
            .copyWith(runs: const [TextRun(0, 3, colorArgb: 0xFFFF0000)]),
      );
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 900),
            textScaler: TextScaler.linear(1.4),
          ),
          child: panel(editor),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('run-clear-all')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
