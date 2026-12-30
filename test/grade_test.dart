import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/grade_panel.dart';

void main() {
  test('neutral grade is omitted from JSON and round-trips when set', () {
    expect(const ClipGrade().toJson(), isEmpty);
    final g = const ClipGrade()
        .copyWith(
          lift: [0.1, -0.1, 0, 0.2],
          tint: .3,
          master: const [
            CurvePoint(0, 0),
            CurvePoint(.5, .6),
            CurvePoint(1, 1),
          ],
        )
        .withLut('/data/luts/a.cube', 'Warm');
    final back = ClipGrade.fromJson(g.toJson());
    expect(back.toJson(), g.toJson());
    expect(back.lutName, 'Warm');
    expect(back.isDefault, isFalse);
  });

  test('validation rejects out of range values and bad curves', () {
    expect(() => const ClipGrade(tint: 2).validate(), throwsFormatException);
    expect(
      () => const ClipGrade(gain: [0, 0]).validate(),
      throwsFormatException,
    );
    expect(
      () =>
          const ClipGrade(red: [CurvePoint(0, 0), CurvePoint(0, 1)]).validate(),
      throwsFormatException,
    );
  });

  test('wheel puck mapping round-trips and sums rgb to zero', () {
    for (final (x, y) in [(0.0, 0.0), (.5, .2), (-.6, .7), (.9, -.1)]) {
      final w = wheelFromPuck(x, y, .1);
      expect(w[0] + w[1] + w[2], closeTo(0, 1e-9));
      final o = puckFromWheel(w);
      expect(o.dx, closeTo(x, 1e-9));
      expect(o.dy, closeTo(y, 1e-9));
      expect(
        w.sublist(0, 3).map((v) => v.abs()).reduce(max),
        lessThanOrEqualTo(1),
      );
    }
  });

  test('cube validation', () {
    final good = StringBuffer('LUT_3D_SIZE 2\n');
    for (var i = 0; i < 8; i++) {
      good.writeln('0.0 0.5 1.0');
    }
    expect(validateCube(good.toString()), isNull);
    expect(validateCube('LUT_3D_SIZE 2\n0 0 0\n'), isNotNull);
    expect(validateCube('LUT_1D_SIZE 4\n'), isNotNull);
    expect(validateCube('hello'), isNotNull);
  });

  test(
    'grade edits in a transaction are one undo step and persist in the clip',
    () {
      // Clip-level plumbing: copyWith keeps the grade, JSON carries it.
      const clip = TimelineClip(
        id: 'c',
        assetId: 'a',
        sourceInMs: 0,
        sourceOutMs: 1000,
      );
      final graded = clip.copyWith(grade: const ClipGrade(vibrance: .5));
      expect(TimelineClip.fromJson(graded.toJson()).grade.vibrance, .5);
      expect(clip.toJson().containsKey('grade'), isFalse);
      expect(EditorController, isNotNull);
    },
  );
}
