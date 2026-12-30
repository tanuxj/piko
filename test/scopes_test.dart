import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/scopes.dart';
import 'package:piko/ui/grade_panel.dart';
import 'package:piko/ui/scopes_panel.dart';

import 'transitions_test.dart' show transitionProject;

Map<Object?, Object?> payload({int seq = 1}) => {
  'seq': seq,
  'w': 128,
  'h': 72,
  'hist': Uint8List(64 * 4)..[63] = 255,
  'wave': Uint8List(64 * 48)..[0] = 200,
  'parade': Uint8List(32 * 48 * 3),
  'vector': Uint8List(64 * 64)..[32 * 64 + 32] = 255,
  'histBins': 64,
  'waveCols': 64,
  'waveRows': 48,
  'paradeCols': 32,
  'vectorSize': 64,
};

void main() {
  test(
    'ScopeData accepts a well-formed payload and rejects malformed ones',
    () {
      final ok = ScopeData.fromMap(payload(seq: 7))!;
      expect(ok.seq, 7);
      expect(ok.hist.length, 256);
      expect(ScopeData.fromMap(null), isNull);
      expect(ScopeData.fromMap({...payload(), 'hist': Uint8List(3)}), isNull);
      expect(ScopeData.fromMap({...payload()}..remove('vector')), isNull);
    },
  );

  testWidgets(
    'ScopesView shows a hint, then draws every scope kind from polled data',
    (tester) async {
      var calls = 0;
      ScopeData? next;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: ScopesView(
                read: () async {
                  calls++;
                  return next;
                },
                interval: const Duration(milliseconds: 50),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Play or scrub'), findsOneWidget);
      next = ScopeData.fromMap(payload());
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(find.textContaining('Play or scrub'), findsNothing);
      expect(calls, greaterThan(1));
      for (final k in ScopeKind.values) {
        await tester.ensureVisible(find.text(k.label));
        await tester.pump();
        await tester.tap(find.text(k.label));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: k.label);
      }
      await tester.pumpWidget(const SizedBox()); // disposes the polling timer
    },
  );

  testWidgets('Grade panel offers a Scopes tab only when it can read scopes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('piko_sc'),
    ))!;
    addTearDown(() => dir.delete(recursive: true));
    final editor = EditorController(
      transitionProject(),
      ProjectRepository(dir),
    );
    final clip = editor.project.clips.first;
    Widget host(Future<ScopeData?> Function()? read) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GradePanel(editor: editor, clip: clip, readScopes: read),
        ),
      ),
    );
    await tester.pumpWidget(host(null));
    expect(find.text('Scopes'), findsNothing);
    await tester.pumpWidget(host(() async => ScopeData.fromMap(payload())));
    await tester.tap(find.text('Scopes'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Waveform'), findsOneWidget);
    expect(find.text('Vectorscope'), findsOneWidget);
    // Stop the polling timer before the test ends.
    await tester.pumpWidget(const SizedBox());
  });
}
