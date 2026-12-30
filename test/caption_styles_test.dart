import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/auto_captions.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/caption_styles.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/transcript.dart';
import 'package:piko/ui/caption_style_picker.dart';
import 'package:piko/ui/captions_sheet.dart';

import 'editing_panels_test.dart' show controller;

const _words = [
  CaptionWord('hello', 1100, 1500),
  CaptionWord('big', 2000, 2400),
  CaptionWord('world', 3000, 3500),
];
const _caption = Caption(
  id: 'a',
  startMs: 1000,
  endMs: 4000,
  text: 'hello big world',
  words: _words,
);

void main() {
  group('caption words', () {
    test('they round trip, and an old caption without words is unchanged', () {
      expect(Caption.fromJson(_caption.toJson()).words, _words);
      const plain = Caption(id: 'b', startMs: 0, endMs: 1000, text: 'hi there');
      expect(plain.toJson().containsKey('words'), isFalse);
      expect(Caption.fromJson(plain.toJson()).words, isNull);
    });

    test('they must match the text and stay inside the caption', () {
      _caption.validate();
      expect(
        () => const Caption(
          id: 'x',
          startMs: 0,
          endMs: 1000,
          text: 'one two',
          words: [CaptionWord('one', 0, 100)],
        ).validate(),
        throwsFormatException,
      );
      expect(
        () => const Caption(
          id: 'x',
          startMs: 0,
          endMs: 1000,
          text: 'one two',
          words: [CaptionWord('one', 0, 100), CaptionWord('two', 900, 1200)],
        ).validate(),
        throwsFormatException,
      );
      expect(
        () => const Caption(
          id: 'x',
          startMs: 500,
          endMs: 1000,
          text: 'one two',
          words: [CaptionWord('one', 100, 200), CaptionWord('two', 600, 700)],
        ).validate(),
        throwsFormatException,
      );
    });

    test('new text drops the word times; new timing moves them along', () {
      expect(_caption.copyWith(text: 'hello big planet').words, isNull);
      final moved = _caption.copyWith(startMs: 2000, endMs: 5000);
      expect(moved.words!.first.startMs, 2100);
      expect(moved.words!.last.endMs, 4500);
      moved.validate();
      final stretched = _caption.copyWith(endMs: 7000);
      expect(stretched.words![1].startMs, 1000 + (1000 * 2).round());
      stretched.validate();
      expect(_caption.copyWith(clearWords: true).words, isNull);
    });

    test('typed captions spread their words by length', () {
      const c = Caption(id: 'c', startMs: 0, endMs: 1300, text: 'aa bbbbbb cc');
      final w = c.timedWords;
      expect(w.map((e) => e.text), ['aa', 'bbbbbb', 'cc']);
      expect(w.map((e) => e.startMs), [0, 300, 1000]);
      expect(w.last.endMs, lessThanOrEqualTo(1300));
      expect(_caption.timedWords, _words);
    });
  });

  group('caption styles', () {
    test('an old style has none of the new keys, and still loads', () {
      final json = const CaptionStyle().toJson();
      expect(json.keys, {'size', 'color', 'bold', 'background', 'y'});
      final back = CaptionStyle.fromJson(json);
      expect(back.mode, CaptionMode.line);
      expect(back.look.isDefault, isTrue);
    });

    test('every preset is valid, round trips, and keeps the chosen height', () {
      for (final p in captionPresets) {
        final style = p.applyTo(const CaptionStyle(y: .3));
        style.validate();
        expect(style.y, .3, reason: p.id);
        expect(style.preset, p.id);
        final back = CaptionStyle.fromJson(style.toJson());
        expect(
          back.toJson().toString(),
          style.toJson().toString(),
          reason: p.id,
        );
        CaptionTrack(style: style, captions: [_caption]).validate();
      }
      expect(
        captionPresets.map((p) => p.id).toSet().length,
        captionPresets.length,
      );
      expect(captionPresetFor('neon')!.look.glow, greaterThan(0));
      expect(captionPresetFor('nope'), isNull);
    });

    test(
      'a project keeps the look and the words through save and load',
      () async {
        final editor = await controller(null);
        editor.addGeneratedCaptions([
          CaptionLine('hello big world', 0, 3000, [
            const CaptionWord('hello', 100, 500),
            const CaptionWord('big', 1000, 1400),
            const CaptionWord('world', 2000, 2500),
          ]),
        ], replace: true);
        editor.updateCaptionStyle(
          captionPresetFor('creator')!.applyTo(const CaptionStyle()),
        );
        final back = PikoProject.fromJson(editor.project.toJson());
        expect(back.captions.style.mode, CaptionMode.karaoke);
        expect(back.captions.style.look.strokeWidth, 7);
        expect(back.captions.captions.single.words!.length, 3);
      },
    );
  });

  group('words from speech reach the captions', () {
    test('a whole line keeps its word times, a trimmed one drops them', () {
      var n = 0;
      String id() => 'i${n++}';
      final whole = captionTrackFromLines(
        CaptionTrack(),
        const [
          CaptionLine('hello big', 0, 1000, [
            CaptionWord('hello', 0, 400),
            CaptionWord('big', 500, 900),
          ]),
        ],
        10000,
        id,
        replace: true,
      );
      expect(whole.captions.single.words!.length, 2);
      final trimmed = captionTrackFromLines(
        CaptionTrack(),
        const [
          CaptionLine('hello big', 9500, 11000, [
            CaptionWord('hello', 9500, 9900),
            CaptionWord('big', 10000, 10900),
          ]),
        ],
        10000,
        id,
        replace: true,
      );
      expect(trimmed.captions.single.words, isNull);
    });

    test('grouped speech carries a time for every word', () {
      final lines = groupWords(const [
        SpokenWord('hello', 0, 300),
        SpokenWord('big', 350, 600),
        SpokenWord('world', 650, 1000),
      ]);
      expect(lines.single.words!.map((w) => w.text), ['Hello', 'big', 'world']);
      expect(lines.single.words!.map((w) => w.startMs), [0, 350, 650]);
      expect(
        Caption(
          id: 'z',
          startMs: lines.single.startMs,
          endMs: lines.single.endMs,
          text: lines.single.text,
          words: lines.single.words,
        ).words,
        isNotNull,
      );
    });
  });

  group('the picker', () {
    Future<EditorController> open(
      WidgetTester tester, {
      double width = 400,
    }) async {
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      editor.addCaption('hello big world', 0, endMs: 2000);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: Size(width, 900),
            textScaler: const TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: width,
                child: SingleChildScrollView(
                  child: ListenableBuilder(
                    listenable: editor,
                    builder: (_, _) => CaptionStylePicker(editor: editor),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return editor;
    }

    testWidgets(
      'a look card sets the whole style, the effect chips change only the effect',
      (tester) async {
        final editor = await open(tester);
        await tester.tap(find.byKey(const Key('caption-preset-creator')));
        await tester.pump();
        expect(editor.project.captions.style.preset, 'creator');
        expect(editor.project.captions.style.mode, CaptionMode.karaoke);
        expect(find.byKey(const Key('caption-highlight-Lime')), findsOneWidget);

        await tester.tap(find.byKey(const Key('caption-highlight-Lime')));
        await tester.pump();
        expect(editor.project.captions.style.highlightArgb, 0xFF7CFF6B);
        expect(
          editor.project.captions.style.preset,
          isNull,
          reason: 'now a custom look',
        );
        expect(
          editor.project.captions.style.look.strokeWidth,
          7,
          reason: 'the type stays',
        );

        await tester.tap(find.byKey(const Key('caption-mode-line')));
        await tester.pump();
        expect(editor.project.captions.style.mode, CaptionMode.line);
        expect(find.byKey(const Key('caption-highlight-Lime')), findsNothing);
        editor.undo();
        expect(editor.project.captions.style.mode, CaptionMode.karaoke);
      },
    );

    testWidgets('fits a 320 wide phone with large text', (tester) async {
      await open(tester, width: 320);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('caption-mode-karaoke')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Captions sheet shows the picker', (tester) async {
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CaptionsSheet(
              editor: editor,
              playheadMs: 0,
              onImportSrt: () async {},
              onSeek: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('caption-presets')), findsOneWidget);
    });
  });
}
