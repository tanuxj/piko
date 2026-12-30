import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/keyframes.dart';
import 'package:piko/ui/key_graph.dart';
import 'package:piko/ui/keyframe_panel.dart';

import 'editing_panels_test.dart' show controller, host;

const _scale = AnimProp('scale', 'Scale', .1, 4, 1, '×');
const _inMs = 0, _outMs = 2000;

/// Mirrors what the keyframe panel does with the graph's callbacks.
class _Harness extends StatefulWidget {
  const _Harness(this.start, {this.log});
  final ClipAnim start;
  final List<String>? log;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late ClipAnim anim = widget.start;
  int? sel;
  int source = 0;
  void select(int i) => setState(() => sel = i);

  @override
  Widget build(BuildContext context) {
    final keys = anim.keys('scale');
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: KeyGraph(
              anim: anim,
              prop: _scale,
              fallback: 1,
              inMs: _inMs,
              outMs: _outMs,
              sourceMs: source,
              selected: sel,
              format: (v) => '${v.toStringAsFixed(2)}×',
              onSeek: (ms) => setState(() => source = ms),
              onSelect: (i) => setState(() => sel = i),
              onMove: (i, ms, v) => setState(() {
                widget.log?.add('move $i $ms ${v.toStringAsFixed(2)}');
                anim = anim.withTrack(
                  'scale',
                  [...keys]..[i] = keys[i].copyWith(ms: ms, value: v),
                );
                sel = i;
              }),
              onAdd: (ms, v) => setState(() {
                widget.log?.add('add $ms ${v.toStringAsFixed(2)}');
                anim = anim.withKey('scale', ms, v);
              }),
              onBezier: (i, bz) => setState(() {
                widget.log?.add('bezier $i $bz');
                anim = anim.withTrack(
                  'scale',
                  [...keys]..[i] = keys[i].copyWith(bz: bz),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a key sits on screen, using the same geometry as the graph (44 left, 12 right, 12 top, 22 bottom).
Offset _at(WidgetTester tester, ClipAnim anim, int ms, double value) {
  final box = tester.getRect(find.byType(KeyGraph));
  final view = keyGraphView(anim, _scale, 1, _inMs, _outMs);
  final plot = Rect.fromLTRB(
    box.left + 44,
    box.top + 12,
    box.right - 12,
    box.bottom - 22,
  );
  return Offset(
    plot.left + (ms - _inMs) / (_outMs - _inMs) * plot.width,
    plot.bottom - (value - view.lo) / (view.hi - view.lo) * plot.height,
  );
}

void main() {
  final anim = const ClipAnim()
      .withKey('scale', 500, 1)
      .withKey('scale', 1500, 2);

  test('graph view fits the keys, with air and a minimum height', () {
    final v = keyGraphView(anim, _scale, 1, _inMs, _outMs);
    expect(v.lo < 1 && v.hi > 2, isTrue);
    final flat = keyGraphView(const ClipAnim(), _scale, 1, _inMs, _outMs);
    expect(flat.hi - flat.lo, greaterThanOrEqualTo((4 - .1) * .12));
    expect((flat.lo + flat.hi) / 2, closeTo(1, 1e-9));
  });

  testWidgets('tapping a point selects it and moves the playhead onto it', (
    tester,
  ) async {
    await tester.pumpWidget(_Harness(anim));
    await tester.tapAt(_at(tester, anim, 1500, 2));
    await tester.pump();
    final state = tester.state<_HarnessState>(find.byType(_Harness));
    expect(state.sel, 1);
    expect(state.source, 1500);
    await tester.tapAt(_at(tester, anim, 1000, 1.5) + const Offset(0, 40));
    await tester.pump();
    expect(state.sel, isNull);
    expect(state.source, closeTo(1000, 40));
  });

  testWidgets('dragging a point changes its time and value together', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(anim, log: log));
    final from = _at(tester, anim, 500, 1);
    final g = await tester.startGesture(from);
    // Several steps: the graph rebuilds in between and must keep dragging the same point.
    for (var i = 1; i <= 5; i++) {
      await g.moveBy(const Offset(10, -12));
      await tester.pump();
    }
    await g.up();
    await tester.pump();
    final keys = tester
        .state<_HarnessState>(find.byType(_Harness))
        .anim
        .keys('scale');
    expect(keys.length, 2);
    expect(keys.first.ms, greaterThan(500));
    expect(keys.first.value, greaterThan(1));
    expect(keys.last.ms, 1500);
    expect(keys.last.value, 2);
    expect(log.every((l) => l.startsWith('move 0')), isTrue);
  });

  testWidgets('a point cannot cross its neighbour or leave the value range', (
    tester,
  ) async {
    await tester.pumpWidget(_Harness(anim));
    final g = await tester.startGesture(_at(tester, anim, 500, 1));
    await g.moveBy(const Offset(400, -2000));
    await tester.pump();
    await g.up();
    await tester.pump();
    final keys = tester
        .state<_HarnessState>(find.byType(_Harness))
        .anim
        .keys('scale');
    expect(keys.first.ms, 1480);
    expect(keys.first.value, 4);
    expect(() => ClipAnim({'scale': keys}).validate(), returnsNormally);
  });

  testWidgets('press and hold adds a point on the curve', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(_Harness(anim, log: log));
    final p = _at(tester, anim, 1000, 1.5);
    final g = await tester.startGesture(p);
    await tester.pump(const Duration(milliseconds: 650));
    await g.up();
    await tester.pump();
    final keys = tester
        .state<_HarnessState>(find.byType(_Harness))
        .anim
        .keys('scale');
    expect(keys.length, 3);
    expect(keys[1].ms, closeTo(1000, 40));
    expect(
      keys[1].value,
      closeTo(anim.valueAt('scale', keys[1].ms.toDouble(), 1), 1e-6),
      reason: 'the new point sits on the existing curve, so nothing jumps',
    );
  });

  testWidgets('the handles of a custom curve can be dragged', (tester) async {
    final custom = const ClipAnim()
        .withKey('scale', 500, 1)
        .withKey('scale', 1500, 2);
    final k = custom.keys('scale');
    final withBez = custom.withTrack('scale', [
      k[0].copyWith(interp: Interp.bezier),
      k[1],
    ]);
    final log = <String>[];
    await tester.pumpWidget(_Harness(withBez, log: log));
    final state = tester.state<_HarnessState>(find.byType(_Harness));
    state.select(0);
    await tester.pump();
    // The first handle starts at (.42, 0) of the segment.
    final a = _at(tester, withBez, 500, 1), b = _at(tester, withBez, 1500, 2);
    final handle = Offset(a.dx + .42 * (b.dx - a.dx), a.dy);
    final g = await tester.startGesture(handle);
    await g.moveBy(const Offset(0, -30));
    await tester.pump();
    await g.up();
    await tester.pump();
    final bz = state.anim.keys('scale').first.bz!;
    expect(bz[1], greaterThan(0), reason: 'dragged up = more value');
    expect(bz[0], closeTo(.42, .05));
    expect(log.any((l) => l.startsWith('bezier 0')), isTrue);
    expect(state.anim.keys('scale').first.ms, 500, reason: 'the key stayed');
  });

  testWidgets(
    'dragging a point inside the scrolling panel does not scroll the panel',
    (tester) async {
      tester.view.physicalSize = const Size(800, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final clip = editor.project.clips.first;
      editor.beginTransaction();
      editor.updateAnim(
        clip.id,
        const ClipAnim()
            .withKey('scale', clip.sourceInMs + 200, 1)
            .withKey('scale', clip.sourceInMs + 1200, 2),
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
      expect(find.byType(KeyGraph), findsOneWidget);
      final graph = tester.widget<KeyGraph>(find.byType(KeyGraph));
      final box = tester.getRect(find.byType(KeyGraph));
      final view = keyGraphView(
        graph.anim,
        graph.prop,
        graph.fallback,
        graph.inMs,
        graph.outMs,
      );
      final range = graph.outMs - graph.inMs;
      final plot = Rect.fromLTRB(
        box.left + 44,
        box.top + 12,
        box.right - 12,
        box.bottom - 22,
      );
      final start = Offset(
        plot.left + 200 / range * plot.width,
        plot.bottom - (1 - view.lo) / (view.hi - view.lo) * plot.height,
      );
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(box.bottom, lessThan(520), reason: 'graph is on screen');
      expect(
        scroll.position.maxScrollExtent,
        greaterThan(0),
        reason:
            'the panel really can scroll, so the check below means something',
      );
      final g = await tester.startGesture(start);
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(4, -14));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      expect(scroll.position.pixels, 0);
      final keys = editor.project.clips.first.anim.keys('scale');
      expect(keys.first.value, greaterThan(1.3));
      expect(keys.first.ms, greaterThan(clip.sourceInMs + 200));
      editor.cancelTransaction();
    },
  );
}
