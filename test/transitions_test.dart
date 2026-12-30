import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';

import 'support/timeline_host.dart';

import 'package:piko/ui/visual_sheets.dart';

import 'audio_fades_test.dart' show fadeProject;
import 'legacy_project.dart';

PikoProject transitionProject({bool dissolve = true}) {
  final base = fadeProject();
  final clip = base.clips.single;
  return base.copyWith(
    clips: [
      clip.copyWith(id: 'a', sourceInMs: 1000, sourceOutMs: 4000),
      clip.copyWith(id: 'b', sourceInMs: 4000, sourceOutMs: 7000),
      clip.copyWith(id: 'c', sourceInMs: 7000, sourceOutMs: 10000),
    ],
    transitions: dissolve
        ? const [
            VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: 1000),
            VideoTransition(fromClipId: 'b', toClipId: 'c', durationMs: 1000),
          ]
        : const [],
  );
}

Widget sheetHost(
  PikoProject project,
  ValueChanged<TransitionChoice?> onResult,
) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () async => onResult(
          await showModalBottomSheet<TransitionChoice>(
            context: context,
            isScrollControlled: true,
            builder: (_) => TransitionSheet(project: project, fromClipId: 'a'),
          ),
        ),
        child: const Text('Open transition'),
      ),
    ),
  ),
);

void main() {
  test(
    'schemas 1–6 retain cuts; schema 7 round trips transitions and other edits',
    () {
      final project = transitionProject();
      for (var version = 1; version <= 6; version++) {
        final json = legacyJson(project, version);
        json.remove('transitions');
        final restored = PikoProject.fromJson(json);
        expect(restored.transitions, isEmpty);
        expect(restored.durationMs, 9000);
        if (version >= 3) expect(restored.voice!.fadeInMs, 500);
        if (version >= 2) expect(restored.audio!.fadeOutMs, 2000);
        expect(restored.clips.first.color.warmth, .3);
      }
      expect(PikoProject.fromJson(project.toJson()).toJson(), project.toJson());
      final clips = NativeMedia().projectPayload(project)['clips'] as List;
      expect(clips.map((c) => (c as Map)['transitionInMs']), [0, 1000, 1000]);
    },
  );

  test('timing overlaps adjacent clips, caps short clips, and prevents triple overlap', () {
    final project = transitionProject();
    expect(project.timeline.startsMs, [0, 2000, 4000]);
    expect(project.durationMs, 7000);
    expect(project.startOf('b'), 2000);
    final short = project.copyWith(
      clips: [
        project.clips.first.copyWith(sourceOutMs: 1400),
        project.clips[1],
        project.clips[2],
      ],
    );
    expect(short.timeline.overlapsMs, [0, 400, 1000]);
    expect(short.transitionAfter('a')!.durationMs, 1000);
    expect(short.audio!.startMs, project.audio!.startMs);
    final layout = TimelineLayout([2000, 2000, 2000], [0, 2000, 2000]);
    expect(layout.startsMs, [0, 1000, 2000]);
    expect(layout.durationMs, 4000);
    expect(TimelineLayout([1, 1], [0, 1000]).overlapsMs, [0, 1]);
    expect(TimelineLayout([], []).durationMs, 0);
  });

  test(
    'non-adjacent, duplicated, negative and oversized transitions are rejected',
    () {
      final project = transitionProject(dissolve: false);
      for (final list in [
        [
          const VideoTransition(
            fromClipId: 'a',
            toClipId: 'c',
            durationMs: 1000,
          ),
        ],
        [const VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: 0)],
        [const VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: -1)],
        [
          const VideoTransition(
            fromClipId: 'a',
            toClipId: 'b',
            durationMs: 2001,
          ),
        ],
        List.filled(
          2,
          const VideoTransition(
            fromClipId: 'a',
            toClipId: 'b',
            durationMs: 1000,
          ),
        ),
      ]) {
        expect(
          () => project.copyWith(transitions: list),
          throwsFormatException,
        );
      }
    },
  );

  test('split preserves exterior joins; reorder/delete prune obsolete pairs and undo restores', () async {
    final directory = await Directory.systemTemp.createTemp('piko-joins-');
    final repository = ProjectRepository(directory);
    final editor = EditorController(transitionProject(), repository);
    try {
      editor.updateTransition('a', 'b', 1000);
      expect(editor.canUndo, false);
      expect(editor.split(2500), false);
      editor.select('b');
      expect(editor.split(2500), false);
      expect(editor.split(3500), true);
      final right = editor.selectedId!;
      expect(editor.project.durationMs, 7000);
      expect(editor.project.transitionAfter('a')!.toClipId, 'b');
      expect(editor.project.transitionAfter('b'), isNull);
      expect(editor.project.transitionAfter(right)!.toClipId, 'c');
      editor.undo();
      expect(editor.project.clips.length, 3);
      editor.moveClipTo('c', 1);
      expect(editor.project.transitions, isEmpty);
      editor.undo();
      expect(editor.project.transitions.length, 2);
      editor.select('b');
      editor.removeSelected();
      expect(editor.project.transitions, isEmpty);
      editor.undo();
      editor.updateTransition('a', 'b', 0);
      expect(editor.project.durationMs, 8000);
      editor.undo();
      expect(editor.project.durationMs, 7000);
      editor.redo();
      expect(editor.project.durationMs, 8000);
      editor.undo();
      await editor.flush();
      final saved = (await repository.load()).projects.single;
      expect(saved.toJson(), editor.project.toJson());
      expect(saved.voice!.fadeOutMs, 1000);
      expect(saved.audio!.fadeOutMs, 2000);
      expect(saved.clips.first.color.warmth, .3);
    } finally {
      await editor.flush();
      editor.dispose();
      await directory.delete(recursive: true);
    }
  });

  testWidgets(
    'transition sheet stages dissolve duration and applies one result',
    (tester) async {
      final project = transitionProject(dissolve: false);
      TransitionChoice? result;
      await tester.pumpWidget(sheetHost(project, (value) => result = value));
      await tester.tap(find.text('Open transition'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cross Dissolve'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(project.transitions, isEmpty);
      final slider = find.byKey(const ValueKey('transition-duration'));
      await tester.ensureVisible(slider);
      await tester.tapAt(tester.getCenter(slider));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply transition'));
      await tester.tap(find.text('Apply transition'));
      await tester.pumpAndSettle();
      expect(result?.durationMs, inInclusiveRange(900, 1150));
    },
  );

  testWidgets(
    'reset and cancel are staged; applying Cut removes the dissolve',
    (tester) async {
      TransitionChoice? result;
      await tester.pumpWidget(
        sheetHost(transitionProject(), (value) => result = value),
      );
      await tester.tap(find.text('Open transition'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reset to Cut'));
      await tester.tap(find.text('Reset to Cut'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.ensureVisible(find.byTooltip('Cancel changes'));
      await tester.tap(find.byTooltip('Cancel changes'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open transition'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cut'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply transition'));
      await tester.tap(find.text('Apply transition'));
      await tester.pumpAndSettle();
      expect(result?.durationMs, 0);
    },
  );

  testWidgets('fully overlapped clips each remain selectable', (tester) async {
    final base = transitionProject();
    final project = base.copyWith(
      clips: [
        base.clips[0].copyWith(sourceOutMs: 2000),
        base.clips[1].copyWith(sourceOutMs: 5000),
      ],
      transitions: const [
        VideoTransition(fromClipId: 'a', toClipId: 'b', durationMs: 1000),
      ],
    );
    final selected = <String>[];
    await tester.pumpWidget(timelineHost(project, onSelectClip: selected.add));
    await tester.pumpAndSettle();
    // Tap the outer edge of each tile, clear of the join button between them.
    await tester.tapAt(
      tester.getTopLeft(find.byKey(const ValueKey('clip-a'))) +
          const Offset(2, 12),
    );
    await tester.tapAt(
      tester.getTopRight(find.byKey(const ValueKey('clip-b'))) +
          const Offset(-2, 12),
    );
    expect(selected, ['a', 'b']);
  });

  testWidgets('timeline joins expose both pairs and respect disabled editing', (
    tester,
  ) async {
    String? join;
    Widget app(bool enabled) => timelineHost(
      transitionProject(),
      positionMs: 2500,
      enabled: enabled,
      onSelectTransition: (id) => join = id,
    );
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('transition-a')));
    expect(join, 'a');
    join = null;
    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('transition-b')));
    expect(join, isNull);
  });
}
