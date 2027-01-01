import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/composite_panel.dart';
import 'package:piko/ui/mask_guide.dart';

const _square = [
  MaskPoint(-.5, -.5),
  MaskPoint(.5, -.5),
  MaskPoint(.5, .5),
  MaskPoint(-.5, .5),
];

void main() {
  group('pen mask model', () {
    test('saves its points only as a pen and reads them back', () {
      const m = ClipMask(
        shape: MaskShape.pen,
        w: .4,
        points: _square,
        smooth: false,
      );
      final json = m.toJson();
      expect(json['points'], [
        [-.5, -.5],
        [.5, -.5],
        [.5, .5],
        [-.5, .5],
      ]);
      expect(json['smooth'], false);
      final back = ClipMask.fromJson(json)!;
      expect(back, m);
      expect(back.hashCode, m.hashCode);
      expect(back.points, _square);
      expect(back.smooth, isFalse);
      // Smooth is the default and is not written.
      expect(m.copyWith(smooth: true).toJson().containsKey('smooth'), isFalse);
      // Other shapes write no points.
      expect(
        m.copyWith(shape: MaskShape.rect).toJson().containsKey('points'),
        isFalse,
      );
      expect(ClipMask.fromJson({'shape': 'pen'})!.points, isEmpty);
    });

    test('equal masks with the same points are equal', () {
      const a = ClipMask(shape: MaskShape.pen, points: _square);
      final b = ClipMask(shape: MaskShape.pen, points: [..._square]);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == b.copyWith(points: [..._square.take(3)]), isFalse);
    });

    test('needs 3 to 16 points inside the box', () {
      const ClipMask(shape: MaskShape.pen, points: _square).validate();
      for (final bad in [
        _square.take(2).toList(),
        List.filled(17, const MaskPoint(0, 0)),
        [..._square.take(3), const MaskPoint(1.2, 0)],
        [..._square.take(3), const MaskPoint(0, double.nan)],
      ]) {
        expect(
          () => ClipMask(shape: MaskShape.pen, points: bad).validate(),
          throwsFormatException,
        );
      }
      // Points do not matter to other shapes.
      const ClipMask(points: [MaskPoint(5, 5)]).validate();
    });

    test('turning a mask into a pen keeps its points or starts from six', () {
      expect(const ClipMask().asPen().points, defaultPenPoints);
      expect(const ClipMask().asPen().shape, MaskShape.pen);
      const drawn = ClipMask(shape: MaskShape.pen, points: _square, x: .3);
      final round = drawn.copyWith(shape: MaskShape.ellipse).asPen();
      expect(round.points, _square);
      expect(round.x, .3);
    });

    test('the outline passes through every point (same curve as Kotlin)', () {
      expect(penOutline(_square, false), _square);
      final curve = penOutline(_square, true, perEdge: 4);
      expect(curve, hasLength(16));
      for (var i = 0; i < 4; i++) {
        expect(curve[i * 4], _square[i]);
      }
      // PenMaskTest in Kotlin checks the same sample.
      expect(curve[1].x, closeTo(-0.296875, 1e-9));
      expect(curve[1].y, closeTo(-0.59375, 1e-9));
    });

    test('box points map to the frame and back', () {
      const place = (
        x: .4,
        y: .3,
        w: .5,
        h: .2,
        rotation: 30.0,
        aspect: 16 / 9,
      );
      (double, double) to(MaskPoint q) => maskToFrame(
        q,
        x: place.x,
        y: place.y,
        w: place.w,
        h: place.h,
        rotation: place.rotation,
        aspect: place.aspect,
      );
      MaskPoint from(double fx, double fy) => frameToMask(
        fx,
        fy,
        x: place.x,
        y: place.y,
        w: place.w,
        h: place.h,
        rotation: place.rotation,
        aspect: place.aspect,
      );
      // The centre is the box position, with y measured from the bottom.
      final (cx, cy) = to(const MaskPoint(0, 0));
      expect(cx, closeTo(.4, 1e-9));
      expect(cy, closeTo(.7, 1e-9));
      for (final q in [
        const MaskPoint(1, 0),
        const MaskPoint(-.3, .8),
        const MaskPoint(.9, -.9),
      ]) {
        final (fx, fy) = to(q);
        final back = from(fx, fy);
        expect(back.x, closeTo(q.x, 1e-9));
        expect(back.y, closeTo(q.y, 1e-9));
      }
      // Unturned, the right edge of the box is half its width away.
      final (rx, ry) = maskToFrame(
        const MaskPoint(1, 0),
        x: .5,
        y: .5,
        w: .6,
        h: .6,
        rotation: 0,
        aspect: 1,
      );
      expect(rx, closeTo(.8, 1e-9));
      expect(ry, closeTo(.5, 1e-9));
      // A quarter turn (counter-clockwise) puts it above the centre.
      final (ux, uy) = maskToFrame(
        const MaskPoint(1, 0),
        x: .5,
        y: .5,
        w: .6,
        h: .6,
        rotation: 90,
        aspect: 1,
      );
      expect(ux, closeTo(.5, 1e-9));
      expect(uy, closeTo(.2, 1e-9));
    });

    test('the guide map inverts through a turned layer frame', () {
      const m = ClipMask(shape: MaskShape.pen, points: _square, rotation: -20);
      final map = PenMaskMap(m, const Rect.fromLTWH(40, 30, 200, 120), 25);
      for (final q in _square) {
        final back = map.toMask(map.toScreen(q));
        expect(back.x, closeTo(q.x, 1e-9));
        expect(back.y, closeTo(q.y, 1e-9));
      }
      final flat = PenMaskMap(
        const ClipMask(shape: MaskShape.pen, w: 1, h: 1),
        const Rect.fromLTWH(0, 0, 200, 100),
      );
      expect(flat.toScreen(const MaskPoint(-1, 1)), const Offset(0, 0));
      expect(flat.toScreen(const MaskPoint(1, -1)), const Offset(200, 100));
    });

    test('midpoints sit between neighbours', () {
      final straight = penMidpoint(_square, false, 0);
      expect(straight, const MaskPoint(0, -.5));
      final wrap = penMidpoint(_square, false, 3);
      expect(wrap, const MaskPoint(-.5, 0));
      // On the smooth curve the middle bulges outwards.
      expect(penMidpoint(_square, true, 0).y, lessThan(-.5));
    });

    test('keyframed boxes are read at the time asked', () {
      const m = ClipMask(shape: MaskShape.pen, points: _square);
      const keys = ClipAnim({
        'mask.x': [Keyframe(0, .2), Keyframe(1000, .8)],
      });
      expect(maskAt(m, keys, 500).x, closeTo(.5, .05));
      expect(maskAt(m, keys, 500).points, _square);
      expect(maskAt(m, const ClipAnim(), 500), same(m));
    });
  });

  group('pen mask guide', () {
    Future<List<List<MaskPoint>>> pump(
      WidgetTester tester,
      ClipMask mask,
    ) async {
      final applied = <List<MaskPoint>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 400,
              child: PenMaskGuide(
                mask: mask,
                onBegin: () {},
                onApply: applied.add,
              ),
            ),
          ),
        ),
      );
      return applied;
    }

    // A 1:1 frame, box .5 wide at the centre: box point (qx, qy) is at 200 + qx*100, 200 - qy*100.
    const mask = ClipMask(
      shape: MaskShape.pen,
      w: .5,
      h: .5,
      points: _square,
      smooth: false,
    );
    Offset at(WidgetTester tester, double x, double y) =>
        tester.getTopLeft(find.byKey(const ValueKey('pen-guide'))) +
        Offset(200 + x * 100, 200 - y * 100);

    testWidgets('dragging a dot moves that point', (tester) async {
      final applied = await pump(tester, mask);
      final g = await tester.startGesture(at(tester, .5, .5));
      await g.moveBy(const Offset(10, 0));
      await g.moveTo(at(tester, .8, .2));
      await g.up();
      await tester.pump();
      expect(applied, hasLength(1));
      expect(applied.single[2].x, closeTo(.8, .01));
      expect(applied.single[2].y, closeTo(.2, .01));
      expect(applied.single[0], _square[0]);
    });

    testWidgets('dragging past the box stops at its edge', (tester) async {
      final applied = await pump(tester, mask);
      final g = await tester.startGesture(at(tester, -.5, -.5));
      await g.moveBy(const Offset(-10, 0));
      await g.moveTo(at(tester, -1.8, -1.5));
      await g.up();
      await tester.pump();
      expect(applied.single[0], const MaskPoint(-1, -1));
    });

    testWidgets('dragging empty space changes nothing', (tester) async {
      final applied = await pump(tester, mask);
      await tester.dragFrom(at(tester, 0, 0), const Offset(40, 40));
      await tester.pump();
      expect(applied, isEmpty);
    });

    testWidgets('tapping a + adds a point there', (tester) async {
      final applied = await pump(tester, mask);
      await tester.tapAt(at(tester, 0, -.5));
      await tester.pump();
      expect(applied.single, [
        _square[0],
        const MaskPoint(0, -.5),
        ..._square.skip(1),
      ]);
    });

    testWidgets('long-pressing a dot removes it, but never below three', (
      tester,
    ) async {
      final applied = await pump(tester, mask);
      await tester.longPressAt(at(tester, .5, .5));
      await tester.pump();
      expect(applied.single, [_square[0], _square[1], _square[3]]);
      final three = await pump(
        tester,
        mask.copyWith(points: _square.take(3).toList()),
      );
      await tester.longPressAt(at(tester, .5, -.5));
      await tester.pump();
      expect(three, isEmpty);
    });

    testWidgets('no + shows once a mask has 16 points', (tester) async {
      final full = [
        for (var i = 0; i < 16; i++)
          MaskPoint(i < 8 ? -.9 + i * .2 : .9 - (i - 8) * .2, i < 8 ? -.5 : .5),
      ];
      final applied = await pump(tester, mask.copyWith(points: full));
      // Between two bottom dots: would be a + with fewer points.
      await tester.tapAt(at(tester, -.8, -.5));
      await tester.pump();
      expect(applied, isEmpty);
    });
  });

  testWidgets('the mask panel starts a pen shape and offers its options', (
    tester,
  ) async {
    ClipMask? mask;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: MaskEditor(
                mask: mask,
                onChanged: (m) => setState(() => mask = m),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('mask-smooth')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('mask-shape-pen')));
    await tester.pumpAndSettle();
    expect(mask!.shape, MaskShape.pen);
    expect(mask!.points, defaultPenPoints);
    expect(find.text('Width'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mask-smooth')));
    await tester.pumpAndSettle();
    expect(mask!.smooth, isFalse);
    mask = mask!.copyWith(points: _square);
    await tester.tap(find.byKey(const ValueKey('mask-pen-reset')));
    await tester.pumpAndSettle();
    expect(mask!.points, defaultPenPoints);
    await tester.tap(find.byKey(const ValueKey('mask-shape-ellipse')));
    await tester.pumpAndSettle();
    expect(mask!.shape, MaskShape.ellipse);
    expect(find.byKey(const ValueKey('mask-smooth')), findsNothing);
  });
}
