import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/motion_track.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/composite_panel.dart';

/// A thing that stays at the canvas centre while it grows from 1 to 1.5 times and turns 90 degrees
/// clockwise over 1 s of source (every 30 ms from 1000 ms).
List<TrackSample> _spin({int from = 1000}) => [
  for (var k = 0; k <= 33; k++)
    TrackSample(from + k * 30, .5, .5, 1, 1 + .5 * k / 33, 90.0 * k / 33),
];

TrackResult get _shape => TrackResult(_spin(), shape: true);

const _clip = TimelineClip(
  id: 'c',
  assetId: 'a',
  sourceInMs: 500,
  sourceOutMs: 6000,
);

void main() {
  group('reading size and turn', () {
    test('the native answer carries them, and old answers still read', () {
      final r = TrackResult.fromNative({
        'samples': [
          [0, .5, .5, 1.0, 1.0, 0.0],
          [30, .5, .5, .9, 1.2, 15.0],
          [60, .5, .5, .9, double.nan, 20.0], // broken size: the last one stays
          [90, .5, .5, .9, 9.0, -30.0], // far too big: held at 5
        ],
        'shape': true,
      });
      expect(r.shape, isTrue);
      expect(r.samples.map((s) => s.scale), [1, 1.2, 1.2, 5]);
      expect(r.samples.map((s) => s.rot), [0, 15, 20, -30]);
      final old = TrackResult.fromNative({
        'samples': [
          [0, .5, .5, 1.0],
          [30, .6, .5, .9],
        ],
      });
      expect(old.shape, isFalse);
      expect(old.samples.last.scale, 1);
      expect(old.samples.last.rot, 0);
    });

    test('a change in size or turn alone keeps its point on the path', () {
      final path = [
        const TrackSample(0, .5, .5),
        const TrackSample(30, .5, .5, 1, 1.2),
        const TrackSample(60, .5, .5),
        const TrackSample(90, .5, .5, 1, 1, 10),
        const TrackSample(120, .5, .5),
      ];
      expect(simplifyPath(path, .0015).map((s) => s.ms), [0, 30, 60, 90, 120]);
      // Plain position tracks are simplified as before.
      expect(
        simplifyPath([
          for (var k = 0; k < 5; k++) TrackSample(k * 30, .5, .5),
        ], .0015).map((s) => s.ms),
        [0, 120],
      );
    });
  });

  group('geometry', () {
    test('an offset turns on the picture, not on the -1..1 square', () {
      // A quarter turn clockwise on a square canvas takes "right" to "down".
      final (x1, y1) = turnedOffset(.4, 0, 1, 90, 1);
      expect(x1, closeTo(0, 1e-9));
      expect(y1, closeTo(.4, 1e-9));
      // On 16:9, .4 of the width is 16/9 × .4 of the height.
      final (x2, y2) = turnedOffset(.4, 0, 1, 90, 16 / 9);
      expect(x2, closeTo(0, 1e-9));
      expect(y2, closeTo(.4 * 16 / 9, 1e-9));
      // Growing doubles it, turning the other way goes up.
      final (x3, y3) = turnedOffset(.1, 0, 2, -90, 1);
      expect(x3, closeTo(0, 1e-9));
      expect(y3, closeTo(-.2, 1e-9));
    });

    test('a title\'s anchor and centre convert both ways', () {
      const box = (.35, .12);
      // Unturned, it is the renderer's x × (0.9 − box × scale).
      final (cx, cy) = titleCentre(.5, -.4, box, 1.2, 0, 16 / 9);
      expect(cx, closeTo(.5 * (.9 - .35 * 1.2), 1e-9));
      expect(cy, closeTo(-.4 * (.9 - .12 * 1.2), 1e-9));
      final rand = math.Random(3);
      for (var i = 0; i < 50; i++) {
        final x = rand.nextDouble() * 2 - 1, y = rand.nextDouble() * 2 - 1;
        final k = .3 + rand.nextDouble() * 3;
        final deg = rand.nextDouble() * 720 - 360;
        final aspect = [9 / 16, 1.0, 16 / 9][i % 3];
        final (ccx, ccy) = titleCentre(x, y, box, k, deg, aspect);
        final (ax, ay) = titleAnchor(ccx, ccy, box, k, deg, aspect);
        expect(ax, closeTo(x, 1e-9));
        expect(ay, closeTo(y, 1e-9));
      }
    });
  });

  group('following size and turn', () {
    test(
      'a sticker grows and turns with the thing and stays on its spot',
      () {
        const s = Sticker(
          id: 's',
          glyph: '🔥',
          startMs: 2000,
          endMs: 4000,
          x: .3,
          y: 0,
          rotation: 10,
        );
        final out = FollowPlan.sticker(s, _shape, _clip, 2000, aspect: 1);
        final scale = out.keys.keys('scale'), turn = out.keys.keys('rotation');
        expect(scale.first.value, closeTo(1, 1e-9));
        expect(scale.last.value, closeTo(1.5, 1e-9));
        // Its own 10 degrees plus the thing's quarter turn.
        expect(turn.first.value, closeTo(10, 1e-9));
        expect(turn.last.value, closeTo(100, 1e-9));
        // .3 to the right of the centre becomes .45 below it.
        expect(out.keys.keys('x').last.value, closeTo(0, 1e-9));
        expect(out.keys.keys('y').last.value, closeTo(.45, 1e-9));
        // Keys land at the same moments on every property.
        expect(
          scale.map((k) => k.ms),
          out.keys.keys('x').map((k) => k.ms),
        );
        out.validate();
      },
    );

    test('without size and turn only the position is keyed', () {
      const s = Sticker(
        id: 's',
        glyph: '🔥',
        startMs: 2000,
        endMs: 4000,
        x: .3,
      );
      final out = FollowPlan.sticker(s, TrackResult(_spin()), _clip, 2000);
      expect(out.keys.animated('scale'), isFalse);
      expect(out.keys.animated('rotation'), isFalse);
      // The offset does not turn either.
      expect(out.keys.keys('x').last.value, closeTo(.3, 1e-9));
    });

    test('a layer grows and turns from its own keyed size and turn', () {
      final o = VideoOverlay(
        assetId: 'l',
        sourceInMs: 3000,
        sourceOutMs: 8000,
        startMs: 2000,
        x: .4,
        y: .4,
        width: .2,
        keys: ClipAnim({
          'scale': [const Keyframe(0, 1.2)],
          'rotation': [const Keyframe(0, -20)],
        }),
      );
      final out = FollowPlan.layer(o, _shape, _clip, 2000, 16 / 9, 16 / 9);
      expect(out.keys.keys('scale').last.value, closeTo(1.8, 1e-9));
      expect(out.keys.keys('rotation').last.value, closeTo(70, 1e-9));
      // The key at the layer's start stays; the followed ones start 500 ms in.
      expect(out.keys.keys('scale').first.ms, 0);
      expect(out.keys.keys('scale')[1].ms, 3500);
    });

    test('a mask grows, and its angle (counter-clockwise) turns back', () {
      final c = _clip.copyWith(
        mask: const ClipMask(x: .7, y: .5, w: .4, h: .2, rotation: 30),
      );
      final out = FollowPlan.mask(c, _shape, aspect: 1).anim;
      expect(out.keys('mask.w').last.value, closeTo(.6, 1e-9));
      expect(out.keys('mask.h').last.value, closeTo(.3, 1e-9));
      expect(out.keys('mask.rot').last.value, closeTo(-60, 1e-9));
      // .2 right of the centre turns to .3 below it: y is measured upwards.
      expect(out.keys('mask.x').last.value, closeTo(.5, 1e-9));
      expect(out.keys('mask.y').last.value, closeTo(.2, 1e-9));
    });

    test('a title\'s centre stays on the spot while it grows and turns', () {
      const box = (.3, .1);
      const aspect = 16 / 9;
      const t = ClipTitle(
        text: 'HELLO',
        sourceInMs: 500,
        sourceOutMs: 4000,
        x: .4,
        y: -.2,
      );
      final c = _clip.copyWith(title: t);
      final out = FollowPlan.title(c, _shape, box, aspect: aspect).title!;
      final (c0x, c0y) = titleCentre(.4, -.2, box, 1, 0, aspect);
      final (wantX, wantY) = turnedOffset(c0x, c0y, 1.5, 90, aspect);
      final last = out.keys.keys('x').last.ms.toDouble();
      final (gotX, gotY) = titleCentre(
        out.keys.valueAt('x', last, t.x),
        out.keys.valueAt('y', last, t.y),
        box,
        out.keys.valueAt('scale', last, 1),
        out.keys.valueAt('rotation', last, 0),
        aspect,
      );
      expect(out.keys.valueAt('scale', last, 1), closeTo(1.5, 1e-9));
      expect(out.keys.valueAt('rotation', last, 0), closeTo(90, 1e-9));
      expect(gotX, closeTo(wantX, 1e-9));
      expect(gotY, closeTo(wantY, 1e-9));
    });

    test('the key limit counts every followed property', () {
      final busy = ClipAnim({
        'rotation': [
          for (var k = 0; k < ClipAnim.maxKeysPerTrack - 1; k++)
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
      // One free key on rotation is not enough to follow: nothing changes.
      expect(
        FollowPlan.sticker(s, _shape, _clip, 0).keys,
        same(busy),
      );
    });
  });
}
