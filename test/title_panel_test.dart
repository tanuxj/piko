import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/kit.dart' show ChipStrip;
import 'package:piko/ui/panels.dart';

import 'transitions_test.dart' show transitionProject;

void main() {
  Future<EditorController> make(
    WidgetTester tester, {
    bool withFont = false,
  }) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('piko_tt'),
    ))!;
    addTearDown(() => dir.delete(recursive: true));
    final editor = EditorController(
      transitionProject(),
      ProjectRepository(dir),
    );
    final clip = editor.project.clips.first;
    editor.updateTitle(
      clip.id,
      ClipTitle(
        text: 'Hello',
        sourceInMs: clip.sourceInMs,
        sourceOutMs: clip.sourceInMs + 1500,
        look: withFont
            ? const TitleLook(
                fontFile: '/data/fonts/1.ttf',
                fontName: 'My Font',
              )
            : const TitleLook(),
      ),
    );
    return editor;
  }

  Widget host(EditorController editor, TextTab tab) => MediaQuery(
    data: const MediaQueryData(
      size: Size(320, 1400),
      textScaler: TextScaler.linear(1.3),
    ),
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: TextPanel(
              key: ValueKey(tab),
              editor: editor,
              clip: editor.project.clips.first,
              initialTab: tab,
            ),
          ),
        ),
      ),
    ),
  );

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a template restyles the title and keeps its words', (
    tester,
  ) async {
    tall(tester);
    final editor = await make(tester);
    await tester.pumpWidget(host(editor, TextTab.templates));
    await tester.scrollUntilVisible(
      find.text('Neon'),
      120,
      scrollable: find.descendant(
        of: find.byType(ChipStrip).at(1),
        matching: find.byType(Scrollable),
      ),
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Neon')),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Neon'));
    await tester.pump();
    final t = editor.project.clips.first.title!;
    expect(t.text, 'Hello');
    expect(t.look.glow, greaterThan(0));
    expect(t.look.glowArgb, 0xFFFF3DCB);
  });

  testWidgets(
    'style tab edits outer outline and glow; colour tab sets and clears a gradient',
    (tester) async {
      tall(tester);
      final semantics = tester.ensureSemantics();
      final editor = await make(tester);
      await tester.pumpWidget(host(editor, TextTab.style));
      expect(find.text('Outer outline'), findsOneWidget);
      expect(find.text('Glow'), findsOneWidget);
      final sliders = find.byType(Slider);
      // Order: Size, Outline, Shadow, Outer outline, Glow.
      await tester.drag(sliders.at(4), const Offset(120, 0));
      await tester.pump();
      expect(editor.project.clips.first.title!.look.glow, greaterThan(0));
      await tester.pumpWidget(host(editor, TextTab.color));
      expect(find.text('Angle'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Gradient Orange'));
      await tester.pump();
      expect(editor.project.clips.first.title!.look.gradientArgb, 0xFFFF9F43);
      await tester.pumpWidget(
        host(editor, TextTab.color),
      ); // the parent rebuilds with the edited clip
      expect(find.text('Angle'), findsOneWidget);
      await tester.tap(find.text('Off'));
      await tester.pump();
      expect(editor.project.clips.first.title!.look.gradientArgb, isNull);
      semantics.dispose();
    },
  );

  testWidgets('font tab shows an imported font and removes it', (tester) async {
    tall(tester);
    final editor = await make(tester, withFont: true);
    await tester.pumpWidget(host(editor, TextTab.font));
    expect(find.text('Import font'), findsOneWidget);
    expect(find.text('My Font'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pump();
    expect(editor.project.clips.first.title!.look.fontFile, isNull);
  });
}
