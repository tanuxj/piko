import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/item_keys.dart';
import 'package:piko/domain/motion_track.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/composite_panel.dart';
import 'package:piko/ui/track_guide.dart';

/// A straight move from (.5, .5) to (.7, .6) over 1 s of source, sampled every 30 ms, starting at [from].
List<TrackSample> _line({int from = 1000}) => [
  for (var k = 0; k <= 33; k++)
    TrackSample(from + k * 30, .5 + .2 * k / 33, .5 + .1 * k / 33),
];

const _clip = TimelineClip(
  id: 'c',
  assetId: 'a',
  sourceInMs: 500,
  sourceOutMs: 6000,
);

void main() {
  group('tracking results', () {
    test('read from native, in order and on the canvas', () {
      final r = TrackResult.fromNative({
        'samples': [
          [1000, .5, .5, 1.0],
          [1030, .52, 1.3, .9],
          [1030, .6, .6, .9], // same time again: dropped
          [1060, double.nan, .5, .9], // broken: dropped
          [1090, .54, .5],
        ],
        'lostAtMs': 1120,
      });
      expect(r.samples, [
        const TrackSample(1000, .5, .5, 1),
        const TrackSample(1030, .52, 1, .9),
        const TrackSample(1090, .54, .5, 1),
      ]);
      expect(r.lostAtMs, 1120);
      expect(
        TrackResult.fromNative({
          'samples': [
            [0, .1, .1],
          ],
        }).lostAtMs,
        isNull,
      );
      for (final bad in [
        null,
        'x',
        {'samples': 3},
        {'samples': []},
        {
          'samples': [
            ['a', 1, 1],
          ],
        },
      ]) {
        expect(() => TrackResult.fromNative(bad), throwsFormatException);
      }
    });

    test('a straight move needs only its two ends', () {
      final path = _line();
      expect(simplifyPath(path, .001), [path.first, path.last]);
    });

    test('corners are kept', () {
      final path = [
        for (var k = 0; k <= 20; k++)
          TrackSample(
            k * 50,
            k <= 10 ? k * .05 : .5,
            k <= 10 ? .2 : .2 + (k - 10) * .05,
          ),
      ];
      final simple = simplifyPath(path, .002);
      expect(simple.map((p) => p.ms), [0, 500, 1000]);
    });

    test('fitting squeezes a long wiggle into the key budget', () {
      final wiggle = [
        for (var k = 0; k < 1000; k++)
          TrackSample(k * 30, .5 + (k.isEven ? .05 : -.05), .5),
      ];
      final fitted = fitPath(wiggle, maxKeys: 40);
      expect(fitted.length, lessThanOrEqualTo(40));
      expect(fitted.first, wiggle.first);
      expect(fitted.last, wiggle.last);
      // Closer than the key gap: merged.
      final close = fitPath([
        const TrackSample(0, .1, .1),
        const TrackSample(5, .9, .9),
        const TrackSample(40, .2, .2),
      ]);
      expect(close.map((p) => p.ms), [0, 40]);
    });

    test('a followed path replaces only the keys in its stretch', () {
      final keys = ClipAnim({
        'x': const [Keyframe(0, -.5), Keyframe(1500, .9), Keyframe(4000, .3)],
        'opacity': const [Keyframe(0, 1)],
      });
      final out = withFollowedPath(
        keys,
        'x',
        'y',
        const [(1000, .1, .2), (2000, .3, .4)],
        1000,
        2000,
      );
      expect(out.keys('x').map((k) => (k.ms, k.value)), [
        (0, -.5),
        (1000, .1),
        (2000, .3),
        (4000, .3),
      ]);
      expect(out.keys('y').map((k) => k.ms), [1000, 2000]);
      expect(out.keys('opacity'), keys.keys('opacity'));
    });

    test('boxes stay on the canvas and a sensible size', () {
      expect(
        const TrackBox(.99, .01, .2, .001).clamped(),
        const TrackBox(.9, .015, .2, .03),
      );
      expect(const TrackBox(.5, .5, 2, 2).clamped().w, TrackBox.maxSide);
    });
  });

  group('following', () {
    test('a sticker keeps its distance from the tracked point', () {
      // The clip starts at 2 s on the timeline; source 1000 ms is 500 ms into it.
      const s = Sticker(
        id: 's',
        glyph: '🔥',
        startMs: 2000,
        endMs: 4000,
        x: .2,
        y: -.1,
      );
      final out = FollowPlan.sticker(s, TrackResult(_line()), _clip, 2000);
      final x = out.keys.keys('x'), y = out.keys.keys('y');
      expect(x.map((k) => k.ms), [500, 1490]);
      expect(x.first.value, closeTo(.2, 1e-9));
      expect(x.last.value, closeTo(.2 + .4, 1e-9));
      expect(y.first.value, closeTo(-.1, 1e-9));
      expect(y.last.value, closeTo(-.1 + .2, 1e-9));
      out.validate();
    });

    test('a fast clip maps source time onto the timeline', () {
      final fast = _clip.copyWith(speed: ClipSpeed.twice);
      const s = Sticker(id: 's', glyph: '🔥', startMs: 0, endMs: 9000);
      final out = FollowPlan.sticker(s, TrackResult(_line()), fast, 0);
      // Source 1000 is 500 ms after the in-point: 250 ms at 2x.
      expect(out.keys.keys('x').map((k) => k.ms), [250, 745]);
    });

    test(
      'keys outside the sticker are dropped and values stay on the canvas',
      () {
        const s = Sticker(
          id: 's',
          glyph: '🔥',
          startMs: 2000,
          endMs: 2800,
          x: .9,
        );
        final out = FollowPlan.sticker(s, TrackResult(_line()), _clip, 2000);
        expect(out.keys.keys('x').every((k) => k.ms <= 800), isTrue);
        expect(out.keys.keys('x').every((k) => k.value <= 1), isTrue);
        out.validate();
      },
    );

    test('a layer is keyed in its own source time', () {
      const o = VideoOverlay(
        assetId: 'l',
        sourceInMs: 3000,
        sourceOutMs: 8000,
        startMs: 2000,
        x: .4,
        y: .4,
        width: .2,
      );
      final out = FollowPlan.layer(
        o,
        TrackResult(_line()),
        _clip,
        2000,
        16 / 9,
        16 / 9,
      );
      final x = out.keys.keys('x');
      // Timeline 2500 is 500 ms into the layer: its source 3500.
      expect(x.first.ms, 3500);
      expect(x.first.value, closeTo(o.centerX(), 1e-9));
      expect(x.last.value, closeTo(o.centerX() + .4, 1e-9));
      out.validate(
        durationMs: 20000,
        projectAspect: 16 / 9,
        sourceAspect: 16 / 9,
      );
    });

    test('a mask follows in source time with y measured upwards', () {
      final c = _clip.copyWith(
        mask: const ClipMask(
          shape: MaskShape.pen,
          points: defaultPenPoints,
          x: .3,
          y: .6,
        ),
      );
      final out = FollowPlan.mask(c, TrackResult(_line()));
      final x = out.anim.keys('mask.x'), y = out.anim.keys('mask.y');
      expect(x.first.ms, 1000);
      expect(x.first.value, closeTo(.3, 1e-9));
      expect(x.last.value, closeTo(.5, 1e-9));
      expect(y.first.value, closeTo(.6, 1e-9));
      // The point moved down the picture by .1, so the mask goes down.
      expect(y.last.value, closeTo(.5, 1e-9));
      expect(FollowPlan.mask(_clip, TrackResult(_line())), same(_clip));
    });

    test('existing keys outside the stretch leave less room', () {
      final busy = ClipAnim({
        'x': [
          for (var k = 0; k < ClipAnim.maxKeysPerTrack - 3; k++)
            Keyframe(5000 + k * 30, 0),
        ],
      });
      final s = Sticker(
        id: 's',
        glyph: '🔥',
        startMs: 0,
        endMs: 20000,
        keys: busy,
      );
      final wiggle = [
        for (var k = 0; k < 60; k++)
          TrackSample(500 + k * 30, .5 + (k.isEven ? .05 : -.05), .5),
      ];
      final out = FollowPlan.sticker(s, TrackResult(wiggle), _clip, 0);
      expect(
        out.keys.keys('x').length,
        lessThanOrEqualTo(ClipAnim.maxKeysPerTrack),
      );
      out.validate();
    });
  });

  group('tracking box', () {
    Future<List<TrackBox>> pump(
      WidgetTester tester, {
      bool busy = false,
    }) async {
      final changes = <TrackBox>[];
      var box = const TrackBox(.5, .5, .2, .2);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 200,
              child: StatefulBuilder(
                builder: (context, setState) => TrackBoxGuide(
                  box: box,
                  busy: busy,
                  onChanged: (b) => setState(() {
                    box = b;
                    changes.add(b);
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      return changes;
    }

    Offset at(WidgetTester tester, double x, double y) =>
        tester.getTopLeft(find.byKey(const ValueKey('track-guide'))) +
        Offset(x, y);

    testWidgets('dragging inside moves it', (tester) async {
      final changes = await pump(tester);
      await tester.dragFrom(at(tester, 200, 100), const Offset(40, 20));
      await tester.pump();
      expect(changes.last.x, closeTo(.6, .01));
      expect(changes.last.y, closeTo(.6, .01));
      expect(changes.last.w, .2);
    });

    testWidgets('dragging the corner sizes it about its centre', (
      tester,
    ) async {
      final changes = await pump(tester);
      // The corner is at (240, 120); pull it out to (280, 150).
      final g = await tester.startGesture(at(tester, 240, 120));
      await g.moveBy(const Offset(20, 15));
      await g.moveTo(at(tester, 280, 150));
      await g.up();
      await tester.pump();
      expect(changes.last.x, .5);
      expect(changes.last.w, closeTo(.4, .01));
      expect(changes.last.h, closeTo(.5, .01));
    });

    testWidgets('the middle of a small box moves it, even near its corner', (
      tester,
    ) async {
      final changes = <TrackBox>[];
      var box = const TrackBox(.5, .5, .09, .18); // 36 x 36 px
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 200,
              child: StatefulBuilder(
                builder: (context, setState) => TrackBoxGuide(
                  box: box,
                  onChanged: (b) => setState(() {
                    box = b;
                    changes.add(b);
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      // The centre is 25 px from the corner, inside its reach, but it is the middle of the box.
      await tester.dragFrom(at(tester, 200, 100), const Offset(60, 0));
      await tester.pump();
      expect(changes.last.x, closeTo(.65, .01));
      expect(changes.last.w, .09);
    });

    testWidgets('outside the box and while busy nothing moves', (tester) async {
      final changes = await pump(tester);
      await tester.dragFrom(at(tester, 20, 20), const Offset(40, 20));
      await tester.pump();
      expect(changes, isEmpty);
      final busy = await pump(tester, busy: true);
      await tester.dragFrom(at(tester, 200, 100), const Offset(40, 20));
      await tester.pump();
      expect(busy, isEmpty);
    });

    testWidgets('the mask panel offers tracking once a mask is on', (
      tester,
    ) async {
      var tracked = 0;
      Future<void> show(ClipMask? m) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MaskEditor(
                mask: m,
                onChanged: (_) {},
                onTrack: () => tracked++,
              ),
            ),
          ),
        ),
      );
      await show(null);
      expect(find.byKey(const ValueKey('mask-track')), findsNothing);
      await show(const ClipMask());
      await tester.ensureVisible(find.byKey(const ValueKey('mask-track')));
      await tester.tap(find.byKey(const ValueKey('mask-track')));
      expect(tracked, 1);
    });
  });

  test('the sticker key gap is what the fitter keeps', () {
    expect(keyGapMs, 20);
  });
}
