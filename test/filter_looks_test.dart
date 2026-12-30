import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/clip_fx.dart';

void main() {
  test('every filter look exists natively and vice versa', () {
    final kt = File('android/app/src/main/kotlin/app/piko/piko/FxLook.kt')
        .readAsStringSync();
    final graded = RegExp(
      r'^\s*"(\w+)" to Grade\(',
      multiLine: true,
    ).allMatches(kt).map((m) => m.group(1)!).toSet();
    const classic = {
      'none',
      'mono',
      'noir',
      'sepia',
      'warm',
      'cool',
      'tealOrange',
      'fade',
      'vivid',
      'vintage',
    };
    expect(FilterLook.values.map((l) => l.name).toSet(), {
      ...classic,
      ...graded,
    });
  });

  test('every group has looks and old projects still load', () {
    for (final g in LookGroup.values) {
      expect(
        FilterLook.values.where((l) => l.group == g),
        isNotEmpty,
        reason: g.label,
      );
    }
    expect(ClipFx.fromJson({'look': 'sepia'}).look, FilterLook.sepia);
    expect(ClipFx.fromJson({'look': 'doesNotExist'}).look, FilterLook.none);
    expect(ClipFx.fromJson({'look': 'clarendon'}).look, FilterLook.clarendon);
  });
}
