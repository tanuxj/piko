import 'dart:math' show max;

import 'project.dart';

/// Locked timeline rows. A row is named by a key: `video` (the main track, V1), `overlay:N` (layer
/// track N, shown as V(N+2)), `music:N` or `voice:N` (sound rows, numbered A1… music first).
///
/// Nothing on a locked row can be picked, moved, trimmed or changed; new sounds and layers skip it.
/// A linked sound still follows its clip: it is part of that clip.
abstract final class TrackLock {
  static const video = 'video';
  static String overlay(int track) => 'overlay:$track';
  static String sound(bool voice, int track) =>
      '${voice ? 'voice' : 'music'}:$track';

  static final _pattern = RegExp(r'^(video|(overlay|music|voice):(\d{1,2}))$');

  /// Whether [key] names a row kind this build knows (older or newer keys are dropped on load).
  static bool valid(String key) => _pattern.hasMatch(key);

  /// The label the timeline shows for [key] in [p]: V1, V2…, A1….
  static String label(PikoProject p, String key) {
    if (key == video) return 'V1';
    final m = _pattern.firstMatch(key);
    if (m == null) return key;
    final n = int.parse(m.group(3)!);
    return switch (m.group(2)) {
      'overlay' => 'V${n + 2}',
      'music' => 'A${n + 1}',
      _ => 'A${_count(p.audioClips.map((c) => c.track)) + n + 1}',
    };
  }

  static int _count(Iterable<int> tracks) =>
      tracks.isEmpty ? 0 : tracks.reduce(max) + 1;

  /// [locked] without rows that no longer exist in [p] (a sound or layer row past the last one in
  /// use; V1 once the project has no clips), so a lock is never left on a row nobody can see.
  static Set<String> prune(PikoProject p, Set<String> locked) {
    if (locked.isEmpty) return locked;
    final music = _count(p.audioClips.map((c) => c.track));
    final voice = _count(p.voiceClips.map((c) => c.track));
    final overlays = p.overlayTrackCount;
    bool keep(String key) {
      if (key == video) return p.clips.isNotEmpty;
      final m = _pattern.firstMatch(key);
      if (m == null) return false;
      final n = int.parse(m.group(3)!);
      return n <
          switch (m.group(2)) {
            'overlay' => overlays,
            'music' => music,
            _ => voice,
          };
    }

    final kept = {
      for (final k in locked)
        if (keep(k)) k,
    };
    return kept.length == locked.length ? locked : kept;
  }

  /// Checks an edit from [before] to [next] against [before]'s locked rows. [refused] is the first
  /// locked row whose content the edit changes (null when none does). [locks] is [next]'s lock set
  /// with each locked sound or layer row renumbered to wherever its unchanged content went (rows
  /// close up when one empties). Clip titles are not part of V1: text stays editable.
  static ({String? refused, Set<String> locks}) check(
    PikoProject before,
    PikoProject next,
  ) {
    final locked = before.lockedTracks;
    if (locked.isEmpty) return (refused: null, locks: next.lockedTracks);
    final moves = <String, String>{};
    for (final key in locked) {
      if (key == video) {
        if (!_sameClips(before.clips, next.clips) ||
            !_sameJson(
              before.transitions,
              next.transitions,
              (t) => t.toJson(),
            )) {
          return (refused: key, locks: next.lockedTracks);
        }
        continue;
      }
      final m = _pattern.firstMatch(key);
      if (m == null) continue;
      final n = int.parse(m.group(3)!);
      final kind = m.group(2)!;
      final String? to = switch (kind) {
        'overlay' => _follow(
          before.overlays,
          next.overlays,
          n,
          (o) => o.id,
          (o) => o.track,
          (o) => o.toJson(),
        ),
        'music' => _follow(
          before.audioClips,
          next.audioClips,
          n,
          (s) => s.id,
          (s) => s.track,
          (s) => s.toJson(),
        ),
        _ => _follow(
          before.voiceClips,
          next.voiceClips,
          n,
          (s) => s.id,
          (s) => s.track,
          (s) => s.toJson(),
        ),
      }?.toString();
      if (to == null) return (refused: key, locks: next.lockedTracks);
      if (to != '$n') moves[key] = '$kind:$to';
    }
    if (moves.isEmpty) return (refused: null, locks: next.lockedTracks);
    return (
      refused: null,
      locks: {for (final k in next.lockedTracks) moves[k] ?? k},
    );
  }

  /// The row that locked row [n] of [a] is on in [b], unchanged; null when its content changed.
  static int? _follow<T>(
    List<T> a,
    List<T> b,
    int n,
    String Function(T) id,
    int Function(T) track,
    Map<String, Object?> Function(T) json,
  ) {
    final old = [
      for (final x in a)
        if (track(x) == n) x,
    ];
    if (old.isEmpty) {
      return b.any((x) => track(x) == n) ? null : n;
    }
    final ids = {for (final x in old) id(x)};
    final moved = [
      for (final x in b)
        if (ids.contains(id(x))) x,
    ];
    if (moved.length != old.length) return null;
    final to = track(moved.first);
    final row = [
      for (final x in b)
        if (track(x) == to) x,
    ];
    if (row.length != old.length) return null;
    Map<String, Object?> body(T x) => json(x)..remove('track');
    for (var i = 0; i < old.length; i++) {
      if (identical(old[i], row[i])) continue;
      if (!_deepEquals(body(old[i]), body(row[i]))) return null;
    }
    return to;
  }

  static bool _sameClips(List<TimelineClip> a, List<TimelineClip> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (identical(a[i], b[i])) continue;
      Map<String, Object?> body(TimelineClip c) => c.toJson()..remove('title');
      if (!_deepEquals(body(a[i]), body(b[i]))) return false;
    }
    return true;
  }

  static bool _sameJson<T>(
    List<T> a,
    List<T> b,
    Map<String, Object?> Function(T) json,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (identical(a[i], b[i])) continue;
      if (!_deepEquals(json(a[i]), json(b[i]))) return false;
    }
    return true;
  }

  static bool _deepEquals(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final k in a.keys) {
        if (!b.containsKey(k) || !_deepEquals(a[k], b[k])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }
}
