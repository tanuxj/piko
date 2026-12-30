import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/export_options.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/preview_scrubber.dart';
import 'package:piko/ui/export_sheet.dart';

import 'transitions_test.dart' show transitionProject;

import 'project_test.dart' show fixtureProject;

Widget host(ExportOptions initial, ValueChanged<ExportOptions?> result) =>
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result(
              await showModalBottomSheet<ExportOptions>(
                context: context,
                isScrollControlled: true,
                builder: (_) =>
                    ExportSheet(project: fixtureProject(), initial: initial),
              ),
            ),
            child: const Text('Open export'),
          ),
        ),
      ),
    );

void main() {
  test('export sizes retain landscape portrait and square; all presets have valid budgets', () {
    for (final quality in ExportQuality.values) {
      final options = ExportOptions.preset(quality);
      options.validate();
      for (final frame in ProjectFrame.values) {
        expect(
          options.width(frame) / options.height(frame),
          closeTo(frame.width / frame.height, .0001),
        );
        expect(options.videoBitrate(frame), inInclusiveRange(500000, 28000000));
        expect(options.estimatedMegabytes(frame, 10000), greaterThan(0));
      }
    }
    final small = ExportOptions.preset(ExportQuality.smaller);
    expect(
      [
        small.width(ProjectFrame.landscape),
        small.height(ProjectFrame.landscape),
      ],
      [1280, 720],
    );
    expect(
      [small.width(ProjectFrame.portrait), small.height(ProjectFrame.portrait)],
      [720, 1280],
    );
    expect(
      [small.width(ProjectFrame.square), small.height(ProjectFrame.square)],
      [720, 720],
    );
    expect(const ExportOptions().videoBitrate(ProjectFrame.landscape), 8709120);
    expect(
      small.estimatedMegabytes(ProjectFrame.landscape, 10000),
      lessThan(
        const ExportOptions().estimatedMegabytes(ProjectFrame.landscape, 10000),
      ),
    );
  });
  test(
    'unsupported export settings are rejected and source fps can be restored',
    () {
      for (final options in [
        const ExportOptions(resolution: 480),
        const ExportOptions(resolution: 1000),
        const ExportOptions(bitrateMbps: 0.2),
        const ExportOptions(bitrateMbps: 500),
        const ExportOptions(maxFrameRate: 25),
        const ExportOptions(maxFrameRate: 0),
      ]) {
        expect(options.validate, throwsFormatException);
      }
      expect(
        const ExportOptions(maxFrameRate: 24)
            .copyWith(keepSourceRate: true)
            .maxFrameRate,
        isNull,
      );
    },
  );
  testWidgets(
    'drag requests keep the latest position and ending cancels delayed old work',
    (tester) async {
      final positions = <int>[];
      final scrubber = PreviewScrubber(positions.add);
      scrubber.request(100);
      scrubber.request(200);
      scrubber.request(300);
      await tester.pump(const Duration(milliseconds: 79));
      expect(positions, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(positions, [300]);
      scrubber.request(400);
      scrubber.cancel();
      await tester.pump(const Duration(milliseconds: 200));
      expect(positions, [300]);
      scrubber.request(500);
      await tester.pump(const Duration(milliseconds: 80));
      expect(positions, [300, 500]);
      scrubber.cancel();
    },
  );
  testWidgets(
    'presets are staged until Export video and show the requested geometry',
    (tester) async {
      ExportOptions? result;
      await tester.pumpWidget(host(const ExportOptions(), (v) => result = v));
      await tester.tap(find.text('Open export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Smaller file'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.textContaining('1280 × 720'), findsOneWidget);
      await tester.ensureVisible(find.text('Export video'));
      await tester.tap(find.text('Export video'));
      await tester.pumpAndSettle();
      expect(result!.quality, ExportQuality.smaller);
      expect(result!.resolution, 720);
      expect(result!.maxFrameRate, 30);
    },
  );
  testWidgets(
    'closing settings discards the draft and frame-rate controls are limits',
    (tester) async {
      ExportOptions? result;
      await tester.pumpWidget(host(const ExportOptions(), (v) => result = v));
      await tester.tap(find.text('Open export'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Frame rate'));
      await tester.tap(find.text('Frame rate'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Up to 24 fps'));
      await tester.tap(find.text('Up to 24 fps'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Cancel export settings'));
      await tester.tap(find.byTooltip('Cancel export settings'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open export'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Export video'));
      await tester.tap(find.text('Export video'));
      await tester.pumpAndSettle();
      expect(result!.maxFrameRate, isNull);
      expect(result!.resolution, 1080);
    },
  );

  group('4K, H.265 and bitrate', () {
    test('4K and 1440p are valid; sizes are exact multiples of the frame', () {
      for (final r in [720, 1080, 1440, 2160]) {
        final o = ExportOptions(resolution: r)..validate();
        expect(o.width(ProjectFrame.landscape) % 2, 0);
        expect(o.height(ProjectFrame.feed) % 2, 0);
      }
      const four = ExportOptions(resolution: 2160);
      expect(four.width(ProjectFrame.landscape), 3840);
      expect(four.height(ProjectFrame.landscape), 2160);
      expect(four.width(ProjectFrame.feed), 2160);
      expect(four.height(ProjectFrame.feed), 2700);
      expect(four.videoBitrate(ProjectFrame.landscape), greaterThan(28000000));
      expect(
        four.videoBitrate(ProjectFrame.landscape),
        lessThanOrEqualTo(80000000),
      );
    });

    test('H.265 asks for about two thirds of the H.264 bitrate; a custom bitrate wins', () {
      const h264 = ExportOptions();
      const h265 = ExportOptions(codec: ExportCodec.h265);
      expect(
        h265.videoBitrate(ProjectFrame.landscape) /
            h264.videoBitrate(ProjectFrame.landscape),
        closeTo(.65, .01),
      );
      const custom = ExportOptions(codec: ExportCodec.h265, bitrateMbps: 12.5);
      expect(custom.videoBitrate(ProjectFrame.landscape), 12500000);
      expect(custom.copyWith(autoBitrate: true).bitrateMbps, isNull);
      expect(custom.toJson()['codec'], 'h265');
      expect(custom.toJson()['bitrateMbps'], 12.5);
    });

    test('support map reads the native answer', () {
      final s = ExportSupport.fromJson({
        'h264': [720, 1080],
        'h265': <int>[],
      });
      expect(s.supports(ExportCodec.h264, 1080), isTrue);
      expect(s.supports(ExportCodec.h264, 2160), isFalse);
      expect(s.hasCodec(ExportCodec.h265), isFalse);
    });

    testWidgets(
      'options the phone cannot encode are disabled and the choice is moved down',
      (tester) async {
        ExportOptions? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async =>
                      result = await showModalBottomSheet<ExportOptions>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => ExportSheet(
                          project: transitionProject(),
                          initial: const ExportOptions(
                            resolution: 2160,
                            codec: ExportCodec.h265,
                          ),
                          support: Future.value(
                            ExportSupport.fromJson({
                              'h264': [720, 1080, 1440],
                              'h265': [720, 1080],
                            }),
                          ),
                        ),
                      ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        // 4K H.265 was requested, but only up to 1080p exists in H.265 here.
        expect(find.textContaining('1920 × 1080 • H.265'), findsOneWidget);
        final fourK = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, '4K'),
        );
        expect(fourK.onSelected, isNull);
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'H.264'));
        await tester.tap(find.widgetWithText(ChoiceChip, 'H.264'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1440p'))
              .onSelected,
          isNotNull,
        );
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, '1440p'));
        await tester.tap(find.widgetWithText(ChoiceChip, '1440p'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Export video'));
        await tester.tap(find.text('Export video'));
        await tester.pumpAndSettle();
        expect(result!.resolution, 1440);
        expect(result!.codec, ExportCodec.h264);
      },
    );
  });
}
