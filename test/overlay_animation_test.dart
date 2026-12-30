import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/overlay_animation_sheet.dart';

import 'video_overlay_test.dart' show layered;

OverlayPose pose(
  OverlayAnimation a,
  int t, {
  int length = 3000000,
  bool positioning = false,
}) => a.sample(
  timeUs: t,
  startUs: 1000000,
  visibleUs: length,
  x: .1,
  y: .2,
  width: .35,
  height: .35,
  opacity: .6,
  positioning: positioning,
);

void main() {
  test(
    'linear fades multiply opacity and stay inside the exact visible window',
    () {
      const a = OverlayAnimation(
        enter: OverlayEffect.fade,
        exit: OverlayEffect.fade,
        enterMs: 1000,
        exitMs: 1000,
      );
      for (final entry in <int, double>{
        999999: 0,
        1000000: 0,
        1250000: .15,
        1500000: .3,
        2000000: .6,
        2500000: .6,
        3000000: .6,
        3500000: .3,
        3999999: .0000006,
        4000000: 0,
      }.entries) {
        expect(pose(a, entry.key).alpha, closeTo(entry.value, 1e-10));
      }
      expect(pose(a, 3500000).width, .35);
    },
  );
  test(
    'short placements fit both bookends in microseconds and retain requests',
    () {
      const a = OverlayAnimation(
        enter: OverlayEffect.fade,
        exit: OverlayEffect.slide,
        enterMs: 1000,
        exitMs: 2000,
      );
      expect(a.effective(1000001), (enterUs: 333333, exitUs: 666668));
      expect(a.effective(0), (enterUs: 0, exitUs: 0));
      expect(a.effective(-1), (enterUs: 0, exitUs: 0));
      expect(a.enterMs, 1000);
      expect(a.exitMs, 2000);
      expect(pose(a, 1333333, length: 1000001).alpha, .6);
    },
  );
  test('instant and zero-duration effects preserve the old static look', () {
    expect(pose(const OverlayAnimation(), 1000000).alpha, .6);
    const a = OverlayAnimation(
      enter: OverlayEffect.zoom,
      exit: OverlayEffect.slide,
      enterMs: 0,
      exitMs: 0,
    );
    expect(pose(a, 1000000).width, .35);
    expect(pose(a, 3999999).alpha, .6);
    expect(a.enabled, isFalse);
  });
  test('every slide starts completely offscreen with legal GL anchors', () {
    for (final edge in OverlayEdge.values) {
      final a = OverlayAnimation(
        enter: OverlayEffect.slide,
        exit: OverlayEffect.slide,
        enterMs: 1000,
        exitMs: 1000,
        enterEdge: edge,
        exitEdge: edge,
      );
      final start = pose(a, 1000000), middle = pose(a, 1500000);
      switch (edge) {
        case OverlayEdge.left:
          expect(start.x, closeTo(-.35, 1e-10));
          expect(middle.x, closeTo(-.125, 1e-10));
        case OverlayEdge.right:
          expect(start.x, 1);
          expect(middle.x, closeTo(.55, 1e-10));
        case OverlayEdge.top:
          expect(start.y, closeTo(-.35, 1e-10));
          expect(middle.y, closeTo(-.075, 1e-10));
        case OverlayEdge.bottom:
          expect(start.y, 1);
          expect(middle.y, closeTo(.6, 1e-10));
      }
      for (final p in [start, middle, pose(a, 3999999)]) {
        for (final v in [p.backgroundX, p.backgroundY, p.anchorX, p.anchorY]) {
          expect(v, inInclusiveRange(-1, 1));
        }
        expect(p.backgroundX - p.width * p.anchorX, closeTo(p.centerX, 1e-10));
        expect(p.backgroundY - p.height * p.anchorY, closeTo(p.centerY, 1e-10));
      }
    }
  });
  test(
    'zoom stays centered, fades, preserves aspect and avoids singular matrices',
    () {
      const a = OverlayAnimation(
        enter: OverlayEffect.zoom,
        exit: OverlayEffect.zoom,
        enterMs: 1000,
        exitMs: 1000,
      );
      for (final t in [
        1000000,
        1250000,
        1500000,
        1999999,
        2500000,
        3500000,
        3999999,
      ]) {
        final p = pose(a, t);
        expect(p.x + p.width / 2, closeTo(.275, 1e-10));
        expect(p.y + p.height / 2, closeTo(.375, 1e-10));
        expect(p.width / p.height, closeTo(1, 1e-10));
        expect(p.width, greaterThanOrEqualTo(.069999999));
        expect(p.alpha, inInclusiveRange(0, .6));
      }
      expect(pose(a, 1000000).alpha, 0);
      expect(pose(a, 1500000).width, closeTo(.21, 1e-10));
    },
  );
  test('backward seeks and resting-view positioning are stateless', () {
    const a = OverlayAnimation(
      enter: OverlayEffect.slide,
      exit: OverlayEffect.zoom,
      enterMs: 1500,
      exitMs: 1500,
    );
    final first = pose(a, 1300000);
    pose(a, 3900000);
    pose(a, 900000);
    final again = pose(a, 1300000);
    expect(again.x, first.x);
    expect(again.width, first.width);
    expect(again.alpha, first.alpha);
    final edit = pose(a, 1000000, positioning: true);
    expect([edit.x, edit.y, edit.width, edit.alpha], [.1, .2, .35, .6]);
    expect(pose(a, 999999, positioning: true).alpha, 0);
  });
  test(
    'schema 13 migrates instantly; schema 14 requires complete animation data',
    () {
      final project = layered().copyWith(
        overlay: layered().overlay!.copyWith(
          animation: const OverlayAnimation(
            enter: OverlayEffect.fade,
            exit: OverlayEffect.zoom,
            enterMs: 750,
            exitMs: 1250,
          ),
        ),
      );
      // Schemas 13-15 stored one layer under 'overlay'.
      final old = project.toJson()
        ..['schemaVersion'] = 13
        ..['overlay'] = (project.toJson()['overlays'] as List).first
        ..remove('overlays');
      expect(PikoProject.fromJson(old).overlay!.animation.enabled, isFalse);
      final restored = PikoProject.fromJson(project.toJson());
      expect(restored.toJson(), project.toJson());
      final bad = project.toJson();
      ((bad['overlays'] as List).first as Map).remove('animation');
      expect(() => PikoProject.fromJson(bad), throwsFormatException);
      for (final v in [-1, 10001]) {
        expect(
          () => project.copyWith(
            overlay: project.overlay!.copyWith(
              animation: OverlayAnimation(enterMs: v),
            ),
          ),
          throwsFormatException,
        );
      }
      final invalid = project.toJson();
      (((invalid['overlays'] as List).first as Map)['animation']
              as Map)['enter'] =
          'spin';
      expect(
        () => PikoProject.fromJson(invalid),
        throwsA(isA<ArgumentError>()),
      );
    },
  );
  test('animation survives trim, move, size, save, and one-step undo with sound intact', () async {
    final dir = Directory.systemTemp.createTempSync('piko-animation-');
    final editor = EditorController(layered(), ProjectRepository(dir));
    const a = OverlayAnimation(
      enter: OverlayEffect.fade,
      exit: OverlayEffect.slide,
      enterMs: 1500,
      exitMs: 2500,
    );
    try {
      final before = editor.project;
      editor.updateOverlay(before.overlay!.copyWith(animation: a));
      expect(editor.project.overlay!.animation.exit, OverlayEffect.slide);
      editor.undo();
      expect(editor.project.overlay!.animation.enabled, isFalse);
      editor.redo();
      expect(editor.project.overlay!.animation.enterMs, 1500);
      editor.updateOverlay(
        editor.project.overlay!.copyWith(
          sourceOutMs: 2500,
          startMs: 1000,
          width: .1,
        ),
      );
      expect(editor.project.overlay!.animation.toJson(), a.toJson());
      expect(editor.project.audio!.toJson(), before.audio!.toJson());
      expect(editor.project.ducking.toJson(), before.ducking.toJson());
      await editor.flush();
      expect(
        File(
          '${editor.repository.directoryFor(editor.project.id).path}/project.json',
        ).readAsStringSync(),
        contains('"enterMs":1500'),
      );
    } finally {
      editor.dispose();
      dir.deleteSync(recursive: true);
    }
  });
  test('equal animation drafts do not add history or trigger a save', () async {
    final dir = Directory.systemTemp.createTempSync('piko-animation-noop-');
    final editor = EditorController(layered(), ProjectRepository(dir));
    try {
      final before = editor.project;
      final equal = before.overlay!.copyWith(
        animation: OverlayAnimation.fromJson(
          before.overlay!.animation.toJson(),
        ),
      );
      expect(equal, before.overlay);
      expect(equal.hashCode, before.overlay.hashCode);
      editor.updateOverlay(equal);
      expect(identical(editor.project, before), isTrue);
      expect(editor.canUndo, isFalse);
      expect(editor.saving, isFalse);
      await editor.flush();
    } finally {
      editor.dispose();
      dir.deleteSync(recursive: true);
    }
  });
  testWidgets('presets, durations and reset stay staged until Apply', (
    tester,
  ) async {
    OverlayAnimation? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                applied = await showModalBottomSheet<OverlayAnimation>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => OverlayAnimationSheet(project: layered()),
                );
              },
              child: const Text('Open animation'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open animation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fade both'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('Entrance-1000')));
    await tester.pump();
    await tester.tap(find.byTooltip('Cancel overlay animation'));
    await tester.pumpAndSettle();
    expect(applied, isNull);
    await tester.tap(find.text('Open animation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slide both'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('Entrance-top')));
    await tester.tap(find.byKey(const ValueKey('Entrance-top')));
    await tester.pump();
    await tester.ensureVisible(find.text('Apply animation'));
    await tester.tap(find.text('Apply animation'));
    await tester.pumpAndSettle();
    expect(applied!.enter, OverlayEffect.slide);
    expect(applied!.enterEdge, OverlayEdge.top);
    await tester.tap(find.text('Open animation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zoom both'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reset animation'));
    await tester.tap(find.text('Reset animation'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply animation'));
    await tester.tap(find.text('Apply animation'));
    await tester.pumpAndSettle();
    expect(applied!.enabled, isFalse);
  });
  test(
    'positioning is a preview-only flag and is absent from export payloads',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('piko/media'), (
            call,
          ) async {
            if (call.method == 'load') {
              expect(
                (call.arguments as Map)['positioningOverlayId'],
                'overlay',
              );
            }
            return null;
          });
      try {
        final media = NativeMedia();
        await media.load(layered(), 2000, positioningOverlayId: 'overlay');
        expect(
          media.projectPayload(layered()).containsKey('positioningOverlayId'),
          isFalse,
        );
        expect(
          ((media.projectPayload(layered())['overlays'] as List).first
              as Map)['animation'],
          isA<Map>(),
        );
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('piko/media'), null);
      }
    },
  );
}
