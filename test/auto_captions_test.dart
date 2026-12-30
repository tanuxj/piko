import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/auto_captions.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/transcript.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/auto_captions_sheet.dart';

import 'audio_test.dart' show withAudio;
import 'editing_panels_test.dart' show controller;
import 'transitions_test.dart' show transitionProject;

String _utterance(List<(String, double, double)> words) => jsonEncode({
  'result': [
    for (final (w, s, e) in words) {'word': w, 'start': s, 'end': e, 'conf': 1},
  ],
  'text': words.map((w) => w.$1).join(' '),
});

void main() {
  group('reading recogniser output', () {
    test('words get source times from the offset, in order', () {
      final words = parseSpeechResults([
        _utterance([('later', 2.0, 2.4)]),
        _utterance([('hello', .5, .9), ('there', 1.0, 1.3)]),
      ], offsetMs: 1000);
      expect(words, [
        const SpokenWord('hello', 1500, 1900),
        const SpokenWord('there', 2000, 2300),
        const SpokenWord('later', 3000, 3400),
      ]);
    });

    test('broken, empty and odd entries are skipped, not fatal', () {
      final words = parseSpeechResults([
        'not json',
        '{}',
        '{"text":""}',
        '{"result":[{"word":" ","start":0,"end":1},{"word":"ok","start":1}]}',
        '{"result":[{"word":"fine","start":1,"end":.5}]}',
        _utterance([('good', 0, .3)]),
      ]);
      expect(words, [const SpokenWord('good', 0, 300)]);
    });

    test('filler words are dropped, real words kept', () {
      final words = withoutFillers(const [
        SpokenWord('Um', 0, 100),
        SpokenWord('hello', 100, 200),
        SpokenWord('uh', 200, 300),
        SpokenWord('umbrella', 300, 400),
      ]);
      expect(words.map((w) => w.text), ['hello', 'umbrella']);
    });
  });

  group('caption lines', () {
    List<SpokenWord> run(List<(String, int, int)> w) => [
      for (final (t, s, e) in w) SpokenWord(t, s, e),
    ];

    test('a pause starts a new line, with a short tail, and the first letter is capital', () {
      final lines = groupWords(
        run([('hello', 0, 400), ('world', 450, 900), ('again', 2500, 3000)]),
      );
      expect(lines.map((l) => l.text), ['Hello world', 'Again']);
      expect(lines[0].startMs, 0);
      expect(lines[0].endMs, 1100, reason: 'last word + 200 ms tail');
      expect(lines[1].startMs, 2500);
    });

    test(
      'lines stay readable: character and time limits both break a line',
      () {
        final long = run([
          for (var i = 0; i < 12; i++) ('wordnumber$i', i * 300, i * 300 + 250),
        ]);
        final lines = groupWords(long);
        expect(lines.length, greaterThan(1));
        expect(lines.every((l) => l.text.length <= 34), isTrue);
        final slow = run([
          for (var i = 0; i < 8; i++) ('a', i * 900, i * 900 + 800),
        ]);
        final slowLines = groupWords(slow);
        expect(
          slowLines.every((l) => l.endMs - l.startMs <= 3500 + 200),
          isTrue,
        );
        expect(slowLines.length, greaterThan(1));
      },
    );

    test(
      'a line never runs into the next one and very short ones stay visible',
      () {
        final lines = groupWords(
          run([('ok', 0, 100), ('then', 900, 1000)]),
          pauseMs: 300,
        );
        expect(lines[0].endMs, lessThanOrEqualTo(lines[1].startMs));
        expect(lines[0].endMs - lines[0].startMs, 500);
      },
    );

    test('a line does not end on a little word like "a" or "the" when it breaks for length', () {
      final lines = groupWords(
        run([
          ('today', 0, 300),
          ('we', 300, 500),
          ('are', 500, 700),
          ('going', 700, 900),
          ('to', 900, 1000),
          ('build', 1000, 1300),
          ('a', 1300, 1400),
          ('mobile', 1400, 1700),
          ('video', 1700, 2000),
          ('editor', 2000, 2400),
        ]),
      );
      expect(lines.map((l) => l.text), [
        'Today we are going to build',
        'A mobile video editor',
      ]);
      // After a real pause the word stays where it was said.
      final paused = groupWords(
        run([('well', 0, 300), ('the', 300, 500), ('end', 1500, 1800)]),
      );
      expect(paused.map((l) => l.text), ['Well the', 'End']);
    });

    test('English "i" is fixed; other languages are left alone', () {
      final en = groupWords(
        run([('i', 0, 100), ("i'm", 100, 300), ('here', 300, 600)]),
      );
      expect(en.single.text, "I I'm here");
      final es = groupWords(
        run([('yo', 0, 300), ('i', 300, 500)]),
        language: 'es',
      );
      expect(es.single.text, 'Yo i');
    });

    test('languages written without spaces join words with none', () {
      final cn = groupWords(
        run([('你好', 0, 300), ('世界', 300, 700)]),
        language: 'cn',
      );
      expect(cn.single.text, '你好世界');
    });

    test('merging keeps time order and trims overlaps', () {
      final merged = mergeLines(const [
        CaptionLine('b', 1500, 3000),
        CaptionLine('a', 0, 2000),
        CaptionLine('swallowed', 500, 1900),
      ]);
      expect(merged.map((l) => (l.text, l.startMs, l.endMs)), [
        ('a', 0, 2000),
        ('b', 2000, 3000),
      ]);
    });
  });

  group('jobs and timeline mapping', () {
    test('every unmuted video clip is a job; muted clips and silent projects are not', () {
      final p = transitionProject();
      expect(captionJobs(p, {CaptionSource.video}).length, 3);
      final muted = p.copyWith(
        clips: [p.clips[0].copyWith(muted: true), ...p.clips.skip(1)],
      );
      expect(captionJobs(muted, {CaptionSource.video}).length, 2);
      expect(
        captionJobs(p.copyWith(originalAudioVolume: 0), {CaptionSource.video}),
        isEmpty,
      );
      expect(
        captionJobs(p, {CaptionSource.voice}).length,
        p.voiceClips.length,
        reason: 'this fixture has one voiceover',
      );
    });

    test('video words land where the clip sits on the timeline, including its speed', () {
      final p = transitionProject();
      final jobs = captionJobs(p, {CaptionSource.video});
      // Clip a: source 1000..4000 starts at 0.
      expect(jobs[0].startMs, 1000);
      expect(jobs[0].toTimelineMs(1500), 500);
      expect(
        jobs[0].toTimelineMs(0),
        0,
        reason: 'before the clip clamps to its start',
      );
      // Clip b: source 4000..7000 starts after the one second dissolve.
      expect(jobs[1].toTimelineMs(4500), p.startOf('b') + 500);
      final slow = p.copyWith(
        clips: [
          p.clips[0].copyWith(speed: ClipSpeed.half),
          ...p.clips.skip(1),
        ],
      );
      expect(
        captionJobs(slow, {CaptionSource.video})[0].toTimelineMs(1500),
        1000,
      );
    });

    test('music-lane sound maps by its start on the timeline', () {
      final p = withAudio();
      final jobs = captionJobs(p, {CaptionSource.audio});
      expect(jobs.length, 1);
      expect(jobs.single.startMs, 500);
      expect(jobs.single.toTimelineMs(1500), 2000 + 1000);
    });
  });

  group('generating', () {
    SpeechResult speech(
      List<(String, double, double)> words, {
      int offset = 0,
    }) => SpeechResult(offset, [_utterance(words)]);

    test(
      'lines come out on the project timeline, with progress, fillers gone',
      () async {
        final p = transitionProject();
        final progress = <double>[];
        final lines = await generateCaptionLines(
          captionJobs(p, {CaptionSource.video}),
          language: 'en-us',
          onProgress: progress.add,
          transcribe: (path, start, end, report) async {
            report(.5);
            report(1);
            if (start == 1000) {
              return speech([
                ('um', .0, .2),
                ('hello', .3, .8),
                ('world', .9, 1.4),
              ], offset: 1000);
            }
            return const SpeechResult(0, []);
          },
        );
        expect(lines.length, 1);
        expect(lines.single.text, 'Hello world');
        expect(lines.single.startMs, 300);
        expect(progress.last, 1);
        for (var i = 1; i < progress.length; i++) {
          expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
        }
      },
    );

    test(
      'words outside the part of the clip that is used are ignored',
      () async {
        final p = transitionProject();
        final lines = await generateCaptionLines(
          captionJobs(p, {CaptionSource.video}).take(1).toList(),
          language: 'en-us',
          transcribe: (path, start, end, report) async => speech([
            ('before', 0, .5),
            ('inside', 1.2, 1.6),
            ('after', 4.5, 5.0),
          ]),
        );
        expect(lines.map((l) => l.text), ['Inside']);
      },
    );

    test('cancelling stops before the next clip', () async {
      final p = transitionProject();
      var calls = 0;
      var stop = false;
      await expectLater(
        generateCaptionLines(
          captionJobs(p, {CaptionSource.video}),
          language: 'en-us',
          cancelled: () => stop,
          transcribe: (a, b, c, d) async {
            calls++;
            stop = true;
            return const SpeechResult(0, []);
          },
        ),
        throwsA(isA<CaptionRunCancelled>()),
      );
      expect(calls, 1);
    });

    test('a track built from lines replaces, or only fills the gaps', () {
      var n = 0;
      String id() => 'n${n++}';
      final base = captionTrackFromLines(
        CaptionTrack(),
        const [CaptionLine('mine', 1000, 2000)],
        10000,
        id,
        replace: true,
      );
      final lines = const [
        CaptionLine('a', 0, 1500),
        CaptionLine('b', 1200, 1800),
        CaptionLine('c', 2500, 3000),
        CaptionLine('past the end', 9900, 12000),
        CaptionLine('gone', 11000, 12000),
      ];
      final filled = captionTrackFromLines(
        base,
        lines,
        10000,
        id,
        replace: false,
      );
      expect(filled.captions.map((c) => c.text), [
        'a',
        'mine',
        'c',
        'past the end',
      ]);
      expect(
        filled.captions.first.endMs,
        1000,
        reason: 'trimmed to the existing caption',
      );
      expect(filled.captions.last.endMs, 10000);
      final replaced = captionTrackFromLines(
        base,
        lines,
        10000,
        id,
        replace: true,
      );
      expect(replaced.captions.map((c) => c.text), [
        'a',
        'b',
        'c',
        'past the end',
      ]);
    });
  });

  test('adding generated captions is one undo step', () async {
    final editor = await controller(null);
    final end = editor.project.durationMs;
    final n = editor.addGeneratedCaptions(const [
      CaptionLine('one', 0, 1000),
      CaptionLine('two', 1000, 2000),
    ], replace: true);
    expect(n, 2);
    expect(editor.project.captions.captions.length, 2);
    expect(end, greaterThan(2000));
    editor.undo();
    expect(editor.project.captions.isEmpty, isTrue);
  });

  group('the sheet', () {
    testWidgets('download, generate, captions land and the sheet closes', (
      tester,
    ) async {
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final engine = _FakeEngine();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) =>
                      AutoCaptionsSheet(editor: editor, engine: engine),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Auto captions'), findsOneWidget);
      FilledButton generate() =>
          tester.widget<FilledButton>(find.byKey(const Key('speech-generate')));
      expect(generate().onPressed, isNull, reason: 'no language pack yet');

      await tester.tap(find.byKey(const Key('speech-download')));
      await tester.pumpAndSettle();
      expect(engine.downloaded, ['en-us']);
      expect(generate().onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('speech-generate')));
      await tester.pumpAndSettle();
      expect(editor.project.captions.captions, isNotEmpty);
      expect(editor.project.captions.captions.first.text, 'Hello world');
      expect(find.text('Auto captions'), findsNothing, reason: 'sheet closed');
      editor.undo();
      expect(editor.project.captions.isEmpty, isTrue);
    });

    testWidgets('a recogniser error is shown and nothing is added', (
      tester,
    ) async {
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final engine = _FakeEngine(installed: true, fail: true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AutoCaptionsSheet(editor: editor, engine: engine),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('speech-generate')));
      await tester.pumpAndSettle();
      expect(find.textContaining('model exploded'), findsOneWidget);
      expect(editor.project.captions.isEmpty, isTrue);
    });
  });
}

class _FakeEngine implements SpeechEngine {
  _FakeEngine({this.installed = false, this.fail = false});
  bool installed;
  final bool fail;
  final downloaded = <String>[];

  @override
  Future<List<SpeechModelInfo>> models() async => [
    SpeechModelInfo(
      id: 'en-us',
      label: 'English (US)',
      bytes: 41205931,
      installed: installed,
    ),
    const SpeechModelInfo(
      id: 'hi',
      label: 'Hindi',
      bytes: 44458845,
      installed: false,
    ),
  ];

  @override
  Future<void> download(String id, void Function(double) onProgress) async {
    onProgress(.5);
    downloaded.add(id);
    installed = true;
  }

  @override
  Future<SpeechResult> transcribe(
    String languageId,
    String path,
    int startMs,
    int endMs,
    void Function(double) onProgress,
  ) async {
    if (fail) throw Exception('model exploded');
    onProgress(1);
    return SpeechResult(startMs, [
      _utterance([('hello', .1, .5), ('world', .6, 1.0)]),
    ]);
  }

  @override
  Future<void> cancel() async {}
}
