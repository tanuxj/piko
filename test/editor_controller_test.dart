import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;

class _FailingRepository extends ProjectRepository {
  _FailingRepository(super.root);
  bool fail = true;
  @override
  Future<void> save(PikoProject project) => fail
      ? Future.error(const FileSystemException('Disk full'))
      : super.save(project);
}

void main() {
  late Directory directory;
  late ProjectRepository repository;
  late EditorController editor;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('piko-editor-');
    repository = ProjectRepository(directory);
    editor = EditorController(fixtureProject(), repository);
  });
  tearDown(() async {
    await editor.flush();
    editor.dispose();
    await directory.delete(recursive: true);
  });

  test(
    'split preserves source continuity and survives save, undo and redo',
    () async {
      expect(editor.split(3000), isTrue);
      expect(editor.project.clips.map((clip) => clip.durationMs), [3000, 5000]);
      expect(
        editor.project.clips[0].sourceOutMs,
        editor.project.clips[1].sourceInMs,
      );
      expect(editor.project.durationMs, 8000);
      final rightId = editor.selectedId!;
      editor.trim(rightId, 4500, 8000);
      expect(editor.project.durationMs, 6500);
      editor.undo();
      expect(editor.project.durationMs, 8000);
      editor.undo();
      expect(editor.project.clips.length, 1);
      editor.redo();
      editor.redo();
      await editor.flush();
      final reopened = (await repository.load()).projects.single;
      expect(reopened.durationMs, 6500);
      expect(reopened.clips[1].sourceInMs, 4500);
      expect(reopened.assets.single.durationMs, 10000);
    },
  );

  test('splits reject clip edges and do not add history', () {
    expect(editor.split(0), isFalse);
    expect(editor.split(50), isFalse);
    expect(editor.split(7950), isFalse);
    expect(editor.canUndo, isFalse);
  });

  test('reorder and removal preserve media and clear stale redo branches', () {
    editor.split(3000);
    final right = editor.selectedId;
    editor.moveSelected(-1);
    expect(editor.project.clips.first.id, right);
    editor.removeSelected();
    expect(editor.project.clips.length, 1);
    expect(editor.project.assets.length, 1);
    editor.undo();
    expect(editor.project.clips.length, 2);
    expect(editor.canRedo, isTrue);
    editor.select(editor.project.clips.first.id);
    editor.moveSelected(1);
    expect(editor.canRedo, isFalse);
    expect(editor.project.durationMs, 8000);
  });

  test('save failures are visible, retain edits, and can be retried', () async {
    final failing = _FailingRepository(directory);
    final controller = EditorController(fixtureProject(), failing);
    controller.split(3000);
    await expectLater(controller.flush(), throwsA(isA<FileSystemException>()));
    expect(controller.project.clips.length, 2);
    expect(controller.saveError, isNotNull);
    failing.fail = false;
    controller.retrySave();
    await controller.flush();
    expect(controller.saveError, isNull);
    expect((await failing.load()).projects.single.clips.length, 2);
    controller.dispose();
  });
}
