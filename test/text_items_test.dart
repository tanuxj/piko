import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/timeline.dart';

import 'project_test.dart' show fixtureProject;
import 'support/timeline_host.dart';

TextItem item(String id, int start, int len, {String text = 'Hi'}) => TextItem(
  id: id,
  startMs: start,
  title: ClipTitle(text: text, sourceInMs: 0, sourceOutMs: len),
);

EditorController editor([PikoProject? p]) => EditorController(
  p ?? fixtureProject(),
  ProjectRepository(Directory.systemTemp.createTempSync('piko_txt')),
);

void main() {
  group('model', () {
    test('round-trips through project JSON, and is left out when empty', () {
      final p = fixtureProject();
      expect(p.toJson().containsKey('texts'), isFalse);
      final keyed = item('a', 1200, 2000).copyWith(
        title: item('a', 1200, 2000).title.copyWith(
          keys: const ClipAnim({
            'x': [Keyframe(0, -.5), Keyframe(1000, .5)],
          }),
        ),
      );
      final withText = p.copyWith(texts: [keyed, item('b', 0, 500)]);
      final back = PikoProject.fromJson(withText.toJson());
      expect(back.texts.length, 2);
      expect(back.texts.first, keyed);
      expect(back.texts.first.endMs, 3200);
      expect(back.toJson(), withText.toJson());
    });

    test(
      'refuses items that are too short, start early or are not timed from 0',
      () {
        for (final bad in [
          item('a', 0, 299),
          item('a', -1, 1000),
          TextItem(
            id: 'a',
            startMs: 0,
            title: const ClipTitle(
              text: 'x',
              sourceInMs: 100,
              sourceOutMs: 900,
            ),
          ),
        ]) {
          expect(
            () => PikoProject.fromJson(
              fixtureProject().copyWith(texts: [bad]).toJson(),
            ),
            throwsFormatException,
          );
        }
        // Two items with one id are refused too.
        expect(
          () => fixtureProject()
              .copyWith(texts: [item('a', 0, 500), item('a', 900, 500)])
              .validate(),
          throwsFormatException,
        );
      },
    );

    test(
      'lanes: items at different times share one, overlapping ones stack',
      () {
        expect(
          textLanes([item('a', 0, 1000), item('b', 1000, 1000)]).length,
          1,
        );
        final lanes = textLanes([
          item('c', 2000, 2000),
          item('a', 0, 2000),
          item('b', 1000, 2000),
        ]);
        expect(
          [for (final l in lanes) l.map((t) => t.id).toList()],
          [
            ['a', 'c'],
            ['b'],
          ],
        );
        // Same start: dealt by id, as the renderer does.
        expect(
          textLanes([item('z', 0, 500), item('m', 0, 500)]).first.single.id,
          'm',
        );
      },
    );

    test('spanning keeps keys on the same moments of the timeline', () {
      final t = item('a', 1000, 3000).copyWith(
        title: item('a', 1000, 3000).title.copyWith(
          keys: const ClipAnim({
            'y': [Keyframe(0, 0), Keyframe(2000, .4)],
          }),
        ),
      );
      final later = t.spanning(2000, 4000);
      expect(later.durationMs, 2000);
      expect(later.title.sourceInMs, 0);
      // The key at timeline 3000 is still at 3000; the cut-off start keeps its value there.
      expect(later.title.keys.keys('y').map((k) => k.ms), [0, 1000]);
      expect(later.title.keys.keys('y').first.value, closeTo(.2, 1e-9));
      expect(later.at(1000).y, closeTo(.4, 1e-9));
    });
  });

  group('editor', () {
    test('adds text at the playhead inside the video; a second one at the same time sits elsewhere', () {
      final e = editor();
      final a = e.addTextItem(7900)!;
      // The 8 s video leaves room for the shortest text only.
      expect((a.startMs, a.endMs), (7700, 8000));
      final b = e.addTextItem(7800)!;
      expect(b.title.y, isNot(a.title.y));
      expect(e.project.texts.map((t) => t.id), [a.id, b.id]);
      expect(e.canUndo, isTrue);
      e.undo();
      expect(e.project.texts.length, 1);
    });

    test('there is no text without a video', () {
      final e = editor(fixtureProject().copyWith(clips: const []));
      expect(e.addTextItem(0), isNull);
    });

    test('drag moves, trims from either end and stays inside the video', () {
      final e = editor();
      final base = e.addTextItem(1000, durationMs: 2000)!;
      e.dragTextItem(base, 'move', 500);
      expect(
        (e.textItem(base.id)!.startMs, e.textItem(base.id)!.endMs),
        (1500, 3500),
      );
      e.dragTextItem(base, 'move', 1 << 30);
      expect(e.textItem(base.id)!.endMs, 8000);
      e.dragTextItem(base, 'move', -9000);
      expect(e.textItem(base.id)!.startMs, 0);
      e.dragTextItem(base, 'left', 1700);
      // No shorter than the shortest text.
      expect(
        (e.textItem(base.id)!.startMs, e.textItem(base.id)!.endMs),
        (2700, 3000),
      );
      e.dragTextItem(base, 'right', 99999);
      expect(
        (e.textItem(base.id)!.startMs, e.textItem(base.id)!.endMs),
        (1000, 8000),
      );
      e.dragTextItem(base, 'left', -5000);
      expect(e.textItem(base.id)!.startMs, 0);
      expect(e.textItem(base.id)!.title.sourceOutMs, 3000);
    });

    test('updateTitle edits a text item by id, and null removes it', () {
      final e = editor();
      final t = e.addTextItem(0)!;
      e.updateTitle(t.id, t.title.copyWith(text: 'Sale!', size: 80));
      expect(e.textItem(t.id)!.title.text, 'Sale!');
      expect(e.textItem(t.id)!.title.size, 80);
      // Clip titles are untouched.
      expect(e.project.clips.single.title, isNull);
      e.updateTitle(t.id, null);
      expect(e.project.texts, isEmpty);
    });

    test('split makes two halves that play as the one before', () {
      final e = editor();
      final t = e.addTextItem(1000, durationMs: 3000)!;
      e.updateTitle(
        t.id,
        t.title.copyWith(
          look: t.title.look.copyWith(
            animIn: TitleAnimation.fade,
            animOut: TitleAnimation.fade,
          ),
          keys: const ClipAnim({
            'x': [Keyframe(0, -.6), Keyframe(3000, .6)],
          }),
        ),
      );
      expect(e.splitTextItem(t.id, 1200), isNull, reason: 'too near the start');
      expect(e.splitTextItem(t.id, 3900), isNull, reason: 'too near the end');
      final b = e.splitTextItem(t.id, 2500)!;
      final a = e.textItem(t.id)!;
      expect(
        (a.startMs, a.endMs, b.startMs, b.endMs),
        (1000, 2500, 2500, 4000),
      );
      expect(a.title.look.animIn, TitleAnimation.fade);
      expect(a.title.look.animOut, TitleAnimation.none);
      expect(b.title.look.animIn, TitleAnimation.none);
      expect(b.title.look.animOut, TitleAnimation.fade);
      // Where the cut is, both halves show the text at the same place.
      expect(a.at(1500).x, closeTo(0, 1e-9));
      expect(b.at(0).x, closeTo(0, 1e-9));
      expect(b.at(1500).x, closeTo(.6, 1e-9));
    });

    test('duplicate goes right after when it fits, else on top and lower', () {
      final e = editor();
      final t = e.addTextItem(1000, durationMs: 2000)!;
      final after = e.duplicateTextItem(t.id)!;
      expect((after.startMs, after.endMs), (3000, 5000));
      expect(after.title.y, t.title.y);
      final late = e.addTextItem(6000, durationMs: 2000)!;
      final over = e.duplicateTextItem(late.id)!;
      expect(over.startMs, 6000);
      expect(over.title.y, closeTo(late.title.y - .22, 1e-9));
    });

    test('a locked row elsewhere does not stop text edits', () {
      final e = editor();
      e.toggleTrackLock(TrackLock.video);
      final t = e.addTextItem(0)!;
      e.updateTitle(t.id, t.title.copyWith(text: 'Still works'));
      expect(e.textItem(t.id)!.title.text, 'Still works');
      expect(e.refusal, isNull);
    });
  });

  group('timeline', () {
    testWidgets(
      'the text row appears only with text items, one lane per overlap',
      (tester) async {
        await tester.pumpWidget(timelineHost(fixtureProject()));
        expect(find.byKey(const ValueKey('texts-row')), findsNothing);
        final p = fixtureProject().copyWith(
          texts: [
            item('a', 500, 2000, text: 'One'),
            item('b', 1000, 2000),
          ],
        );
        await tester.pumpWidget(timelineHost(p));
        expect(find.byKey(const ValueKey('texts-row')), findsOneWidget);
        final a = tester.getRect(find.byKey(const ValueKey('text-tile-a')));
        final b = tester.getRect(find.byKey(const ValueKey('text-tile-b')));
        expect(a.overlaps(b), isFalse);
        expect(find.text('One'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping a text tile reports it; the selected one can be trimmed',
      (tester) async {
        final picked = <String>[];
        final drags = <(String, String, DragPhase)>[];
        final p = fixtureProject().copyWith(texts: [item('a', 500, 2500)]);
        await tester.pumpWidget(timelineHost(p, onSelectTextItem: picked.add));
        await tester.tap(find.byKey(const ValueKey('text-tile-a')));
        expect(picked, ['a']);
        expect(find.bySemanticsLabel('Trim end of text'), findsNothing);
        await tester.pumpWidget(
          timelineHost(
            p,
            selectedTextItemId: 'a',
            onTextItemDrag: (id, kind, phase, _) =>
                drags.add((id, kind, phase)),
          ),
        );
        final end = tester.getCenter(find.bySemanticsLabel('Trim end of text'));
        await tester.dragFrom(end, const Offset(55, 0));
        expect(drags.first, ('a', 'right', DragPhase.start));
        expect(drags.last.$3, DragPhase.end);
        drags.clear();
        await tester.drag(
          find.byKey(const ValueKey('text-tile-a')),
          const Offset(60, 0),
        );
        expect(drags.first, ('a', 'move', DragPhase.start));
      },
    );
  });
}
