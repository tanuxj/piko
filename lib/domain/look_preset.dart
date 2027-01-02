import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'project.dart';

/// A saved look: a clip's filter, effects, colour and grade under a name, to put on other clips and in
/// other projects. A LUT file belongs to its project, so a look leaves it out and applying one keeps the
/// clip's own LUT.
@immutable
class LookPreset {
  const LookPreset({
    required this.id,
    required this.name,
    this.fx = const ClipFx(),
    this.stack = const [],
    this.color = const ClipColor(),
    this.grade = const ClipGrade(),
  });
  final String id, name;
  final ClipFx fx;
  final List<EffectInstance> stack;
  final ClipColor color;
  final ClipGrade grade;

  static const maxName = 40;

  /// [clip]'s look, named [name] (its LUT left out).
  factory LookPreset.of(TimelineClip clip, String name, {String? id}) =>
      LookPreset(
        id: id ?? newId(),
        name: name.trim(),
        fx: clip.fx,
        stack: clip.stack,
        color: clip.color,
        grade: clip.grade.withLut(null, null),
      );

  /// True when there is nothing to save: no filter, effects, colour or grade.
  bool get isEmpty =>
      fx.isDefault &&
      stack.isEmpty &&
      mapEquals(color.toJson(), const ClipColor().toJson()) &&
      grade.isDefault;

  /// A short list of what the look holds, for its card.
  String get summary {
    final parts = <String>[
      if (fx.hasLook) fx.look.label,
      if (stack.isNotEmpty)
        stack.length == 1
            ? effectDef(stack.first.id)?.label ?? '1 effect'
            : '${stack.length} effects',
      if (!mapEquals(color.toJson(), const ClipColor().toJson())) 'colour',
      if (!grade.isDefault) 'grade',
      if (fx.grain > 0 || fx.vignette > 0 || fx.blur > 0) 'texture',
    ];
    return parts.isEmpty ? 'No changes' : parts.join(' · ');
  }

  /// [clip] with this look: its filter, effects, colour and grade replaced; its LUT and everything else
  /// kept. Effect keyframes belonged to the old effects, so they go, and so do keyed grades (they would
  /// hide the new one).
  TimelineClip applyTo(TimelineClip clip) {
    final old = clip.grade;
    final fxKey = RegExp(r'^fx\d\.[ab]$');
    return clip.copyWith(
      fx: fx,
      stack: stack,
      color: color,
      grade: grade
          .withLut(old.lut, old.lutName)
          .copyWith(lutIntensity: old.lutIntensity),
      gradeKeys: const [],
      anim: ClipAnim({
        for (final e in clip.anim.tracks.entries)
          if (!fxKey.hasMatch(e.key)) e.key: e.value,
      }),
    );
  }

  LookPreset copyWith({String? name}) => LookPreset(
    id: id,
    name: name?.trim() ?? this.name,
    fx: fx,
    stack: stack,
    color: color,
    grade: grade,
  );

  void validate() {
    if (id.isEmpty || name.isEmpty || name.length > maxName) {
      throw const FormatException('A look needs a name of up to 40 letters.');
    }
    if (grade.lut != null) {
      throw const FormatException('A look cannot carry a LUT file.');
    }
    fx.validate();
    validateEffectStack(stack);
    color.validate();
    grade.validate();
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (!fx.isDefault || fx.lookAmount != 1) 'fx': fx.toJson(),
    if (stack.isNotEmpty) 'stack': [for (final e in stack) e.toJson()],
    'color': color.toJson(),
    if (!grade.isDefault) 'grade': grade.toJson(),
  };

  factory LookPreset.fromJson(Map json) => LookPreset(
    id: json['id'] as String,
    name: json['name'] as String,
    fx: ClipFx.fromJson(json['fx']),
    stack: [
      for (final e in (json['stack'] as List?) ?? const [])
        EffectInstance.fromJson(e as Map),
    ],
    color: json['color'] is Map
        ? ClipColor.fromJson(Map<String, dynamic>.from(json['color'] as Map))
        : const ClipColor(),
    grade: ClipGrade.fromJson(json['grade']).withLut(null, null),
  );

  @override
  bool operator ==(Object other) =>
      other is LookPreset && jsonEncode(other.toJson()) == jsonEncode(toJson());
  @override
  int get hashCode => Object.hash(id, name);
}

/// Saved looks, newest first, at most [max].
@immutable
class LookShelf {
  const LookShelf([this.looks = const []]);
  final List<LookPreset> looks;
  static const max = 60;

  /// A name not used yet: "Look 1", "Look 2", …
  String nextName() {
    final used = {for (final l in looks) l.name};
    for (var n = 1; ; n++) {
      final name = 'Look $n';
      if (!used.contains(name)) return name;
    }
  }

  /// [look] added first (the oldest drops off past [max]).
  LookShelf add(LookPreset look) {
    look.validate();
    return LookShelf(
      [look, ...looks.where((l) => l.id != look.id)].take(max).toList(),
    );
  }

  LookShelf rename(String id, String name) {
    final next = [
      for (final l in looks) l.id == id ? l.copyWith(name: name) : l,
    ];
    for (final l in next) {
      l.validate();
    }
    return LookShelf(next);
  }

  LookShelf remove(String id) => LookShelf([
    for (final l in looks)
      if (l.id != id) l,
  ]);

  Map<String, Object?> toJson() => {
    'looks': [for (final l in looks) l.toJson()],
  };

  /// Reads a saved shelf; a damaged look is skipped rather than losing the rest.
  factory LookShelf.fromJson(Object? json) {
    final list = json is Map ? json['looks'] : null;
    if (list is! List) return const LookShelf();
    final looks = <LookPreset>[];
    for (final raw in list) {
      try {
        final look = LookPreset.fromJson(raw as Map);
        look.validate();
        looks.add(look);
      } catch (_) {}
    }
    return LookShelf(looks.take(max).toList());
  }
}
