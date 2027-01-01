import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/cutout_panel.dart';

import 'project_test.dart' show fixtureProject;

const _cut = ClipCutout(matte: '/p/mattes/a.pkm', fromMs: 1000, toMs: 9000);

const _layerAsset = MediaAsset(
  id: 'layer',
  name: 'layer.mp4',
  path: '/media/layer.mp4',
  durationMs: 6000,
  width: 1920,
  height: 1080,
);

void main() {
  late Directory dir;
  late EditorController editor;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_cutout');
    editor = EditorController(fixtureProject(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  group('the cut-out setting', () {
    test('round-trips through JSON and writes only what is set', () {
      expect(_cut.toJson().containsKey('bg'), isFalse);
      expect(_cut.toJson().containsKey('color'), isFalse);
      const coloured = ClipCutout(
        matte: '/p/m.pkm',
        fromMs: 0,
        toMs: 500,
        background: CutoutBackground.color,
        color: 0xFF1E63FF,
        feather: .6,
        invert: true,
      );
      expect(ClipCutout.fromJson(coloured.toJson()), coloured);
      expect(ClipCutout.fromJson(_cut.toJson()), _cut);
      expect(ClipCutout.fromJson({'matte': 'x', 'from': 5, 'to': 1}), isNull);
      expect(ClipCutout.fromJson({'from': 0, 'to': 1}), isNull);
    });

    test('knows when the clip uses footage it was not made for', () {
      expect(_cut.stale(1000, 9000), isFalse);
      expect(_cut.stale(2000, 8000), isFalse);
      expect(_cut.stale(500, 9000), isTrue);
      expect(_cut.stale(1000, 9500), isTrue);
    });

    test('is saved with the clip and sent to the native side', () {
      editor.updateCutout('clip', _cut);
      final restored = PikoProject.fromJson(editor.project.toJson());
      expect(restored.clips.single.cutout, _cut);
      final payload = NativeMedia().projectPayload(editor.project);
      final clip = (payload['clips'] as List).single as Map;
      expect(clip['cutout'], _cut.toJson());
      editor.updateCutout('clip', null);
      expect(editor.project.clips.single.cutout, isNull);
      expect(editor.project.clips.single.toJson().containsKey('cutout'), isFalse);
    });

    test('an overlay layer carries its own', () {
      final layer = editor.addOverlay(_layerAsset, 0);
      const cut = ClipCutout(matte: '/p/mattes/b.pkm', fromMs: 0, toMs: 6000);
      editor.updateOverlayCutout(layer.id, cut);
      expect(editor.project.overlays.single.cutout, cut);
      final payload = NativeMedia().projectPayload(editor.project);
      final sent = (payload['overlays'] as List).single as Map;
      expect(sent['cutout'], cut.toJson());
      expect(
        PikoProject.fromJson(editor.project.toJson()).overlays.single.cutout,
        cut,
      );
    });

    test('is dropped when the clip moves to other footage', () {
      editor.updateCutout('clip', _cut);
      editor.replaceClipMedia(
        'clip',
        const MediaAsset(
          id: 'other',
          name: 'other.mp4',
          path: '/media/other.mp4',
          durationMs: 12000,
          width: 1920,
          height: 1080,
        ),
      );
      expect(editor.project.clips.single.cutout, isNull);
    });

    test('only videos up to three minutes can be processed', () {
      final video = editor.project.assets.single;
      expect(editor.cutoutProblem(video, 0, 8000), isNull);
      expect(editor.cutoutProblem(video, 0, 200000), contains('180 seconds'));
      const photo = MediaAsset(
        id: 'p',
        name: 'p.jpg',
        path: '/media/p.jpg',
        durationMs: 3000,
        width: 100,
        height: 100,
        kind: MediaKind.image,
      );
      expect(editor.cutoutProblem(photo, 0, 3000), contains('videos'));
    });

    test('a duplicated project points at its own copy of the matte', () async {
      final repo = ProjectRepository(dir);
      final projectDir = repo.directoryFor(editor.project.id);
      final matte = File('${projectDir.path}/mattes/a.pkm')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      editor.updateCutout(
        'clip',
        ClipCutout(matte: matte.path, fromMs: 1000, toMs: 9000),
      );
      final copy = await repo.duplicate(editor.project);
      final path = copy.clips.single.cutout!.matte;
      expect(path, isNot(matte.path));
      expect(path, startsWith(repo.directoryFor(copy.id).path.replaceAll('\\', '/')));
      expect(File(path).readAsBytesSync(), [1, 2, 3]);
    });
  });

  group('the Remove background panel', () {
    Future<List<Object?>> pump(
      WidgetTester tester, {
      ClipCutout? cutout,
      double? progress,
      bool stale = false,
    }) async {
      final calls = <Object?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CutoutPanel(
                cutout: cutout,
                progress: progress,
                stale: stale,
                onStart: () => calls.add('start'),
                onCancel: () => calls.add('cancel'),
                onChanged: calls.add,
              ),
            ),
          ),
        ),
      );
      return calls;
    }

    testWidgets('starts with one button', (tester) async {
      final calls = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('cutout-start')));
      expect(calls, ['start']);
    });

    testWidgets('shows progress with a cancel while it runs', (tester) async {
      final calls = await pump(tester, progress: .42);
      expect(find.text('Finding people… 42%'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cutout-cancel')));
      expect(calls, ['cancel']);
    });

    testWidgets('then offers the background, edge and invert', (tester) async {
      final calls = await pump(tester, cutout: _cut);
      expect(find.text('Black'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cutout-bg-blur')));
      expect((calls.last as ClipCutout).background, CutoutBackground.blur);
      await tester.tap(find.byKey(const ValueKey('cutout-invert')));
      expect((calls.last as ClipCutout).invert, isTrue);
      await tester.tap(find.byKey(const ValueKey('cutout-off')));
      expect(calls.last, isNull);
    });

    testWidgets('colour swatches appear for a colour background', (tester) async {
      final calls = await pump(
        tester,
        cutout: _cut.copyWith(background: CutoutBackground.color),
      );
      await tester.tap(find.bySemanticsLabel('#1e63ff'));
      expect((calls.last as ClipCutout).color, 0xFF1E63FF);
    });

    testWidgets('asks to update when the clip was trimmed wider', (tester) async {
      final calls = await pump(tester, cutout: _cut, stale: true);
      await tester.tap(find.byKey(const ValueKey('cutout-update')));
      expect(calls, ['start']);
    });
  });
}
