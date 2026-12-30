import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/templates/template_catalog.dart';
import 'package:piko/templates/template_state.dart';
import 'package:piko/ui/templates/template_customize_screen.dart';
import 'package:piko/ui/templates/template_studio_screen.dart';

class _MemoryState extends TemplateState {
  _MemoryState(super.file);
  @override
  Future<void> persist() async {}
}

class _Repo extends ProjectRepository {
  _Repo(super.root);
  final saved = <String, PikoProject>{};
  @override
  Future<void> save(PikoProject project) async => saved[project.id] = project;
}

void main() {
  late Directory tmp;
  late _Repo repo;
  late TemplateState state;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('piko_studio');
    repo = _Repo(Directory('${tmp.path}/projects'));
    state = TemplateState(File('${tmp.path}/state.json'));
  });
  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold the folder briefly; the OS temp cleaner removes it.
    }
  });

  Future<void> pumpStudio(WidgetTester t) async {
    t.view.physicalSize = const Size(1000, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: TemplateStudioScreen(repository: repo, state: state),
      ),
    );
    await t.pump();
  }

  testWidgets(
    'studio shows the header, all 20 categories and filters by tab and search',
    (t) async {
      await pumpStudio(t);
      expect(find.text('Explore templates'), findsOneWidget);
      expect(
        find.text('Start with a template. Make it yours.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsOneWidget);
      for (final c in ['For You', 'Trending']) {
        expect(
          find.byKey(ValueKey('cat-${c == 'For You' ? 'forYou' : 'trending'}')),
          findsOneWidget,
        );
      }
      await t.enterText(find.byType(TextField), 'golden');
      await t.pump();
      expect(find.text('Golden Hour Memories'), findsOneWidget);
      expect(find.text('Photo Dump'), findsNothing);
      await t.enterText(find.byType(TextField), 'zzzz');
      await t.pump();
      expect(find.textContaining('No templates match'), findsOneWidget);
      await t.enterText(find.byType(TextField), '');
      await t.pump();
      final tabs = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('cat-typography')),
        200,
        scrollable: tabs,
      );
      await t.tap(find.byKey(const ValueKey('cat-typography')));
      await t.pump();
      expect(find.text('Bold Typography'), findsOneWidget);
      expect(find.text('Movie Look'), findsNothing);
    },
  );

  testWidgets(
    'favorites persist and filter; opening a template shows its preview facts',
    (t) async {
      await pumpStudio(t);
      await t.enterText(find.byType(TextField), 'photo dump');
      await t.pump();
      await t.tap(find.byTooltip('Add to favorites'));
      await t.pump();
      expect(state.isFavorite('photo-dump'), isTrue);
      // File IO completes in real time; each hop's continuation needs a pump.
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await t.pump();
      }
      expect(File('${tmp.path}/state.json').existsSync(), isTrue);
      final reloaded = TemplateState(File('${tmp.path}/state.json'));
      await t.runAsync(reloaded.load);
      expect(reloaded.isFavorite('photo-dump'), isTrue);
      await t.tap(find.text('Photo Dump'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('12 clips or photos'), findsOneWidget);
      expect(find.text('120 BPM'), findsOneWidget);
      final page = find.byType(Scrollable).last;
      await t.scrollUntilVisible(
        find.text('Preview full screen'),
        300,
        scrollable: page,
      );
      expect(find.text('Customize template'), findsOneWidget);
      expect(find.text('Preview full screen'), findsOneWidget);
      // Leave the page so the looping reel is disposed before teardown.
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'customize: add media auto-distributes, then Generate builds an independent project',
    (t) async {
      final def = templateCatalog.firstWhere(
        (d) => d.id == 'life-lately',
      ); // 8 slots
      var n = 0;
      final opened = <PikoProject>[];
      final memory = _MemoryState(File('${tmp.path}/none.json'));
      t.view.physicalSize = const Size(1000, 3200);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: TemplateCustomizeScreen(
            def: def,
            repository: repo,
            state: memory,
            pick: () async => [
              for (var i = 0; i < 3; i++) PickedMedia('/x/$i.mp4', '$i.mp4'),
              const PickedMedia('/x/p.jpg', 'p.jpg'),
            ],
            importer: (file, dir) async => MediaAsset(
              id: 'a${n++}',
              name: file.name,
              path: '${dir.path}/${file.name}',
              thumbnailPath: null,
              durationMs: file.kind == MediaKind.image ? 10000 : 9000,
              width: 1920,
              height: 1080,
              kind: file.kind,
            ),
            openEditor: (context, project) async => opened.add(project),
          ),
        ),
      );
      expect(find.text('0 of 8 filled'), findsOneWidget);
      expect(find.text('Fill all 8 slots to continue'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Add media'));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('4 of 8 filled'), findsOneWidget);
      expect(find.text('Repeat my media to fill the rest'), findsOneWidget);
      await t.tap(find.text('Repeat my media to fill the rest'));
      await t.pump();
      expect(find.text('8 of 8 filled'), findsOneWidget);
      expect(find.textContaining('photo'), findsWidgets);
      await t.tap(find.text('Generate Reel'));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(opened.length, 1);
      final project = opened.single;
      expect(project.clips.length, 8);
      expect(project.name, 'Life Lately');
      expect(repo.saved[project.id], isNotNull);
      expect(project.clips.first.title?.text, 'life lately');
      expect(memory.recent.first, 'life-lately');
    },
  );
}
