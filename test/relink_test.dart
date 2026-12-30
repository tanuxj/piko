import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/domain/relink.dart';
import 'package:piko/ui/relink_sheet.dart';

import 'transitions_test.dart' show transitionProject;

MediaAsset fresh(
  MediaAsset like, {
  int? durationMs,
  MediaKind? kind,
  int? width,
  int? height,
  String path = '/new/file.mp4',
}) => MediaAsset(
  id: 'new-id',
  name: 'replacement.mp4',
  path: path,
  durationMs: durationMs ?? like.durationMs,
  width: width ?? like.width,
  height: height ?? like.height,
  thumbnailPath: '/new/file.jpg',
  kind: kind ?? like.kind,
);

void main() {
  test('only used assets whose file is gone count as missing', () {
    final p = transitionProject();
    final a = p.assets.first;
    expect(MediaRelink.missing(p, (_) => true), isEmpty);
    expect(MediaRelink.missing(p, (path) => path != a.path).map((x) => x.id), [
      a.id,
    ]);
    // An unused asset's file going missing does not matter.
    final withSpare = p.copyWith(
      assets: [
        ...p.assets,
        MediaAsset(
          id: 'spare',
          name: 's.mp4',
          path: '/spare.mp4',
          durationMs: 1000,
          width: 10,
          height: 10,
        ),
      ],
    );
    expect(
      MediaRelink.missing(withSpare, (path) => path != '/spare.mp4'),
      isEmpty,
    );
  });

  test('a replacement must be the same kind and long enough for what the project uses', () {
    final p = transitionProject();
    final a = p.assets.first;
    final need = MediaRelink.requiredDurationMs(p, a.id);
    expect(need, 10000, reason: 'the last clip uses up to 10 s');
    expect(MediaRelink.problem(a, fresh(a, durationMs: need), need), isNull);
    expect(
      MediaRelink.problem(a, fresh(a, durationMs: need - 2000), need),
      contains('only'),
    );
    expect(
      MediaRelink.problem(a, fresh(a, kind: MediaKind.audio), need),
      contains('audio'),
    );
    expect(
      MediaRelink.problem(a, fresh(a, kind: MediaKind.image), need),
      contains('picture'),
    );
    expect(
      MediaRelink.warning(a, fresh(a, width: a.width * 2, height: a.height)),
      isNotNull,
    );
    expect(
      MediaRelink.warning(
        a,
        fresh(a, width: a.width * 2, height: a.height * 2),
      ),
      isNull,
    );
  });

  test('adopting keeps the old identity so every clip still points at it', () {
    final a = transitionProject().assets.first;
    final adopted = MediaRelink.adopt(a, fresh(a, durationMs: 30000));
    expect(adopted.id, a.id);
    expect(adopted.path, '/new/file.mp4');
    expect(adopted.durationMs, 30000);
    final still = MediaAsset(
      id: 'i',
      name: 'i.png',
      path: '/i.png',
      durationMs: 4000,
      width: 10,
      height: 10,
      kind: MediaKind.image,
    );
    expect(
      MediaRelink.adopt(
        still,
        fresh(still, durationMs: 10000, kind: MediaKind.image),
      ).durationMs,
      4000,
      reason: 'stills keep their hold',
    );
  });

  test(
    'relinkAsset swaps the file in one undo step and rejects unsuitable files',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko_rl');
      addTearDown(() => dir.delete(recursive: true));
      final editor = EditorController(
        transitionProject(),
        ProjectRepository(dir),
      );
      final a = editor.project.assets.first;
      expect(
        editor.relinkAsset(a.id, fresh(a, durationMs: 4000)),
        contains('only'),
      );
      expect(
        editor.project.assets.first.path,
        a.path,
        reason: 'nothing changed',
      );
      expect(editor.relinkAsset('nope', fresh(a)), contains('not part'));
      expect(editor.relinkAsset(a.id, fresh(a, durationMs: 20000)), isNull);
      final now = editor.project.assets.first;
      expect(
        (now.id, now.path, now.durationMs),
        (a.id, '/new/file.mp4', 20000),
      );
      expect(editor.project.clips.every((c) => c.assetId == a.id), isTrue);
      editor.undo();
      expect(editor.project.assets.first.path, a.path);
    },
  );

  testWidgets('sheet lists missing media, reports failures and successes', (
    tester,
  ) async {
    final p = transitionProject();
    final a = p.assets.first;
    final replies = [
      'That file is only 1.0 s long.',
      '!The picture shape is different.',
      null,
    ];
    var i = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RelinkSheet(
              missing: [a],
              onRelink: (_) async => replies[i++],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Missing media'), findsOneWidget);
    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(find.textContaining('only 1.0 s'), findsOneWidget);
    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(find.textContaining('shape is different'), findsOneWidget);
    expect(
      find.text('Choose file'),
      findsNothing,
      reason: 'linked, so the button goes away',
    );
    expect(find.text('Done'), findsOneWidget);
  });
}
