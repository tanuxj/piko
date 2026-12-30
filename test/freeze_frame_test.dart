import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/freeze_frame.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/freeze_sheet.dart';

import 'audio_test.dart' show withAudio;
import 'legacy_project.dart';

const frame = MediaAsset(
  id: 'frame',
  name: 'Freeze frame.png',
  path: '/owned/frame.png',
  durationMs: 10000,
  width: 640,
  height: 360,
  kind: MediaKind.image,
  thumbnailPath: '/owned/frame.png',
);

PikoProject movingProject() {
  final base = withAudio();
  return base.copyWith(
    clips: [
      base.clips.first.copyWith(
        sourceInMs: 500,
        sourceOutMs: 3500,
        speed: ClipSpeed.oneAndHalf,
        transform: const ClipTransform(
          rotation: 90,
          flipHorizontal: true,
          left: .1,
          top: .05,
          motion: ClipMotion(
            sourceInMs: 500,
            sourceOutMs: 3500,
            start: MotionPose(zoom: 1.2, x: -.2, y: 0),
            end: MotionPose(zoom: 1.4, x: .2, y: .1),
          ),
        ),
        color: const ClipColor(exposure: .2, saturation: .3),
        title: const ClipTitle(
          text: 'Moment',
          sourceInMs: 1000,
          sourceOutMs: 3000,
        ),
      ),
    ],
    ducking: const AudioDucking(enabled: true),
  );
}

Widget sheetHost(
  ValueChanged<int?> result, {
  bool editing = false,
  int maximum = 10000,
}) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () async => result(
          await showModalBottomSheet<int>(
            context: context,
            isScrollControlled: true,
            builder: (_) => FreezeSheet(editing: editing, maximumMs: maximum),
          ),
        ),
        child: const Text('Open freeze'),
      ),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('schemas 1 through 11 preserve prior speed and mix; schema 12 retains image assets', () async {
    final p = movingProject();
    for (var version = 1; version <= 11; version++) {
      final old = version < 9
          ? legacyJson(p, version)
          : (p.toJson()..['schemaVersion'] = version);
      final restored = PikoProject.fromJson(old);
      expect(
        restored.clips.single.speed,
        version < 11 ? ClipSpeed.normal : ClipSpeed.oneAndHalf,
      );
      expect(restored.clips.single.sourceInMs, 500);
      expect(restored.clips.single.title!.text, 'Moment');
      if (version >= 10) expect(restored.ducking, p.ducking);
    }
    final dir = await Directory.systemTemp.createTemp('piko-freeze-schema-');
    final e = EditorController(p, ProjectRepository(dir));
    try {
      final held = e.insertFreeze(p.clips.single.id, 800, 2000, frame);
      final saved = PikoProject.fromJson(e.project.toJson());
      expect(saved.toJson(), e.project.toJson());
      expect(saved.toJson()['schemaVersion'], 17);
      expect(saved.assets.last.kind, MediaKind.image);
      final payload = (NativeMedia().projectPayload(saved)['clips'] as List)
          .firstWhere((c) => c['path'] == frame.path);
      expect(payload, containsPair('kind', 'image'));
      expect(payload, containsPair('sourceDurationMs', 10000));
      expect(payload, containsPair('speed', 1));
      expect(saved.clips[1].id, held.id);
      final invalid = e.project.toJson()..['schemaVersion'] = 11;
      expect(() => PikoProject.fromJson(invalid), throwsFormatException);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });

  test(
    'held frame samples the source-anchored pose, style and visible title once',
    () {
      final p = movingProject(), clip = movingProject().clips.single;
      // Use the clip instance owned by p.
      final source = p.clips.single;
      final cut = FreezeFrame.cutAt(p, source, 800)!;
      expect(cut.sourceMs, 1700);
      final held = FreezeFrame.heldClip(source, cut, frame, 3000);
      expect(held.speed, ClipSpeed.normal);
      expect(held.durationMs, 3000);
      expect(held.transform.motion, isNull);
      expect(held.transform.zoom, closeTo(1.28, 1e-8));
      expect(held.transform.x, closeTo(-.04, 1e-8));
      expect(held.transform.y, closeTo(.04, 1e-8));
      expect(held.transform.rotation, clip.transform.rotation);
      expect(held.transform.flipHorizontal, true);
      expect(held.transform.left, .1);
      expect(held.color.toJson(), source.color.toJson());
      expect(held.title!.text, 'Moment');
      expect(held.title!.sourceInMs, 0);
      expect(held.title!.sourceOutMs, 10000);
    },
  );

  test('title capture respects half-open source timing at both edges', () {
    final p = movingProject(), clip = movingProject().clips.single;
    final cut = FreezeFrame.cutAt(p, p.clips.single, 800)!;
    for (final times in [
      [1700, 2000],
      [1000, 1700],
      [1701, 2000],
    ]) {
      final source = clip.copyWith(
        title: clip.title!.copyWith(
          sourceInMs: times[0],
          sourceOutMs: times[1],
        ),
      );
      final held = FreezeFrame.heldClip(source, cut, frame, 1000);
      expect(held.title != null, times[0] == 1700);
    }
  });

  test('insertion resumes the exact source cut and preserves independent audio and motion anchors', () async {
    final p = movingProject(),
        dir = await Directory.systemTemp.createTemp('piko-freeze-cut-');
    final e = EditorController(p, ProjectRepository(dir));
    try {
      final held = e.insertFreeze(p.clips.single.id, 800, 2000, frame);
      final left = e.project.clips[0], right = e.project.clips[2];
      expect(
        [
          left.sourceInMs,
          left.sourceOutMs,
          right.sourceInMs,
          right.sourceOutMs,
        ],
        [500, 1700, 1700, 3500],
      );
      expect(left.speed, ClipSpeed.oneAndHalf);
      expect(right.speed, left.speed);
      expect(left.transform.toJson(), p.clips.single.transform.toJson());
      expect(right.transform.toJson(), left.transform.toJson());
      expect(left.title!.toJson(), right.title!.toJson());
      expect(e.project.timeline.startsUs, [0, 800000, 2800000]);
      expect(e.project.durationMs, p.durationMs + 2000);
      expect(e.selectedId, held.id);
      expect(
        e.project.audioClips.map((c) => c.toJson()),
        p.audioClips.map((c) => c.toJson()),
      );
      expect(e.project.originalAudioVolume, p.originalAudioVolume);
      expect(e.project.ducking, p.ducking);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });

  test(
    'all visible joins stay fixed when old requested dissolves were overbooked',
    () async {
      final base = withAudio(), source = withAudio().clips.single;
      final p = base.copyWith(
        clips: [
          source.copyWith(id: 'a', sourceInMs: 0, sourceOutMs: 1000),
          source.copyWith(id: 'b', sourceInMs: 0, sourceOutMs: 1000),
          source.copyWith(id: 'c', sourceInMs: 0, sourceOutMs: 3000),
        ],
        transitions: const [
          VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: 1000),
          VideoTransition(fromClipId: 'b', toClipId: 'c', durationMs: 1000),
        ],
      );
      final dir = await Directory.systemTemp.createTemp('piko-freeze-joins-');
      final e = EditorController(p, ProjectRepository(dir));
      try {
        expect(p.timeline.overlapsMs, [0, 500, 500]);
        e.insertFreeze('c', 2000, 2000, frame);
        expect(e.project.transitions.map((t) => t.durationMs), [500, 500]);
        expect(e.project.timeline.startsUs.take(3), p.timeline.startsUs);
        expect(e.project.timeline.durationUs, p.timeline.durationUs + 2000000);
        e.undo();
        expect(e.project.transitions.map((t) => t.durationMs), [1000, 1000]);
      } finally {
        await e.flush();
        e.dispose();
        await dir.delete(recursive: true);
      }
    },
  );

  test('invalid duration, source edges, image metadata and duplicate assets do not commit', () async {
    final p = movingProject(),
        dir = await Directory.systemTemp.createTemp('piko-freeze-invalid-');
    final e = EditorController(p, ProjectRepository(dir));
    try {
      for (final duration in [0, 99, 10001]) {
        expect(
          () => e.insertFreeze(p.clips.single.id, 800, duration, frame),
          throwsArgumentError,
        );
      }
      for (final time in [0, 99, 1950, 2000, 4000]) {
        expect(
          () => e.insertFreeze(p.clips.single.id, time, 2000, frame),
          throwsArgumentError,
        );
      }
      expect(
        () => e.insertFreeze(p.clips.single.id, 800, 2000, p.assets.first),
        throwsArgumentError,
      );
      const bad = MediaAsset(
        id: 'bad',
        name: 'bad.png',
        path: '/bad.png',
        durationMs: 10000,
        width: 0,
        height: 360,
        kind: MediaKind.image,
      );
      expect(
        () => e.insertFreeze(p.clips.single.id, 800, 2000, bad),
        throwsFormatException,
      );
      expect(e.canUndo, false);
      expect(e.project, same(p));
      final held = e.insertFreeze(p.clips.single.id, 800, 2000, frame);
      expect(
        () => e.updateSpeed(held.id, ClipSpeed.twice),
        throwsArgumentError,
      );
      expect(FreezeFrame.cutAt(e.project, held, 1000), isNull);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });

  test('one insertion revision survives undo redo save reopen and no-op hold Apply', () async {
    final p = movingProject(),
        dir = await Directory.systemTemp.createTemp('piko-freeze-history-');
    final repo = ProjectRepository(dir),
        e = EditorController(p, ProjectRepository(dir));
    try {
      final held = e.insertFreeze(p.clips.single.id, 800, 2000, frame);
      e.updateFreezeDuration(held.id, 2000);
      e.undo();
      expect(e.canUndo, false);
      expect(e.project.assets.length, p.assets.length);
      e.redo();
      expect(e.project.assets.last.id, frame.id);
      await e.flush();
      expect((await repo.load()).projects.single.toJson(), e.project.toJson());
      e.updateFreezeDuration(held.id, 3000);
      expect(e.project.durationMs, 5000);
      e.undo();
      expect(e.project.durationMs, 4000);
      e.redo();
      expect(e.project.clips[1].durationMs, 3000);
      expect(e.project.assets.length, p.assets.length + 1);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });

  test('held frames can split and retain the same image and title across virtual source ranges', () async {
    final p = movingProject(),
        dir = await Directory.systemTemp.createTemp('piko-freeze-image-split-');
    final e = EditorController(p, ProjectRepository(dir));
    try {
      e.insertFreeze(p.clips.single.id, 800, 2000, frame);
      expect(e.split(1800), true);
      final images = e.project.clips
          .where((c) => c.assetId == frame.id)
          .toList();
      expect(images.map((c) => [c.sourceInMs, c.sourceOutMs]), [
        [0, 1000],
        [1000, 2000],
      ]);
      expect(images.first.title!.toJson(), images.last.title!.toJson());
      expect(e.project.durationMs, 4000);
      e.updateFreezeDuration(images.last.id, 3000);
      expect(e.project.clips[2].sourceOutMs, 4000);
      expect(e.project.durationMs, 6000);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });

  test(
    'image virtual duration and speed are validated before loading a project',
    () {
      final p = movingProject();
      PikoProject withFrame(MediaAsset value, ClipSpeed speed) => p.copyWith(
        assets: [...p.assets, value],
        clips: [
          TimelineClip(
            id: 'image',
            assetId: value.id,
            sourceInMs: 0,
            sourceOutMs: 1000,
            speed: speed,
          ),
        ],
      );
      expect(() => withFrame(frame, ClipSpeed.twice), throwsFormatException);
      const long = MediaAsset(
        id: 'long',
        name: 'long.png',
        path: '/long.png',
        durationMs: 10001,
        width: 640,
        height: 360,
        kind: MediaKind.image,
      );
      expect(() => withFrame(long, ClipSpeed.normal), throwsFormatException);
    },
  );

  const channel = MethodChannel('piko/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  test('extraction waits for waveform drain and returns a reusable owned image asset', () async {
    final dir = await Directory.systemTemp.createTemp('piko-freeze-channel-');
    final release = Completer<void>(),
        started = Completer<void>(),
        calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'cancelWaveforms') {
        started.complete();
        await release.future;
      }
      if (call.method == 'freezeFrame') {
        expect(call.arguments['sourceMs'], 1700);
        await File(call.arguments['targetPath'] as String)
            .writeAsBytes([1, 2, 3]);
        return {'width': 640, 'height': 360};
      }
      return null;
    });
    try {
      final result = NativeMedia().freezeFrame(
        source: movingProject().assets.first,
        sourceMs: 1700,
        projectDirectory: dir,
      );
      await started.future;
      expect(calls, ['cancelWaveforms']);
      release.complete();
      final image = await result;
      expect(calls, ['cancelWaveforms', 'freezeFrame']);
      expect(image.kind, MediaKind.image);
      expect(image.durationMs, 10000);
      expect(image.thumbnailPath, image.path);
      expect(await File(image.path).exists(), true);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      await dir.delete(recursive: true);
    }
  });

  test(
    'a native extraction failure cannot delete a file it did not create',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'piko-freeze-ownership-',
      );
      File? existing;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'freezeFrame') {
          existing = File(call.arguments['targetPath'] as String);
          await existing!.writeAsString('pre-existing');
          throw PlatformException(
            code: 'FREEZE_ERROR',
            message: 'The target already exists.',
          );
        }
        return null;
      });
      try {
        await expectLater(
          NativeMedia().freezeFrame(
            source: movingProject().assets.first,
            sourceMs: 1700,
            projectDirectory: dir,
          ),
          throwsA(isA<PlatformException>()),
        );
        expect(await existing!.readAsString(), 'pre-existing');
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'malformed successful extraction metadata removes only its new image',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko-freeze-cleanup-');
      File? created;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'freezeFrame') {
          created = File(call.arguments['targetPath'] as String);
          await created!.writeAsString('new');
          return {'width': 'invalid', 'height': 360};
        }
        return null;
      });
      try {
        await expectLater(
          NativeMedia().freezeFrame(
            source: movingProject().assets.first,
            sourceMs: 1700,
            projectDirectory: dir,
          ),
          throwsA(isA<TypeError>()),
        );
        expect(await created!.exists(), false);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        await dir.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'duration choices stay staged until Insert and cancel returns no edit',
    (tester) async {
      int? result;
      await tester.pumpWidget(sheetHost((value) => result = value));
      await tester.tap(find.text('Open freeze'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3 s'));
      await tester.pumpAndSettle();
      expect(find.text('3.0 seconds'), findsOneWidget);
      expect(result, isNull);
      await tester.tap(find.byTooltip('Cancel freeze changes'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open freeze'));
      await tester.pumpAndSettle();
      expect(find.text('2.0 seconds'), findsOneWidget);
      await tester.tap(find.text('5 s'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Insert freeze frame'));
      await tester.tap(find.text('Insert freeze frame'));
      await tester.pumpAndSettle();
      expect(result, 5000);
    },
  );

  testWidgets(
    'hold editing stays reachable on a narrow screen and respects its remaining range',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? result;
      await tester.pumpWidget(
        sheetHost((value) => result = value, editing: true, maximum: 3000),
      );
      await tester.tap(find.text('Open freeze'));
      await tester.pumpAndSettle();
      expect(find.text('5 s'), findsNothing);
      await tester.tap(find.text('3 s'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply hold duration'));
      await tester.tap(find.text('Apply hold duration'));
      await tester.pumpAndSettle();
      expect(result, 3000);
      expect(tester.takeException(), isNull);
    },
  );
}
