import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/project.dart';

void main() {
  test(
    'easings keep endpoints and match the numbers the Kotlin tests assert',
    () {
      for (final i in Interp.values) {
        final bz = i == Interp.bezier ? const [.25, .1, .25, 1.0] : null;
        expect(easeValue(i, bz, 0), closeTo(0, 1e-4), reason: i.name);
        expect(easeValue(i, bz, 1), closeTo(1, 1e-3), reason: i.name);
      }
      expect(easeValue(Interp.easeInOut, null, .5), closeTo(.5, 1e-9));
      expect(easeValue(Interp.smooth, null, .5), closeTo(.5, 1e-9));
      expect(easeValue(Interp.hold, null, .999), 0);
      expect(
        easeValue(Interp.bezier, const [.25, .1, .25, 1], .5),
        closeTo(.802, 5e-3),
      );
      expect(
        easeValue(Interp.bezier, const [0, 0, 1, 1], .3),
        closeTo(.3, 1e-3),
      );
      expect(
        [
          for (var i = 1; i < 100; i++)
            easeValue(Interp.overshoot, null, i / 100),
        ].any((v) => v > 1.02),
        isTrue,
      );
    },
  );

  test('tracks interpolate, clamp and fall back like the native evaluator', () {
    const a = ClipAnim({
      'x': [Keyframe(0, -1), Keyframe(1000, 1)],
      'opacity': [Keyframe(500, 0, interp: Interp.hold), Keyframe(1500, 1)],
      'scale': [
        Keyframe(0, 1, interp: Interp.bezier, bz: [.42, 0, .58, 1]),
        Keyframe(1000, 2),
        Keyframe(2000, 1),
      ],
    });
    expect(a.valueAt('x', 500, 9), closeTo(0, 1e-9));
    expect(a.valueAt('x', -50, 9), -1);
    expect(a.valueAt('x', 5000, 9), 1);
    expect(a.valueAt('y', 500, 7), 7);
    expect(a.valueAt('opacity', 1400, 1), 0);
    expect(a.valueAt('scale', 500, 1), closeTo(1.5, 1e-3));
    expect(a.valueAt('scale', 1500, 1), closeTo(1.5, 1e-3));
  });

  test(
    'withKey adds in order, replaces at the same time, and JSON round-trips',
    () {
      var a = const ClipAnim();
      a = a.withKey('x', 500, .2);
      a = a.withKey('x', 100, -.2);
      a = a.withKey('x', 500, .4, interp: Interp.bounce);
      expect(a.keys('x').map((k) => k.ms), [100, 500]);
      expect(a.keys('x')[1].value, .4);
      expect(a.keys('x')[1].interp, Interp.bounce);
      final custom = a.withTrack('y', [
        const Keyframe(0, 0, interp: Interp.bezier, bz: [.3, 0, .7, 1]),
        const Keyframe(900, .5),
      ]);
      final back = ClipAnim.fromJson(custom.toJson());
      expect(back, custom);
      expect(back.keys('y').first.bz, [.3, 0, .7, 1]);
      custom.validate();
    },
  );

  test(
    'invalid animation is rejected and unknown properties are dropped on load',
    () {
      expect(
        () => const ClipAnim({
          'x': [Keyframe(0, 2)],
        }).validate(),
        throwsFormatException,
      );
      expect(
        () => const ClipAnim({
          'x': [Keyframe(5, 0), Keyframe(5, .1)],
        }).validate(),
        throwsFormatException,
      );
      expect(
        () => const ClipAnim({
          'nope': [Keyframe(0, 0)],
        }).validate(),
        throwsFormatException,
      );
      expect(
        ClipAnim.fromJson({
          'nope': [
            {'ms': 0, 'v': 0},
          ],
        }).isEmpty,
        isTrue,
      );
      expect(animPropFor('fx3.a'), isNotNull);
      expect(animPropFor('fx9.a'), isNull);
    },
  );

  test(
    'every preset produces valid, in-order keyframes for several clip lengths',
    () {
      for (final p in motionPresets) {
        for (final (inMs, outMs) in [(0, 2000), (1500, 9000), (0, 300)]) {
          for (final k in [0.0, .5, 1.0]) {
            final tracks = presetTracks(p.id, inMs, outMs, intensity: k);
            expect(tracks, isNotEmpty, reason: p.id);
            ClipAnim(tracks).validate();
            for (final keys in tracks.values) {
              expect(
                keys.first.ms >= inMs && keys.last.ms <= outMs,
                isTrue,
                reason: '${p.id} $inMs-$outMs',
              );
            }
          }
        }
      }
      expect(() => presetTracks('nope', 0, 1000), throwsArgumentError);
    },
  );

  test('a clip carries keyframes in JSON and omits an empty set', () {
    const clip = TimelineClip(
      id: 'c',
      assetId: 'a',
      sourceInMs: 0,
      sourceOutMs: 2000,
    );
    expect(clip.toJson().containsKey('anim'), isFalse);
    final animated = clip.copyWith(
      anim: const ClipAnim().withKey('scale', 0, 1).withKey('scale', 1000, 1.5),
    );
    expect(TimelineClip.fromJson(animated.toJson()).anim, animated.anim);
  });
}
