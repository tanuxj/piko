import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/brand_store.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/brand_kit_screen.dart';

import 'transitions_test.dart' show transitionProject;

MediaAsset card(String prefix) => MediaAsset(
  id: '$prefix${newId()}',
  name: 'card',
  path: '/tmp/none.png',
  durationMs: MediaAsset.maxImageDurationMs,
  width: 1080,
  height: 1920,
  kind: MediaKind.image,
);

PikoProject withTitles(PikoProject p) => p.copyWith(
  clips: [
    p.clips.first.copyWith(
      title: const ClipTitle(
        text: 'Hello',
        sourceInMs: 1000,
        sourceOutMs: 3000,
      ),
    ),
    ...p.clips.skip(1),
  ],
);

void main() {
  const kit = BrandKit(
    name: 'Acme',
    primary: 0xFF0B3D91,
    secondary: 0xFFFFFFFF,
    accent: 0xFFFFE066,
    headingFont: TitleFont.serif,
    introText: 'ACME STUDIO',
    outroText: 'Follow for more',
    tagline: 'Made well',
  );

  test('kits round trip, validate, and tolerate old or damaged JSON', () {
    expect(BrandKit.fromJson(kit.toJson()).toJson(), kit.toJson());
    final odd = BrandKit.fromJson({
      'name': 'X',
      'headingFont': 'comic sans',
      'logoCorner': 'middle',
    });
    expect(odd.headingFont, TitleFont.condensed);
    expect(odd.logoCorner, BrandCorner.topRight);
    for (final bad in [
      const BrandKit(name: ' '),
      BrandKit(introText: 'x' * 61),
      const BrandKit(introText: 'a\nb\nc'),
      const BrandKit(logoScale: .9),
      const BrandKit(primary: -1),
    ]) {
      expect(bad.validate, throwsFormatException);
    }
    expect(() => BrandKit.fromJson({'name': ''}), throwsFormatException);
  });

  test('text colour contrasts with any background', () {
    expect(BrandKit.onColor(0xFF000000), 0xFFFFFFFF);
    expect(BrandKit.onColor(0xFFFFFFFF), 0xFF101010);
    expect(BrandKit.onColor(0xFF0B3D91), 0xFFFFFFFF);
    expect(BrandKit.onColor(0xFFFFE066), 0xFF101010);
  });

  test('titles take the brand font, accent colour and a primary outline', () {
    final t = kit.styleTitle(
      const ClipTitle(
        text: 'Hi',
        sourceInMs: 0,
        sourceOutMs: 500,
        look: TitleLook(animIn: TitleAnimation.fade),
      ),
    );
    expect(t.look.font, TitleFont.serif);
    expect(t.look.colorArgb, kit.accent);
    expect(t.look.strokeArgb, kit.primary);
    expect(t.look.strokeWidth, greaterThanOrEqualTo(2));
    expect(
      t.look.animIn,
      TitleAnimation.fade,
      reason: 'animations survive branding',
    );
    t.validate(1000);
  });

  test(
    'project logo round trips, old projects have none, bad logos are rejected',
    () {
      final project = transitionProject(dissolve: false);
      expect(project.toJson().containsKey('logo'), isFalse);
      final logo = project.copyWith(
        logo: const ProjectLogo(
          path: '/x.png',
          corner: BrandCorner.bottomLeft,
          scale: .2,
          opacity: .7,
        ),
      );
      final back = PikoProject.fromJson(logo.toJson());
      expect(back.logo!.corner, BrandCorner.bottomLeft);
      expect(back.logo!.scale, .2);
      expect(PikoProject.fromJson(project.toJson()).logo, isNull);
      expect(
        () =>
            project.copyWith(logo: const ProjectLogo(path: '/x.png', scale: 2)),
        throwsFormatException,
      );
      expect(logo.copyWith(removeLogo: true).logo, isNull);
    },
  );

  test(
    'apply is one undo step, replaces earlier cards, and brands titles',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko-brand-');
      final logoFile = File('${dir.path}/logo.png')
        ..writeAsBytesSync([1, 2, 3]);
      final k = kit.copyWith(logoPath: logoFile.path);
      final editor = EditorController(
        withTitles(transitionProject(dissolve: false)),
        ProjectRepository(Directory('${dir.path}/p')),
      );
      try {
        final before = editor.project;
        editor.applyBrandKit(
          k,
          intro: card(BrandKit.introPrefix),
          outro: card(BrandKit.outroPrefix),
        );
        var p = editor.project;
        expect(p.clips.length, before.clips.length + 2);
        expect(p.clips.first.id.startsWith(BrandKit.introPrefix), isTrue);
        expect(p.clips.last.id.startsWith(BrandKit.outroPrefix), isTrue);
        expect(p.clips.first.title!.text, 'ACME STUDIO');
        expect(p.clips[1].title!.look.font, TitleFont.serif);
        expect(p.logo!.path, logoFile.path);
        expect(p.transitionAfter(p.clips.first.id)!.durationMs, 500);
        expect(
          p.transitionAfter(p.clips[p.clips.length - 2].id)!.durationMs,
          500,
        );
        expect(p.durationMs, greaterThan(before.durationMs));

        // Applying again swaps the cards rather than stacking them.
        editor.applyBrandKit(
          k.copyWith(introText: 'NEW INTRO'),
          intro: card(BrandKit.introPrefix),
          outro: card(BrandKit.outroPrefix),
        );
        p = editor.project;
        expect(p.clips.length, before.clips.length + 2);
        expect(p.clips.first.title!.text, 'NEW INTRO');
        expect(p.assets.where((a) => a.id.startsWith('brand-')).length, 2);

        // Without cards: the old ones are removed and the footage is untouched.
        editor.applyBrandKit(k);
        expect(editor.project.clips.length, before.clips.length);
        expect(
          editor.project.assets.any((a) => a.id.startsWith('brand-')),
          isFalse,
        );

        editor.undo(); // back to the second application
        expect(editor.project.clips.length, before.clips.length + 2);
        editor.undo();
        editor.undo();
        expect(editor.project.clips.length, before.clips.length);
        expect(editor.project.logo, isNull);
        expect(editor.project.clips.first.title!.look.font, TitleFont.sans);

        // Nothing to put on a card without text.
        expect(
          () => editor.applyBrandKit(
            const BrandKit(),
            intro: card(BrandKit.introPrefix),
          ),
          throwsArgumentError,
        );
        // A missing logo file is skipped instead of breaking the export.
        editor.applyBrandKit(kit.copyWith(logoPath: '${dir.path}/gone.png'));
        expect(editor.project.logo, isNull);
      } finally {
        editor.dispose();
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    },
  );

  test('payload carries the logo only while its file exists', () async {
    final dir = await Directory.systemTemp.createTemp('piko-logo-');
    final file = File('${dir.path}/l.png')..writeAsBytesSync([1]);
    try {
      final p = transitionProject(dissolve: false).copyWith(
        logo: ProjectLogo(path: file.path, corner: BrandCorner.topLeft),
      );
      expect(
        NativeMedia().projectPayload(p)['logo'],
        containsPair('corner', 'topLeft'),
      );
      file.deleteSync();
      expect(NativeMedia().projectPayload(p)['logo'], isNull);
    } finally {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('store saves, reloads, clears and survives a damaged file', () async {
    final dir = await Directory.systemTemp.createTemp('piko-store-');
    final file = File('${dir.path}/brand/brand_kit.json');
    try {
      final store = BrandStore(file);
      await store.load();
      expect(store.kit, isNull);
      await store.save(kit);
      final again = BrandStore(file);
      await again.load();
      expect(again.kit!.toJson(), kit.toJson());
      await expectLater(
        store.save(const BrandKit(name: '')),
        throwsFormatException,
      );
      file.writeAsStringSync('{not json');
      final damaged = BrandStore(file);
      await damaged.load();
      expect(damaged.kit, isNull);
      await again.clear();
      expect(file.existsSync(), isFalse);
    } finally {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets('brand screen edits and saves the kit', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('piko-screen-');
    final store = BrandStore(File('${dir.path}/b.json'));
    BrandKit? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => saved = await Navigator.of(context)
                .push<BrandKit>(
                  MaterialPageRoute(
                    builder: (_) => BrandKitScreen(
                      store: store,
                      pickLogo: () async => null,
                    ),
                  ),
                ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Kit name'),
      'Zed Co',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Intro card text'),
      'ZED',
    );
    await tester.tap(find.byKey(const ValueKey('heading-serif')));
    await tester.tap(find.bySemanticsLabel('Primary colour #0B3D91'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save brand kit'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Save brand kit'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(saved?.name, 'Zed Co');
    expect(saved?.introText, 'ZED');
    expect(saved?.headingFont, TitleFont.serif);
    expect(saved?.primary, 0xFF0B3D91);
    expect(store.kit?.name, 'Zed Co');
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('apply sheet only offers what the kit can supply', (
    tester,
  ) async {
    BrandApplyChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showModalBottomSheet<BrandApplyChoice>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => BrandApplySheet(
                    kit: const BrandKit(introText: 'Hi'),
                    onEdit: () {},
                  ),
                ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply brand kit'));
    await tester.pumpAndSettle();
    expect(result?.titles, isTrue);
    expect(result?.intro, isTrue);
    expect(result?.outro, isFalse, reason: 'no outro text');
    expect(result?.logo, isFalse, reason: 'no logo');
  });
}
