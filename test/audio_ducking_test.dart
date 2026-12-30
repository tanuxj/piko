import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/audio_track.dart';
import 'package:piko/ui/ducking_sheet.dart';

import 'audio_clips_test.dart' show multiple;
import 'legacy_project.dart';

Widget host(PikoProject project, ValueChanged<AudioDucking?> result) =>
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result(
              await showModalBottomSheet<AudioDucking>(
                context: context,
                isScrollControlled: true,
                builder: (_) => DuckingSheet(project: project),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );

void main() {
  test('schema 10 round trips each strength and bridges the complete unchanged mix', () {
    final base = multiple();
    for (final strength in DuckingStrength.values) {
      final p = base.copyWith(
        ducking: AudioDucking(enabled: true, strength: strength),
      );
      final saved = PikoProject.fromJson(p.toJson());
      expect(saved.toJson(), p.toJson());
      final payload = NativeMedia().projectPayload(saved);
      expect(payload['ducking'], {'enabled': true, 'strength': strength.name});
      expect((payload['audioClips'] as List).length, 2);
      expect(
        (payload['voiceClips'] as List).single,
        containsPair('startMs', 500),
      );
      expect(
        saved.audioClips.map((c) => c.toJson()),
        base.audioClips.map((c) => c.toJson()),
      );
      expect(saved.originalAudioVolume, base.originalAudioVolume);
    }
  });

  test(
    'schemas 1 through 9 default to off without changing old visuals or audio',
    () {
      final base = multiple();
      for (var version = 1; version <= 9; version++) {
        final old = version < 9
            ? legacyJson(base, version)
            : (base.toJson()
                ..remove('ducking')
                ..['schemaVersion'] = 9);
        final migrated = PikoProject.fromJson(old);
        expect(migrated.ducking, const AudioDucking());
        expect(migrated.durationMs, base.durationMs);
        expect(migrated.clips.first.toJson(), base.clips.first.toJson());
        expect(
          migrated.audioClips.length,
          version == 1
              ? 0
              : version == 9
              ? 2
              : 1,
        );
        expect(
          PikoProject.fromJson(migrated.toJson()).toJson(),
          migrated.toJson(),
        );
      }
    },
  );

  test('malformed new settings fail even when disabled; unknown versions stay rejected', () {
    for (final value in [
      null,
      [],
      {},
      {'enabled': 'true', 'strength': 'medium'},
      {'enabled': false, 'strength': 'loud'},
      {'enabled': true, 'strength': 1},
    ]) {
      expect(
        () => PikoProject.fromJson(multiple().toJson()..['ducking'] = value),
        throwsFormatException,
      );
    }
    expect(
      () => PikoProject.fromJson(multiple().toJson()..['schemaVersion'] = 18),
      throwsFormatException,
    );
  });

  test('apply is one revision, no-op is ignored and off retains the chosen strength', () async {
    final dir = await Directory.systemTemp.createTemp('piko-ducking-');
    final repository = ProjectRepository(dir);
    final e = EditorController(multiple(), repository);
    const strong = AudioDucking(
      enabled: true,
      strength: DuckingStrength.strong,
    );
    try {
      e.setDucking(const AudioDucking());
      expect(e.canUndo, false);
      e.setDucking(strong);
      e.setDucking(
        const AudioDucking(enabled: true, strength: DuckingStrength.strong),
      );
      e.undo();
      expect(e.project.ducking.enabled, false);
      expect(e.canUndo, false);
      e.redo();
      expect(e.project.ducking, strong);
      e.setDucking(strong.copyWith(enabled: false));
      expect(e.project.ducking.strength, DuckingStrength.strong);
      await e.flush();
      expect(
        (await repository.load()).projects.single.ducking,
        strong.copyWith(enabled: false),
      );
      e.undo();
      expect(e.project.ducking, strong);
      e.moveSound(true, e.project.voice!.id, 4000);
      e.updateSound(false, e.project.audio!.copyWith(fadeInMs: 500));
      expect(e.project.ducking, strong);
    } finally {
      await e.flush();
      e.dispose();
      await dir.delete(recursive: true);
    }
  });

  testWidgets(
    'switch and strength edits stay staged until Apply; close discards them',
    (tester) async {
      AudioDucking? result;
      await tester.pumpWidget(host(multiple(), (value) => result = value));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Strong'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.byTooltip('Cancel voice balance'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply voice balance'));
      await tester.tap(find.text('Apply voice balance'));
      await tester.pumpAndSettle();
      expect(
        result,
        const AudioDucking(enabled: true, strength: DuckingStrength.light),
      );
    },
  );

  testWidgets(
    'small screens and empty tracks keep the control usable and explain what to add',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        host(PikoProject.create('Empty', ProjectFrame.portrait), (_) {}),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Add music to hear voice balance.'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Strong'))
            .onSelected,
        isNull,
      );
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply voice balance'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'music panel exposes the persisted status and obeys the editor enabled state',
    (tester) async {
      var opened = false;
      final p = multiple().copyWith(ducking: const AudioDucking(enabled: true));
      Widget panel(bool enabled) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AudioTrackPanel(
              project: p,
              enabled: enabled,
              onImport: () {},
              onEdit: (_) {},
              onRemove: (_) {},
              onSplit: (_) {},
              positionMs: 0,
              onDucking: () => opened = true,
            ),
          ),
        ),
      );
      await tester.pumpWidget(panel(false));
      await tester.tap(find.text('Voice balance · Medium'));
      expect(opened, false);
      await tester.pumpWidget(panel(true));
      await tester.tap(find.text('Voice balance · Medium'));
      expect(opened, true);
    },
  );
}
