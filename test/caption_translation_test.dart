import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/captions_sheet.dart';

import 'editing_panels_test.dart' show controller;

const _a = Caption(id: 'a', startMs: 1000, endMs: 3000, text: 'hello world');
const _b = Caption(id: 'b', startMs: 4000, endMs: 6000, text: 'second line');

Caption _cue(String id, int s, int e, String t) =>
    Caption(id: id, startMs: s, endMs: e, text: t);

void main() {
  group('Caption translation', () {
    test('it round trips, is omitted when absent, and survives edits', () {
      expect(_a.toJson().containsKey('translation'), isFalse);
      final t = _a.copyWith(translation: 'hola mundo');
      expect(Caption.fromJson(t.toJson()).translation, 'hola mundo');
      expect(t.copyWith(startMs: 1500, endMs: 3500).translation, 'hola mundo');
      expect(t.copyWith(text: 'hello again').translation, 'hola mundo');
      expect(t.copyWith(clearTranslation: true).translation, isNull);
    });

    test('it must be real text of sensible length', () {
      _a.copyWith(translation: 'ok').validate();
      expect(
        () => _a.copyWith(translation: '  ').validate(),
        throwsFormatException,
      );
      expect(
        () => _a.copyWith(translation: 'x' * 121).validate(),
        throwsFormatException,
      );
      expect(
        () => _a.copyWith(translation: 'a\nb\nc\nd').validate(),
        throwsFormatException,
      );
    });

    test('the second line colour is written only when changed', () {
      expect(
        const CaptionStyle().toJson().containsKey('translationColor'),
        isFalse,
      );
      final s = const CaptionStyle().copyWith(translationArgb: 0xFF7CFF6B);
      expect(CaptionStyle.fromJson(s.toJson()).translationArgb, 0xFF7CFF6B);
    });
  });

  group('attachTranslations', () {
    test('each cue goes under the caption it overlaps most', () {
      final r = attachTranslations(
        [_a, _b],
        [_cue('x', 3900, 6100, 'segunda'), _cue('y', 1100, 2900, 'hola')],
      );
      expect(r.matched, 2);
      expect(r.captions.map((c) => c.translation), ['hola', 'segunda']);
    });

    test('a cue that barely touches a caption is not used', () {
      final r = attachTranslations([_a], [_cue('x', 2950, 5000, 'late')]);
      expect(r.matched, 0);
      expect(r.captions.single.translation, isNull);
    });

    test('one cue is never used twice', () {
      final r = attachTranslations(
        [_a, _cue('c', 2000, 3500, 'overlaps a')],
        [_cue('x', 1000, 3400, 'only one')],
      );
      expect(r.matched, 1);
    });
  });

  group('editor', () {
    test('import, clear, undo and save/load', () async {
      final editor = await controller(null);
      editor.addCaption('hello world', 1000, endMs: 3000);
      editor.addCaption('second line', 4000, endMs: 6000);
      const srt =
          '1\n00:00:01,100 --> 00:00:02,900\nhola mundo\n\n2\n00:00:04,000 --> 00:00:06,000\nsegunda línea\n';
      expect(editor.importTranslationSrt(srt), 2);
      expect(editor.project.captions.captions.map((c) => c.translation), [
        'hola mundo',
        'segunda línea',
      ]);
      final back = PikoProject.fromJson(editor.project.toJson());
      expect(back.captions.captions.first.translation, 'hola mundo');
      expect(editor.project.captions.hasTranslations, isTrue);

      editor.clearTranslations();
      expect(editor.project.captions.hasTranslations, isFalse);
      editor.undo();
      expect(editor.project.captions.hasTranslations, isTrue);
    });

    test('a file with nothing that lines up changes nothing', () async {
      final editor = await controller(null);
      editor.addCaption('hello', 1000, endMs: 2000);
      final before = editor.project;
      expect(
        editor.importTranslationSrt(
          '1\n00:00:08,000 --> 00:00:09,000\nlejos\n',
        ),
        0,
      );
      expect(identical(editor.project, before), isTrue);
      expect(editor.importTranslationSrt('not a subtitle file'), 0);
    });

    test('updateCaption sets and clears the second line', () async {
      final editor = await controller(null);
      final c = editor.addCaption('hello', 1000, endMs: 2000)!;
      expect(editor.updateCaption(c.id, translation: 'hola'), isTrue);
      expect(editor.project.captions.captions.single.translation, 'hola');
      expect(editor.updateCaption(c.id, clearTranslation: true), isTrue);
      expect(editor.project.captions.captions.single.translation, isNull);
    });
  });

  group('captions sheet', () {
    testWidgets('the edit dialog has a second line; the list shows it', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final editor = await tester.runAsync(() => controller(tester)) as dynamic;
      final c = editor.addCaption('hello', 1000, endMs: 2500);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CaptionsSheet(
              editor: editor,
              playheadMs: 0,
              onImportSrt: () async {},
              onImportTranslation: () async {},
              onSeek: (_) {},
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('import-translation')), findsOneWidget);
      await tester.tap(find.text('hello'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('caption-translation')),
        'hola',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(editor.project.captions.captions.single.translation, 'hola');
      expect(find.textContaining('hola'), findsOneWidget);
      expect(find.byKey(const Key('translation-colors')), findsOneWidget);
      await tester.tap(find.byKey(const Key('translation-color-Mint')));
      await tester.pump();
      expect(editor.project.captions.style.translationArgb, 0xFF7CFF6B);
      await tester.tap(find.byKey(const Key('clear-translations')));
      await tester.pump();
      expect(find.byKey(const Key('translation-colors')), findsNothing);
      expect(c, isNotNull);
    });
  });
}
