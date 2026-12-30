/// Placement rules shared by the video-overlay and audio tracks.
///
/// A track holds clips that never overlap in time. Moving a clip onto a track
/// either finds the free spot nearest to where it was dropped or says there is
/// no room, so a drop never silently stacks two clips on one row.
library;

import 'dart:math' as math;

/// How many video tracks sit above the main one (V2, V3, ...).
const maxOverlayTracks = 4;

/// Most video overlays one project may hold, across all its tracks.
const maxOverlays = 24;

/// How many tracks the music lane and the voice lane may each have.
const maxSoundTracks = 4;

/// Half-open span `[startMs, endMs)` already taken on a track.
typedef TrackSpan = (int startMs, int endMs);

/// The start nearest to [desired] where a clip of [durationMs] fits between
/// [others], or null when the track has no gap that long. [maxStart] keeps the
/// clip from starting after the end of the project.
int? freeStart({
  required List<TrackSpan> others,
  required int desired,
  required int durationMs,
  required int maxStart,
}) {
  if (durationMs <= 0) return null;
  final upper = math.max(0, maxStart);
  final want = desired.clamp(0, upper).toInt();
  final spans = [...others]..sort((a, b) => a.$1.compareTo(b.$1));
  bool fits(int start) {
    if (start < 0 || start > upper) return false;
    final end = start + durationMs;
    return spans.every((s) => end <= s.$1 || start >= s.$2);
  }

  if (fits(want)) return want;
  // Every edge of a neighbour is a place the clip can sit flush against.
  final candidates = <int>{
    for (final s in spans) ...[s.$2, s.$1 - durationMs],
    0,
  };
  int? best;
  for (final c in candidates) {
    if (!fits(c)) continue;
    if (best == null || (c - want).abs() < (best - want).abs()) best = c;
  }
  return best;
}

/// Renumbers [tracks] so the rows in use are 0..n-1 in the same order,
/// closing any gap left when a track empties.
List<int> compactTracks(List<int> tracks) {
  final used = tracks.toSet().toList()..sort();
  return [for (final t in tracks) used.indexOf(t)];
}

/// The first track in `0..limit-1` whose [spansPerTrack] leaves room for a clip
/// at [startMs], or null when every track is busy there.
int? firstFreeTrack({
  required List<List<TrackSpan>> spansPerTrack,
  required int startMs,
  required int durationMs,
  required int limit,
}) {
  for (var track = 0; track < limit; track++) {
    final spans = track < spansPerTrack.length
        ? spansPerTrack[track]
        : const <TrackSpan>[];
    final end = startMs + durationMs;
    if (spans.every((s) => end <= s.$1 || startMs >= s.$2)) return track;
  }
  return null;
}

/// Where a clip of [durationMs] can sit: exactly at [desired] on the first
/// track with room (trying [preferTrack] first), otherwise the nearest free
/// spot on [preferTrack]. Null when nothing fits.
({int start, int track})? placeOnTracks({
  required List<List<TrackSpan>> spansPerTrack,
  required int limit,
  required int desired,
  required int durationMs,
  required int maxStart,
  int preferTrack = 0,
}) {
  final want = desired.clamp(0, math.max(0, maxStart)).toInt();
  final order = [
    preferTrack.clamp(0, limit - 1),
    for (var t = 0; t < limit; t++)
      if (t != preferTrack.clamp(0, limit - 1)) t,
  ];
  List<TrackSpan> spans(int t) =>
      t < spansPerTrack.length ? spansPerTrack[t] : const [];
  for (final t in order) {
    if (freeStart(
          others: spans(t),
          desired: want,
          durationMs: durationMs,
          maxStart: maxStart,
        ) ==
        want) {
      return (start: want, track: t);
    }
  }
  final near = freeStart(
    others: spans(order.first),
    desired: want,
    durationMs: durationMs,
    maxStart: maxStart,
  );
  return near == null ? null : (start: near, track: order.first);
}
