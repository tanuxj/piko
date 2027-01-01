import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/look_store.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/look_preset.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/panels.dart';
import 'package:piko/ui/studio_components.dart' show PikoCategoryTabs;

import 'transitions_test.dart' show transitionProject;

const _grade = ClipGrade(
  shadows: .2,
  master: [CurvePoint(0, 0), CurvePoint(.5, .6), CurvePoint(1, 1)],
);

/// Clip 'a' with a full look, its own LUT and a keyframed effect plus a zoom key.
TimelineClip _styled(TimelineClip clip) => clip.copyWith(
  fx: const ClipFx(look: FilterLook.noir, lookAmount: .7, grain: .3),
  stack: const [EffectInstance('bloom', amount: .4), EffectInstance('vhs')],
  color: const ClipColor(contrast: .25, warmth: -.1),
  grade: _grade.withLut('/luts/a.cube', 'A'),
  anim: const ClipAnim()
      .withKey('fx0.a', 0, .1)
      .withKey('fx0.a', 800, .9)
      .withKey('scale', 0, 1.2),
);

Future<Directory> _temp() async {
  final dir = await Directory.systemTemp.createTemp('piko_looks');
  addTearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });
  return dir;
}

void main() {
  group('LookPreset', () {
    test('a look takes filter, effects, colour and grade but not the LUT', () {
      final clip = _styled(transitionProject().clips.first);
      final look = LookPreset.of(clip, '  Night  ', id: 'n');
      expect(look.name, 'Night');
      expect(look.grade.lut, isNull);
      expect(look.grade.shadows, .2);
      expect(look.stack.length, 2);
      expect(look.isEmpty, isFalse);
      expect(look.summary, 'Noir · 2 effects · colour · grade · texture');
      look.validate();
    });

    test('applying keeps the target clip LUT and its other keys', () {
      final p = transitionProject();
      final look = LookPreset.of(_styled(p.clips.first), 'Night', id: 'n');
      final target = p.clips[1].copyWith(
        grade: const ClipGrade().withLut('/luts/b.cube', 'B'),
        stack: const [EffectInstance('glow')],
        anim: const ClipAnim().withKey('fx0.b', 0, .2).withKey('x', 0, .1),
      );
      final out = look.applyTo(target);
      expect(out.fx.look, FilterLook.noir);
      expect(out.fx.lookAmount, .7);
      expect(out.stack.map((e) => e.id), ['bloom', 'vhs']);
      expect(out.color.contrast, .25);
      expect(out.grade.shadows, .2);
      expect(out.grade.lut, '/luts/b.cube', reason: 'its own LUT stays');
      expect(out.grade.lutName, 'B');
      expect(
        out.anim.animated('fx0.b'),
        isFalse,
        reason: 'keys of the old effects go with them',
      );
      expect(out.anim.animated('x'), isTrue);
      expect(out.id, target.id);
      expect(out.sourceInMs, target.sourceInMs);
    });

    test('JSON round trip, and bad names are refused', () {
      final look = LookPreset.of(
        _styled(transitionProject().clips.first),
        'Night',
        id: 'n',
      );
      final back = LookPreset.fromJson(
        jsonDecode(jsonEncode(look.toJson())) as Map,
      );
      expect(back, look);
      expect(back.grade.master, _grade.master);
      expect(jsonEncode(look.toJson()).contains('cube'), isFalse);

      expect(() => look.copyWith(name: '').validate(), throwsFormatException);
      expect(
        () => look.copyWith(name: 'x' * 41).validate(),
        throwsFormatException,
      );
      const plain = LookPreset(id: 'p', name: 'Plain');
      expect(plain.isEmpty, isTrue);
      expect(plain.summary, 'No changes');
      expect(LookPreset.fromJson(plain.toJson()), plain);
    });
  });

  group('LookShelf', () {
    LookPreset l(String id, [String? name]) => LookPreset(
      id: id,
      name: name ?? id,
      color: const ClipColor(exposure: .1),
    );

    test('newest first, same id replaced, capped, names counted', () {
      var shelf = const LookShelf();
      expect(shelf.nextName(), 'Look 1');
      shelf = shelf.add(l('a', 'Look 1')).add(l('b', 'Look 2'));
      expect(shelf.looks.map((e) => e.id), ['b', 'a']);
      expect(shelf.nextName(), 'Look 3');
      shelf = shelf.add(l('a', 'Again'));
      expect(shelf.looks.map((e) => e.name), ['Again', 'Look 2']);
      for (var i = 0; i < 70; i++) {
        shelf = shelf.add(l('x$i'));
      }
      expect(shelf.looks.length, LookShelf.max);
      expect(shelf.looks.first.id, 'x69');
      shelf = shelf.rename('x69', ' Sunset ').remove('x68');
      expect(shelf.looks.first.name, 'Sunset');
      expect(shelf.looks.any((e) => e.id == 'x68'), isFalse);
      expect(() => shelf.rename('x67', ''), throwsFormatException);
    });

    test('a damaged look in the file is skipped, the rest kept', () {
      final shelf = LookShelf.fromJson({
        'looks': [
          l('a').toJson(),
          {
            'id': 'bad',
            'name': 'Bad',
            'stack': [
              {'id': 'nope', 'a': .5, 'b': .5},
            ],
          },
          'junk',
          l('c').toJson(),
        ],
      });
      expect(shelf.looks.map((e) => e.id), ['a', 'c']);
      expect(LookShelf.fromJson('nonsense').looks, isEmpty);
    });
  });

  group('applyLook', () {
    Future<EditorController> editor() async {
      final dir = await _temp();
      final p = transitionProject();
      return EditorController(
        p.copyWith(clips: [_styled(p.clips.first), ...p.clips.skip(1)]),
        ProjectRepository(dir),
      );
    }

    test('one clip, then all clips, each one undo step', () async {
      final e = await editor();
      final look = LookPreset.of(e.project.clips.first, 'Night', id: 'n');
      expect(e.applyLook('b', look), 1);
      expect(e.project.clips[1].fx.look, FilterLook.noir);
      expect(e.project.clips[2].fx.look, FilterLook.none);
      expect(e.applyLook('b', look), 0, reason: 'already on');

      expect(
        e.applyLook('b', look, all: true),
        2,
        reason: 'a loses its effect keys, c gets the look, b has it',
      );
      expect(e.project.clips[2].stack.length, 2);
      expect(e.project.clips.first.grade.lut, '/luts/a.cube');
      expect(e.project.clips.first.anim.animated('fx0.a'), isFalse);
      expect(e.project.clips.first.anim.animated('scale'), isTrue);
      e.undo();
      expect(e.project.clips[2].fx.look, FilterLook.none);
      expect(e.project.clips[1].fx.look, FilterLook.noir);
      expect(e.project.clips.first.anim.animated('fx0.a'), isTrue);
      e.undo();
      expect(e.project.clips[1].fx.look, FilterLook.none);
    });
  });

  group('LookStore', () {
    test('saves beside the projects and reads back in a new store', () async {
      final dir = await _temp();
      final root = Directory('${dir.path}/projects');
      final file = File('${dir.path}/looks/looks.json');
      final store = LookStore(file);
      await store.load();
      expect(store.shelf.looks, isEmpty);
      await store.add(
        const LookPreset(id: 'a', name: 'Warm', color: ClipColor(warmth: .4)),
      );
      await store.add(
        const LookPreset(id: 'b', name: 'Cold', color: ClipColor(warmth: -.4)),
      );
      await store.rename('a', 'Warmer');
      await store.remove('b');
      final again = LookStore(file);
      await again.load();
      expect(again.shelf.looks.single.name, 'Warmer');
      expect(again.shelf.looks.single.color.warmth, .4);
      expect(
        LookStore.forProjects(root).file.path.replaceAll('\\', '/'),
        '${dir.path}/looks/looks.json'.replaceAll('\\', '/'),
      );
    });

    test('a damaged file opens as an empty shelf', () async {
      final dir = await _temp();
      final file = File('${dir.path}/looks.json');
      await file.writeAsString('{not json');
      final store = LookStore(file);
      await store.load();
      expect(store.loaded, isTrue);
      expect(store.shelf.looks, isEmpty);
    });
  });

  group('My looks tab', () {
    testWidgets('save a look from one clip and put it on all clips', (
      tester,
    ) async {
      late EditorController editor;
      late LookStore store;
      await tester.runAsync(() async {
        final dir = await _temp();
        final p = transitionProject();
        editor = EditorController(
          p.copyWith(clips: [_styled(p.clips.first), ...p.clips.skip(1)]),
          ProjectRepository(dir),
        );
        store = LookStore(File('${dir.path}/looks/looks.json'));
        await store.load();
      });
      var clipId = 'a';
      TimelineClip current() =>
          editor.project.clips.firstWhere((c) => c.id == clipId);
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) {
                rebuild = set;
                return ListenableBuilder(
                  listenable: editor,
                  builder: (_, _) => FiltersPanel(
                    key: ValueKey(clipId),
                    editor: editor,
                    clip: current(),
                    thumbnail: null,
                    looks: store,
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('My looks'));
      await tester.pump();
      expect(find.textContaining('No saved looks yet'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('look-save')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Look 1'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('look-name')), 'Night');
      await tester.tap(find.byKey(const ValueKey('look-name-save')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle();
      expect(store.shelf.looks.single.name, 'Night');
      expect(find.text('Night'), findsOneWidget);

      rebuild(() => clipId = 'b');
      await tester.pumpAndSettle();
      await tester.tap(find.text('My looks'));
      await tester.pump();
      final id = store.shelf.looks.single.id;
      await tester.tap(find.byKey(ValueKey('look-$id')));
      await tester.pump();
      expect(editor.project.clips[1].fx.look, FilterLook.noir);
      expect(editor.project.clips[2].fx.look, FilterLook.none);

      await tester.tap(find.byKey(ValueKey('look-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('look-all')));
      await tester.pumpAndSettle();
      expect(editor.project.clips[2].fx.look, FilterLook.noir);
      expect(find.textContaining('on 2 clips'), findsOneWidget);
    });

    testWidgets('an unstyled clip cannot be saved', (tester) async {
      late EditorController editor;
      late LookStore store;
      await tester.runAsync(() async {
        final dir = await _temp();
        final p = transitionProject();
        editor = EditorController(
          p.copyWith(
            clips: [
              for (final c in p.clips) c.copyWith(color: const ClipColor()),
            ],
          ),
          ProjectRepository(dir),
        );
        store = LookStore(File('${dir.path}/looks.json'));
        await store.load();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FiltersPanel(
              editor: editor,
              clip: editor.project.clips.first,
              thumbnail: null,
              looks: store,
            ),
          ),
        ),
      );
      await tester.tap(find.text('My looks'));
      await tester.pump();
      final save = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('Save look'),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      expect(save.onPressed, isNull);
    });

    testWidgets('narrow screen with large text fits', (tester) async {
      late EditorController editor;
      late LookStore store;
      await tester.runAsync(() async {
        final dir = await _temp();
        final p = transitionProject();
        editor = EditorController(
          p.copyWith(clips: [_styled(p.clips.first), ...p.clips.skip(1)]),
          ProjectRepository(dir),
        );
        store = LookStore(File('${dir.path}/looks.json'));
        await store.load();
        await store.add(
          LookPreset.of(editor.project.clips.first, 'A long look name here'),
        );
      });
      addTearDown(tester.view.reset);
      for (final scale in [1.0, 1.4, 2.0]) {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 900),
              textScaler: TextScaler.linear(scale),
            ),
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: FiltersPanel(
                    key: ValueKey(scale),
                    editor: editor,
                    clip: editor.project.clips.first,
                    thumbnail: null,
                    looks: store,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.text('My looks'),
          60,
          scrollable: find
              .descendant(
                of: find.byType(PikoCategoryTabs),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(find.text('My looks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('My looks'));
        await tester.pump();
        expect(find.text('A long look name here'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'text scale $scale');
      }
    });
  });
}
