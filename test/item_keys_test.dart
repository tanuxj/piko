import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/item_keys.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/sticker_panel.dart';

import 'editing_panels_test.dart' show controller;
import 'project_test.dart' show fixtureProject;

ClipAnim _x(List<(int, double)> keys) => ClipAnim({
  'x': [for (final (ms, v) in keys) Keyframe(ms, v)],
});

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
    dir = Directory.systemTemp.createTempSync('piko_item_keys');
    editor = EditorController(fixtureProject(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  group('sticker keyframes', () {
    test('round-trip through JSON and are left out when empty', () {
      const plain = Sticker(id: 'a', glyph: '🔥', startMs: 0, endMs: 2000);
      expect(plain.toJson().containsKey('keys'), isFalse);
      final keyed = plain.copyWith(keys: _x([(0, -.5), (1000, .5)]));
      final back = Sticker.fromJson(keyed.toJson());
      expect(back, keyed);
      expect(back == plain, isFalse);
      expect(back.keys.valueAt('x', 500, 0), closeTo(0, 1e-9));
    });

    test('only position, scale, rotation and opacity may be keyed', () {
      final bad = const Sticker(
        id: 'a',
        glyph: '🔥',
        startMs: 0,
        endMs: 2000,
      ).copyWith(keys: const ClipAnim({'fx0.a': [Keyframe(0, .5)]}));
      expect(bad.validate, throwsFormatException);
    });

    test('trimming the start keeps keys at their moment; moving keeps them relative', () {
      final s = editor.addSticker('🔥', 1000)!;
      editor.updateSticker(s.copyWith(keys: _x([(500, -.5), (1500, .5)])));
      final keyed = editor.project.stickers.single;
      editor.dragSticker(keyed, 'left', 400);
      final trimmed = editor.project.stickers.single;
      expect(trimmed.startMs, 1400);
      // The key that was at 1500 ms on the timeline (500 after 1000) is still at 1500.
      expect(trimmed.keys.keys('x').last.ms, 1100);
      editor.dragSticker(trimmed, 'move', 600);
      expect(editor.project.stickers.single.keys, trimmed.keys);
    });

    test('a duplicate moves its keyed path along with its resting place', () {
      final s = editor.addSticker('🔥', 0)!;
      editor.updateSticker(s.copyWith(keys: _x([(0, 0), (1000, .2)])));
      final copy = editor.duplicateSticker(s.id)!;
      expect(copy.keys.keys('x').map((k) => k.value), [
        closeTo(.15, 1e-9),
        closeTo(.35, 1e-9),
      ]);
    });

    test('at() shows the keyed pose; a drag keys animated properties only', () {
      final s = const Sticker(
        id: 'a',
        glyph: '🔥',
        startMs: 0,
        endMs: 4000,
        size: 200,
      ).copyWith(keys: _x([(0, -.5), (2000, .5)]));
      final shown = s.at(1000);
      expect(shown.x, closeTo(0, 1e-9));
      final moved = shown.copyWith(x: .3, y: .4, size: 300);
      final placed = s.placed(shown, moved, 1000, false);
      // x is animated: a key at 1000. y and size are not: their resting values change.
      expect(placed.keys.keys('x').map((k) => k.ms), [0, 1000, 2000]);
      expect(placed.keys.valueAt('x', 1000, 0), closeTo(.3, 1e-9));
      expect(placed.y, .4);
      expect(placed.size, 300);
      expect(placed.keys.animated('scale'), isFalse);
      // With auto-key everything that changed is keyed and the resting values stay.
      final auto = s.placed(shown, moved, 1000, true);
      expect(auto.y, 0);
      expect(auto.size, 200);
      expect(auto.keys.valueAt('y', 1000, 0), closeTo(.4, 1e-9));
      expect(auto.keys.valueAt('scale', 1000, 1), closeTo(1.5, 1e-9));
    });

    test('turning past 180 degrees keeps going the same way', () {
      final s = const Sticker(
        id: 'a',
        glyph: '🔥',
        startMs: 0,
        endMs: 4000,
        rotation: 170,
      ).copyWith(keys: const ClipAnim({'rotation': [Keyframe(0, 170)]}));
      final shown = s.at(1000);
      final placed = s.placed(shown, shown.copyWith(rotation: -170), 1000, false);
      expect(placed.keys.valueAt('rotation', 1000, 0), closeTo(190, 1e-9));
    });
  });

  group('text keyframes', () {
    ClipTitle title() => const ClipTitle(
      text: 'Hello',
      sourceInMs: 2000,
      sourceOutMs: 6000,
    );

    test('round-trip inside the clip and are checked', () {
      final t = title().copyWith(keys: _x([(2000, -.5), (4000, .5)]));
      editor.updateTitle('clip', t);
      final back = PikoProject.fromJson(editor.project.toJson());
      expect(back.clips.single.title!.keys, t.keys);
      expect(title().toJson().containsKey('keys'), isFalse);
      expect(
        () => title()
            .copyWith(keys: const ClipAnim({'volume': [Keyframe(0, 1)]}))
            .validate(10000),
        throwsFormatException,
      );
    });

    test('a drag keys the position once it is animated', () {
      final t = title().copyWith(keys: _x([(2000, -.5), (4000, .5)]));
      final moved = t.movedTo(.2, .1, 3000, false);
      expect(moved.keys.valueAt('x', 3000, 0), closeTo(.2, 1e-9));
      expect(moved.y, .1);
      expect(t.at(3000).x, closeTo(0, 1e-9));
    });

    test('reversing the clip mirrors the text and its keys', () {
      editor.updateTitle(
        'clip',
        title().copyWith(keys: _x([(2000, -.5), (3000, .5)])),
      );
      editor.reverseClip(
        'clip',
        const MediaAsset(
          id: 'rev',
          name: 'rev.mp4',
          path: '/media/rev.mp4',
          durationMs: 8000,
          width: 1920,
          height: 1080,
        ),
      );
      final t = editor.project.clips.single.title!;
      // The clip used 1000..9000; the text sat at 2000..6000, so it now sits at 3000..7000.
      expect((t.sourceInMs, t.sourceOutMs), (3000, 7000));
      // The key at 2000 (-0.5) is now at 9000 - 2000 = 7000.
      expect(t.keys.keys('x').map((k) => (k.ms, k.value)), [
        (6000, .5),
        (7000, -.5),
      ]);
      editor.project.validate();
    });
  });

  group('overlay layer keyframes', () {
    test('round-trip, survive a split and evaluate in source time', () {
      final layer = editor.addOverlay(_layerAsset, 1000);
      editor.updateOverlay(
        layer.copyWith(
          keys: ClipAnim({
            'x': const [Keyframe(0, -.5), Keyframe(2000, .5)],
            'opacity': const [Keyframe(0, 0), Keyframe(1000, 1)],
          }),
        ),
      );
      final back = PikoProject.fromJson(editor.project.toJson());
      expect(back.overlays.single.keys, editor.project.overlays.single.keys);
      final right = editor.splitOverlay(layer.id, 2000)!;
      // Keys are in source time, so the right half starts half-way through its animation.
      expect(right.keys, editor.project.overlays.first.keys);
      final shown = right.at(1500, 16 / 9, 16 / 9);
      expect(shown.centerX(), closeTo(.25, 1e-9));
      expect(shown.opacity, 1);
    });

    test('a drag on an animated layer keys its centre', () {
      final layer = editor.addOverlay(_layerAsset, 0);
      final keyed = layer.copyWith(keys: _x([(0, -.5), (2000, .5)]));
      final shown = keyed.at(1000, 16 / 9, 16 / 9);
      final moved = shown.copyWith(x: shown.x + .1, y: shown.y - .05);
      final placed = keyed.placed(shown, moved, 1000, false, 16 / 9, 16 / 9);
      expect(placed.keys.valueAt('x', 1000, 0), closeTo(.2, 1e-9));
      // y is not animated: the resting place moved up by the same amount.
      expect(placed.y, closeTo(layer.y - .05, 1e-9));
      expect(() => editor.updateOverlay(placed), returnsNormally);
    });
  });

  test('the ◆ button pins every property and leaves existing keys alone', () {
    final k = keyAllAt(_x([(500, .3)]), 500, {
      'x': .9,
      'y': .1,
      'scale': 1,
      'rotation': 0,
      'opacity': 1,
    });
    expect(k.tracks.keys, containsAll(['x', 'y', 'scale', 'rotation', 'opacity']));
    expect(k.keys('x').single.value, .3);
  });

  testWidgets('the sticker panel animates the selected sticker', (tester) async {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final editor =
        await tester.runAsync(() => controller(tester)) as EditorController;
    final s = editor.addSticker('🔥', 0)!;
    final sel = ValueNotifier<String?>(s.id);
    final pos = ValueNotifier<int>(600);
    final auto = ValueNotifier<bool>(false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: StickerPanel(
                editor: editor,
                selection: sel,
                position: pos,
                autoKey: auto,
                onSeek: (ms) => pos.value = ms,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('sticker-mode-keys')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-toggle')));
    await tester.pumpAndSettle();
    final keyed = editor.project.stickers.single;
    expect(keyed.keys.keys('x').single.ms, 600);
    expect(keyed.keys.keys('x').single.value, keyed.x);
    // The playhead moves; the same button now adds a second key there.
    pos.value = 1800;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('key-toggle')));
    await tester.pumpAndSettle();
    expect(editor.project.stickers.single.keys.keys('x').length, 2);
  });
}
