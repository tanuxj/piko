import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/studio_components.dart';
import 'package:piko/ui/studio_library.dart';
import 'package:piko/ui/studio_workspace.dart';
import 'package:piko/ui/theme.dart';
import 'package:piko/ui/timeline.dart';

Widget host(Widget child, {double scale = 1}) => MaterialApp(
  theme: pikoTheme(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Scaffold(body: child),
  ),
);

void main() {
  for (final width in [320.0, 360.0, 393.0, 430.0, 1024.0]) {
    testWidgets('library grid, list and search remain usable at $width dp', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final projects = [
        PikoProject.create('Evening light', ProjectFrame.portrait),
        PikoProject.create('Morning walk', ProjectFrame.landscape),
      ];
      await tester.pumpWidget(
        host(
          StudioLibrary(
            library: ProjectLibrary(projects, []),
            onRefresh: () async {},
            onCreate: () {},
            onTemplates: () {},
            onBrand: () {},
            onOpen: (_) {},
            onAction: (_, _) {},
          ),
          scale: width == 320 ? 1.4 : 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New project'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Evening light'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Evening light'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Show project list'));
      await tester.tap(find.byTooltip('Show project list'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'evening');
      await tester.pumpAndSettle();
      expect(find.text('Morning walk'), findsNothing);
      expect(find.text('Evening light'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'tools filter by category and invoke the real selected callback',
    (tester) async {
      var selected = '';
      await tester.pumpWidget(
        host(
          PikoToolBrowser(
            tools: [
              (
                label: 'Grade',
                icon: Icons.palette_outlined,
                group: 'Color',
                action: () => selected = 'Grade',
              ),
              (
                label: 'Trim',
                icon: Icons.content_cut,
                group: 'Edit',
                action: () => selected = 'Trim',
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Color'));
      await tester.pumpAndSettle();
      expect(find.text('Trim'), findsNothing);
      await tester.tap(find.text('Grade'));
      expect(selected, 'Grade');
    },
  );

  testWidgets(
    'opening inspectors retains the preview state and stays visible',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const preview = ValueKey('preview-probe');
      const timeline = ValueKey('timeline-probe');
      var open = false;
      var keyboard = false;
      late StateSetter change;
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (_, set) {
              change = set;
              return StudioWorkspace(
                preview: _PreviewProbe(key: preview),
                playback: const SizedBox(height: 52),
                timelineControls: const SizedBox(height: 48),
                hideTimeline: keyboard,
                timeline: const SizedBox(
                  height: 110,
                  child: _PreviewProbe(key: timeline),
                ),
                dock: const SizedBox(height: 66),
                inspector: open ? const SizedBox(height: 240) : null,
              );
            },
          ),
        ),
      );
      final state = tester.state<_PreviewProbeState>(find.byKey(preview));
      final timelineState = tester.state<_PreviewProbeState>(
        find.byKey(timeline),
      );
      change(() => open = true);
      await tester.pumpAndSettle();
      expect(
        tester.state<_PreviewProbeState>(find.byKey(preview)),
        same(state),
      );
      expect(tester.getSize(find.byKey(preview)).height, greaterThan(200));
      change(() => keyboard = true);
      await tester.pumpAndSettle();
      expect(find.byKey(timeline), findsNothing);
      expect(
        tester.state<_PreviewProbeState>(
          find.byKey(timeline, skipOffstage: false),
        ),
        same(timelineState),
      );
      change(() => keyboard = false);
      await tester.pumpAndSettle();
      expect(
        tester.state<_PreviewProbeState>(find.byKey(timeline)),
        same(timelineState),
      );
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      expect(
        tester.state<_PreviewProbeState>(find.byKey(preview)),
        same(state),
      );
      expect(tester.getSize(find.byKey(preview)).width, closeTo(683, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tablet keyboard resizing keeps the inspector focus and preview alive',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        host(
          StudioWorkspace(
            preview: const _PreviewProbe(key: ValueKey('tablet-preview')),
            playback: const SizedBox(height: 52),
            timeline: const SizedBox(height: 110),
            inspector: SizedBox(
              height: 240,
              child: TextField(focusNode: focus),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      final editor = tester.state(find.byType(EditableText));
      final preview = tester.state(
        find.byKey(const ValueKey('tablet-preview')),
      );
      tester.view.physicalSize = const Size(1024, 360);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(EditableText)), same(editor));
      expect(
        tester.state(find.byKey(const ValueKey('tablet-preview'))),
        same(preview),
      );
      expect(focus.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  test('accessible zoom controls stay bounded and retain their scale', () {
    final viewport = TimelineViewportController();
    viewport.zoom(2);
    expect(viewport.value, 110);
    viewport.zoom(100);
    expect(viewport.value, 260);
    viewport.zoom(.001);
    expect(viewport.value, 20);
    viewport.dispose();
  });
}

class _PreviewProbe extends StatefulWidget {
  const _PreviewProbe({super.key});
  @override
  State<_PreviewProbe> createState() => _PreviewProbeState();
}

class _PreviewProbeState extends State<_PreviewProbe> {
  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}
