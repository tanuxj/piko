import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/ai/edit_plan.dart';
import 'package:piko/ai/edit_planner.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/ai_edit_sheet.dart';

import 'transitions_test.dart' show transitionProject;

const planner = RuleBasedPlanner();
ProjectDigest digest({bool music = true}) => ProjectDigest(
  clipCount: 3,
  durationMs: 9000,
  titleCount: 1,
  joinCount: 2,
  hasMusic: music,
  frame: 'portrait',
);

PikoProject titled([bool dissolve = true]) {
  final p = transitionProject(dissolve: dissolve);
  return p.copyWith(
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
}

void main() {
  test('each example request becomes a sensible plan', () async {
    final expected = {
      'Make this more cinematic': [LookOp, TransitionsOp, TitleStyleOp],
      'Make transitions faster': [TransitionsOp],
      'Use a warm aesthetic': [LookOp, TitleStyleOp],
      'Make the text look professional': [TitleStyleOp],
      'Sync cuts to the music': [BeatSyncOp],
      'Replace the intro': [IntroOp],
      'Make it minimal': [ClearEffectsOp, TransitionsOp, TitleStyleOp],
      'Create a more engaging opening': [IntroOp],
      'Make this a travel edit': [LookOp, TransitionsOp, TitleStyleOp],
    };
    expect(expected.keys.toSet(), RuleBasedPlanner.examples.toSet());
    for (final e in expected.entries) {
      final plan = await planner.plan(e.key, digest());
      expect(
        plan.ops.map((o) => o.runtimeType).toList(),
        e.value,
        reason: e.key,
      );
      expect(plan.summary, isNotEmpty);
    }
  });

  test('requests it cannot map are honest, not guessed', () async {
    final none = await planner.plan('Please bake me a cake', digest());
    expect(none.isEmpty, isTrue);
    expect(none.summary, contains("couldn't"));
    final noMusic = await planner.plan(
      'Sync cuts to the music',
      digest(music: false),
    );
    expect(noMusic.isEmpty, isTrue);
    expect(noMusic.summary, contains('music'));
    expect(() => planner.plan('  ', digest()), throwsFormatException);
    expect(() => planner.plan('x' * 301, digest()), throwsFormatException);
    final both = await planner.plan(
      'Make it cinematic and sync to the beat',
      digest(),
    );
    expect(both.wantsBeatSync, isTrue);
    expect(both.ops.length, 4);
  });

  test(
    'plans round trip as JSON and reject anything outside the whitelist',
    () async {
      final plan = await planner.plan('Make this more cinematic', digest());
      final back = EditPlan.fromJson(jsonDecode(jsonEncode(plan.toJson())));
      expect(back.toJson(), plan.toJson());
      for (final bad in <Object?>[
        'text',
        {'ops': 'nope'},
        {
          'ops': [
            {'op': 'deleteEverything'},
          ],
        },
        {
          'ops': [
            {'op': 'look', 'look': 'holographic'},
          ],
        },
        {
          'ops': [
            {'op': 'look', 'look': 'sepia', 'grain': 3},
          ],
        },
        {
          'ops': [
            {'op': 'transitions'},
          ],
        },
        {
          'ops': [
            {'op': 'transitions', 'durationMs': 50},
          ],
        },
        {
          'ops': [
            {'op': 'transitions', 'scale': 99},
          ],
        },
        {
          'ops': [
            {'op': 'titleStyle', 'weight': 450},
          ],
        },
        {
          'ops': [
            {'op': 'titleStyle', 'animOut': 'typewriter'},
          ],
        },
        {
          'ops': [
            {'op': 'intro', 'text': ''},
          ],
        },
        {
          'ops': List.generate(13, (_) => {'op': 'clearEffects'}),
        },
        {
          'ops': [42],
        },
      ]) {
        expect(
          () => EditPlan.fromJson(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    },
  );

  test('cinematic and minimal change the project as described', () async {
    final base = titled();
    final cine = EditPlanExecutor.apply(
      base,
      await planner.plan('Make this more cinematic', digest()),
    );
    expect(
      cine.clips.every(
        (c) => c.fx.look == FilterLook.tealOrange && c.fx.vignette == .35,
      ),
      isTrue,
    );
    expect(cine.transitions.map((t) => t.durationMs), [700, 700]);
    expect(cine.clips.first.title!.look.font, TitleFont.serif);
    expect(
      cine.clips[1].title,
      isNull,
      reason: 'clips without a title stay without one',
    );
    expect(cine.clips.first.color.contrast, closeTo(.1, 1e-9));
    expect(
      cine.clips.first.color.exposure,
      0,
      reason: 'other colour settings untouched',
    );

    final minimal = EditPlanExecutor.apply(
      cine,
      await planner.plan('Make it minimal', digest()),
    );
    expect(minimal.clips.every((c) => c.fx.isDefault), isTrue);
    expect(minimal.transitions.map((t) => t.durationMs), [300, 300]);
    expect(minimal.clips.first.title!.look.shadow, 0);
    expect(minimal.clips.first.title!.look.animIn, TitleAnimation.fade);
    for (final project in [cine, minimal]) {
      PikoProject.fromJson(project.toJson()); // still a valid, loadable project
    }
  });

  test(
    'faster halves joins, never makes cuts into joins, and respects limits',
    () async {
      final p = EditPlanExecutor.apply(
        titled(),
        await planner.plan('make transitions faster', digest()),
      );
      expect(p.transitions.map((t) => t.durationMs), [500, 500]);
      final again = EditPlanExecutor.apply(
        p,
        EditPlan(summary: 's', ops: const [TransitionsOp(scale: .1)]),
      );
      expect(again.transitions.map((t) => t.durationMs), [100, 100]);
      final cuts = EditPlanExecutor.apply(
        titled(false),
        EditPlan(summary: 's', ops: const [TransitionsOp(scale: .5)]),
      );
      expect(cuts.transitions, isEmpty);
      final kindOnly = EditPlanExecutor.apply(
        titled(false),
        EditPlan(
          summary: 's',
          ops: const [TransitionsOp(kind: TransitionKind.push)],
        ),
      );
      expect(kindOnly.transitions, isEmpty);
      final made = EditPlanExecutor.apply(
        titled(false),
        EditPlan(
          summary: 's',
          ops: const [
            TransitionsOp(
              kind: TransitionKind.push,
              durationMs: 400,
              direction: TransitionDirection.up,
            ),
          ],
        ),
      );
      expect(made.transitions.map((t) => t.kind), [
        TransitionKind.push,
        TransitionKind.push,
      ]);
      expect(made.transitions.first.direction, TransitionDirection.up);
      final slow = EditPlanExecutor.apply(
        titled(),
        EditPlan(
          summary: 's',
          ops: const [TransitionsOp(scale: 4), TransitionsOp(scale: 4)],
        ),
      );
      expect(
        slow.transitions.every(
          (t) => t.durationMs <= VideoTransition.maxDurationMs,
        ),
        isTrue,
      );
    },
  );

  test(
    'opening: adds or restyles the first title and only the first join',
    () async {
      final noTitle = transitionProject();
      final plan = await planner.plan(
        'Create a more engaging opening',
        digest(),
      );
      final p = EditPlanExecutor.apply(noTitle, plan);
      expect(p.clips.first.title!.text, noTitle.name);
      expect(p.clips.first.title!.look.animIn, TitleAnimation.kinetic);
      expect(p.transitionAfter(p.clips[0].id)!.kind, TransitionKind.whipPan);
      expect(
        p.transitionAfter(p.clips[1].id)!.kind,
        TransitionKind.dissolve,
        reason: 'other joins untouched',
      );
      final restyled = EditPlanExecutor.apply(
        titled(),
        EditPlan(
          summary: 's',
          ops: const [IntroOp(text: 'NEW')],
        ),
      );
      expect(restyled.clips.first.title!.text, 'NEW');
      expect(
        restyled.clips.first.title!.sourceInMs,
        1000,
        reason: 'timing kept',
      );
    },
  );

  test(
    'look tweaks are set rather than stacked, and stay within colour limits',
    () {
      final p = titled();
      final once = EditPlanExecutor.apply(
        p,
        EditPlan(
          summary: 's',
          ops: const [LookOp(look: FilterLook.warm, warmth: .5)],
        ),
      );
      final twice = EditPlanExecutor.apply(
        once,
        EditPlan(
          summary: 's',
          ops: const [LookOp(look: FilterLook.warm, warmth: .5)],
        ),
      );
      expect(twice.clips.first.color.warmth, .5);
      expect(twice.toJson()['clips'], once.toJson()['clips']);
      expect(
        () => EditPlan(
          summary: 's',
          ops: const [LookOp(look: FilterLook.warm, warmth: 2)],
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'controller applies a plan as one undo step and reports no-ops',
    () async {
      final dir = await Directory.systemTemp.createTemp('piko-ai-');
      final editor = EditorController(titled(), ProjectRepository(dir));
      try {
        final before = editor.project.toJson();
        final plan = await planner.plan('Make this more cinematic', digest());
        expect(editor.applyEditPlan(plan), isTrue);
        expect(
          editor.applyEditPlan(plan),
          isFalse,
          reason: 'the same plan twice changes nothing',
        );
        expect(
          editor.applyEditPlan(EditPlan(summary: 'x', ops: const [])),
          isFalse,
        );
        editor.undo();
        expect(editor.project.toJson()['clips'], before['clips']);
        expect(editor.project.toJson()['transitions'], before['transitions']);
        expect(
          editor.canUndo,
          isFalse,
          reason: 'exactly one step was recorded',
        );
      } finally {
        editor.dispose();
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    },
  );

  group('remote planner', () {
    final good = jsonEncode({
      'plan': {
        'summary': 'Warmer',
        'ops': [
          {'op': 'look', 'look': 'warm', 'amount': .5},
        ],
      },
    });

    test(
      'sends only a digest, no names or paths, and parses a strict reply',
      () async {
        late Uri seenUrl;
        late Map<String, String> seenHeaders;
        late String seenBody;
        final remote = RemoteEditPlanner(
          endpoint: Uri.parse('https://ai.example.com/plan'),
          apiKey: 'sk-secret',
          transport: (url, headers, body) async {
            seenUrl = url;
            seenHeaders = headers;
            seenBody = body;
            return good;
          },
        );
        final plan = await remote.plan(
          'warmer please',
          ProjectDigest.of(titled()),
        );
        expect(plan.ops.single, isA<LookOp>());
        expect(seenUrl.host, 'ai.example.com');
        expect(seenHeaders['authorization'], 'Bearer sk-secret');
        expect(
          seenBody,
          isNot(contains('sk-secret')),
          reason: 'the key is only in the header',
        );
        final body = jsonDecode(seenBody) as Map;
        expect((body['project'] as Map).keys.toSet(), {
          'clipCount',
          'durationMs',
          'titleCount',
          'joinCount',
          'hasMusic',
          'frame',
        });
        expect(seenBody, isNot(contains('.mp4')));
        expect(seenBody, isNot(contains('/data/')));
      },
    );

    test(
      'rejects insecure endpoints, missing keys, and hostile replies',
      () async {
        expect(
          () => RemoteEditPlanner(
            endpoint: Uri.parse('http://ai.example.com'),
            apiKey: 'k',
          ),
          throwsFormatException,
        );
        expect(
          () => RemoteEditPlanner(
            endpoint: Uri.parse('https://ai.example.com'),
            apiKey: ' ',
          ),
          throwsFormatException,
        );
        expect(
          RemoteEditPlanner(
            endpoint: Uri.parse('http://localhost:8080'),
            apiKey: '',
          ).endpoint.port,
          8080,
        );
        Future<void> bad(String reply) => RemoteEditPlanner(
          endpoint: Uri.parse('https://ai.example.com'),
          apiKey: 'k',
          transport: (_, _, _) async => reply,
        ).plan('x y', ProjectDigest.of(titled()));
        await expectLater(bad('not json'), throwsFormatException);
        await expectLater(
          bad(
            jsonEncode({
              'ops': [
                {'op': 'runShell', 'cmd': 'rm -rf'},
              ],
            }),
          ),
          throwsFormatException,
        );
        await expectLater(
          bad(
            jsonEncode({
              'ops': [
                {'op': 'look', 'look': 'sepia', 'grain': 9},
              ],
            }),
          ),
          throwsFormatException,
        );
        await expectLater(
          bad('x' * (RemoteEditPlanner.maxResponseChars + 1)),
          throwsFormatException,
        );
      },
    );
  });

  testWidgets('sheet shows the plan before applying and returns it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    EditPlan? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showModalBottomSheet<EditPlan>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => AiEditSheet(project: titled()),
                ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Apply these edits'), findsNothing);
    await tester.tap(
      find.widgetWithText(ActionChip, 'Make this more cinematic'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan the edit'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Colour look'), findsOneWidget);
    expect(find.text('Apply these edits'), findsOneWidget);
    await tester.tap(find.text('Apply these edits'));
    await tester.pumpAndSettle();
    expect(result?.ops, isNotEmpty);

    // Unknown request: a hint, and nothing to apply.
    result = null;
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'bake a cake');
    await tester.pump();
    await tester.tap(find.text('Plan the edit'));
    await tester.pumpAndSettle();
    expect(find.textContaining("couldn't"), findsOneWidget);
    expect(find.text('Apply these edits'), findsNothing);
  });
}
