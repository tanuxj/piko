import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
}
