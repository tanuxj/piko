import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/media/proxies.dart';
import 'package:piko/ui/preview_copies_sheet.dart';

import 'project_test.dart' show fixtureProject;

MediaAsset video(String id, int w, int h) => MediaAsset(
  id: id,
  name: '$id.mp4',
  path: '/media/$id.mp4',
  durationMs: 5000,
  width: w,
  height: h,
);

void main() {
  test('only videos bigger than 720p are worth a copy', () {
    expect(Proxies.worthIt(video('a', 1920, 1080)), isTrue);
    expect(Proxies.worthIt(video('a', 1080, 1920)), isTrue);
    expect(Proxies.worthIt(video('a', 3840, 2160)), isTrue);
    expect(Proxies.worthIt(video('a', 1280, 720)), isFalse);
    expect(Proxies.worthIt(video('a', 0, 0)), isFalse);
    const photo = MediaAsset(
      id: 'p',
      name: 'p.png',
      path: '/media/p.png',
      durationMs: 10000,
      width: 4000,
      height: 3000,
      kind: MediaKind.image,
    );
    expect(Proxies.worthIt(photo), isFalse);
  });

  test('candidates are the big videos the project uses', () {
    final p = fixtureProject();
    final unused = p.copyWith(
      assets: [...p.assets, video('spare', 3840, 2160)],
    );
    expect(Proxies.candidates(unused).map((a) => a.id), ['asset']);
  });

  test('existing copies are found by asset id and can be removed', () async {
    final dir = Directory.systemTemp.createTempSync('piko_proxy');
    final p = fixtureProject();
    expect(Proxies.existing(p, dir), isEmpty);
    final f = Proxies.fileFor(dir, 'asset')..createSync(recursive: true);
    f.writeAsBytesSync(List.filled(2048, 1));
    expect(Proxies.existing(p, dir), {'asset': f.path});
    expect(Proxies.sizeOnDisk(dir), 2048);
    expect(await Proxies.removeAll(dir), 2048);
    expect(Proxies.existing(p, dir), isEmpty);
    expect(await Proxies.removeAll(dir), 0);
  });

  test('the preview plays a copy; export gets the original', () {
    final p = fixtureProject();
    final media = NativeMedia();
    List<Object?> paths(Map<String, Object?> payload) => [
      for (final c in payload['clips']! as List) (c as Map)['path'],
    ];
    expect(paths(media.projectPayload(p)), ['/media/walk.mp4']);
    expect(
      paths(media.projectPayload(p, proxies: {'asset': '/proxies/asset.mp4'})),
      ['/proxies/asset.mp4'],
    );
  });

  test('sizes read plainly', () {
    expect(formatBytes(2048), '2 KB');
    expect(formatBytes(5 * 1048576), '5 MB');
    expect(formatBytes(3 * 1073741824 ~/ 2), '1.5 GB');
  });

  group('sheet', () {
    Future<String?> open(
      WidgetTester tester, {
      required int big,
      required int made,
      int bytes = 0,
      String? tap,
    }) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showModalBottomSheet(
                context: context,
                builder: (_) => PreviewCopiesSheet(
                  bigVideos: big,
                  made: made,
                  bytesOnDisk: bytes,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (tap != null) {
        await tester.tap(find.byKey(ValueKey(tap)));
        await tester.pumpAndSettle();
      }
      return result;
    }

    testWidgets('offers to make the missing copies', (tester) async {
      expect(
        await open(tester, big: 3, made: 0, tap: 'preview-copies-make'),
        'make',
      );
    });

    testWidgets('offers removal once copies exist', (tester) async {
      await open(tester, big: 2, made: 2, bytes: 5 << 20);
      expect(find.byKey(const ValueKey('preview-copies-make')), findsNothing);
      expect(find.textContaining('5 MB'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('preview-copies-remove')));
      await tester.pumpAndSettle();
    });

    testWidgets('says when nothing is needed', (tester) async {
      await open(tester, big: 0, made: 0);
      expect(find.textContaining('already light enough'), findsOneWidget);
      expect(find.byKey(const ValueKey('preview-copies-make')), findsNothing);
      expect(find.byKey(const ValueKey('preview-copies-remove')), findsNothing);
    });
  });
}
