import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/sound_library.dart';
import 'package:piko/media/native_media.dart';
import 'package:piko/ui/sound_library_sheet.dart';
import 'package:piko/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('catalog', () {
    test(
      'ids are unique and every sound has a file, and every file a sound',
      () {
        final ids = soundEffects.map((s) => s.id).toList();
        expect(ids.toSet().length, ids.length);
        final files = Directory('assets/sounds')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.m4a'))
            .map((f) => f.uri.pathSegments.last.replaceAll('.m4a', ''))
            .toSet();
        expect(files, ids.toSet());
        for (final s in soundEffects) {
          expect(
            File(s.assetPath).lengthSync(),
            greaterThan(1000),
            reason: s.id,
          );
        }
      },
    );

    test('every category is used, every sound is short, and the files are real AAC', () {
      expect(soundEffects.length, greaterThanOrEqualTo(40));
      for (final c in soundCategories) {
        expect(soundsIn(c), isNotEmpty, reason: c);
      }
      expect(
        soundEffects
            .map((s) => s.category)
            .toSet()
            .difference(soundCategories.toSet()),
        isEmpty,
      );
      for (final s in soundEffects) {
        expect(s.durationMs, inInclusiveRange(50, 6000), reason: s.id);
        // An MP4 container starts with a size and the 'ftyp' box.
        final head = File(s.assetPath).readAsBytesSync().sublist(4, 8);
        expect(String.fromCharCodes(head), 'ftyp', reason: s.id);
      }
    });

    test('the library is a small download', () {
      final bytes = Directory('assets/sounds')
          .listSync()
          .whereType<File>()
          .fold<int>(0, (n, f) => n + f.lengthSync());
      expect(bytes, lessThan(2 * 1024 * 1024));
    });
  });

  group('sheet', () {
    final calls = <MethodCall>[];
    late Directory tmp;

    setUp(() {
      calls.clear();
      tmp = Directory.systemTemp.createTempSync('piko_sfx');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('piko/media'), (
        call,
      ) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tmp.path,
      );
    });
    tearDown(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('piko/media'),
        null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      tmp.deleteSync(recursive: true);
    });

    Future<void> open(
      WidgetTester tester,
      Future<String?> Function(SoundEffect) onAdd,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: pikoTheme(),
          home: Scaffold(
            body: SoundLibrarySheet(media: NativeMedia(), onAdd: onAdd),
          ),
        ),
      );
    }

    testWidgets('categories switch the list and Add reports the chosen sound', (
      tester,
    ) async {
      final added = <String>[];
      await open(tester, (e) async {
        added.add(e.id);
        return null;
      });
      expect(find.byKey(const ValueKey('sfx-whoosh')), findsOneWidget);
      expect(find.byKey(const ValueKey('sfx-boom')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sfx-cat-Impact')));
      await tester.pump();
      expect(find.byKey(const ValueKey('sfx-whoosh')), findsNothing);
      expect(find.byKey(const ValueKey('sfx-boom')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sfx-add-boom')));
      await tester.pump();
      await tester.pump();
      expect(added, ['boom']);
      // The sheet stays open and offers to add it again.
      expect(find.text('Add again'), findsOneWidget);
    });

    testWidgets('an add error is shown and the sound is not marked added', (
      tester,
    ) async {
      await open(tester, (e) async => 'Every music track is busy there.');
      await tester.tap(find.byKey(const ValueKey('sfx-add-whoosh')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Every music track is busy there.'), findsOneWidget);
      expect(find.text('Add again'), findsNothing);
    });

    testWidgets('preview plays the cached file natively, and stop ends it', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await open(tester, (e) async => null);
        await tester.tap(find.byKey(const ValueKey('sfx-play-whoosh')));
        await tester.pump();
        for (
          var i = 0;
          i < 40 && !calls.any((c) => c.method == 'previewSound');
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
      });
      final play = calls.firstWhere((c) => c.method == 'previewSound');
      final path = (play.arguments as Map)['path'] as String;
      expect(path, endsWith('whoosh.m4a'));
      expect(File(path).existsSync(), isTrue);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sfx-play-whoosh')));
      await tester.pump();
      expect(calls.any((c) => c.method == 'stopSoundPreview'), isTrue);
      expect(find.byIcon(Icons.stop_rounded), findsNothing);
      // Closing the sheet stops any preview.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
