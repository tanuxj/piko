import 'package:flutter/foundation.dart';

/// Letters [start] until [end] of a title (UTF-16 indexes into its text) with their own colour, weight, slant,
/// underline and size. Native twin: `TextRun` in TitleRuns.kt.
@immutable
class TextRun {
  const TextRun(
    this.start,
    this.end, {
    this.colorArgb,
    this.weight,
    this.italic = false,
    this.underline = false,
    this.scale = 1,
  });
  final int start, end;
  final int? colorArgb, weight;
  final bool italic, underline;

  /// Size of these letters against the rest (0.5..2).
  final double scale;

  static const maxRuns = 32;
  static const minScale = .5, maxScale = 2.0;

  /// The weight used for "Bold" on selected letters.
  static const boldWeight = 800;

  bool get isPlain =>
      colorArgb == null &&
      weight == null &&
      !italic &&
      !underline &&
      scale == 1;

  bool get isBold => (weight ?? 0) >= 600;

  bool sameStyle(TextRun o) =>
      o.colorArgb == colorArgb &&
      o.weight == weight &&
      o.italic == italic &&
      o.underline == underline &&
      o.scale == scale;

  /// The same style over [s] until [e].
  TextRun over(int s, int e) => TextRun(
    s,
    e,
    colorArgb: colorArgb,
    weight: weight,
    italic: italic,
    underline: underline,
    scale: scale,
  );

  TextRun copyWith({
    int? colorArgb,
    bool clearColor = false,
    int? weight,
    bool clearWeight = false,
    bool? italic,
    bool? underline,
    double? scale,
  }) => TextRun(
    start,
    end,
    colorArgb: clearColor ? null : colorArgb ?? this.colorArgb,
    weight: clearWeight ? null : weight ?? this.weight,
    italic: italic ?? this.italic,
    underline: underline ?? this.underline,
    scale: scale ?? this.scale,
  );

  void validate() {
    if (start < 0 ||
        end <= start ||
        (colorArgb != null && (colorArgb! < 0 || colorArgb! > 0xFFFFFFFF)) ||
        (weight != null &&
            (weight! < 100 || weight! > 900 || weight! % 100 != 0)) ||
        !scale.isFinite ||
        scale < minScale ||
        scale > maxScale) {
      throw const FormatException('Invalid letter style.');
    }
  }

  Map<String, Object?> toJson() => {
    's': start,
    'e': end,
    if (colorArgb != null) 'c': colorArgb,
    if (weight != null) 'w': weight,
    if (italic) 'i': true,
    if (underline) 'u': true,
    if (scale != 1) 'z': scale,
  };

  factory TextRun.fromJson(Map json) => TextRun(
    json['s'] as int,
    json['e'] as int,
    colorArgb: json['c'] as int?,
    weight: json['w'] as int?,
    italic: json['i'] == true,
    underline: json['u'] == true,
    scale: (json['z'] as num?)?.toDouble() ?? 1,
  );

  @override
  bool operator ==(Object other) =>
      other is TextRun &&
      other.start == start &&
      other.end == end &&
      sameStyle(other);
  @override
  int get hashCode =>
      Object.hash(start, end, colorArgb, weight, italic, underline, scale);

  @override
  String toString() => 'TextRun($start..$end ${toJson()})';
}

/// Checks runs for a title of [textLength] letters: in order, apart, inside the text, at most [TextRun.maxRuns].
void validateRuns(List<TextRun> runs, int textLength) {
  if (runs.length > TextRun.maxRuns) {
    throw const FormatException('Too many letter styles.');
  }
  var last = 0;
  for (final r in runs) {
    r.validate();
    if (r.start < last || r.end > textLength) {
      throw const FormatException(
        'Letter styles must be in order and inside the text.',
      );
    }
    last = r.end;
  }
}

/// Drops plain runs and joins touching runs that look the same.
List<TextRun> tidyRuns(List<TextRun> runs) {
  final out = <TextRun>[];
  for (final r in runs) {
    if (r.isPlain || r.end <= r.start) continue;
    if (out.isNotEmpty && out.last.end == r.start && out.last.sameStyle(r)) {
      out[out.length - 1] = out.last.over(out.last.start, r.end);
    } else {
      out.add(r);
    }
  }
  return out;
}

/// The style of letter [i] (a plain run when it has none).
TextRun runAt(List<TextRun> runs, int i) {
  for (final r in runs) {
    if (i >= r.start && i < r.end) return r;
  }
  return TextRun(i, i + 1);
}

/// [runs] with [change] applied to every letter from [start] until [end]; letters outside keep their style.
List<TextRun> styleRuns(
  List<TextRun> runs,
  int start,
  int end,
  TextRun Function(TextRun) change,
) {
  if (end <= start) return runs;
  final out = <TextRun>[];
  var at = start;
  void gap(int to) {
    if (to > at) out.add(change(TextRun(at, to)).over(at, to));
  }

  for (final r in runs) {
    if (r.end <= start || r.start >= end) {
      out.add(r);
      continue;
    }
    if (r.start < start) out.add(r.over(r.start, start));
    final s = r.start < start ? start : r.start;
    final e = r.end > end ? end : r.end;
    gap(s);
    out.add(change(r.over(s, e)).over(s, e));
    at = e;
    if (r.end > end) out.add(r.over(end, r.end));
  }
  gap(end);
  out.sort((a, b) => a.start.compareTo(b.start));
  return tidyRuns(out);
}

/// [runs] moved to follow an edit from [before] to [after]: letters that stay keep their style, typed letters take
/// the style of the letter before them (or of the letters they replace), and deleted letters take theirs away.
///
/// [at] is where the edit began (the start of the selection before it), when known: "sale" → "ssale" could be a
/// letter typed before or after the first s, and only the cursor tells which.
List<TextRun> remapRuns(
  String before,
  String after,
  List<TextRun> runs, {
  int? at,
}) {
  if (runs.isEmpty || before == after) return runs;
  var p = 0;
  final shortest = before.length < after.length ? before.length : after.length;
  while (p < shortest && before.codeUnitAt(p) == after.codeUnitAt(p)) {
    p++;
  }
  if (at != null && at >= 0 && at < p) p = at;
  var q = 0;
  while (q < shortest - p &&
      before.codeUnitAt(before.length - 1 - q) ==
          after.codeUnitAt(after.length - 1 - q)) {
    q++;
  }
  final oldEnd = before.length - q, newEnd = after.length - q;
  final delta = after.length - before.length;
  final replaced = oldEnd > p;
  int mapStart(int s) {
    if (s < p) return s;
    if (s >= oldEnd && !(s == p && replaced)) return s + delta;
    return s == p ? p : newEnd;
  }

  int mapEnd(int s, int e) {
    if (e < p) return e;
    if (e == p) return (!replaced && s < p) ? newEnd : p;
    if (e < oldEnd) return newEnd;
    return e + delta;
  }

  final out = <TextRun>[];
  for (final r in runs) {
    final s = mapStart(r.start);
    final e = mapEnd(r.start, r.end).clamp(0, after.length);
    if (e > s) out.add(r.over(s, e));
  }
  // A run that took typed letters can now touch the next one; keep them apart.
  for (var i = 1; i < out.length; i++) {
    if (out[i].start < out[i - 1].end) {
      out[i] = out[i].over(out[i - 1].end, out[i].end);
    }
  }
  return tidyRuns(out.where((r) => r.end > r.start).toList());
}
