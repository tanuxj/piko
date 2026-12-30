import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/instagram.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/instagram_sheet.dart';

import 'transitions_test.dart' show transitionProject;

void main() {
  test('every preset maps to a real frame and a sane safe area', () {
    for (final p in InstagramPreset.values) {
      final r = p.insets.rect(const Size(1080, 1920));
      expect(r.width, greaterThan(500), reason: p.label);
      expect(r.height, greaterThan(800), reason: p.label);
      expect(p.insets.contains(.5, .5), isTrue);
    }
    expect(
      InstagramPreset.reels.insets.contains(.5, .02),
      isFalse,
      reason: 'top bar is covered',
    );
    expect(
      InstagramPreset.reels.insets.contains(.5, .97),
      isFalse,
      reason: 'caption area is covered',
    );
    expect(
      ProjectFrame.feed.width / ProjectFrame.feed.height,
      closeTo(.8, 1e-9),
    );
    expect(
      InstagramPreset.forFrame(ProjectFrame.portrait),
      InstagramPreset.reels,
    );
  });

  test('warnings name the real mismatch', () {
    expect(InstagramPreset.reels.warning(ProjectFrame.portrait, 30000), isNull);
    expect(
      InstagramPreset.reels.warning(ProjectFrame.landscape, 30000),
      contains('16:9'),
    );
    expect(
      InstagramPreset.reels.warning(ProjectFrame.portrait, 120000),
      contains('90 s'),
    );
  });

  test(
    'a project can move to the feed frame, round-trips, and undoes',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko_ig');
      addTearDown(() => dir.delete(recursive: true));
      final editor = EditorController(
        transitionProject(),
        ProjectRepository(dir),
      );
      final before = editor.project.frame;
      expect(editor.setFrame(ProjectFrame.feed), isTrue);
      expect(
        editor.setFrame(ProjectFrame.feed),
        isFalse,
        reason: 'same frame is a no-op',
      );
      expect(editor.project.frame, ProjectFrame.feed);
      final again = PikoProject.fromJson(
        Map<String, dynamic>.from((editor.project.toJson())),
      );
      expect(again.frame, ProjectFrame.feed);
      editor.undo();
      expect(editor.project.frame, before);
    },
  );

  testWidgets(
    'the sheet returns the chosen preset, safe zones and cover request',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      InstagramChoice? got;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  got = await showModalBottomSheet<InstagramChoice>(
                    context: context,
                    builder: (_) => const InstagramSheet(
                      frame: ProjectFrame.landscape,
                      durationMs: 10000,
                      safeZones: false,
                      canSaveCover: true,
                    ),
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('uses 4:5'),
        findsOneWidget,
        reason: 'landscape project vs feed default',
      );
      await tester.tap(find.text('Feed 4:5'));
      await tester.pump();
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.tap(find.text('Save the frame at the playhead as a cover'));
      await tester.pumpAndSettle();
      expect(got?.preset, InstagramPreset.feed);
      expect(got?.safeZones, isTrue);
      expect(got?.saveCover, isTrue);
    },
  );
}
