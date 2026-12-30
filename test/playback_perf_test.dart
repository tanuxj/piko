import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/export_options.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;
import 'support/timeline_host.dart';

MediaAsset _video(String id) => MediaAsset(
  id: id,
  name: '$id.mp4',
  path: '/owned/$id.mp4',
  durationMs: 8000,
  width: 1920,
  height: 1080,
);

MediaAsset _sound(String id) => MediaAsset(
  id: id,
  name: '$id.m4a',
  path: '/owned/$id.m4a',
  durationMs: 8000,
  width: 0,
  height: 0,
  kind: MediaKind.audio,
);

/// A busy project: 4 overlay tracks of 4 layers each and 3 + 3 sound rows.
PikoProject busy() {
  final base = fixtureProject();
  return base.copyWith(
    assets: [
      ...base.assets,
      for (var i = 0; i < 16; i++) _video('v$i'),
      for (var i = 0; i < 6; i++) _sound('s$i'),
    ],
    overlays: [
      for (var i = 0; i < 16; i++)
        VideoOverlay(
          id: 'o$i',
          assetId: 'v$i',
          sourceInMs: 0,
          sourceOutMs: 1800,
          startMs: (i % 4) * 2000,
          track: i ~/ 4,
          width: .3,
        ),
    ],
    audioClips: [
      for (var i = 0; i < 3; i++)
        AudioClip(
          id: 'm$i',
          assetId: 's$i',
          sourceInMs: 0,
          sourceOutMs: 7000,
          startMs: 0,
          track: i,
        ),
    ],
    voiceClips: [
      for (var i = 0; i < 3; i++)
        AudioClip(
          id: 'p$i',
          assetId: 's${i + 3}',
          sourceInMs: 0,
          sourceOutMs: 7000,
          startMs: 0,
          track: i,
        ),
    ],
  );
}

void main() {
  devicePolicy();
  testWidgets('a playing playhead moves without rebuilding the tracks', (
    tester,
  ) async {
    final position = ValueNotifier<int>(0);
    var builds = 0;
    final project = busy();
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          builds++;
          return timelineHost(project, position: position);
        },
      ),
    );
    final before = builds;
    double leftOf() =>
        tester.getTopLeft(find.byKey(const ValueKey('playhead')).last).dx;
    final start = leftOf();
    for (var ms = 0; ms <= 4000; ms += 150) {
      position.value = ms;
      await tester.pump();
    }
    expect(builds, before, reason: 'ticks must not rebuild the host');
    expect(leftOf(), greaterThan(start + 100));
  });

  testWidgets(
    'a tick costs far less through the notifier than through a rebuild',
    (tester) async {
      final project = busy();

      // Old path: the whole timeline is rebuilt with each new position.
      await tester.pumpWidget(timelineHost(project, positionMs: 0));
      final rebuild = Stopwatch()..start();
      for (var i = 1; i <= 80; i++) {
        await tester.pumpWidget(timelineHost(project, positionMs: i * 150));
      }
      rebuild.stop();

      // New path: the playhead listens to a notifier.
      final position = ValueNotifier<int>(0);
      await tester.pumpWidget(timelineHost(project, position: position));
      final live = Stopwatch()..start();
      for (var i = 1; i <= 80; i++) {
        position.value = i * 150;
        await tester.pump();
      }
      live.stop();

      // ignore: avoid_print
      print(
        '80 playback ticks: rebuild ${rebuild.elapsedMilliseconds} ms, notifier ${live.elapsedMilliseconds} ms',
      );
      expect(
        live.elapsedMicroseconds,
        lessThan(rebuild.elapsedMicroseconds * 0.6),
      );
    },
  );
}

void devicePolicy() {
  group('preview quality follows the phone and the project', () {
    test('peak video layers counts only layers that play together', () {
      final p =
          busy(); // 4 tracks, each with layers at 0, 2000, 4000, 6000 (1.8 s)
      expect(p.peakVideoLayers, 5);
      expect(fixtureProject().peakVideoLayers, 1);
    });

    test(
      'a strong phone keeps the clear preview unless the project is heavy',
      () {
        const strong = DeviceProfile();
        expect(strong.previewFor(1), PreviewQuality.clear);
        expect(strong.previewFor(3), PreviewQuality.clear);
        expect(strong.previewFor(4), PreviewQuality.fast);
      },
    );

    test(
      'a modest phone drops to the fast preview as soon as videos stack',
      () {
        const modest = DeviceProfile(memoryClassMb: 128, cores: 4);
        expect(modest.previewFor(1), PreviewQuality.clear);
        expect(modest.previewFor(2), PreviewQuality.fast);
        expect(
          const DeviceProfile(lowRam: true).previewFor(1),
          PreviewQuality.fast,
        );
      },
    );
  });
}
