import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/speed_sheet.dart';

import 'transitions_test.dart' show transitionProject;
import 'legacy_project.dart';

Widget speedHost(PikoProject p, ValueChanged<ClipSpeed?> result) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () async => result(
          await showModalBottomSheet<ClipSpeed>(
            context: context,
            isScrollControlled: true,
            builder: (_) => SpeedSheet(project: p, clip: p.clips.first),
          ),
        ),
        child: const Text('Open speed'),
      ),
    ),
  ),
);

void main() {
  test(
    'all presets retain source trims and round-trip into the native payload',
    () {
      final p = transitionProject();
      for (final speed in ClipSpeed.values) {
        final changed = p.copyWith(
          clips: [
            p.clips.first.copyWith(speed: speed),
            ...p.clips.skip(1),
          ],
        );
        final restored = PikoProject.fromJson(changed.toJson());
        expect(restored.toJson(), changed.toJson());
        expect(restored.clips.first.sourceDurationMs, 3000);
        expect(restored.clips.first.durationUs, 3000000 * 2 ~/ speed.halves);
        expect(
          (NativeMedia().projectPayload(restored)['clips'] as List)
              .first['speed'],
          speed.multiplier,
        );
        expect(
          restored.audioClips.map((c) => c.toJson()),
          p.audioClips.map((c) => c.toJson()),
        );
      }
    },
  );

  test('schemas 1 through 10 open at normal speed and malformed schema 11 speeds fail', () {
    final p = transitionProject();
    for (var version = 1; version <= 10; version++) {
      final old = version < 9
          ? legacyJson(p, version)
          : (p.toJson()..['schemaVersion'] = version);
      for (final clip in old['clips'] as List) {
        (clip as Map).remove('speed');
      }
      if (version < 10) old.remove('ducking');
      final restored = PikoProject.fromJson(old);
      expect(restored.clips.every((c) => c.speed == ClipSpeed.normal), true);
      expect(restored.durationMs, version < 7 ? 9000 : p.durationMs);
    }
    for (final invalid in [
      null,
      0,
      -1,
      .25,
      3,
      1.25,
      double.nan,
      double.infinity,
      '2',
    ]) {
      final raw = p.toJson();
      ((raw['clips'] as List).first as Map)['speed'] = invalid;
      expect(() => PikoProject.fromJson(raw), throwsFormatException);
    }
    final missing = p.toJson();
    ((missing['clips'] as List).first as Map).remove('speed');
    expect(() => PikoProject.fromJson(missing), throwsFormatException);
  });

  test('fractional durations accumulate in microseconds rather than rounded clip lengths', () {
    final p = transitionProject(dissolve: false),
        base = transitionProject().clips.first;
    final many = p.copyWith(
      clips: [
        for (var i = 0; i < 1000; i++)
          base.copyWith(
            id: 'c$i',
            sourceInMs: 0,
            sourceOutMs: 1000,
            speed: ClipSpeed.oneAndHalf,
          ),
      ],
    );
    expect(many.timeline.startsUs.last, 666666 * 999);
    expect(many.timeline.durationUs, 666666000);
    expect(many.durationMs, 666666);
    expect(many.clips.fold(0, (total, c) => total + c.durationMs), 667000);
  });

  test(
    'speed changes fit dissolves to output footage without triple overlap',
    () {
      final p = transitionProject();
      final changed = p.copyWith(
        clips: [
          p.clips[0],
          p.clips[1].copyWith(
            sourceInMs: 0,
            sourceOutMs: 101,
            speed: ClipSpeed.twice,
          ),
          p.clips[2],
        ],
      );
      expect(changed.timeline.overlapsMs, [0, 25, 25]);
      expect(changed.timeline.startsUs, [0, 2975000, 3000500]);
      expect(changed.timeline.durationUs, 6000500);
      expect(changed.transitions.map((t) => t.durationMs), [1000, 1000]);
    },
  );

  test('apply, undo, redo, trim, split and reopening retain speed and source anchors', () async {
    final dir = await Directory.systemTemp.createTemp('piko-speed-');
    final e = EditorController(
      transitionProject(dissolve: false),
      ProjectRepository(dir),
    );
    final original = e.project;
    try {
      e.updateSpeed('a', ClipSpeed.normal);
      expect(e.canUndo, false);
      e.updateSpeed('a', ClipSpeed.oneAndHalf);
      e.updateSpeed('a', ClipSpeed.oneAndHalf);
      expect(e.project.durationMs, 8000);
      e.undo();
      expect(e.project.durationMs, original.durationMs);
      expect(e.canUndo, false);
      e.redo();
      expect(e.project.clips.first.speed, ClipSpeed.oneAndHalf);
      expect(e.split(500), true);
      expect(e.project.clips.take(2).map((c) => c.speed), [
        ClipSpeed.oneAndHalf,
        ClipSpeed.oneAndHalf,
      ]);
      expect(e.project.clips[0].sourceOutMs, 1750);
      expect(e.project.clips[1].sourceInMs, 1750);
      expect(e.project.durationMs, 8000);
      e.trim(e.project.clips[1].id, 2000, 3500);
      expect(e.project.clips[1].durationUs, 1000000);
      await e.flush();
      final saved = (await e.repository.load()).projects.single;
      expect(saved.toJson(), e.project.toJson());
      expect(
        saved.audioClips.map((c) => c.toJson()),
        original.audioClips.map((c) => c.toJson()),
      );
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });

  test(
    'speed-aware splits reject audible short edges and transition spans',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko-speed-split-');
      final p = transitionProject();
      final e = EditorController(
        p.copyWith(
          clips: [
            p.clips.first.copyWith(speed: ClipSpeed.twice),
            ...p.clips.skip(1),
          ],
        ),
        ProjectRepository(dir),
      );
      try {
        expect(e.split(99), false);
        expect(e.split(1401), false);
        expect(e.split(1000), false); // Outgoing dissolve begins at 500 ms.
        expect(e.split(300), true);
        expect(e.project.clips.first.sourceOutMs, 1600);
        expect(e.project.clips[1].sourceInMs, 1600);
      } finally {
        await e.flush();
        e.dispose();
        await dir.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'presets and Reset are staged, closing discards changes, Apply returns speed',
    (tester) async {
      final p = transitionProject(dissolve: false);
      ClipSpeed? result;
      await tester.pumpWidget(speedHost(p, (value) => result = value));
      await tester.tap(find.text('Open speed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('0.5×'));
      await tester.pumpAndSettle();
      expect(find.text('Clip: 3.00 s → 6.00 s'), findsOneWidget);
      expect(find.text('Video length: 12.00 s'), findsOneWidget);
      expect(result, isNull);
      await tester.tap(find.byTooltip('Cancel speed changes'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open speed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2×'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset to 1×'));
      await tester.pumpAndSettle();
      expect(find.text('Clip: 3.00 s → 3.00 s'), findsOneWidget);
      await tester.tap(find.text('1.5×'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply speed'));
      await tester.tap(find.text('Apply speed'));
      await tester.pumpAndSettle();
      expect(result, ClipSpeed.oneAndHalf);
    },
  );

  testWidgets('all presets and Apply remain reachable on a narrow display', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final p = transitionProject();
    await tester.pumpWidget(speedHost(p, (_) {}));
    await tester.tap(find.text('Open speed'));
    await tester.pumpAndSettle();
    for (final speed in ClipSpeed.values) {
      await tester.tap(find.text(speed.label));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Apply speed'));
    expect(tester.takeException(), isNull);
  });
}
