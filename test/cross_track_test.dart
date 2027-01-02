import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;

/// Dragging between V1 and the layer tracks (V2+).
void main() {
  late Directory dir;
  late EditorController editor;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_cross');
    // clip (8 s, 0..8000) + a second 4 s clip on the same asset.
    final base = fixtureProject();
    editor = EditorController(
      base.copyWith(
        clips: [
          ...base.clips,
          const TimelineClip(
            id: 'second',
            assetId: 'asset',
            sourceInMs: 0,
            sourceOutMs: 4000,
          ),
        ],
      ),
      ProjectRepository(dir),
    );
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  test('a V1 clip lifted to V2 keeps its time and leaves a gap on V1', () {
    expect(editor.project.startOf('second'), 8000);
    expect(editor.liftClipToOverlay('clip', 1000, 0), isNull);
    expect(editor.project.clips.map((c) => c.id), ['second']);
    // The other clip did not slide left.
    expect(editor.project.startOf('second'), 8000);
    final layer = editor.project.overlays.single;
    expect(layer.startMs, 1000);
    expect(layer.track, 0);
    expect(layer.durationMs, 8000);
    expect(layer.volume, 1);
  });

  test('the last main clip, a retimed clip and a full track are refused', () {
    expect(editor.liftClipToOverlay('clip', 0, 0), isNull);
    expect(editor.liftClipToOverlay('second', 0, 0), contains('main track'));
  });

  test('a layer dropped on V1 becomes a clip and the layer is gone', () {
    expect(editor.liftClipToOverlay('clip', 0, 0), isNull);
    final id = editor.project.overlays.single.id;
    expect(editor.dropOverlayToMain(id, 0), isNull);
    expect(editor.project.overlays, isEmpty);
    expect(editor.project.clips.length, 2);
    expect(editor.project.clips.first.assetId, 'asset');
    expect(editor.project.startOf(editor.project.clips.first.id), 0);
  });

  test('motion blur goes with a clip to a layer track and back', () {
    editor.updateTransform(
      'clip',
      editor.project.clips.first.transform.copyWith(blur: .7),
    );
    expect(editor.liftClipToOverlay('clip', 0, 0), isNull);
    final layer = editor.project.overlays.single;
    expect(layer.blur, .7);
    expect(editor.dropOverlayToMain(layer.id, 0), isNull);
    expect(editor.project.clips.any((c) => c.transform.blur == .7), isTrue);
  });

  test('lifting is one undo step', () {
    editor.liftClipToOverlay('clip', 0, 0);
    editor.undo();
    expect(editor.project.clips.length, 2);
    expect(editor.project.overlays, isEmpty);
  });
}
