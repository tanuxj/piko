import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';

import 'support/timeline_host.dart';
import 'video_placement_test.dart' show placementProject, moved;

PikoProject soundProject() {
  final p = placementProject();
  return p.copyWith(
    assets: [
      ...p.assets,
      const MediaAsset(
        id: 'sound',
        name: 'sound.wav',
        path: '/owned/sound.wav',
        durationMs: 5000,
        width: 0,
        height: 0,
        kind: MediaKind.audio,
      ),
    ],
    audioClips: const [
      AudioClip(
        id: 'music',
        assetId: 'sound',
        sourceInMs: 0,
        sourceOutMs: 1000,
        startMs: 1000,
      ),
    ],
  );
}

void main() {
  testWidgets(
    'quick audio drag keeps the first delta and commits once on release',
    (tester) async {
      final drops = <(bool, String, int)>[];
      final p = soundProject();
      await tester.pumpWidget(
        timelineHost(
          p,
          snapping: false,
          onMoveAudio: (voice, id, start) => drops.add((voice, id, start)),
          onMoveSoundTo: (_, _, _, _, _) {},
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('sound-tile-music-music'))),
      );
      await gesture.moveBy(const Offset(55, 0));
      await tester.pump();
      expect(drops, isEmpty);
      await gesture.up();
      await tester.pump();
      expect(drops, [(false, 'music', 2000)]);
      expect(p.audioClips.single.startMs, 1000);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'audio edge scrolling includes the time scrolled under the finger',
    (tester) async {
      tester.view.physicalSize = const Size(320, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final drops = <int>[];
      await tester.pumpWidget(
        timelineHost(
          soundProject(),
          snapping: false,
          onMoveAudio: (_, _, start) => drops.add(start),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('sound-tile-music-music'))),
      );
      final initial = gesture;
      await initial.moveTo(const Offset(305, 97));
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await initial.up();
      await tester.pump();
      expect(drops.single, greaterThan(1000 + (305 - 114.5) / 55 * 1000));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('held audio still uses its lane callback and keeps free spaces', (
    tester,
  ) async {
    final drops = <(bool, String, int, bool, int)>[];
    await tester.pumpWidget(
      timelineHost(
        soundProject(),
        snapping: false,
        onMoveSoundTo: (a, b, c, d, e) => drops.add((a, b, c, d, e)),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('sound-tile-music-music'))),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(55, 0));
    await gesture.up();
    await tester.pump();
    expect(drops, [(false, 'music', 2000, false, 0)]);
  });

  testWidgets('preview and export receive the same explicit video gap', (
    tester,
  ) async {
    const channel = MethodChannel('piko/media');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      return call.method == 'export' ? <String, dynamic>{} : null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final p = moved(placementProject(), 'b', 3000);
    final media = NativeMedia();
    await media.load(p, 2500);
    await media.export(p);
    for (final method in ['load', 'export']) {
      final args =
          calls.firstWhere((call) => call.method == method).arguments as Map;
      expect((args['clips'] as List).map((c) => c['gapBeforeMs']), [
        0,
        1000,
        0,
      ]);
    }
  });
}
