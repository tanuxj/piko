import 'dart:math';

import 'project.dart';

/// Pack only disjoint time spans together. Overlapping clips remain selectable.
List<List<AudioClip>> audioRows(List<AudioClip> clips, int durationMs) {
  final ordered = [...clips]..sort((a, b) => a.startMs.compareTo(b.startMs));
  final rows = <List<AudioClip>>[];
  final ends = <int>[];
  for (final clip in ordered) {
    if (clip.audibleDurationMs(durationMs) == 0) {
      rows.add([clip]);
      ends.add(1 << 53);
      continue;
    }
    var row = ends.indexWhere((end) => end <= clip.startMs);
    if (row < 0) {
      row = rows.length;
      rows.add([]);
      ends.add(0);
    }
    rows[row].add(clip);
    ends[row] = clip.startMs + max(1, clip.audibleDurationMs(durationMs));
  }
  return rows.isEmpty ? [[]] : rows;
}
