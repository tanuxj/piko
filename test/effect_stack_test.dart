import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/project.dart';

void main() {
  test('every Dart effect has a shader and vice versa', () {
    final full = File('android/app/src/main/kotlin/app/piko/piko/ShaderLib.kt')
        .readAsStringSync();
    // Only the user-facing effects (DEFS); INTERNAL shaders are engine-only.
    final kotlin = full.substring(0, full.indexOf('val INTERNAL'));
    final shaderIds = RegExp(
      r'^\s*"(\w+)" to """',
      multiLine: true,
    ).allMatches(kotlin).map((m) => m.group(1)!).toSet();
    expect(effectDefs.map((d) => d.id).toSet(), shaderIds);
    expect(
      effectDefs.map((d) => d.id).toSet().length,
      effectDefs.length,
      reason: 'duplicate id',
    );
  });

  test('stack persists, round-trips, and empty stacks are omitted', () {
    const clip = TimelineClip(
      id: 'c',
      assetId: 'a',
      sourceInMs: 0,
      sourceOutMs: 1000,
    );
    expect(clip.toJson().containsKey('stack'), isFalse);
    final withStack = clip.copyWith(
      stack: const [
        EffectInstance('bloom', amount: .8),
        EffectInstance('vhs', enabled: false, p2: .2),
      ],
    );
    final back = TimelineClip.fromJson(withStack.toJson());
    expect(back.stack, withStack.stack);
    expect(back.stack[1].enabled, isFalse);
  });

  test(
    'unknown effects in old/foreign files are dropped, invalid values rejected',
    () {
      expect(
        effectStackFromJson([
          {'id': 'nope'},
          {'id': 'glow', 'a': .3},
        ]).map((e) => e.id),
        ['glow'],
      );
      expect(
        () => const EffectInstance('glow', amount: 2).validate(),
        throwsFormatException,
      );
      expect(
        () => validateEffectStack([
          for (var i = 0; i < 9; i++) const EffectInstance('glow'),
        ]),
        throwsFormatException,
      );
    },
  );
}
