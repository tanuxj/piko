import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/audio_edit.dart';
import 'package:piko/media/waveforms.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/audio_waveform.dart';
import 'package:piko/ui/timeline.dart';

import 'support/timeline_host.dart';

import 'audio_test.dart' show withAudio;

PikoProject trimProject() {
  final p = withAudio();
  return p.copyWith(
    audioClips: [
      p.audio!.copyWith(
        id: 'target',
        sourceInMs: 1000,
        sourceOutMs: 4000,
        startMs: 2000,
      ),
    ],
    voiceClips: [
      p.audio!.copyWith(
        id: 'other',
        sourceInMs: 0,
        sourceOutMs: 1000,
        startMs: 6000,
      ),
    ],
  );
}

WaveformData peaks() =>
    WaveformData(durationUs: 40000, binUs: 10000, peaks: [0, .5, 1, .25]);
AudioEditDraft drag(
  PikoProject p,
  AudioDrag side,
  double delta, {
  bool snap = false,
  int playhead = 4000,
  double tolerance = 150,
}) => editAudio(
  project: p,
  clip: p.audio!,
  voice: false,
  drag: side,
  deltaMs: delta,
  playheadMs: playhead,
  snapping: snap,
  toleranceMs: tolerance,
);

Widget timeline(
  PikoProject p, {
  required void Function(bool, AudioClip) trim,
  void Function(bool, String, int)? move,
  bool enabled = true,
  int playhead = 4000,
  bool snapping = true,
  double scale = 55,
}) => timelineHost(
  p,
  positionMs: playhead,
  selection: TimelineSelection.sound,
  selectedId: p.audio?.id,
  enabled: enabled,
  snapping: snapping,
  initialScale: scale,
  onMoveAudio: move,
  onTrimAudio: trim,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piko/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('waveform projection pools every intersecting source bin and keeps data immutable', () {
    final data = peaks();
    expect(data.peakBetween(0, 10000), 0);
    expect(data.peakBetween(10000, 20000), .5);
    expect(data.peakBetween(19000, 31000), 1);
    expect(data.peakBetween(30000, 80000), .25);
    expect(data.peakBetween(-1000, 0), 0);
    expect(data.peakBetween(40000, 50000), 0);
    expect(() => data.peaks[0] = 1, throwsUnsupportedError);
    expect(data.maximum, 1);
  });
  test('malformed waveform responses never reach a painter', () {
    expect(
      () => WaveformData(durationUs: 10000, binUs: 10000, peaks: [double.nan]),
      throwsFormatException,
    );
    expect(
      () => WaveformData(durationUs: 20000, binUs: 10000, peaks: [.5]),
      throwsFormatException,
    );
    expect(
      () => WaveformData(durationUs: 10000, binUs: 0, peaks: [.5]),
      throwsFormatException,
    );
    final data = peaks();
    final same = AudioWaveformPainter(data, 0, 10, Colors.green);
    expect(
      same.shouldRepaint(AudioWaveformPainter(data, 0, 10, Colors.green)),
      false,
    );
    expect(
      same.shouldRepaint(AudioWaveformPainter(data, 10, 10, Colors.green)),
      true,
    );
  });
  test('a zoomed long waveform paints only the visible bars', () {
    final canvas = _CountingCanvas();
    AudioWaveformPainter(
      peaks(),
      0,
      40,
      Colors.green,
      visibleFrom: 50000,
      visibleTo: 50300,
    ).paint(canvas, const Size(100000, 24));
    expect(canvas.rectangles.length, inInclusiveRange(99, 104));
    expect(canvas.rectangles.first.left, greaterThanOrEqualTo(49997));
    expect(canvas.rectangles.last.right, lessThanOrEqualTo(50303));
  });
  testWidgets(
    'play and pause retain command order while the waveform decoder drains',
    (tester) async {
      final release = Completer<void>(), calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'cancelWaveforms') await release.future;
        return null;
      });
      final media = NativeMedia();
      final play = media.play(), pause = media.pause();
      await tester.pump();
      expect(calls, ['cancelWaveforms']);
      release.complete();
      await tester.pump();
      await Future.wait([play, pause]);
      expect(calls, ['cancelWaveforms', 'play', 'pause']);
    },
  );
  testWidgets(
    'scrub completion cannot overtake its paused begin or final seek',
    (tester) async {
      final release = Completer<void>(), calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'cancelWaveforms') await release.future;
        return null;
      });
      final media = NativeMedia();
      final begin = media.beginScrub(),
          seek = media.seek(1200),
          end = media.endScrub(2400);
      await tester.pump();
      expect(calls, ['cancelWaveforms']);
      release.complete();
      await tester.pump();
      await Future.wait([begin, seek, end]);
      expect(calls, ['cancelWaveforms', 'beginScrub', 'seek', 'endScrub']);
    },
  );
  testWidgets(
    'retired loads are skipped and a new seek follows the active load',
    (tester) async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      final media = NativeMedia(), project = trimProject();
      final old = media.load(project, 11),
          latest = media.load(project, 22),
          seek = media.seek(1800);
      await tester.pump();
      await Future.wait([old, latest, seek]);
      expect(calls.map((c) => c.method), ['cancelWaveforms', 'load', 'seek']);
      expect((calls[1].arguments as Map)['positionMs'], 22);
    },
  );
  testWidgets(
    'export cancellation during waveform release prevents encoding from starting',
    (tester) async {
      final release = Completer<void>(), calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'cancelWaveforms') await release.future;
        return null;
      });
      final media = NativeMedia();
      final output = media.export(trimProject());
      final failure = expectLater(
        output,
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'CANCELLED'),
        ),
      );
      await tester.pump();
      await media.cancelExport();
      release.complete();
      await tester.pump();
      await failure;
      await media.pause();
      expect(calls, ['cancelWaveforms', 'cancelExport', 'pause']);
    },
  );
  testWidgets(
    'an active export can be cancelled without waiting behind its own result',
    (tester) async {
      final encoded = Completer<Map<String, dynamic>>(), calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'export') return encoded.future;
        if (call.method == 'cancelExport') {
          encoded.completeError(PlatformException(code: 'CANCELLED'));
        }
        return null;
      });
      final media = NativeMedia();
      final output = media.export(trimProject());
      final failure = expectLater(output, throwsA(isA<PlatformException>()));
      await tester.pump();
      expect(calls, ['cancelWaveforms', 'export']);
      await media.cancelExport();
      await tester.pump();
      await failure;
      await media.pause();
      expect(calls.last, 'pause');
    },
  );
  testWidgets(
    'shared placements request one source and queued requests remain sequential',
    (tester) async {
      final p = trimProject(),
          first = Completer<WaveformData>(),
          second = Completer<WaveformData>();
      final asset = p.soundAsset(p.audio!);
      final another = MediaAsset(
        id: 'another',
        name: 'second',
        path: '/owned/second.wav',
        durationMs: 1000,
        width: 0,
        height: 0,
        kind: MediaKind.audio,
      );
      final calls = <String>[];
      final store = WaveformStore((a) {
        calls.add(a.id);
        return calls.length == 1 ? first.future : second.future;
      }, () async {});
      store.synchronize([asset, asset, another], enabled: true);
      await tester.pump();
      expect(calls, [asset.id]);
      store.synchronize([asset, another], enabled: true);
      await tester.pump();
      expect(calls.length, 1);
      first.complete(peaks());
      await tester.pump();
      expect(calls, [asset.id, 'another']);
      second.complete(peaks());
      await tester.pump();
      expect(store.entries[asset.id]!.data, isNotNull);
      store.synchronize([asset, another], enabled: true);
      await tester.pump();
      expect(calls.length, 2);
      store.dispose();
    },
  );
  testWidgets(
    'paused and cancelled waveform work resumes without a permanent failure',
    (tester) async {
      final asset = trimProject().soundAsset(trimProject().audio!);
      final pending = Completer<WaveformData>();
      var calls = 0;
      final store = WaveformStore((_) {
        calls++;
        return calls == 1 ? pending.future : Future.value(peaks());
      }, () async {});
      store.synchronize([asset], enabled: false);
      await tester.pump();
      expect(calls, 0);
      store.synchronize([asset], enabled: true);
      await tester.pump();
      expect(calls, 1);
      store.pause();
      pending.completeError(PlatformException(code: 'WAVEFORM_CANCELLED'));
      await tester.pump();
      expect(store.entries.containsKey(asset.id), false);
      store.synchronize([asset], enabled: true);
      await tester.pump();
      expect(calls, 2);
      expect(store.entries[asset.id]!.data, isNotNull);
      store.dispose();
    },
  );
  testWidgets('waveform failure stays editable and retry does not loop', (
    tester,
  ) async {
    final p = trimProject(), asset = p.soundAsset(p.audio!);
    var calls = 0;
    final store = WaveformStore((_) async {
      calls++;
      if (calls == 1) throw StateError('unsupported');
      return peaks();
    }, () async {});
    store.synchronize([asset], enabled: true);
    await tester.pump();
    expect(store.entries[asset.id]!.unavailable, true);
    store.synchronize([asset], enabled: true);
    await tester.pump();
    expect(calls, 1);
    store.retry();
    await tester.pump();
    expect(calls, 2);
    expect(store.entries[asset.id]!.data, isNotNull);
    store.dispose();
  });
  test(
    'left trim preserves the source-to-timeline offset and fixed right edge',
    () {
      final p = trimProject();
      final next = drag(p, AudioDrag.start, 500).clip;
      expect(
        [next.startMs, next.sourceInMs, next.sourceOutMs],
        [2500, 1500, 4000],
      );
      expect(next.startMs + next.durationMs, 5000);
      expect(drag(p, AudioDrag.start, -9000).clip.sourceInMs, 0);
      expect(drag(p, AudioDrag.start, 9000).clip.durationMs, 100);
      expect(identical(drag(p, AudioDrag.start, 0).clip, p.audio), true);
    },
  );
  test('right trim can extend to remaining source, video bounds and a minimum duration', () {
    final p = trimProject();
    expect(drag(p, AudioDrag.end, 1000).clip.sourceOutMs, 5000);
    expect(drag(p, AudioDrag.end, 9000).clip.sourceOutMs, 7000);
    expect(drag(p, AudioDrag.end, -9000).clip.durationMs, 100);
    final long = p.copyWith(audio: p.audio!.copyWith(sourceOutMs: 12000));
    expect(identical(drag(long, AudioDrag.end, 0).clip, long.audio), true);
    expect(drag(long, AudioDrag.end, -1000).clip.sourceOutMs, 6000);
  });
  test('snapping chooses the nearest valid playhead or other edge and can be disabled', () {
    final p = trimProject();
    final end = drag(p, AudioDrag.end, 900, snap: true, playhead: 0);
    expect(end.clip.sourceOutMs, 5000);
    expect(end.snap!.positionMs, 6000);
    final left = drag(p, AudioDrag.start, -900, snap: true, playhead: 1000);
    expect(left.clip.startMs, 1000);
    expect(left.snap!.label, 'playhead');
    final move = drag(p, AudioDrag.move, 900, snap: true, playhead: 0);
    expect(move.clip.startMs, 3000);
    expect(move.snap!.positionMs, 6000);
    expect(drag(p, AudioDrag.move, 900, snap: false).clip.startMs, 2900);
    final tie = drag(p, AudioDrag.move, 1900, snap: true, playhead: 4000);
    expect(tie.clip.startMs, 4000);
    expect(tie.snap!.label, 'playhead');
    expect(drag(p, AudioDrag.move, 823.4, snap: false).clip.startMs, 2823);
  });
  test('many free drags never escape source or timeline constraints', () {
    final p = trimProject(), r = Random(91);
    for (var i = 0; i < 150; i++) {
      for (final side in AudioDrag.values) {
        final clip = drag(p, side, r.nextDouble() * 30000 - 15000).clip;
        expect(clip.sourceInMs, greaterThanOrEqualTo(0));
        expect(clip.sourceOutMs, lessThanOrEqualTo(12000));
        expect(clip.durationMs, greaterThanOrEqualTo(100));
        expect(clip.startMs, inInclusiveRange(0, 7900));
        if (side == AudioDrag.start) {
          expect(clip.startMs + clip.durationMs, 5000);
        }
      }
    }
  });
  testWidgets(
    'edge dragging stages one source edit until release and keeps the row steady',
    (tester) async {
      final p = trimProject();
      final edits = <AudioClip>[];
      await tester.pumpWidget(timeline(p, trim: (_, c) => edits.add(c)));
      final handle = find.byKey(const ValueKey('trim-start-music-target'));
      final before = tester
          .getTopLeft(find.byKey(const ValueKey('sound-tile-music-target')))
          .dy;
      final pointer = await tester.startGesture(tester.getCenter(handle));
      await pointer.moveBy(const Offset(55, 0));
      await tester.pump();
      expect(edits, isEmpty);
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('sound-tile-music-target')))
            .dy,
        before,
      );
      final waveform = tester.widget<AudioWaveform>(
        find.descendant(
          of: find.byKey(const ValueKey('sound-tile-music-target')),
          matching: find.byType(AudioWaveform),
        ),
      );
      expect(waveform.sourceInMs, 2000);
      await pointer.up();
      await tester.pump();
      expect(edits.length, 1);
      expect(
        [
          edits.single.startMs,
          edits.single.sourceInMs,
          edits.single.sourceOutMs,
        ],
        [3000, 2000, 4000],
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('a handle remains active while shrinking to a very short clip', (
    tester,
  ) async {
    final edits = <AudioClip>[];
    await tester.pumpWidget(
      timeline(trimProject(), trim: (_, c) => edits.add(c)),
    );
    final pointer = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('trim-end-music-target'))),
    );
    await pointer.moveBy(const Offset(-220, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('trim-end-music-target')), findsOneWidget);
    await pointer.up();
    await tester.pump();
    expect(edits.single.durationMs, 100);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'cancel and project replacement discard drafts without a commit',
    (tester) async {
      var p = trimProject();
      var commits = 0;
      late StateSetter rebuild;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return timeline(p, trim: (_, _) => commits++);
          },
        ),
      );
      var pointer = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('trim-end-music-target'))),
      );
      await pointer.moveBy(const Offset(30, 0));
      await tester.pump();
      await pointer.cancel();
      await tester.pump();
      expect(commits, 0);
      pointer = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('trim-end-music-target'))),
      );
      await pointer.moveBy(const Offset(30, 0));
      await tester.pump();
      rebuild(() => p = p.copyWith(name: 'Changed elsewhere'));
      await tester.pump();
      await pointer.up();
      await tester.pump();
      expect(commits, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'snap off preserves millisecond trims and zoom exposes short clip handles',
    (tester) async {
      AudioClip? result;
      await tester.pumpWidget(
        timeline(
          trimProject(),
          trim: (_, c) => result = c,
          playhead: 5800,
          snapping: false,
        ),
      );
      final pointer = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('trim-end-music-target'))),
      );
      await pointer.moveBy(const Offset(43.9, 0));
      await tester.pump();
      await pointer.up();
      await tester.pump();
      expect(result!.sourceOutMs, 4798);
      final p = trimProject();
      final short = p.copyWith(audio: p.audio!.copyWith(sourceOutMs: 2000));
      await tester.pumpWidget(timeline(short, trim: (_, _) {}, scale: 55));
      expect(
        find.byKey(const ValueKey('trim-start-music-target')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(timeline(short, trim: (_, _) {}, scale: 130));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('trim-start-music-target')),
        findsOneWidget,
      );
    },
  );
}

class _CountingCanvas extends Fake implements Canvas {
  final rectangles = <Rect>[];
  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {}
  @override
  void drawRRect(RRect rect, Paint paint) {
    rectangles.add(rect.outerRect);
  }
}
