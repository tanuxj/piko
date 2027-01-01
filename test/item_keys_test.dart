import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/item_keys.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/key_graph.dart';
import 'package:piko/ui/keyframe_panel.dart';
import 'package:piko/ui/panels.dart';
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
      final bad = const Sticker(id: 'a', glyph: '🔥', startMs: 0, endMs: 2000)
          .copyWith(
            keys: const ClipAnim({
              'fx0.a': [Keyframe(0, .5)],
            }),
          );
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
      final s =
          const Sticker(
            id: 'a',
            glyph: '🔥',
            startMs: 0,
            endMs: 4000,
            rotation: 170,
          ).copyWith(
            keys: const ClipAnim({
              'rotation': [Keyframe(0, 170)],
            }),
          );
      final shown = s.at(1000);
      final placed = s.placed(
        shown,
        shown.copyWith(rotation: -170),
        1000,
        false,
      );
      expect(placed.keys.valueAt('rotation', 1000, 0), closeTo(190, 1e-9));
    });
  });

  group('text keyframes', () {
    ClipTitle title() =>
        const ClipTitle(text: 'Hello', sourceInMs: 2000, sourceOutMs: 6000);

    test('round-trip inside the clip and are checked', () {
      final t = title().copyWith(keys: _x([(2000, -.5), (4000, .5)]));
      editor.updateTitle('clip', t);
      final back = PikoProject.fromJson(editor.project.toJson());
      expect(back.clips.single.title!.keys, t.keys);
      expect(title().toJson().containsKey('keys'), isFalse);
      expect(
        () => title()
            .copyWith(
              keys: const ClipAnim({
                'volume': [Keyframe(0, 1)],
              }),
            )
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

    test('a masked layer can key its mask shape', () {
      final layer = editor.addOverlay(_layerAsset, 0);
      editor.updateOverlay(layer.copyWith(mask: const ClipMask()));
      final masked = editor.project.overlays.single;
      final target = overlayKeyTarget(editor, masked, 500, 16 / 9, 16 / 9);
      expect(target.props.map((p) => p.id), contains('mask.w'));
      final keyed = masked.copyWith(
        keys: const ClipAnim({
          'mask.w': [Keyframe(0, .3), Keyframe(1000, .9)],
        }),
      );
      expect(editor.updateOverlay(keyed), isTrue);
      expect(
        PikoProject.fromJson(editor.project.toJson()).overlays.single.keys,
        keyed.keys,
      );
      // Without a mask the shape is not offered.
      expect(
        overlayKeyTarget(
          editor,
          layer,
          500,
          16 / 9,
          16 / 9,
        ).props.map((p) => p.id),
        isNot(contains('mask.w')),
      );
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
    expect(
      k.tracks.keys,
      containsAll(['x', 'y', 'scale', 'rotation', 'opacity']),
    );
    expect(k.keys('x').single.value, .3);
  });

  testWidgets('the sticker panel animates the selected sticker', (
    tester,
  ) async {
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

  group('adjust (colour) keyframes', () {
    test('ranges match the native list', () {
      final native = File(
        'android/app/src/main/kotlin/app/piko/piko/KeyTracks.kt',
      ).readAsStringSync();
      for (final p in colorAnimProps) {
        String n(double v) => v.toStringAsFixed(0);
        expect(
          native,
          contains('"${p.id}" to (${n(p.min)}f..${n(p.max)}f)'),
          reason: p.id,
        );
      }
    });

    test('the Keyframes tool lists them with the clip\'s values at rest', () {
      editor.updateColor('clip', const ClipColor(contrast: .3));
      final props = animatablePropsFor(editor.project.clips.single);
      final contrast = props.firstWhere((p) => p.id == 'color.contrast');
      expect(contrast.label, 'Contrast');
      expect(contrast.neutral, .3);
      final target = clipKeyTarget(editor, editor.project.clips.single, 2000);
      expect(target.value(contrast), .3);
      // Without a key, a value change moves the resting setting.
      expect(target.writeRest!(contrast, .6), isTrue);
      expect(editor.project.clips.single.color.contrast, .6);
    });

    testWidgets(
      'Adjust keys a setting at the playhead and then edits that key',
      (tester) async {
        final editor =
            await tester.runAsync(() => controller(tester)) as EditorController;
        final id = editor.project.clips.first.id;
        editor.updateColor(id, const ClipColor(exposure: .5));
        Widget panel(int at) => MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdjustPanel(
                editor: editor,
                clip: editor.project.clips.first,
                sourceMs: at,
              ),
            ),
          ),
        );
        final start = editor.project.clips.first.sourceInMs;
        await tester.pumpWidget(panel(start + 100));
        await tester.tap(find.byKey(const ValueKey('adjust-key')));
        await tester.pumpWidget(panel(start + 100));
        var keys = editor.project.clips.first.anim.keys('color.exposure');
        expect(keys.map((k) => (k.ms, k.value)), [(start + 100, .5)]);
        expect(find.byIcon(Icons.diamond_rounded), findsOneWidget);
        await tester.pumpWidget(panel(start + 900));
        expect(find.textContaining('Animated'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('adjust-key')));
        await tester.pumpWidget(panel(start + 900));
        keys = editor.project.clips.first.anim.keys('color.exposure');
        expect(keys.length, 2);
        // Tapping the filled diamond removes the key under the playhead.
        await tester.tap(find.byKey(const ValueKey('adjust-key')));
        await tester.pumpWidget(panel(start + 900));
        expect(
          editor.project.clips.first.anim.keys('color.exposure').length,
          1,
        );
      },
    );
  });

  group('keyframe editor zoom and ease-all', () {
    Future<(List<int>, ValueNotifier<ClipAnim>)> open(
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final anim = ValueNotifier(
        const ClipAnim({
          'x': [Keyframe(0, -.5), Keyframe(5000, 0), Keyframe(10000, .5)],
        }),
      );
      final seeks = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ValueListenableBuilder<ClipAnim>(
                valueListenable: anim,
                builder: (_, a, _) => KeyframeEditor(
                  target: KeyTarget(
                    anim: a,
                    props: itemAnimProps(const {}),
                    inMs: 0,
                    outMs: 10000,
                    nowMs: 5000,
                    base: (p) => p.neutral,
                    onChanged: (n) => anim.value = n,
                  ),
                  autoKey: ValueNotifier(false),
                  onSeek: seeks.add,
                ),
              ),
            ),
          ),
        ),
      );
      return (seeks, anim);
    }

    testWidgets('zooming in shows a window around the playhead', (
      tester,
    ) async {
      final (seeks, _) = await open(tester);
      final graph = tester.getRect(find.byType(KeyGraph));
      // Empty graph near the right edge: the whole item first, then a quarter of it.
      final spot = Offset(graph.right - 14, graph.top + 30);
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 600));
      expect(seeks.last, greaterThan(9500));
      await tester.tap(find.byKey(const ValueKey('key-zoom-in')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('key-zoom-in')));
      await tester.pump();
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 600));
      expect(seeks.last, inInclusiveRange(6000, 6250));
      await tester.tap(find.byKey(const ValueKey('key-zoom-out')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('key-zoom-out')));
      await tester.pump();
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 600));
      expect(seeks.last, greaterThan(9500));
    });

    testWidgets('one easing can be applied to every key', (tester) async {
      final (_, anim) = await open(tester);
      // The playhead sits on the middle key, so it is selected.
      await tester.tap(find.text('Hold'));
      await tester.pump();
      expect(anim.value.keys('x')[1].interp, Interp.hold);
      await tester.tap(find.byKey(const ValueKey('key-ease-all')));
      await tester.pump();
      expect(anim.value.keys('x').map((k) => k.interp).toSet(), {Interp.hold});
    });
  });

  group('copy and paste animation', () {
    final props = itemAnimProps(const {});
    const moving = ClipAnim({
      'x': [Keyframe(2000, -.5), Keyframe(3000, .5)],
      'opacity': [Keyframe(2000, 0), Keyframe(2500, 1)],
    });

    test('keys keep their time from the item start on the new item', () {
      final c = AnimCopy.of(moving, props, 2000, 6000, 'sticker')!;
      expect(c.tracks['x']!.map((k) => k.ms), [0, 1000]);
      final pasted = c.pasteOn(const ClipAnim(), props, 500, 9000, 'sticker');
      expect(pasted.keys('x').map((k) => k.ms), [500, 1500]);
      expect(pasted.keys('opacity').map((k) => k.value), [0, 1]);
    });

    test('a motion longer than the item is squeezed to fit', () {
      final c = AnimCopy.of(moving, props, 2000, 6000, 'sticker')!;
      final pasted = c.pasteOn(const ClipAnim(), props, 0, 500, 'sticker');
      expect(pasted.keys('x').map((k) => k.ms), [0, 500]);
      expect(pasted.keys('opacity').map((k) => k.ms), [0, 250]);
    });

    test('positions only paste on the same kind; effect settings only on the same effect', () {
      final c = AnimCopy.of(moving, props, 2000, 6000, 'sticker')!;
      expect(c.countFor(props, 'sticker'), 2);
      expect(c.countFor(props, 'text'), 1);
      final onText = c.pasteOn(const ClipAnim(), props, 0, 5000, 'text');
      expect(onText.animated('x'), isFalse);
      expect(onText.animated('opacity'), isTrue);

      const glow = AnimProp('fx0.a', 'Glow · Amount', 0, 1, 0, '');
      const blur = AnimProp('fx0.a', 'Blur · Amount', 0, 1, 0, '');
      final fx = AnimCopy.of(
        const ClipAnim({
          'fx0.a': [Keyframe(0, .2), Keyframe(900, .8)],
        }),
        [glow],
        0,
        1000,
        'clip',
      )!;
      expect(fx.countFor([glow], 'clip'), 1);
      expect(fx.countFor([blur], 'clip'), 0);
    });

    test('keys outside the item are not copied', () {
      expect(AnimCopy.of(moving, props, 4000, 6000, 'sticker'), isNull);
    });

    testWidgets('Copy animation on one item, Paste animation on another', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      animClipboard.value = null;
      addTearDown(() => animClipboard.value = null);
      final first = ValueNotifier(moving);
      final second = ValueNotifier(const ClipAnim());
      Widget editorFor(ValueNotifier<ClipAnim> a, int inMs, String key) =>
          ValueListenableBuilder<ClipAnim>(
            key: ValueKey(key),
            valueListenable: a,
            builder: (_, v, _) => KeyframeEditor(
              target: KeyTarget(
                anim: v,
                props: props,
                inMs: inMs,
                outMs: inMs + 4000,
                nowMs: inMs,
                base: (p) => p.neutral,
                onChanged: (n) => a.value = n,
                kind: 'sticker',
              ),
              autoKey: ValueNotifier(false),
              onSeek: (_) {},
            ),
          );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  editorFor(first, 2000, 'a'),
                  editorFor(second, 10000, 'b'),
                ],
              ),
            ),
          ),
        ),
      );
      final paste = find.byKey(const ValueKey('anim-paste'));
      expect(tester.widget<TextButton>(paste.last).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('anim-copy')).first);
      await tester.pump();
      expect(find.text('Paste animation (2)'), findsNWidgets(2));
      await tester.ensureVisible(paste.last);
      await tester.tap(paste.last);
      await tester.pump();
      expect(second.value.keys('x').map((k) => k.ms), [10000, 11000]);
      expect(second.value.keys('opacity').map((k) => k.ms), [10000, 10500]);
    });
  });

  group('picking several keys', () {
    const p = AnimProp('x', 'Position X', -1, 1, 0, '');
    const keys = [
      Keyframe(0, -.5),
      Keyframe(1000, 0),
      Keyframe(2000, .5),
      Keyframe(3000, 1),
    ];

    test('a group moves together and stops at the keys that stay', () {
      final moved = moveKeys(keys, {1, 2}, 300, dv: .2, p: p, lo: 0, hi: 4000);
      expect(moved.map((k) => k.ms), [0, 1300, 2300, 3000]);
      expect(moved[1].value, closeTo(.2, 1e-9));
      expect(moved[3].value, 1);
      // Too far: it stops 20 ms before the next key that is not moving.
      final far = moveKeys(keys, {1, 2}, 5000, p: p, lo: 0, hi: 4000);
      expect(far.map((k) => k.ms), [0, 1980, 2980, 3000]);
      final early = moveKeys(keys, {0, 1}, -500, p: p, lo: 0, hi: 4000);
      expect(early.map((k) => k.ms), keys.map((k) => k.ms));
      // Values stay in range.
      expect(moveKeys(keys, {3}, 0, dv: 5, p: p, lo: 0, hi: 4000)[3].value, 1);
    });

    test('a group can be made faster or slower around its first key', () {
      final slower = stretchKeys(keys, {0, 1, 2}, 1.6, lo: 0, hi: 4000);
      expect(slower, isNull, reason: 'the third key would pass the fourth');
      expect(
        stretchKeys(keys, {0, 1, 2}, 1.25, lo: 0, hi: 4000)!.map((k) => k.ms),
        [0, 1250, 2500, 3000],
      );
      final all = stretchKeys(keys, {0, 1, 2, 3}, 1.25, lo: 0, hi: 4000)!;
      expect(all.map((k) => k.ms), [0, 1250, 2500, 3750]);
      final faster = stretchKeys(keys, {1, 2, 3}, .5, lo: 0, hi: 4000)!;
      expect(faster.map((k) => k.ms), [0, 1000, 1500, 2000]);
      expect(stretchKeys(keys, {1}, 2, lo: 0, hi: 4000), isNull);
    });

    testWidgets('Select several keys, then move, speed up and delete them', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final anim = ValueNotifier(const ClipAnim({'x': keys}));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ValueListenableBuilder<ClipAnim>(
                valueListenable: anim,
                builder: (_, a, _) => KeyframeEditor(
                  target: KeyTarget(
                    anim: a,
                    props: itemAnimProps(const {}),
                    inMs: 0,
                    outMs: 4000,
                    nowMs: 500,
                    base: (p) => p.neutral,
                    onChanged: (n) => anim.value = n,
                  ),
                  autoKey: ValueNotifier(false),
                  onSeek: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('key-multi')));
      await tester.pump();
      expect(find.textContaining('Tap keys'), findsOneWidget);
      // Pick the second and third keys in the strip.
      final strip = tester.getRect(find.byType(KeyStrip));
      for (final ms in [1000, 2000]) {
        await tester.tapAt(
          Offset(strip.left + strip.width * ms / 4000, strip.center.dy),
        );
        await tester.pump();
      }
      expect(find.textContaining('2 keys picked'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('key-multi-later')));
      await tester.pump();
      expect(anim.value.keys('x').map((k) => k.ms), [0, 1100, 2100, 3000]);
      await tester.tap(find.byKey(const ValueKey('key-multi-faster')));
      await tester.pump();
      expect(anim.value.keys('x').map((k) => k.ms), [0, 1100, 1900, 3000]);
      await tester.tap(find.text('Hold'));
      await tester.pump();
      expect(anim.value.keys('x')[1].interp, Interp.hold);
      expect(anim.value.keys('x')[2].interp, Interp.hold);
      expect(anim.value.keys('x')[0].interp, isNot(Interp.hold));
      await tester.tap(find.byKey(const ValueKey('key-multi-delete')));
      await tester.pump();
      expect(anim.value.keys('x').map((k) => k.ms), [0, 3000]);
      await tester.tap(find.byKey(const ValueKey('key-multi-all')));
      await tester.pump();
      expect(find.textContaining('2 keys picked'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

