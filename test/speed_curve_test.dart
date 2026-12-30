import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/clip_cut.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;

/// The curve the Kotlin test (SpeedCurveTest) also uses, so both sides are held to the same numbers.
const _golden = SpeedCurve([
  SpeedPoint(1000, 1),
  SpeedPoint(3000, .25),
  SpeedPoint(5000, 2),
]);

void main() {
  group('curve values', () {
    test('it holds the end speeds outside the points and hits each point', () {
      expect(_golden.at(0), 1);
      expect(_golden.at(1000), 1);
      expect(_golden.at(3000), .25);
      expect(_golden.at(5000), 2);
      expect(_golden.at(9000), 2);
    });

    test('smooth eases flat at each point, straight lines do not', () {
      const smooth = SpeedCurve([SpeedPoint(0, 1), SpeedPoint(1000, 3)]);
      const straight = SpeedCurve([
        SpeedPoint(0, 1),
        SpeedPoint(1000, 3),
      ], smooth: false);
      expect(smooth.at(500), closeTo(2, 1e-12));
      expect(straight.at(500), closeTo(2, 1e-12));
      // Near the start the smooth curve has barely moved; the straight one has.
      expect(smooth.at(100), lessThan(straight.at(100)));
      expect(straight.at(250), closeTo(1.5, 1e-12));
    });

    test('speeds stay inside the legal range between points', () {
      for (var ms = 0.0; ms < 6000; ms += 7) {
        final v = _golden.at(ms);
        expect(v, inInclusiveRange(.25, 2));
      }
    });
  });

  group('time map', () {
    test('a constant curve is plain arithmetic', () {
      const twice = SpeedCurve([SpeedPoint(0, 2)]);
      expect(twice.map(0, 4000).durationUs, 2000000);
      const half = SpeedCurve([SpeedPoint(0, .5)]);
      expect(half.map(300, 3300).durationUs, 6000000);
      expect(half.map(300, 3300).timelineUs(1000000), 2000000);
    });

    test('a slow stretch takes longer than a fast one over equal footage', () {
      final map = _golden.map(500, 6500);
      final fast = map.timelineUs(1000000) - map.timelineUs(0); // 0.5s..1.5s
      final slow = map.timelineUs(3000000) - map.timelineUs(2000000);
      expect(slow, greaterThan(fast));
    });

    test('the duration matches the integral of 1/speed', () {
      final map = _golden.map(500, 6500);
      var integral = 0.0;
      const step = .5; // ms
      for (var ms = 500.0; ms < 6500; ms += step) {
        integral += step * 1000 / _golden.at(ms + step / 2);
      }
      // The map uses 20 ms steps, so it tracks the exact integral closely but not exactly.
      expect(map.durationUs / integral, closeTo(1, .01));
    });

    test('source and timeline times are inverses', () {
      final map = _golden.map(500, 6500);
      for (var offset = 0; offset <= 6000000; offset += 137000) {
        final t = map.timelineUs(offset);
        expect(map.sourceUs(t.toDouble()), closeTo(offset, 3));
      }
      expect(map.sourceUs(-5), 0);
      expect(map.sourceUs(1e12), 6000000);
    });

    test('timeline time only ever moves forward with source time', () {
      final map = _golden.map(500, 6500);
      var last = -1;
      for (var offset = 0; offset <= 6000000; offset += 997) {
        final t = map.timelineUs(offset);
        expect(t, greaterThanOrEqualTo(last));
        last = t;
      }
      expect(map.timelineUs(6000000), map.durationUs);
    });

    test('a moment of footage plays the same however the clip is trimmed', () {
      final whole = _golden.map(0, 8000);
      final trimmed = _golden.map(1000, 6000);
      // Source 2s..4s, measured from each map's own in-point.
      final a = whole.timelineUs(4000000) - whole.timelineUs(2000000);
      final b = trimmed.timelineUs(3000000) - trimmed.timelineUs(1000000);
      expect((a - b).abs(), lessThanOrEqualTo(1));
    });

    test('golden numbers shared with the Kotlin test', () {
      final map = _golden.map(500, 6500);
      // ignore: avoid_print
      print(
        'GOLDEN dur=${map.durationUs} t1=${map.timelineUs(1000000)} '
        't2=${map.timelineUs(2345678)} t3=${map.timelineUs(5999999)} '
        's1=${map.sourceUs(1000000)} s2=${map.sourceUs(4000000)}',
      );
      expect(map.durationUs, _goldenDurationUs);
      expect(map.timelineUs(1000000), _goldenT1);
      expect(map.timelineUs(2345678), _goldenT2);
      expect(map.timelineUs(5999999), _goldenT3);
      expect(map.sourceUs(1000000), closeTo(_goldenS1, 1e-6));
      expect(map.sourceUs(4000000), closeTo(_goldenS2, 1e-6));
    });
  });

  group('validation and json', () {
    test('round trips and rejects bad curves', () {
      final back = SpeedCurve.fromJson(_golden.toJson());
      expect(back, _golden);
      expect(back.smooth, isTrue);
      final straight = SpeedCurve.fromJson(
        const SpeedCurve([
          SpeedPoint(0, 1),
          SpeedPoint(100, 2),
        ], smooth: false).toJson(),
      );
      expect(straight.smooth, isFalse);
      expect(
        () => const SpeedCurve([SpeedPoint(0, 0.01)]).validate(),
        throwsFormatException,
      );
      expect(
        () => const SpeedCurve([SpeedPoint(0, 9)]).validate(),
        throwsFormatException,
      );
      expect(
        () =>
            const SpeedCurve([SpeedPoint(0, 1), SpeedPoint(10, 1)]).validate(),
        throwsFormatException,
      );
      expect(() => const SpeedCurve([]).validate(), throwsFormatException);
      expect(
        () => const SpeedCurve([SpeedPoint(-5, 1)]).validate(),
        throwsFormatException,
      );
    });

    test('editing helpers keep the curve legal', () {
      var curve = _golden;
      curve = curve.movePoint(1, ms: 1010); // too close to the first point
      expect(curve.points[1].ms, 1040);
      curve = curve.movePoint(1, speed: 50);
      expect(curve.points[1].speed, SpeedCurve.maxSpeed);
      curve = curve.movePoint(1, speed: 0);
      expect(curve.points[1].speed, SpeedCurve.minSpeed);
      expect(curve.addPoint(1020), isNull); // too close
      final added = curve.addPoint(2000)!;
      expect(added.points.length, 4);
      expect(added.points[2].ms, 2000);
      expect(added.points[2].speed, closeTo(curve.at(2000), .01));
      expect(added.removePoint(2)!.points.length, 3);
      expect(const SpeedCurve([SpeedPoint(0, 1)]).removePoint(0), isNull);
      curve.validate();
    });

    test('every preset fits an 8 second clip and none fits a tiny one', () {
      for (final preset in speedCurvePresets) {
        final curve = preset.forRange(1000, 9000);
        expect(curve, isNotNull, reason: preset.id);
        curve!.validate();
        expect(curve.points.first.ms, 1000);
        expect(curve.points.last.ms, 9000);
        expect(preset.forRange(0, 100), isNull, reason: preset.id);
      }
    });
  });

  group('clip integration', () {
    late Directory dir;
    late EditorController editor;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('piko_curve');
      editor = EditorController(fixtureProject(), ProjectRepository(dir));
    });
    tearDown(() {
      editor.dispose();
      dir.deleteSync(recursive: true);
    });

    test('a curve changes the clip length and the project length with it', () {
      final before = editor.project.durationMs; // 1000..9000 at 1x = 8 s
      const slowMiddle = SpeedCurve([
        SpeedPoint(1000, 1),
        SpeedPoint(4000, .25),
        SpeedPoint(7000, .25),
        SpeedPoint(9000, 1),
      ]);
      final ms = editor.setSpeedCurve('clip', slowMiddle);
      expect(ms, greaterThan(before));
      expect(editor.project.durationMs, ms);
      final clip = editor.project.clips.single;
      expect(clip.speed, ClipSpeed.normal);
      expect(clip.retimed, isTrue);
      editor.project.validate();
      editor.undo();
      expect(editor.project.durationMs, before);
      expect(editor.project.clips.single.speedCurve, isNull);
    });

    test(
      'choosing a fixed speed removes the curve, and a curve replaces it',
      () {
        editor.updateSpeed('clip', ClipSpeed.twice);
        editor.setSpeedCurve('clip', _golden);
        var clip = editor.project.clips.single;
        expect(clip.speed, ClipSpeed.normal);
        expect(clip.speedCurve, _golden);
        editor.updateSpeed('clip', ClipSpeed.half);
        clip = editor.project.clips.single;
        expect(clip.speed, ClipSpeed.half);
        expect(clip.speedCurve, isNull);
        editor.setSpeedCurve('clip', _golden);
        editor.setSpeedCurve('clip', null);
        expect(editor.project.clips.single.speedCurve, isNull);
      },
    );

    test('the curve survives saving and loading', () {
      editor.setSpeedCurve('clip', _golden);
      final restored = PikoProject.fromJson(editor.project.toJson());
      expect(restored.clips.single.speedCurve, _golden);
      expect(restored.durationMs, editor.project.durationMs);
      expect(restored.toJson(), editor.project.toJson());
    });

    test('a project holding both a fixed speed and a curve is invalid', () {
      final project = fixtureProject();
      // A project is validated as it is built, so the bad combination cannot even be created.
      expect(
        () => project.copyWith(
          clips: [
            project.clips.single.copyWith(
              speed: ClipSpeed.twice,
              speedCurve: _golden,
            ),
          ],
        ),
        throwsFormatException,
      );
    });

    test('retimed clips are refused where a fixed speed was', () {
      editor.setSpeedCurve('clip', _golden);
      final clip = editor.project.clips.single;
      expect(editor.extractAudioProblem(clip), isNotNull);
      expect(editor.reverseProblem(clip), isNotNull);
    });

    test('cutting a curve clip keeps both halves on the same curve', () {
      editor.setSpeedCurve('clip', _golden);
      final project = editor.project;
      final clip = project.clips.single;
      final cut = ClipCut.at(project, clip, clip.durationMs ~/ 2);
      expect(cut, isNotNull);
      expect(
        cut!.sourceMs,
        inInclusiveRange(clip.sourceInMs, clip.sourceOutMs),
      );
      final left = clip.copyWith(sourceOutMs: cut.sourceMs);
      final right = clip.copyWith(sourceInMs: cut.sourceMs);
      // The two pieces play for as long as the whole (within a couple of microseconds of rounding).
      expect(
        (left.durationUs + right.durationUs - clip.durationUs).abs(),
        lessThanOrEqualTo(3),
      );
    });

    test('mapping a playhead position to footage and back agrees', () {
      editor.setSpeedCurve('clip', _golden);
      final clip = editor.project.clips.single;
      for (var ms = 0; ms < clip.durationMs; ms += 250) {
        final source = clip.sourceOffsetMsAt(ms * 1000);
        final back = clip.timelineUsFor(source * 1000) / 1000;
        expect(back, closeTo(ms, 25));
      }
    });
  });
}

// Computed by this Dart implementation; the Kotlin test asserts the same values.
const _goldenDurationUs = 8013140;
const _goldenT1 = 1022102;
const _goldenT2 = 3866929;
const _goldenT3 = 8013140;
const _goldenS1 = 980394.7582843292;
const _goldenS2 = 2380312.803966416;
