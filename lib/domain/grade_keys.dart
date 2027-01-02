import 'dart:convert';

import 'clip_grade.dart';

/// Keyed grades: a whole grade set at a moment of the clip's source. Between two keys the picture goes
/// smoothly from one look to the next (eased in and out); before the first key and after the last the
/// look holds. While a clip has keys they replace its resting grade; the clip's "Grade amount" still
/// mixes the result with the ungraded picture.
class GradeKey {
  const GradeKey(this.ms, this.grade);

  /// Time in the clip's source, in milliseconds.
  final int ms;
  final ClipGrade grade;

  Map<String, Object?> toJson() => {'ms': ms, 'grade': grade.toJson()};

  static GradeKey fromJson(Object? json) {
    if (json is! Map || json['ms'] is! num) {
      throw const FormatException('Invalid grade key.');
    }
    return GradeKey((json['ms'] as num).round(), ClipGrade.fromJson(json['grade']));
  }

  @override
  bool operator ==(Object other) =>
      other is GradeKey &&
      other.ms == ms &&
      jsonEncode(other.grade.toJson()) == jsonEncode(grade.toJson());

  @override
  int get hashCode => Object.hash(ms, jsonEncode(grade.toJson()));
}

/// Each key is baked to its own colour table on the GPU, so a clip holds only a few.
const maxGradeKeys = 8;

/// The playhead within this many ms of a key is on it (about a frame at 50 fps). Seeking to a key
/// through a fast or curved speed can land a few ms off, and a second key a frame away is never wanted.
const gradeKeyReach = 20;

List<GradeKey> gradeKeysFromJson(Object? json) => json is List
    ? List.unmodifiable(json.map(GradeKey.fromJson))
    : const [];

void validateGradeKeys(List<GradeKey> keys) {
  if (keys.length > maxGradeKeys) {
    throw const FormatException('A clip can hold up to $maxGradeKeys looks.');
  }
  for (var i = 0; i < keys.length; i++) {
    if (keys[i].ms < 0 || (i > 0 && keys[i].ms <= keys[i - 1].ms)) {
      throw const FormatException('Invalid grade keys.');
    }
    keys[i].grade.validate();
  }
}

/// The index of the key at [ms], or null.
int? gradeKeyIndexAt(List<GradeKey> keys, int ms) {
  for (var i = 0; i < keys.length; i++) {
    if ((keys[i].ms - ms).abs() <= gradeKeyReach) return i;
  }
  return null;
}

/// The grade the panel works on at [ms]: the key there, else the nearest key (the earlier one on a tie).
ClipGrade gradeNearest(List<GradeKey> keys, int ms) {
  var best = keys.first;
  for (final k in keys.skip(1)) {
    if ((k.ms - ms).abs() < (best.ms - ms).abs()) best = k;
  }
  return best.grade;
}

/// [keys] with [grade] at [ms]: the key there is replaced, or a new one is added in time order.
/// Throws [ArgumentError] when the clip already holds [maxGradeKeys] keys.
List<GradeKey> withGradeKey(List<GradeKey> keys, int ms, ClipGrade grade) {
  final i = gradeKeyIndexAt(keys, ms);
  if (i != null) {
    return List.unmodifiable([...keys]..[i] = GradeKey(keys[i].ms, grade));
  }
  if (keys.length >= maxGradeKeys) {
    throw ArgumentError(
      'A clip can hold up to $maxGradeKeys looks. Remove one to add another.',
    );
  }
  return List.unmodifiable(
    [...keys, GradeKey(ms, grade)]..sort((a, b) => a.ms.compareTo(b.ms)),
  );
}

/// Which two keys frame [ms] and how far from the first to the second (0..1, eased in and out),
/// as the renderer reads it. Before the first and after the last key both are that key.
(int, int, double) gradeSegment(List<GradeKey> keys, double ms) {
  if (ms <= keys.first.ms) return (0, 0, 0);
  if (ms >= keys.last.ms) return (keys.length - 1, keys.length - 1, 0);
  var i = 0;
  while (i < keys.length - 2 && ms >= keys[i + 1].ms) {
    i++;
  }
  final t = ((ms - keys[i].ms) / (keys[i + 1].ms - keys[i].ms)).clamp(0.0, 1.0);
  return (i, i + 1, t * t * (3 - 2 * t));
}

/// The keys played backwards around [pivotMs] (a key at t moves to pivotMs - t); ones that would land
/// before 0 are dropped. Used when a clip is reversed.
List<GradeKey> mirroredGradeKeys(List<GradeKey> keys, int pivotMs) =>
    List.unmodifiable([
      for (final k in keys.reversed)
        if (pivotMs - k.ms >= 0) GradeKey(pivotMs - k.ms, k.grade),
    ]);

/// The keys moved by [deltaMs]. Keys pushed before 0 go, but the last of them moves to 0 when no key
/// is there already, so the start keeps (close to) the look it had.
List<GradeKey> shiftedGradeKeys(List<GradeKey> keys, int deltaMs) {
  if (deltaMs == 0) return keys;
  final next = <GradeKey>[];
  GradeKey? before;
  for (final k in keys) {
    final ms = k.ms + deltaMs;
    if (ms < 0) {
      before = k;
    } else {
      next.add(GradeKey(ms, k.grade));
    }
  }
  if (before != null && (next.isEmpty || next.first.ms > 0)) {
    next.insert(0, GradeKey(0, before.grade));
  }
  return List.unmodifiable(next);
}
