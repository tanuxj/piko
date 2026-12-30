import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';

import 'transitions_test.dart' show transitionProject;
import 'legacy_project.dart';

int _n = 0;
String _id() => 'c${_n++}';
Caption cue(int a, int b, [String t = 'Hi']) =>
    Caption(id: _id(), startMs: a, endMs: b, text: t);

void main() {
  test('track sorts, rejects overlap, and round-trips through the project', () {
    final track = CaptionTrack(captions: [cue(3000, 4000), cue(0, 1000)]);
    expect(track.captions.first.startMs, 0);
    expect(
      () => CaptionTrack(captions: [cue(0, 2000), cue(1000, 3000)]),
      throwsFormatException,
    );
    expect(() => cue(0, 50).validate(), throwsFormatException);
    expect(() => cue(0, 1000, ' ').validate(), throwsFormatException);
    final p = transitionProject().copyWith(captions: track);
    final restored = PikoProject.fromJson(p.toJson());
    expect(restored.toJson(), p.toJson());
    expect(restored.toJson()['schemaVersion'], 17);
    final payload = NativeMedia().projectPayload(restored);
    expect((payload['captions'] as Map)['captions'], hasLength(2));
    expect(
      NativeMedia().projectPayload(transitionProject())['captions'],
      isNull,
    );
  });

  test('older schemas open with an empty caption track', () {
    final json = transitionProject().toJson()
      ..['schemaVersion'] = 14
      ..remove('captions');
    final p = PikoProject.fromJson(json);
    expect(p.captions.isEmpty, isTrue);
    final old = legacyJson(transitionProject(), 8);
    expect(PikoProject.fromJson(old).captions.isEmpty, isTrue);
  });

  test('freeUntil finds the gap and activeAt the visible caption', () {
    final t = CaptionTrack(captions: [cue(1000, 2000), cue(4000, 5000)]);
    expect(t.freeUntil(0, 10000), 1000);
    expect(t.freeUntil(1500, 10000), isNull);
    expect(t.freeUntil(2000, 10000), 4000);
    expect(t.freeUntil(5000, 10000), 10000);
    expect(t.activeAt(1999)?.startMs, 1000);
    expect(t.activeAt(2000), isNull);
  });

  test('fitTo trims and drops captions after a shorter video', () {
    final t = CaptionTrack(
      captions: [cue(0, 1000), cue(2000, 6000), cue(7000, 8000)],
    );
    final fitted = t.fitTo(4000);
    expect(fitted.captions.map((c) => [c.startMs, c.endMs]), [
      [0, 1000],
      [2000, 4000],
    ]);
    expect(identical(t.fitTo(9000), t), isTrue);
  });

  group('SRT', () {
    const sample =
        '\uFEFF1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Hello</i>\r\nworld\r\n\r\n'
        '2\r\n00:00:02,000 --> 00:00:04,000\r\nOverlaps\r\n\r\n'
        '3\r\n00:00:10,000 --> 00:00:12,000\r\nPast end\r\n\r\n'
        'garbage block\r\n\r\n'
        '4\r\n00:00:05.5 --> 00:00:05.55\r\nToo short\r\n';
    test(
      'parses, strips markup, trims overlaps, clips to duration, counts skips',
      () {
        final r = Srt.parse(sample, durationMs: 11000, newId: _id);
        expect(r.captions.map((c) => [c.startMs, c.endMs, c.text]), [
          [1000, 2000, 'Hello\nworld'],
          [2000, 4000, 'Overlaps'],
          [10000, 11000, 'Past end'],
        ]);
        expect(r.skipped, 2);
        CaptionTrack(captions: r.captions); // valid by construction
      },
    );
    test('offset shifts cues and write/parse round-trips', () {
      final r = Srt.parse(sample, durationMs: 60000, newId: _id, offsetMs: 500);
      expect(r.captions.first.startMs, 1500);
      final again = Srt.parse(
        Srt.write(r.captions),
        durationMs: 60000,
        newId: _id,
      );
      expect(
        again.captions.map((c) => [c.startMs, c.endMs, c.text]),
        r.captions.map((c) => [c.startMs, c.endMs, c.text]),
      );
    });
  });
}
