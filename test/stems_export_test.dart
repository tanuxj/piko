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
  double clipVolume = 1,
  bool muted = false,
  bool music = false,
  double musicVolume = .7,
  bool voice = false,
  double layerVolume = 0,
  MediaKind clipKind = MediaKind.video,
}) {
  final now = DateTime(2026);
  return PikoProject(
    id: 'p',
    name: 'P',
    frame: ProjectFrame.landscape,
    createdAt: now,
    updatedAt: now,
    assets: [
      _asset('a', clipKind),
      _asset('m', MediaKind.audio),
      _asset('v', MediaKind.audio),
      _asset('o', MediaKind.video),
    ],
    clips: [
      TimelineClip(
        id: 'c',
        assetId: 'a',
        sourceInMs: 0,
        sourceOutMs: 4000,
        muted: muted,
      ),
    ],
    originalAudioVolume: clipVolume,
    audioClips: [
      if (music)
        AudioClip(
          id: 's',
          assetId: 'm',
          sourceInMs: 0,
          sourceOutMs: 4000,
          volume: musicVolume,
        ),
    ],
    voiceClips: [
      if (voice)
        const AudioClip(
          id: 'vo',
          assetId: 'v',
          sourceInMs: 0,
          sourceOutMs: 2000,
        ),
    ],
    overlays: [
      if (layerVolume > 0)
        VideoOverlay(
          assetId: 'o',
          sourceInMs: 0,
          sourceOutMs: 2000,
          x: .1,
          y: 0,
          width: .2,
          volume: layerVolume,
        ),
    ],
  );
}

Future<ExportOptions?> _openSheet(
  WidgetTester tester,
  PikoProject project,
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
                    project: project,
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
  await tester.tap(find.text('Audio only'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  group('stemsWithSound', () {
    test('lists each group that makes a sound, in order', () {
      expect(
        stemsWithSound(_project(music: true, voice: true, layerVolume: .5)),
        AudioStem.values,
      );
      expect(stemsWithSound(_project()), [AudioStem.clips]);
      expect(stemsWithSound(_project(music: true)), [
        AudioStem.clips,
        AudioStem.music,
      ]);
    });

    test('silent groups are left out', () {
      expect(stemsWithSound(_project(clipVolume: 0, music: true)), [
        AudioStem.music,
      ]);
      expect(stemsWithSound(_project(muted: true, voice: true)), [
        AudioStem.voice,
      ]);
      expect(stemsWithSound(_project(clipKind: MediaKind.image, music: true)), [
        AudioStem.music,
      ], reason: 'a photo has no sound');
      expect(stemsWithSound(_project(music: true, musicVolume: 0)), [
        AudioStem.clips,
      ]);
    });
  });

  group('options', () {
    test('the stem goes to the native side only for a sound export', () {
      const one = ExportOptions(audioOnly: true, stems: true);
      expect(one.toJson().containsKey('stem'), isFalse);
      expect(one.copyWith(stem: AudioStem.music).toJson()['stem'], 'music');
      one.copyWith(stem: AudioStem.voice).validate();
    });

    test('turning audio only off drops stems', () {
      const on = ExportOptions(
        audioOnly: true,
        stems: true,
        stem: AudioStem.music,
      );
      final video = on.copyWith(audioOnly: false);
      expect(video.stems, isFalse);
      expect(video.stem, isNull);
      video.validate();
    });

    test('stems need audio only', () {
      expect(
        () => const ExportOptions(stems: true).validate(),
        throwsFormatException,
      );
      expect(
        () => const ExportOptions(stem: AudioStem.clips).validate(),
        throwsFormatException,
      );
    });
  });

  group('export sheet', () {
    testWidgets('choose Stems and get them back', (tester) async {
      ExportOptions? result;
      final project = _project(music: true, voice: true);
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
                        project: project,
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
      expect(
        find.byKey(const ValueKey('export-stems')),
        findsNothing,
        reason: 'stems are a sound-only choice',
      );
      await tester.tap(find.text('Audio only'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('export-stems')));
      await tester.tap(find.byKey(const ValueKey('export-stems')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('One file each for clip sound, music, voice'),
        findsOneWidget,
      );
      expect(find.textContaining('MB each'), findsOneWidget);
      await tester.ensureVisible(find.text('Export 3 stems'));
      await tester.tap(find.text('Export 3 stems'));
      await tester.pumpAndSettle();
      expect(result?.audioOnly, isTrue);
      expect(result?.stems, isTrue);
      expect(result?.stem, isNull);
    });

    testWidgets('one group of sound offers no stems', (tester) async {
      await _openSheet(tester, _project());
      expect(find.byKey(const ValueKey('export-stems')), findsNothing);
      expect(find.text('Export audio'), findsOneWidget);
    });

    testWidgets('switching back to video drops stems', (tester) async {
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
                        project: _project(music: true),
                        initial: const ExportOptions(
                          audioOnly: true,
                          stems: true,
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
      await tester.tap(find.text('Video'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Export video'));
      await tester.tap(find.text('Export video'));
      await tester.pumpAndSettle();
      expect(result?.audioOnly, isFalse);
      expect(result?.stems, isFalse);
    });
  });
}
