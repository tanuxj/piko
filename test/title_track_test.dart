import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/motion_track.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/canvas_layer.dart';

/// A straight move from (.5, .5) to (.7, .6) over 1 s of source, sampled every 30 ms, from 1000 ms.
List<TrackSample> _line({int from = 1000}) => [
  for (var k = 0; k <= 33; k++)
    TrackSample(from + k * 30, .5 + .2 * k / 33, .5 + .1 * k / 33),
];

TimelineClip _clip(ClipTitle? title) => TimelineClip(
  id: 'c',
  assetId: 'a',
  sourceInMs: 500,
  sourceOutMs: 6000,
  title: title,
);

/// Where the renderer puts the centre of a title's box (-1..1), as in canvas_layer's guide.
double _centre(double anchor, double box) => anchor * (.9 - box);

void main() {
  const box = (.3, .1);

  test('the text keeps its distance from the tracked point', () {
    const t = ClipTitle(
      text: 'HELLO',
      sourceInMs: 500,
      sourceOutMs: 4000,
      x: .2,
    );
    final out = FollowPlan.title(_clip(t), TrackResult(_line()), box).title!;
    final x = out.keys.keys('x'), y = out.keys.keys('y');
    // Keys in the clip's source time, over the followed stretch.
    expect(x.first.ms, 1000);
    expect(x.last.ms, 1990);
    // It starts where it was...
    expect(x.first.value, closeTo(.2, 1e-9));
    expect(y.first.value, closeTo(.7, 1e-9));
    // ...and its centre moves exactly as far as the point did (.2 and .1 of the frame = .4 and .2
    // in -1..1), although the anchor itself moves further.
    expect(
      _centre(x.last.value, box.$1) - _centre(.2, box.$1),
      closeTo(.4, 1e-9),
    );
    expect(
      _centre(y.last.value, box.$2) - _centre(.7, box.$2),
      closeTo(.2, 1e-9),
    );
    expect(x.last.value - .2, greaterThan(.4));
  });

  test('keys stop where the text ends and stay on the frame', () {
    const short = ClipTitle(
      text: 'HI',
      sourceInMs: 500,
      sourceOutMs: 1500,
      x: .8,
    );
    final out = FollowPlan.title(
      _clip(short),
      TrackResult(_line()),
      box,
    ).title!;
    final x = out.keys.keys('x');
    expect(x.last.ms, lessThanOrEqualTo(1500));
    expect(x.every((k) => k.value >= -1 && k.value <= 1), isTrue);
    expect(
      x.last.value,
      1,
      reason: 'pushed off the right edge, so it stops at it',
    );
  });

  test('a clip without text is left alone', () {
    final c = _clip(null);
    expect(FollowPlan.title(c, TrackResult(_line()), box), same(c));
  });

  test(
    'the guide box grows with the text and never drops below its minimum',
    () {
      const size = Size(1920, 1080);
      const short = ClipTitle(text: 'HI', sourceInMs: 0, sourceOutMs: 1000);
      const long = ClipTitle(
        text: 'A MUCH LONGER LINE OF TEXT',
        sourceInMs: 0,
        sourceOutMs: 1000,
      );
      final (sw, sh) = titleGuideBox(short, size);
      final (lw, lh) = titleGuideBox(long, size);
      expect(lw, greaterThan(sw));
      expect(lh, sh);
      expect(sw, greaterThanOrEqualTo(56));
      expect(lw, lessThanOrEqualTo(size.width * .94));
    },
  );
}
