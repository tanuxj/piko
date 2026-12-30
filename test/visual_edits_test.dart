import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/visual_sheets.dart';

import 'project_test.dart' show fixtureProject;

void main() {
  const transform = ClipTransform(
    rotation: 90,
    zoom: .8,
    x: .2,
    left: .25,
    flipHorizontal: true,
  );
  const title = ClipTitle(
    text: 'PIKO',
    sourceInMs: 2000,
    sourceOutMs: 6000,
    color: TitleColor.yellow,
    size: 72,
  );

  test('legacy clips migrate to identity and visual edits round trip', () {
    final legacy = fixtureProject().toJson()..['schemaVersion'] = 3;
    final clip = (legacy['clips'] as List).single as Map;
    clip.remove('transform');
    clip.remove('title');
    final migrated = PikoProject.fromJson(legacy);
    expect(migrated.clips.single.transform.zoom, 1);
    expect(migrated.clips.single.title, isNull);
    final edited = migrated.copyWith(
      clips: [
        migrated.clips.single.copyWith(transform: transform, title: title),
      ],
    );
    expect(PikoProject.fromJson(edited.toJson()).toJson(), edited.toJson());
    final payload = NativeMedia().projectPayload(edited);
    final nativeClip = (payload['clips'] as List).single as Map;
    expect(nativeClip['transform'], transform.toJson());
    expect(nativeClip['title'], title.toJson());
  });

  test('invalid crop, rotation, placement and title ranges are rejected', () {
    final project = fixtureProject();
    for (final value in [
      transform.copyWith(rotation: 45),
      transform.copyWith(zoom: double.nan),
      transform.copyWith(left: .5),
      transform.copyWith(x: 1.1),
      transform.copyWith(zoom: 3.1),
    ]) {
      expect(
        () => project.copyWith(
          clips: [project.clips.single.copyWith(transform: value)],
        ),
        throwsFormatException,
      );
    }
    for (final value in [
      title.copyWith(text: ''),
      title.copyWith(text: 'a\nb\nc\nd'),
      title.copyWith(sourceInMs: -1),
      title.copyWith(sourceOutMs: 10001),
      title.copyWith(size: double.infinity),
      title.copyWith(y: 2),
    ]) {
      expect(
        () => project.copyWith(
          clips: [project.clips.single.copyWith(title: value)],
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'split, trim, undo and reopen preserve source-anchored visual edits',
    () async {
      final directory = await Directory.systemTemp.createTemp('piko-visual-');
      final repository = ProjectRepository(directory);
      final editor = EditorController(fixtureProject(), repository);
      try {
        editor.updateTransform('clip', transform);
        editor.updateTitle('clip', title);
        expect(editor.split(3000), true);
        expect(
          editor.project.clips.every((c) => c.title!.text == 'PIKO'),
          true,
        );
        expect(
          editor.project.clips.every((c) => c.transform.rotation == 90),
          true,
        );
        editor.trim(editor.selectedId!, 7000, 9000);
        expect(editor.project.clips.last.title!.sourceOutMs, 6000);
        editor.undo();
        editor.updateTitle(editor.selectedId!, null);
        expect(editor.project.clips.last.title, isNull);
        editor.undo();
        editor.undo();
        expect(editor.project.clips.length, 1);
        editor.undo();
        expect(editor.project.clips.single.title, isNull);
        expect(editor.project.clips.single.transform.rotation, 90);
        editor.redo();
        await editor.flush();
        final saved = (await repository.load()).projects.single;
        expect(saved.clips.single.title!.toJson(), title.toJson());
        expect(saved.clips.single.transform.toJson(), transform.toJson());
        expect(saved.assets.single.durationMs, 10000);
      } finally {
        await editor.flush();
        editor.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  testWidgets('transform stages rotate/reset and commits only on Apply', (
    tester,
  ) async {
    ClipTransform? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showModalBottomSheet<ClipTransform>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) =>
                      const TransformSheet(initial: ClipTransform()),
                );
              },
              child: const Text('Open transform'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open transform'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rotate right'));
    await tester.pump();
    expect(result, isNull);
    expect(find.text('90° clockwise'), findsOneWidget);
    await tester.ensureVisible(find.text('Apply transform'));
    await tester.tap(find.text('Apply transform'));
    await tester.pumpAndSettle();
    expect(result!.rotation, 90);
  });

  testWidgets(
    'title editor returns styled source timing and supports removal',
    (tester) async {
      TitleEdit? result;
      final clip = fixtureProject().clips.single.copyWith(title: title);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showModalBottomSheet<TitleEdit>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => TitleSheet(clip: clip),
                  );
                },
                child: const Text('Open title'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open title'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Field notes');
      await tester.ensureVisible(find.text('Apply title'));
      await tester.tap(find.text('Apply title'));
      await tester.pumpAndSettle();
      expect(result!.title!.text, 'Field notes');
      expect(result!.title!.sourceInMs, 2000);
      expect(result!.title!.color, TitleColor.yellow);
      await tester.tap(find.text('Open title'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Remove title'));
      await tester.tap(find.text('Remove title'));
      await tester.pumpAndSettle();
      expect(result!.title, isNull);
    },
  );
}
