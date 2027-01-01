import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/timeline.dart';

import 'project_test.dart' show fixtureProject;
import 'support/timeline_host.dart';

Sticker s(String id, int a, int b) =>
    Sticker(id: id, glyph: '🔥', startMs: a, endMs: b);

void main() {
  test('stickers at different times share a lane; overlapping ones stack', () {
    expect(stickerLanes([s('a', 0, 1000), s('b', 1000, 2000)]).length, 1);
    final lanes = stickerLanes([
      s('a', 0, 2000),
      s('b', 1000, 3000),
      s('c', 2000, 4000),
    ]);
    expect(lanes.length, 2);
    expect(lanes[0].map((x) => x.id), ['a', 'c']);
    expect(lanes[1].map((x) => x.id), ['b']);
    expect(stickerLanes(const []), isEmpty);
  });

  testWidgets('the sticker row appears only when there are stickers', (
    tester,
  ) async {
    await tester.pumpWidget(timelineHost(fixtureProject()));
    expect(find.byKey(const ValueKey('sticker-row')), findsNothing);
    final project = fixtureProject().copyWith(
      stickers: [s('a', 500, 2500), s('b', 1000, 3000)],
    );
    await tester.pumpWidget(timelineHost(project));
    expect(find.byKey(const ValueKey('sticker-row')), findsOneWidget);
    expect(find.byKey(const ValueKey('sticker-tile-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('sticker-tile-b')), findsOneWidget);
    // Overlapping stickers sit in separate lanes, so neither tile covers the other.
    final a = tester.getRect(find.byKey(const ValueKey('sticker-tile-a')));
    final b = tester.getRect(find.byKey(const ValueKey('sticker-tile-b')));
    expect(a.overlaps(b), isFalse);
  });

  testWidgets('tapping a sticker tile reports its id', (tester) async {
    final picked = <String>[];
    final project = fixtureProject().copyWith(stickers: [s('a', 500, 2500)]);
    await tester.pumpWidget(timelineHost(project, onSelectSticker: picked.add));
    await tester.tap(find.byKey(const ValueKey('sticker-tile-a')));
    expect(picked, ['a']);
  });

  testWidgets(
    'only the selected tile has trim handles, and they report drags',
    (tester) async {
      final drags = <(String, String, DragPhase, double)>[];
      final project = fixtureProject().copyWith(
        stickers: [s('a', 500, 2500), s('b', 3000, 4500)],
      );
      await tester.pumpWidget(
        timelineHost(
          project,
          selectedStickerId: 'a',
          onStickerDrag: (id, kind, p, d) => drags.add((id, kind, p, d)),
        ),
      );
      expect(find.bySemanticsLabel('Trim start of sticker'), findsOneWidget);
      expect(find.bySemanticsLabel('Trim end of sticker'), findsOneWidget);

      final end = tester.getCenter(
        find.bySemanticsLabel('Trim end of sticker'),
      );
      await tester.dragFrom(end, const Offset(55, 0));
      expect(drags.first.$1, 'a');
      expect(drags.first.$2, 'right');
      expect(drags.first.$3, DragPhase.start);
      expect(drags.last.$3, DragPhase.end);
      // 55 px at 55 px a second is about one second (the drag slop eats a little).
      expect(drags.last.$4, closeTo(1000, 400));

      drags.clear();
      // The unselected tile does not drag.
      await tester.drag(
        find.byKey(const ValueKey('sticker-tile-b')),
        const Offset(40, 0),
      );
      expect(drags.where((d) => d.$1 == 'b'), isEmpty);

      // Dragging the body of the selected tile moves it.
      await tester.drag(
        find.byKey(const ValueKey('sticker-tile-a')),
        const Offset(40, 0),
      );
      expect(drags.map((d) => d.$2).toSet(), {'move'});
    },
  );

  testWidgets('a tile that changes lane mid-drag still reports the end', (
    tester,
  ) async {
    final phases = <DragPhase>[];
    var project = fixtureProject().copyWith(
      stickers: [s('a', 500, 2500), s('b', 1000, 3000)],
    );
    Sticker? base;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => timelineHost(
          project,
          selectedStickerId: 'a',
          onStickerDrag: (id, kind, p, d) {
            phases.add(p);
            if (p == DragPhase.start) {
              base = project.stickers.firstWhere((x) => x.id == id);
              return;
            }
            final shift = d.round();
            setState(() {
              project = project.copyWith(
                stickers: [
                  for (final x in project.stickers)
                    x.id == id
                        ? x.copyWith(
                            startMs: base!.startMs + shift,
                            endMs: base!.endMs + shift,
                          )
                        : x,
                ],
              );
            });
          },
        ),
      ),
    );
    final before = tester.getRect(find.byKey(const ValueKey('sticker-tile-a')));
    // Past the start of 'b': 'b' takes the top lane and 'a' drops below it.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('sticker-tile-a'))),
    );
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    final after = tester.getRect(find.byKey(const ValueKey('sticker-tile-a')));
    expect(after.top, greaterThan(before.top));
    expect(phases.first, DragPhase.start);
    expect(phases.last, DragPhase.end);
  });

  group('dragSticker', () {
    EditorController make() {
      final e = EditorController(
        fixtureProject(),
        ProjectRepository(Directory.systemTemp.createTempSync('piko_stk')),
      );
      e.addSticker('🔥', 1000, durationMs: 2000);
      return e;
    }

    test('moves the whole sticker and keeps its length', () {
      final e = make();
      final base = e.project.stickers.single;
      expect(e.dragSticker(base, 'move', 500), isTrue);
      final moved = e.project.stickers.single;
      expect((moved.startMs, moved.endMs), (1500, 3500));
      // Cannot slide before zero or past the end.
      e.dragSticker(base, 'move', -9000);
      expect(e.project.stickers.single.startMs, 0);
      e.dragSticker(base, 'move', 1 << 30);
      final last = e.project.stickers.single;
      expect(last.endMs, e.project.durationMs);
      expect(last.endMs - last.startMs, 2000);
    });

    test('trims either edge but never below the shortest length', () {
      final e = make();
      final base = e.project.stickers.single;
      e.dragSticker(base, 'left', 400);
      expect(e.project.stickers.single.startMs, 1400);
      e.dragSticker(base, 'left', 5000);
      expect(e.project.stickers.single.startMs, 3000 - Sticker.minDurationMs);
      e.dragSticker(base, 'right', -300);
      final t = e.project.stickers.single;
      expect((t.startMs, t.endMs), (1000, 2700));
      e.dragSticker(base, 'right', 1 << 30);
      expect(e.project.stickers.single.endMs, e.project.durationMs);
      expect(() => e.dragSticker(base, 'spin', 1), throwsArgumentError);
    });

    test('a whole drag is one undo step', () {
      final e = make();
      final base = e.project.stickers.single;
      e.beginTransaction();
      for (final d in [100, 200, 300]) {
        e.dragSticker(base, 'right', d);
      }
      e.commitTransaction();
      expect(e.project.stickers.single.endMs, 3300);
      e.undo();
      expect(e.project.stickers.single.endMs, 3000);
    });
  });
}
