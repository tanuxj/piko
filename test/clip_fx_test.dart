import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/visual_sheets.dart';

import 'transitions_test.dart' show transitionProject;

void main() {
  test('defaults stay out of the JSON; effects round trip; old clips load', () {
    final project = transitionProject(dissolve: false);
    expect(project.clips.first.toJson().containsKey('fx'), isFalse);
    final styled = project.copyWith(
      clips: [
        project.clips.first.copyWith(
          fx: const ClipFx(
            look: FilterLook.tealOrange,
            lookAmount: .6,
            grain: .3,
            vignette: .4,
            blur: .1,
          ),
        ),
        ...project.clips.skip(1),
      ],
    );
    final back = PikoProject.fromJson(styled.toJson());
    expect(back.clips.first.fx.toJson(), styled.clips.first.fx.toJson());
    expect(back.clips[1].fx.isDefault, isTrue);
    expect(ClipFx.fromJson({'look': 'lomo'}).look, FilterLook.none);
    expect(ClipFx.fromJson(null).isDefault, isTrue);
    expect(
      const ClipFx(look: FilterLook.sepia, lookAmount: 0).hasLook,
      isFalse,
    );
  });

  test('bad values are rejected by the model and the project', () {
    for (final bad in [
      const ClipFx(grain: 2),
      const ClipFx(blur: -.1),
      const ClipFx(vignette: double.nan),
      const ClipFx(lookAmount: 1.5),
    ]) {
      expect(bad.validate, throwsFormatException);
    }
    final project = transitionProject(dissolve: false);
    final badClips = [
      project.clips.first.copyWith(fx: const ClipFx(grain: 5)),
      ...project.clips.skip(1),
    ];
    expect(() => project.copyWith(clips: badClips), throwsFormatException);
    // A hand-edited file is rejected on load too.
    final json = project.toJson();
    ((json['clips'] as List).first as Map)['fx'] = {
      'look': 'sepia',
      'grain': 5,
    };
    expect(() => PikoProject.fromJson(json), throwsFormatException);
  });

  test('payload includes fx only when set; controller edits undo and survive a split', () async {
    final project = transitionProject(dissolve: false);
    var clips = NativeMedia().projectPayload(project)['clips'] as List;
    expect(clips.map((c) => (c as Map)['fx']), [null, null, null]);
    final dir = await Directory.systemTemp.createTemp('piko-fx-');
    final editor = EditorController(project, ProjectRepository(dir));
    try {
      expect(
        () => editor.updateFx('a', const ClipFx(blur: 3)),
        throwsFormatException,
      );
      editor.updateFx('a', const ClipFx(look: FilterLook.noir, vignette: .5));
      clips = NativeMedia().projectPayload(editor.project)['clips'] as List;
      expect((clips.first as Map)['fx'], containsPair('look', 'noir'));
      editor.updateFx(
        'a',
        const ClipFx(look: FilterLook.noir, vignette: .5),
      ); // no-op
      editor.select('a');
      expect(editor.split(1500), true);
      expect(editor.project.clips.length, 4);
      expect(editor.project.clips[1].fx.look, FilterLook.noir);
      editor.undo();
      editor.undo();
      expect(editor.project.clips.first.fx.isDefault, isTrue);
    } finally {
      editor.dispose();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets('effects sheet returns the chosen look and sliders', (
    tester,
  ) async {
    ClipFx? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await showModalBottomSheet<ClipFx>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const EffectsSheet(initial: ClipFx()),
                  ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sepia'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply effects'));
    await tester.tap(find.text('Apply effects'));
    await tester.pumpAndSettle();
    expect(result?.look, FilterLook.sepia);
    expect(result?.grain, 0);
  });
}
