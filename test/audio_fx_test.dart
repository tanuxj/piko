import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/audio_fx_panel.dart';
import 'package:piko/ui/kit.dart' show ChipStrip;
import 'package:piko/ui/panels.dart';

import 'editing_panels_test.dart' show controller, host;
import 'transitions_test.dart' show transitionProject;

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(700, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('AudioFx model', () {
    test('a default chain is not written; edits round-trip through JSON', () {
      expect(const AudioFx().isDefault, isTrue);
      expect(const AudioFx().toJson(), isEmpty);
      final fx = const AudioFx(
        pan: -.4,
        pitch: 3,
        highPass: 120,
      ).withSectionOn('comp').withValue('eq', 'low', 6);
      final back = AudioFx.fromJson(fx.toJson());
      expect(back, fx);
      expect(back.value('comp', 'ratio'), 3);
      expect(back.value('eq', 'low'), 6);
      expect(back.has('gate'), isFalse);
      expect(fx.withSection('comp', null).has('comp'), isFalse);
    });

    test('every preset is valid and not a no-op', () {
      for (final p in audioPresets) {
        p.fx.validate();
        expect(p.fx.isDefault, isFalse, reason: p.id);
      }
      expect(audioPresets.map((p) => p.id).toSet().length, audioPresets.length);
    });

    test('the voice changer has ten distinct character voices', () {
      final voices = audioPresets.where((p) => p.group == voiceChangerGroup);
      expect(voices.map((p) => p.label), [
        'Chipmunk',
        'Helium',
        'Child',
        'Giant',
        'Demon',
        'Robot',
        'Alien',
        'Ghost',
        'Megaphone',
        'Underwater',
      ]);
      // No two voices share settings, so each chip sounds different.
      expect(voices.map((p) => p.fx.toJson().toString()).toSet().length, 10);
      // Every group a preset uses is listed by the panel, and every listed group has presets.
      expect(
        audioPresets
            .map((p) => p.group)
            .toSet()
            .difference(audioPresetGroups.toSet()),
        isEmpty,
      );
      for (final g in audioPresetGroups) {
        expect(audioPresets.where((p) => p.group == g), isNotEmpty, reason: g);
      }
    });

    test('clean-up presets use the native names and survive save and load', () {
      final clean = audioPresets.where((p) => p.group == cleanupGroup).toList();
      expect(clean.length, greaterThanOrEqualTo(5));
      expect(
        clean.any((p) => p.fx.has('denoise')) &&
            clean.any((p) => p.fx.has('hum')),
        isTrue,
      );
      for (final p in clean) {
        expect(AudioFx.fromJson(p.fx.toJson()), p.fx, reason: p.id);
      }
      final json = audioPresets.firstWhere((p) => p.id == 'hum60').fx.toJson();
      expect(json['hum'], {'freq': 60.0, 'depth': 28.0});
      expect(
        () => const AudioFx().withValue('hum', 'freq', 90).validate(),
        throwsFormatException,
      );
    });

    test('a voice survives save and load unchanged', () {
      for (final p in audioPresets.where((p) => p.group == voiceChangerGroup)) {
        expect(AudioFx.fromJson(p.fx.toJson()), p.fx, reason: p.id);
      }
    });

    test('out-of-range values are rejected before they reach the engine', () {
      expect(() => const AudioFx(pan: 2).validate(), throwsFormatException);
      expect(() => const AudioFx(pitch: 13).validate(), throwsFormatException);
      expect(
        () => const AudioFx().withValue('comp', 'ratio', 40).validate(),
        throwsFormatException,
      );
      expect(
        () => const AudioFx(
          sections: {
            'warp': {'x': 1},
          },
        ).validate(),
        throwsFormatException,
      );
      expect(
        () => const AudioFx(
          sections: {
            'comp': {'thr': -10},
          },
        ).validate(),
        throwsFormatException,
      );
    });

    test('Dart parameter keys and ranges match the native engine', () {
      final kotlin = File(
        'android/app/src/main/kotlin/app/piko/piko/AudioFx.kt',
      ).readAsStringSync();
      for (final s in audioSections) {
        for (final p in s.params) {
          final m = RegExp('"${p.key}", (-?[0-9.]+)f, (-?[0-9.]+)f')
              .allMatches(kotlin)
              .toList();
          expect(
            m,
            isNotEmpty,
            reason: '${s.id}.${p.key} missing in AudioFx.kt',
          );
          expect(
            m.any(
              (e) =>
                  double.parse(e.group(1)!) == p.min &&
                  double.parse(e.group(2)!) == p.max,
            ),
            isTrue,
            reason: '${s.id}.${p.key} range differs from native',
          );
        }
      }
      for (final key in ['"pan"', '"pitch"', '"hp"', '"lp"', '"ceil"']) {
        expect(kotlin, contains(key));
      }
      for (final (id, _) in audioFadeCurves) {
        expect(kotlin, contains('"$id"'));
      }
    });

    test('clips, audio clips and the master bus persist effects, automation and fade curve', () async {
      final base = transitionProject();
      final fx = const AudioFx(pan: .3).withSectionOn('reverb');
      final anim = const ClipAnim()
          .withKey('volume', 100, .5)
          .withKey('volume', 900, 1.5)
          .withKey('pan', 100, -1);
      final project = base.copyWith(
        clips: [
          base.clips.first.copyWith(afx: fx, anim: anim),
          ...base.clips.skip(1),
        ],
        audio: base.audio!.copyWith(
          afx: fx,
          anim: anim,
          fadeCurve: 'equalPower',
        ),
        masterAudio: const AudioFx().withSectionOn('limiter'),
      );
      project.validate();
      final back = PikoProject.fromJson(
        Map<String, dynamic>.from(project.toJson() as Map),
      );
      expect(back.clips.first.afx, fx);
      expect(back.clips.first.anim.keys('volume').length, 2);
      expect(back.audio!.afx, fx);
      expect(back.audio!.anim.keys('pan').single.value, -1);
      expect(back.audio!.fadeCurve, 'equalPower');
      expect(back.masterAudio.has('limiter'), isTrue);
      // Untouched projects write none of the new fields.
      final plain = transitionProject().toJson().toString();
      expect(plain.contains('afx'), isFalse);
      expect(plain.contains('masterAudio'), isFalse);
      expect(plain.contains('fadeCurve'), isFalse);
      // They reach the native engine under the names it reads.
      final payload = NativeMedia().projectPayload(project);
      expect((payload['clips'] as List).first['afx'], isNotNull);
      expect(payload['masterAudio'], isNotNull);
      expect((payload['audioClips'] as List).first['afx'], isNotNull);
      expect((payload['audioClips'] as List).first['fadeCurve'], 'equalPower');
      expect(
        NativeMedia().projectPayload(transitionProject())['masterAudio'],
        isNull,
      );
    });
  });

  group('audio panels', () {
    testWidgets(
      'clean-up tab: noise reduction and hum remover are switchable',
      (tester) async {
        tall(tester);
        var fx = const AudioFx();
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, set) => host(
              AudioFxEditor(fx: fx, onChanged: (v) => set(() => fx = v)),
            ),
          ),
        );
        await tester.tap(find.text('Reduce noise'));
        await tester.pump();
        expect(fx.has('denoise'), isTrue);
        expect(fx.value('denoise', 'amount'), .5);
        await tester.tap(find.text('Clean-up'));
        await tester.pump();
        await tester.drag(
          find.byKey(const ValueKey('fx-denoise-amount')),
          const Offset(300, 0),
        );
        await tester.pump();
        expect(fx.value('denoise', 'amount'), greaterThan(.5));
        await tester.tap(find.byKey(const ValueKey('fx-hum')));
        await tester.pump();
        expect(fx.value('hum', 'freq'), 50);
        expect(fx.value('hum', 'depth'), 24);
        await tester.tap(find.byKey(const ValueKey('fx-denoise')));
        await tester.pump();
        expect(fx.has('denoise'), isFalse);
      },
    );

    testWidgets(
      'effects editor: a preset, toggles and sliders edit the chain',
      (tester) async {
        tall(tester);
        var fx = const AudioFx();
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, set) => host(
              AudioFxEditor(fx: fx, onChanged: (v) => set(() => fx = v)),
            ),
          ),
        );
        await tester.tap(find.text('Podcast'));
        await tester.pump();
        expect(fx.has('comp') && fx.has('limiter'), isTrue);
        expect(fx.highPass, 80);
        await tester.tap(find.text('Dynamics'));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('fx-gate')));
        await tester.pump();
        expect(fx.has('gate'), isTrue);
        await tester.drag(
          find.byKey(const ValueKey('fx-gate-thr')),
          const Offset(-120, 0),
        );
        await tester.pump();
        expect(fx.value('gate', 'thr'), lessThan(-50));
        await tester.tap(find.byKey(const ValueKey('fx-comp')));
        await tester.pump();
        expect(fx.has('comp'), isFalse);
        await tester.scrollUntilVisible(
          find.text('Pan & pitch'),
          100,
          scrollable: find
              .descendant(
                of: find.byType(ChipStrip).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(find.text('Pan & pitch'));
        await tester.pump();
        await tester.tap(find.text('Pan & pitch'));
        await tester.pump();
        expect(find.text('Pitch'), findsOneWidget);
        await tester.ensureVisible(find.text('Presets'));
        await tester.pump();
        await tester.tap(find.text('Presets'));
        await tester.pump();
        await tester.tap(find.text('Reset'));
        await tester.pump();
        expect(fx.isDefault, isTrue);
      },
    );

    testWidgets(
      'master editor hides pan and pitch and strips them from presets',
      (tester) async {
        tall(tester);
        var fx = const AudioFx();
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, set) => host(
              AudioFxEditor(
                master: true,
                fx: fx,
                onChanged: (v) => set(() => fx = v),
              ),
            ),
          ),
        );
        expect(find.text('Pan & pitch'), findsNothing);
        await tester.tap(find.text('Deep voice')); // a pitch-only preset
        await tester.pump();
        expect(fx.pitch, 0);
      },
    );

    testWidgets('automation: keys follow the playhead and carry through undo', (
      tester,
    ) async {
      tall(tester);
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final audio = editor.project.audio!;
      var source = audio.sourceInMs + 200;
      editor.beginTransaction();
      Widget build(StateSetter set) => host(
        AudioAutomation(
          anim: editor.project.audio!.anim,
          inMs: audio.sourceInMs,
          outMs: audio.sourceOutMs,
          sourceMs: source,
          onChanged: (a) => editor.updateSound(
            false,
            editor.project.audio!.copyWith(anim: a),
          ),
          onSeekSource: (ms) => set(() => source = ms),
        ),
      );
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (_, set) => ListenableBuilder(
            listenable: editor,
            builder: (_, _) => build(set),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Add keyframe'));
      await tester.pump();
      expect(editor.project.audio!.anim.keys('volume').single.ms, source);
      source = audio.sourceInMs + 1200;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (_, set) => ListenableBuilder(
            listenable: editor,
            builder: (_, _) => build(set),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Add keyframe'));
      await tester.pump();
      expect(editor.project.audio!.anim.keys('volume').length, 2);
      await tester.drag(
        find.byKey(const ValueKey('auto-volume')),
        const Offset(60, 0),
      );
      await tester.pump();
      expect(editor.project.audio!.anim.keys('volume').last.value, isNot(1.0));
      await tester.tap(find.text('Pan'));
      await tester.pump();
      await tester.tap(find.byTooltip('Add keyframe'));
      await tester.pump();
      expect(editor.project.audio!.anim.animated('pan'), isTrue);
      editor.commitTransaction();
      editor.undo();
      expect(
        editor.project.audio!.anim.isEmpty,
        isTrue,
        reason: 'one undo step for the whole panel session',
      );
    });

    testWidgets('clip audio panel writes the video clip chain and keys', (
      tester,
    ) async {
      tall(tester);
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final clip = editor.project.clips.first;
      editor.beginTransaction();
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: editor,
          builder: (_, _) => host(
            ClipAudioPanel(
              editor: editor,
              clip: editor.project.clips.first,
              sourceMs: clip.sourceInMs + 100,
              onSeekSource: (_) {},
            ),
          ),
        ),
      );
      await tester.tap(find.text('Clean voice'));
      await tester.pump();
      expect(editor.project.clips.first.afx.has('gate'), isTrue);
      await tester.tap(find.text('Automation'));
      await tester.pump();
      await tester.tap(find.byTooltip('Add keyframe'));
      await tester.pump();
      expect(editor.project.clips.first.anim.animated('volume'), isTrue);
      editor.commitTransaction();
      editor.undo();
      expect(editor.project.clips.first.afx.isDefault, isTrue);
      expect(editor.project.clips.first.anim.isEmpty, isTrue);
    });

    testWidgets('mixer shows live meters and edits the master bus', (
      tester,
    ) async {
      tall(tester);
      final editor =
          await tester.runAsync(() => controller(tester)) as EditorController;
      final levels = ValueNotifier<Map<String, double>>({
        'orig': .3,
        'master': .95,
      });
      editor.beginTransaction();
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: editor,
          builder: (_, _) => host(MixerPanel(editor: editor, levels: levels)),
        ),
      );
      expect(find.byKey(const ValueKey('meter-master')), findsOneWidget);
      expect(find.byKey(const ValueKey('meter-orig')), findsOneWidget);
      levels.value = {'orig': .8};
      await tester.pump();
      await tester.tap(find.text('Master effects'));
      await tester.pump();
      await tester.tap(find.text('Dynamics'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('fx-limiter')));
      await tester.pump();
      expect(editor.project.masterAudio.has('limiter'), isTrue);
    });

    testWidgets('meter host smooths and stops when not playing', (
      tester,
    ) async {
      var reads = 0;
      final seen = <Map<String, double>>[];
      Widget build(bool playing) => MaterialApp(
        home: MeterHost(
          read: () async {
            reads++;
            return {'master': .9};
          },
          playing: playing,
          builder: (_, levels) => ValueListenableBuilder<Map<String, double>>(
            valueListenable: levels,
            builder: (_, v, _) {
              seen.add(v);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(build(true));
      await tester.pump(const Duration(milliseconds: 160));
      expect(reads, greaterThan(0));
      expect(seen.last['master'], closeTo(.9, 1e-9));
      await tester.pumpWidget(build(false));
      await tester.pump(const Duration(milliseconds: 2600));
      expect(
        seen.last.containsKey('master'),
        isFalse,
        reason: 'bars fall to zero when playback stops',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'audio panel tabs and every audio panel fit 320dp wide at 1.4x text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final clip = editor.project.clips.first;
        editor.beginTransaction();
        final audio = editor.project.audio!;
        final panels = <String, Widget Function()>{
          'audio levels': () => AudioPanel(
            editor: editor,
            voice: false,
            clip: editor.project.audio!,
          ),
          'clip audio': () => ClipAudioPanel(
            editor: editor,
            clip: editor.project.clips.first,
            sourceMs: clip.sourceInMs,
            onSeekSource: (_) {},
          ),
          'mixer': () =>
              MixerPanel(editor: editor, levels: ValueNotifier({'master': .5})),
          'automation': () => AudioAutomation(
            anim: const ClipAnim().withKey('volume', audio.sourceInMs, 1),
            inMs: audio.sourceInMs,
            outMs: audio.sourceOutMs,
            sourceMs: audio.sourceInMs,
            onChanged: (_) {},
            onSeekSource: (_) {},
          ),
        };
        final failures = <String>[];
        Future<void> check(String name, Widget w) async {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 900),
                textScaler: TextScaler.linear(1.4),
              ),
              child: host(w),
            ),
          );
          await tester.pump();
          final error = tester.takeException();
          if (error != null) {
            failures.add(
              '$name: ${(error as FlutterError).toStringDeep().split('\n').where((l) => l.contains('.dart:') || l.contains('overflowed')).take(3).join(' | ')}',
            );
          }
          while (tester.takeException() != null) {}
        }

        for (final e in panels.entries) {
          await check(e.key, e.value());
        }
        for (final tab in [
          'Presets',
          'Clean-up',
          'EQ',
          'Dynamics',
          'Space',
          'Pan & pitch',
        ]) {
          var fx = const AudioFx()
              .withSectionOn('eq')
              .withSectionOn('denoise')
              .withSectionOn('hum')
              .withSectionOn('gate')
              .withSectionOn('comp')
              .withSectionOn('limiter')
              .withSectionOn('chorus')
              .withSectionOn('echo')
              .withSectionOn('reverb');
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 900),
                textScaler: TextScaler.linear(1.4),
              ),
              child: StatefulBuilder(
                builder: (_, set) => host(
                  AudioFxEditor(fx: fx, onChanged: (v) => set(() => fx = v)),
                ),
              ),
            ),
          );
          await tester.scrollUntilVisible(
            find.text(tab),
            60,
            scrollable: find
                .descendant(
                  of: find.byType(ChipStrip).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.tap(find.text(tab));
          await tester.pump();
          final error = tester.takeException();
          if (error != null) {
            failures.add(
              'fx $tab: ${(error as FlutterError).toStringDeep().split('\n').where((l) => l.contains('.dart:') || l.contains('overflowed')).take(3).join(' | ')}',
            );
          }
          while (tester.takeException() != null) {}
        }
        for (final tab in ['Effects', 'Automation']) {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 900),
                textScaler: TextScaler.linear(1.4),
              ),
              child: host(
                AudioPanel(editor: editor, voice: false, clip: audio),
              ),
            ),
          );
          await tester.scrollUntilVisible(
            find.text(tab),
            60,
            scrollable: find
                .descendant(
                  of: find.byType(ChipStrip).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.tap(find.text(tab));
          await tester.pump();
          final error = tester.takeException();
          if (error != null) {
            failures.add(
              'audio $tab: ${(error as FlutterError).toStringDeep().split('\n').where((l) => l.contains('.dart:') || l.contains('overflowed')).take(3).join(' | ')}',
            );
          }
          while (tester.takeException() != null) {}
        }
        expect(failures, isEmpty);
      },
    );
  });
}
