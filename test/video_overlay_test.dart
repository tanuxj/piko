import 'dart:io';

import 'package:flutter/gestures.dart' as gestures;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/overlay_sheet.dart';
import 'package:piko/ui/overlay_guide.dart';

import 'audio_test.dart' show withAudio;

const overlayAsset = MediaAsset(
  id: 'pip',
  name: 'camera.mp4',
  path: '/owned/camera.mp4',
  durationMs: 10000,
  width: 1080,
  height: 1920,
);
VideoOverlay placement() => const VideoOverlay(
  assetId: 'pip',
  sourceInMs: 500,
  sourceOutMs: 9500,
  startMs: 2000,
).fit(16 / 9, 9 / 16);
PikoProject layered() => withAudio().copyWith(
  assets: [...withAudio().assets, overlayAsset],
  overlay: placement(),
);

void main() {
  test(
    'portrait overlay fits the canvas without changing project or sound timing',
    () {
      final project = layered(), layer = project.overlay!;
      expect(layer.height(16 / 9, 9 / 16), lessThanOrEqualTo(1));
      expect(layer.x + layer.width, lessThanOrEqualTo(1));
      expect(layer.y + layer.height(16 / 9, 9 / 16), lessThanOrEqualTo(1));
      expect(layer.volume, 0);
      expect(layer.visibleMs(project.durationMs), 6000);
      expect(project.durationMs, withAudio().durationMs);
      expect(project.audio!.toJson(), withAudio().audio!.toJson());
      expect(PikoProject.fromJson(project.toJson()).toJson(), project.toJson());
      final payload =
          (NativeMedia().projectPayload(project)['overlays'] as List).single
              as Map;
      expect(payload['path'], overlayAsset.path);
      expect(payload['sourceWidth'], 1080);
      expect(payload['sourceOutMs'], 9500);
    },
  );
  test('old schemas gain no overlay; dormant placement retains its source', () {
    final json = layered().toJson()..['schemaVersion'] = 12;
    expect(PikoProject.fromJson(json).overlay, isNull);
    final outside = layered().copyWith(
      overlay: placement().copyWith(startMs: 20000),
    );
    expect(outside.overlay!.visibleMs(outside.durationMs), 0);
    expect(PikoProject.fromJson(outside.toJson()).overlay!.sourceOutMs, 9500);
  });
  test(
    'invalid references, ranges, nonfinite values and off-canvas geometry fail',
    () {
      for (final bad in [
        placement().copyWith(x: -.01),
        placement().copyWith(y: 1),
        placement().copyWith(width: 1),
        placement().copyWith(opacity: double.nan),
        placement().copyWith(volume: 1.1),
        placement().copyWith(sourceInMs: -1),
        placement().copyWith(sourceOutMs: 10001),
        placement().copyWith(startMs: -1),
        placement().copyWith(sourceOutMs: 500),
      ]) {
        expect(() => layered().copyWith(overlay: bad), throwsFormatException);
      }
      expect(
        () => withAudio().copyWith(overlay: placement()),
        throwsFormatException,
      );
      expect(
        () => withAudio().copyWith(
          overlay: const VideoOverlay(
            assetId: 'music',
            sourceInMs: 0,
            sourceOutMs: 100,
          ),
        ),
        throwsFormatException,
      );
    },
  );
  test('add replace edit remove each undo once and save with all other tracks intact', () async {
    final dir = Directory.systemTemp.createTempSync('piko-overlay-');
    final repo = ProjectRepository(dir);
    final editor = EditorController(withAudio(), repo);
    try {
      editor.addOverlay(overlayAsset, 2000);
      final first = editor.project.overlay!;
      editor.updateOverlay(first.copyWith(opacity: .4, volume: .5));
      editor.undo();
      expect(editor.project.overlay!.opacity, 1);
      editor.redo();
      expect(editor.project.overlay!.opacity, .4);
      editor.removeOverlay();
      expect(editor.project.overlay, isNull);
      editor.undo();
      expect(editor.project.overlay!.opacity, .4);
      editor.addOverlay(
        const MediaAsset(
          id: 'replacement',
          name: 'other.mp4',
          path: '/owned/other.mp4',
          durationMs: 3000,
          width: 640,
          height: 360,
        ),
        3000,
      );
      // A second layer that overlaps the first goes on a new track above it.
      expect(editor.project.overlays.map((o) => o.assetId), [
        'pip',
        'replacement',
      ]);
      expect(editor.project.overlays.map((o) => o.track), [0, 1]);
      editor.undo();
      expect(editor.project.overlays.single.assetId, 'pip');
      expect(editor.project.audio!.toJson(), withAudio().audio!.toJson());
      await editor.flush();
      final saved = File(
        '${repo.directoryFor(editor.project.id).path}/project.json',
      );
      expect(saved.readAsStringSync(), contains('"overlays"'));
    } finally {
      editor.dispose();
      dir.deleteSync(recursive: true);
    }
  });
  testWidgets('overlay sheet stages edits; cancel and apply are explicit', (
    tester,
  ) async {
    VideoOverlay? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showModalBottomSheet<VideoOverlay>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => OverlaySheet(project: layered()),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider).at(1);
    (tester.widget<Slider>(slider)).onChanged!(.4);
    await tester.pump();
    await tester.tap(find.byTooltip('Cancel overlay changes'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    (tester.widget<Slider>(find.byType(Slider).at(1))).onChanged!(.4);
    await tester.pump();
    await tester.ensureVisible(find.text('Apply overlay'));
    await tester.tap(find.text('Apply overlay'));
    await tester.pumpAndSettle();
    expect(result!.opacity, .4);
    expect(layered().overlay!.opacity, 1);
  });
  testWidgets('drag commits once, clamps, and cancels retired drafts', (
    tester,
  ) async {
    final results = <VideoOverlay>[];
    var project = withAudio().copyWith(
      overlay: const VideoOverlay(
        assetId: 'asset',
        sourceInMs: 0,
        sourceOutMs: 3000,
        x: .2,
        y: .2,
      ),
    );
    Widget host() => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 225,
            child: OverlayGuide(
              project: project,
              onBegin: () {},
              onApply: results.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host());
    final gesture = await tester.startGesture(const Offset(100, 60));
    await gesture.moveBy(const Offset(30, 20));
    await tester.pump();
    expect(results, isEmpty);
    await gesture.moveBy(const Offset(500, 500));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(results, hasLength(1));
    expect(results.single.x, .65);
    expect(results.single.y, .65);
    final cancelled = await tester.startGesture(const Offset(100, 60));
    await cancelled.moveBy(const Offset(30, 20));
    await tester.pump();
    project = project.copyWith(name: 'Retired draft');
    await tester.pumpWidget(host());
    await cancelled.up();
    await tester.pump();
    expect(results, hasLength(1));
  });
  testWidgets(
    'corner resize keeps aspect, commits once, and pointer cancellation discards',
    (tester) async {
      final results = <VideoOverlay>[];
      final project = withAudio().copyWith(
        overlay: const VideoOverlay(
          assetId: 'asset',
          sourceInMs: 0,
          sourceOutMs: 3000,
          x: .2,
          y: .2,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 225,
                child: OverlayGuide(
                  project: project,
                  onBegin: () {},
                  onApply: results.add,
                ),
              ),
            ),
          ),
        ),
      );
      final handle = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Resize video overlay',
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(20, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(40, 20));
      await tester.pump();
      expect(results, isEmpty);
      await gesture.up();
      await tester.pump();
      expect(results, hasLength(1));
      expect(results.single.width, greaterThan(.35));
      expect(results.single.x, .2);
      expect(results.single.y, .2);
      results.single.validate(
        durationMs: 10000,
        projectAspect: 16 / 9,
        sourceAspect: 16 / 9,
      );
      final cancelled = await tester.startGesture(tester.getCenter(handle));
      await cancelled.moveBy(const Offset(-20, -20));
      await tester.pump();
      await cancelled.cancel();
      await tester.pump();
      expect(results, hasLength(1));
    },
  );
  testWidgets('resize accumulates batched pointer updates before a redraw', (
    tester,
  ) async {
    final results = <VideoOverlay>[];
    final project = withAudio().copyWith(
      overlay: const VideoOverlay(
        assetId: 'asset',
        sourceInMs: 0,
        sourceOutMs: 3000,
        x: .1,
        y: .1,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 225,
              child: OverlayGuide(
                project: project,
                onBegin: () {},
                onApply: results.add,
              ),
            ),
          ),
        ),
      ),
    );
    final handle = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Resize video overlay',
    );
    final detector = tester.widget<GestureDetector>(
      find.ancestor(of: handle, matching: find.byType(GestureDetector)).first,
    );
    var corner = const Offset(180, 101.25);
    detector.onPanStart!(gestures.DragStartDetails(globalPosition: corner));
    for (final delta in const [
      Offset(30, 10),
      Offset(30, 20),
      Offset(40, 30),
    ]) {
      corner += delta;
      detector.onPanUpdate!(
        gestures.DragUpdateDetails(delta: delta, globalPosition: corner),
      );
    }
    expect(results, isEmpty);
    detector.onPanEnd!(gestures.DragEndDetails());
    await tester.pump();
    expect(results, hasLength(1));
    // The corner travels (100,60) in a 400x225 canvas, projected onto its aspect ratio.
    expect(results.single.width, closeTo(.35 + 53500 / 210625, 1e-10));
    expect(results.single.x, .1);
    expect(results.single.y, .1);
  });
}
