import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/export_options.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/group_clips_sheet.dart';

import 'project_test.dart' show fixtureProject;

TimelineClip clip(String id, int a, int b, {int gap = 0}) => TimelineClip(
  id: id,
  assetId: 'asset',
  sourceInMs: a,
  sourceOutMs: b,
  gapBeforeMs: gap,
);

VideoTransition join(String a, String b) =>
    VideoTransition(fromClipId: a, toClipId: b, durationMs: 400);

/// c1 c2 c3 c4 side by side (each joined by a 400 ms dissolve), then c5
/// after a one second gap.
PikoProject fiveClips() => fixtureProject().copyWith(
  clips: [
    clip('c1', 0, 2000),
    clip('c2', 2000, 4000),
    clip('c3', 4000, 6000),
    clip('c4', 6000, 8000),
    clip('c5', 8000, 9000, gap: 1000),
  ],
  transitions: [join('c1', 'c2'), join('c2', 'c3'), join('c3', 'c4')],
);

MediaAsset render(String id, int ms) => MediaAsset(
  id: id,
  name: '$id.mp4',
  path: '/media/$id.mp4',
  durationMs: ms,
  width: 1920,
  height: 1080,
);

String clipsJson(PikoProject p) =>
    jsonEncode([for (final c in p.clips) c.toJson()]);
String joinsJson(PikoProject p) => jsonEncode([
  for (final t in [
    ...p.transitions,
  ]..sort((a, b) => a.fromClipId.compareTo(b.fromClipId)))
    t.toJson(),
]);

void main() {
  test('only clips side by side can be grouped', () {
    final p = fiveClips();
    expect(Compounds.maxGroup(p, 0), 4);
    expect(Compounds.maxGroup(p, 3), 1);
    expect(Compounds.maxGroup(p, 4), 1);
    expect(Compounds.canGroup(p, 1, 3), isTrue);
    expect(Compounds.canGroup(p, 0, 1), isFalse);
    expect(Compounds.canGroup(p, 3, 2), isFalse); // c5 sits after a gap
    expect(Compounds.canGroup(p, 3, 9), isFalse);
  });

  test('the render holds just the group, with its inner transitions', () {
    final p = fiveClips().copyWith(
      stickers: [const Sticker(id: 's', glyph: '🔥', startMs: 0, endMs: 1000)],
    );
    final r = Compounds.renderProject(p, 1, 3);
    expect(r.clips.map((c) => c.id), ['c2', 'c3', 'c4']);
    expect(r.transitions.map((t) => t.fromClipId), ['c2', 'c3']);
    expect(r.stickers, isEmpty);
    expect(r.overlays, isEmpty);
    expect(r.originalAudioVolume, 1);
    expect(r.durationMs, Compounds.groupDurationMs(p, 1, 3));
    // 3 x 2 s minus two 0.4 s dissolves.
    expect(r.durationMs, 5200);
    expect(() => Compounds.renderProject(p, 3, 2), throwsArgumentError);
  });

  test('grouping keeps the timeline length and the joins outside', () {
    final p = fiveClips();
    final g = Compounds.group(p, 1, 3, render('r', 5200), id: 'g');
    expect(g.clips.map((c) => c.id), ['c1', 'g', 'c5']);
    expect(g.durationMs, p.durationMs);
    expect(g.transitionAfter('c1')!.toClipId, 'g');
    expect(g.transitions.length, 1);
    final group = g.clips[1];
    expect(group.compound!.clips.map((c) => c.id), ['c2', 'c3', 'c4']);
    expect(group.compound!.transitions.length, 2);
    // The inner clips' media still counts as used, so it is never cleaned up.
    expect(g.usedAssetIds, containsAll(['asset', 'r']));
    // Saved and loaded, the group is the same.
    final back = PikoProject.fromJson(g.toJson());
    expect(clipsJson(back), clipsJson(g));
  });

  test('a group taking a trailing join re-keys it', () {
    final p = fiveClips();
    final g = Compounds.group(p, 0, 3, render('r', 5200), id: 'g');
    expect(g.transitionAfter('g')!.toClipId, 'c4');
    g.validate();
  });

  test('break apart restores the clips and joins exactly', () {
    final p = fiveClips();
    final g = Compounds.group(p, 1, 3, render('r', 5200), id: 'g');
    final back = Compounds.breakApart(g, 'g', newId: () => 'x');
    expect(clipsJson(back), clipsJson(p));
    expect(joinsJson(back), joinsJson(p));
  });

  test('a gap before the group stays with it and comes back', () {
    final p = fiveClips().copyWith(
      clips: [
        clip('c1', 0, 2000),
        clip('c2', 2000, 4000, gap: 500),
        clip('c3', 4000, 6000),
      ],
      transitions: [join('c2', 'c3')],
    );
    final g = Compounds.group(p, 1, 2, render('r', 3600), id: 'g');
    expect(g.clips[1].gapBeforeMs, 500);
    expect(g.durationMs, p.durationMs);
    final back = Compounds.breakApart(g, 'g', newId: () => 'x');
    expect(clipsJson(back), clipsJson(p));
  });

  test('inner ids taken since are renamed on break apart', () {
    final p = fiveClips();
    var g = Compounds.group(p, 1, 3, render('r', 5200), id: 'g');
    // A copy of the group is broken apart first, taking the ids back.
    g = g.copyWith(
      clips: [
        ...g.clips,
        g.clips[1].copyWith(id: 'g2'),
      ],
    );
    var n = 0;
    final once = Compounds.breakApart(g, 'g', newId: () => 'n${n++}');
    final twice = Compounds.breakApart(once, 'g2', newId: () => 'n${n++}');
    final ids = twice.clips.map((c) => c.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(ids.where((i) => i.startsWith('n')).length, 3);
    twice.validate();
  });

  test('nested groups come apart one level at a time', () {
    final p = fiveClips();
    final inner = Compounds.group(p, 0, 2, render('r1', 3600), id: 'g1');
    final outer = Compounds.group(inner, 0, 3, render('r2', 7200), id: 'g2');
    expect(outer.usedAssetIds, containsAll(['asset', 'r1', 'r2']));
    outer.validate();
    final one = Compounds.breakApart(outer, 'g2', newId: () => 'x');
    expect(one.clips.first.id, 'g1');
    expect(one.clips.first.compound, isNotNull);
  });

  test('render size follows what the device can encode', () {
    expect(Compounds.renderResolution(null), 720);
    expect(
      Compounds.renderResolution(
        const ExportSupport({
          ExportCodec.h264: {720, 1080, 2160},
        }),
      ),
      1080,
    );
    expect(
      Compounds.renderResolution(
        const ExportSupport({
          ExportCodec.h264: {720},
        }),
      ),
      720,
    );
  });

  group('editor', () {
    EditorController make() => EditorController(
      fiveClips(),
      ProjectRepository(Directory.systemTemp.createTempSync('piko_group')),
    );

    test('group and break apart are one undo step each', () {
      final e = make();
      final before = clipsJson(e.project);
      final g = e.groupClips(0, 4, render('r', 6800));
      expect(e.selectedId, g.id);
      expect(e.project.clips.length, 2);
      e.undo();
      expect(clipsJson(e.project), before);
      e.redo();
      expect(e.breakApart(e.project.clips.first.id), isTrue);
      expect(clipsJson(e.project), before);
      expect(e.selectedId, 'c1');
      e.undo();
      expect(e.project.clips.first.compound, isNotNull);
      expect(e.breakApart('c5'), isFalse);
    });

    test('cutting a group makes two plain clips', () {
      final e = make();
      final g = e.groupClips(0, 4, render('r', 6800));
      e.select(g.id);
      expect(e.split(3000), isTrue);
      expect(e.project.clips.take(2).every((c) => c.compound == null), isTrue);
      e.project.validate();
    });
  });

  testWidgets('the sheet counts clips and returns the choice', (tester) async {
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showModalBottomSheet<int>(
              context: context,
              isScrollControlled: true,
              builder: (_) =>
                  GroupClipsSheet(most: 4, durationMsFor: (n) => n * 1000),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('2 clips · 2.0 s'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group-more')));
    await tester.tap(find.byKey(const ValueKey('group-more')));
    await tester.pump();
    expect(find.text('4 clips · 4.0 s'), findsOneWidget);
    // Cannot go past the clips available.
    await tester.tap(find.byKey(const ValueKey('group-more')));
    await tester.pump();
    expect(find.text('4 clips · 4.0 s'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group-apply')));
    await tester.pumpAndSettle();
    expect(result, 4);
  });
}
