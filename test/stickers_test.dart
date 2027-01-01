import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/kit.dart';
import 'package:piko/ui/sticker_guide.dart';
import 'package:piko/ui/sticker_panel.dart';

import 'editing_panels_test.dart' show controller;

Sticker _s({String id = 'a', int start = 1000, int end = 3000}) =>
    Sticker(id: id, glyph: '🔥', startMs: start, endMs: end);

void main() {
  group('Sticker model', () {
    test('round trips and omits default keys', () {
      final json = _s().toJson();
      expect(
        json.keys,
        containsAll([
          'id',
          'glyph',
          'startMs',
          'endMs',
          'x',
          'y',
          'size',
          'anim',
        ]),
      );
      expect(json.containsKey('rotation'), isFalse);
      expect(json.containsKey('color'), isFalse);
      expect(json.containsKey('label'), isFalse);
      final full = _s().copyWith(
        rotation: -30,
        colorArgb: 0xFFFF0000,
        label: true,
        anim: StickerAnim.bounce,
      );
      expect(Sticker.fromJson(full.toJson()), full);
    });

    test('invalid stickers are rejected', () {
      for (final bad in [
        _s().copyWith(glyph: ' '),
        _s().copyWith(glyph: 'x' * 17),
        _s().copyWith(endMs: 1100),
        _s().copyWith(startMs: -1),
        _s().copyWith(size: 10),
        _s().copyWith(size: 900),
        _s().copyWith(rotation: 200),
        _s().copyWith(x: 1.5),
      ]) {
        expect(bad.validate, throwsFormatException);
      }
      _s().validate();
      expect(
        () => validateStickers([_s(), _s()]),
        throwsFormatException,
        reason: 'duplicate id',
      );
    });

    test('every shelf entry is a valid sticker glyph', () {
      for (final shelf in stickerShelves) {
        expect(shelf.glyphs, isNotEmpty);
        expect(
          shelf.glyphs.toSet().length,
          shelf.glyphs.length,
          reason: shelf.id,
        );
        for (final g in shelf.glyphs) {
          Sticker(id: 'x', glyph: g, startMs: 0, endMs: 1000).validate();
        }
      }
      expect(stickerShelfFor('words')!.words, isTrue);
      expect(stickerShelfFor('social')!.words, isTrue);
      expect(stickerShelfFor('nope'), isNull);
    });

    test('no sticker sits on two shelves, so its tint rule is clear', () {
      final seen = <String, String>{};
      for (final shelf in stickerShelves) {
        for (final g in shelf.glyphs) {
          expect(seen[g], isNull, reason: '$g in ${seen[g]} and ${shelf.id}');
          seen[g] = shelf.id;
        }
      }
      expect(
        stickerShelves.map((s) => s.id).toSet().length,
        stickerShelves.length,
      );
      expect(seen.length, greaterThan(250));
    });
  });

  group('Sticker editing', () {
    test('add, move, copy, delete, undo and save/load', () async {
      final editor = await controller(null);
      final first = editor.addSticker('🔥', 500)!;
      expect(editor.project.stickers.single.startMs, 500);
      expect(editor.project.stickers.single.endMs, 3500);

      expect(
        editor.updateSticker(first.copyWith(x: .4, size: 300, rotation: 20)),
        isTrue,
      );
      final copy = editor.duplicateSticker(first.id)!;
      expect(copy.id, isNot(first.id));
      expect(editor.project.stickers.length, 2);

      final back = PikoProject.fromJson(editor.project.toJson());
      expect(back.stickers.first.size, 300);
      expect(back.stickers.first.rotation, 20);
      expect(back.stickers.length, 2);

      editor.removeSticker(first.id);
      expect(editor.project.stickers.single.id, copy.id);
      editor.undo();
      expect(editor.project.stickers.length, 2);
      editor.undo();
      editor.undo();
      editor.undo();
      expect(editor.project.stickers, isEmpty);
    });

    test(
      'a project without stickers has no stickers key and old files load',
      () async {
        final editor = await controller(null);
        expect(editor.project.toJson().containsKey('stickers'), isFalse);
        expect(PikoProject.fromJson(editor.project.toJson()).stickers, isEmpty);
      },
    );

    test('a bad update changes nothing; the limit is enforced; timing stays in the video', () async {
      final editor = await controller(null);
      final s = editor.addSticker('🎉', 0)!;
      final before = editor.project;
      expect(editor.updateSticker(s.copyWith(size: 9999)), isFalse);
      expect(
        editor.updateSticker(
          s.copyWith(endMs: editor.project.durationMs + 5000),
        ),
        isFalse,
      );
      expect(editor.updateSticker(_s(id: 'missing')), isFalse);
      expect(identical(editor.project, before), isTrue);
      for (var i = 1; i < Sticker.maxStickers; i++) {
        expect(editor.addSticker('⭐', i * 10), isNotNull);
      }
      expect(editor.addSticker('⭐', 0), isNull);
      expect(editor.duplicateSticker(s.id), isNull);
    });

    test(
      'a sticker near the end is shortened to fit, one past it is refused',
      () async {
        final editor = await controller(null);
        final end = editor.project.durationMs;
        final late = editor.addSticker('🎉', end - 1000)!;
        expect(late.endMs, end);
        final past = editor.addSticker('🎉', end + 5000)!;
        expect(past.endMs, end);
        expect(
          past.endMs - past.startMs,
          greaterThanOrEqualTo(Sticker.minDurationMs),
        );
      },
    );
  });

  group('Sticker panel', () {
    /// Taps something inside a horizontal chip strip, scrolling it into view first.
    Future<void> tapIn(WidgetTester tester, String strip, Finder target) async {
      await tester.scrollUntilVisible(
        target,
        80,
        scrollable: find.descendant(
          of: find.byKey(ValueKey(strip)),
          matching: find.byType(Scrollable),
        ),
      );
      // Called directly: the chip may sit half under the strip's edge.
      final chip = tester.widget<PickChip>(
        find.ancestor(of: target, matching: find.byType(PickChip)).first,
      );
      chip.onTap!();
      await tester.pump();
    }

    Future<
      (EditorController, ValueNotifier<String?>, ValueNotifier<int>, List<int>)
    >
    open(
      WidgetTester tester, {
      double width = 400,
      VoidCallback? onPickPicture,
    }) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final sel = ValueNotifier<String?>(null);
      final pos = ValueNotifier<int>(1000);
      final seeks = <int>[];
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
                  child: StickerPanel(
                    editor: editor,
                    selection: sel,
                    position: pos,
                    onSeek: seeks.add,
                    onPickPicture: onPickPicture,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return (editor, sel, pos, seeks);
    }

    testWidgets('the picture button appears only when a picker is wired', (
      tester,
    ) async {
      await open(tester);
      expect(find.byKey(const ValueKey('sticker-from-gallery')), findsNothing);
      var opened = 0;
      await open(tester, onPickPicture: () => opened++);
      await tester.tap(find.byKey(const ValueKey('sticker-from-gallery')));
      expect(opened, 1);
    });

    testWidgets('tap adds at the playhead and selects it; controls edit it', (
      tester,
    ) async {
      final (editor, sel, _, seeks) = await open(tester);
      await tester.tap(find.byKey(const ValueKey('sticker-add-😂')));
      await tester.pump();
      final s = editor.project.stickers.single;
      expect(s.glyph, '😂');
      expect(s.startMs, 1000);
      expect(sel.value, s.id);

      await tapIn(tester, 'sticker-anims', find.text('Bounce'));
      expect(editor.project.stickers.single.anim, StickerAnim.bounce);
      expect(
        find.byKey(const ValueKey('sticker-tints')),
        findsNothing,
        reason: 'colour emoji take no tint',
      );

      await tester.tap(find.byKey(const ValueKey('sticker-duplicate')));
      await tester.pump();
      expect(editor.project.stickers.length, 2);
      await tester.tap(find.byKey(const ValueKey('sticker-delete')));
      await tester.pump();
      expect(editor.project.stickers.length, 1);
      expect(sel.value, isNull);
      expect(seeks, [1600], reason: 'moves just past the entrance animation');
    });

    testWidgets('symbols and words take a colour', (tester) async {
      final (editor, _, _, _) = await open(tester);
      await tapIn(tester, 'sticker-shelves', find.text('Shapes'));
      await tester.tap(find.byKey(const ValueKey('sticker-add-★')));
      await tester.pump();
      expect(find.byKey(const ValueKey('sticker-tints')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sticker-tint-Red')));
      await tester.pump();
      expect(editor.project.stickers.single.colorArgb, 0xFFFF4D4D);

      expect(
        find.byKey(const ValueKey('sticker-shelves')),
        findsNothing,
        reason: 'editing the new sticker',
      );
      await tester.tap(find.byKey(const ValueKey('sticker-mode-add')));
      await tester.pump();
      await tapIn(tester, 'sticker-shelves', find.text('Words'));
      await tester.tap(find.byKey(const ValueKey('sticker-add-WOW!')));
      await tester.pump();
      final word = editor.project.stickers.last;
      expect(word.label, isTrue);
      expect(stickerTints(word), isTrue);
    });

    testWidgets('the tabs switch between adding and editing', (tester) async {
      final (_, _, _, _) = await open(tester);
      await tester.tap(find.byKey(const ValueKey('sticker-mode-edit')));
      await tester.pump();
      expect(
        find.text('No stickers yet. Choose Add and tap one.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('sticker-grid')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sticker-mode-add')));
      await tester.pump();
      expect(find.byKey(const ValueKey('sticker-grid')), findsOneWidget);
    });

    testWidgets('picking one from the list seeks to it', (tester) async {
      final (editor, sel, _, seeks) = await open(tester);
      await tester.tap(find.byKey(const ValueKey('sticker-add-😂')));
      await tester.pump();
      sel.value = null;
      await tester.pump();
      final id = editor.project.stickers.single.id;
      await tester.tap(find.byKey(ValueKey('sticker-pick-$id')));
      await tester.pump();
      expect(sel.value, id);
      expect(seeks.last, 1000);
    });

    testWidgets('fits a 320 wide phone with large text', (tester) async {
      await open(tester, width: 320);
      await tester.tap(find.byKey(const ValueKey('sticker-add-😂')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('sticker-mode-add')));
      await tester.pump();
      await tapIn(tester, 'sticker-shelves', find.text('Words'));
      expect(tester.takeException(), isNull);
    });
  });

  group('Sticker guide', () {
    testWidgets('dragging moves it once, on release', (tester) async {
      var begins = 0;
      final applied = <Sticker>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 200,
              height: 360,
              child: StickerGuide(
                sticker: _s(),
                frameHeight: 1080,
                onBegin: () => begins++,
                onApply: applied.add,
              ),
            ),
          ),
        ),
      );
      await tester.drag(
        find.byKey(const ValueKey('sticker-guide')),
        const Offset(45, 0),
      );
      await tester.pump();
      expect(begins, 1);
      expect(applied.length, 1);
      expect(applied.single.x, closeTo(.5, .1));
      expect(applied.single.y, closeTo(0, .001));
      expect(applied.single.size, 260);
    });
  });
}
