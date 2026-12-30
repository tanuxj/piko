import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/project.dart';

import 'editing_panels_test.dart' show controller;

void main() {
  test('ramp bounds cover the clip exactly and refuse pieces that would be too short', () {
    for (final r in speedRamps) {
      expect(
        r.steps.fold<double>(0, (a, s) => a + s.$1),
        closeTo(1, 1e-9),
        reason: r.id,
      );
      final b = r.bounds(1000, 7000)!;
      expect(b.first, 1000);
      expect(b.last, 7000);
      expect(b.length, r.steps.length + 1);
      for (var i = 0; i < b.length - 1; i++) {
        expect(b[i + 1] - b[i], greaterThanOrEqualTo(SpeedRamp.minPieceMs));
      }
      expect(
        r.bounds(0, 900),
        isNull,
        reason: 'a 0.9 s clip cannot hold ${r.steps.length} pieces',
      );
    }
  });

  test('applying a ramp splits the clip, keeps footage and transitions, and is one undo step', () async {
    final editor = await controller(null);
    final clip =
        editor.project.clips.first; // has a transition to the next clip
    final before = editor.project;
    final ramp = speedRamps.firstWhere((r) => r.id == 'slowMoment');
    expect(editor.applySpeedRamp(clip.id, ramp), isTrue);
    final after = editor.project;
    expect(after.clips.length, before.clips.length + 2);
    final pieces = after.clips.take(3).toList();
    expect(pieces.first.id, clip.id);
    expect(
      [for (final p in pieces) p.speed],
      [ClipSpeed.normal, ClipSpeed.half, ClipSpeed.normal],
    );
    expect(pieces.first.sourceInMs, clip.sourceInMs);
    expect(pieces.last.sourceOutMs, clip.sourceOutMs);
    for (var i = 0; i < 2; i++) {
      expect(
        pieces[i].sourceOutMs,
        pieces[i + 1].sourceInMs,
        reason: 'no footage lost or repeated',
      );
    }
    expect(after.clips.map((c) => c.id).toSet().length, after.clips.length);
    // The slow piece plays twice as long, so the project grows.
    expect(after.durationMs, greaterThan(before.durationMs));
    // The join to the following clip still hangs off the last piece.
    expect(after.transitions.first.fromClipId, pieces.last.id);
    after.validate();
    editor.undo();
    expect(editor.project.clips.length, before.clips.length);
    expect(editor.project.clips.first.speed, clip.speed);
    expect(editor.canUndo, isFalse);
  });

  test('a clip too short for the ramp is left alone', () async {
    final editor = await controller(null);
    final clip = editor.project.clips.first;
    editor.trim(clip.id, clip.sourceInMs, clip.sourceInMs + 800);
    final count = editor.project.clips.length;
    expect(editor.applySpeedRamp(clip.id, speedRamps.last), isFalse);
    expect(editor.project.clips.length, count);
  });
}
