import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/timeline.dart';

import 'project_test.dart' show fixtureProject;
import 'support/timeline_host.dart';

PikoProject withLayer() => fixtureProject().copyWith(
  overlays: const [
    VideoOverlay(
      id: 'ov',
      assetId: 'asset',
      sourceInMs: 0,
      sourceOutMs: 3000,
      startMs: 1000,
      width: .3,
    ),
  ],
);

void main() {
  testWidgets('holding the main clip and carrying it up makes a new V2', (
    tester,
  ) async {
    (String, int, int)? moved;
    await tester.pumpWidget(
      timelineHost(
        fixtureProject(),
        onMoveVideo: (_, _) {},
        onMoveVideoToOverlay: (id, s, t) => moved = (id, s, t),
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('clip-clip'))),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('New track'), findsOneWidget);
    await g.moveBy(const Offset(0, -90));
    await tester.pump();
    await g.up();
    await tester.pump();
    expect(moved, isNotNull, reason: 'dropped on the new track row');
    expect(moved!.$1, 'clip');
    expect(moved!.$3, 0);
  });

  testWidgets('a selected main clip dragged straight up needs no hold', (
    tester,
  ) async {
    (String, int, int)? moved;
    await tester.pumpWidget(
      timelineHost(
        fixtureProject(),
        selection: TimelineSelection.clip,
        selectedId: 'clip',
        onMoveVideo: (_, _) {},
        onMoveVideoToOverlay: (id, s, t) => moved = (id, s, t),
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('clip-clip'))),
    );
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, -9));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();
    expect(moved, isNotNull);
    expect(moved!.$3, 0);
  });

  testWidgets('a selected layer dragged down onto V1 becomes a main clip', (
    tester,
  ) async {
    String? lowered;
    await tester.pumpWidget(
      timelineHost(
        withLayer(),
        selection: TimelineSelection.overlay,
        selectedId: 'ov',
        onMoveVideo: (_, _) {},
        onMoveOverlay: (_, _, _) {},
        onMoveOverlayToVideo: (id, _) => lowered = id,
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('overlay-tile-ov'))),
    );
    for (var i = 0; i < 14; i++) {
      await g.moveBy(const Offset(0, 9));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();
    expect(lowered, 'ov');
  });
}
