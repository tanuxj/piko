import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/export_options.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/export_sheet.dart';

MediaAsset _asset(String id, MediaKind kind) => MediaAsset(
  id: id,
  name: id,
  path: '$id.mp4',
  durationMs: 4000,
  width: 1080,
  height: 1920,
  kind: kind,
);

PikoProject _project({
  MediaKind kind = MediaKind.video,
  double volume = 1,
  bool music = false,
}) {
  final now = DateTime(2026);
  final assets = [_asset('a', kind), if (music) _asset('m', MediaKind.audio)];
  return PikoProject(
    id: 'p',
    name: 'P',
    frame: ProjectFrame.landscape,
    createdAt: now,
    updatedAt: now,
    assets: assets,
    clips: [
      TimelineClip(id: 'c', assetId: 'a', sourceInMs: 0, sourceOutMs: 4000),
    ],
    originalAudioVolume: volume,
    audioClips: [
      if (music)
        AudioClip(id: 's', assetId: 'm', sourceInMs: 0, sourceOutMs: 4000),
    ],
  );
}

void main() {
  rangeAndFormatTests();
  test('audioOnly is written to the payload only when on', () {
    expect(const ExportOptions().toJson().containsKey('audioOnly'), isFalse);
    expect(const ExportOptions(audioOnly: true).toJson()['audioOnly'], isTrue);
    expect(const ExportOptions().copyWith(audioOnly: true).audioOnly, isTrue);
    expect(
      const ExportOptions(audioOnly: true)
          .copyWith(codec: ExportCodec.h265)
          .audioOnly,
      isTrue,
    );
  });

  test('an audio estimate ignores the video bitrate', () {
    const video = ExportOptions();
    const audio = ExportOptions(audioOnly: true);
    final v = video.estimatedMegabytes(ProjectFrame.landscape, 10000);
    final a = audio.estimatedMegabytes(ProjectFrame.landscape, 10000);
    expect(a, lessThan(v / 10));
    expect(a, closeTo(.16, .01));
  });

  test('projectHasSound sees clips with sound, music and silence', () {
    expect(projectHasSound(_project()), isTrue);
    expect(projectHasSound(_project(volume: 0)), isFalse);
    expect(projectHasSound(_project(volume: 0, music: true)), isTrue);
    expect(projectHasSound(_project(kind: MediaKind.image)), isFalse);
  });

  testWidgets('the sheet offers audio only and returns it', (tester) async {
    ExportOptions? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showModalBottomSheet<ExportOptions>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => ExportSheet(
                      project: _project(),
                      initial: const ExportOptions(),
                    ),
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Resolution'), findsOneWidget);
    await tester.tap(find.text('Audio only'));
    await tester.pumpAndSettle();
    expect(find.text('Resolution'), findsNothing);
    expect(find.textContaining('Music/Piko'), findsOneWidget);
    await tester.ensureVisible(find.text('Export audio'));
    await tester.tap(find.text('Export audio'));
    await tester.pumpAndSettle();
    expect(result?.audioOnly, isTrue);
  });

  testWidgets('audio only is disabled when nothing makes sound', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportSheet(
            project: _project(volume: 0),
            initial: const ExportOptions(audioOnly: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Audio only'),
    );
    expect(chip.onSelected, isNull);
    expect(
      find.text('Export video'),
      findsOneWidget,
      reason: 'a stale audio-only choice falls back to video',
    );
  });
}

void rangeAndFormatTests() {
  group('range and audio format', () {
    test('json carries a range and a non-default format only when used', () {
      expect(
        const ExportOptions().toJson().keys,
        isNot(contains('rangeStartMs')),
      );
      final o = const ExportOptions(
        audioOnly: true,
        audioFormat: AudioFormat.wav,
        rangeStartMs: 1000,
        rangeEndMs: 4000,
      ).toJson();
      expect(o['audioFormat'], 'wav');
      expect(o['rangeStartMs'], 1000);
      expect(o['rangeEndMs'], 4000);
      expect(
        const ExportOptions(audioOnly: true)
            .toJson()
            .containsKey('audioFormat'),
        isFalse,
      );
    });

    test(
      'validate rejects half-open, tiny, negative and past-the-end ranges',
      () {
        for (final o in [
          const ExportOptions(rangeStartMs: 1000),
          const ExportOptions(rangeStartMs: 1000, rangeEndMs: 1200),
          const ExportOptions(rangeStartMs: -1, rangeEndMs: 2000),
          const ExportOptions(rangeStartMs: 0, rangeEndMs: 9000),
        ]) {
          expect(
            () => o.validate(projectDurationMs: 8000),
            throwsFormatException,
          );
        }
        const ExportOptions(
          rangeStartMs: 0,
          rangeEndMs: 8000,
        ).validate(projectDurationMs: 8000);
      },
    );

    test('a range shortens the size estimate and wholeProject clears it', () {
      const full = ExportOptions();
      const part = ExportOptions(rangeStartMs: 0, rangeEndMs: 2000);
      expect(
        part.estimatedMegabytes(ProjectFrame.landscape, 8000),
        closeTo(full.estimatedMegabytes(ProjectFrame.landscape, 8000) / 4, .01),
      );
      expect(part.copyWith(wholeProject: true).hasRange, isFalse);
      expect(part.copyWith(codec: ExportCodec.h265).hasRange, isTrue);
    });

    test('a WAV estimate is uncompressed', () {
      const wav = ExportOptions(audioOnly: true, audioFormat: AudioFormat.wav);
      expect(
        wav.estimatedMegabytes(ProjectFrame.landscape, 10000),
        closeTo(1.76, .01),
      );
    });

    testWidgets('the sheet returns a chosen range and format', (tester) async {
      ExportOptions? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showModalBottomSheet<ExportOptions>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => ExportSheet(
                        project: _project(),
                        initial: const ExportOptions(),
                      ),
                    ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Part of it'));
      await tester.tap(find.text('Part of it'));
      await tester.pumpAndSettle();
      expect(find.byType(RangeSlider), findsOneWidget);
      await tester.drag(find.byType(RangeSlider), const Offset(120, 0));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Audio only'));
      await tester.tap(find.text('Audio only'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('WAV'));
      await tester.tap(find.text('WAV'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Export audio'));
      await tester.tap(find.text('Export audio'));
      await tester.pumpAndSettle();
      expect(result!.hasRange, isTrue);
      expect(result!.audioFormat, AudioFormat.wav);
      expect(
        result!.rangeEndMs! - result!.rangeStartMs!,
        greaterThanOrEqualTo(minExportRangeMs),
      );
    });

    testWidgets('picking a quality preset keeps the chosen range', (
      tester,
    ) async {
      ExportOptions? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showModalBottomSheet<ExportOptions>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => ExportSheet(
                        project: _project(),
                        initial: const ExportOptions(
                          rangeStartMs: 1000,
                          rangeEndMs: 3000,
                        ),
                      ),
                    ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Smaller file'));
      await tester.tap(find.text('Smaller file'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Export video'));
      await tester.tap(find.text('Export video'));
      await tester.pumpAndSettle();
      expect(result!.quality, ExportQuality.smaller);
      expect(result!.rangeStartMs, 1000);
      expect(result!.rangeEndMs, 3000);
    });
  });
}
