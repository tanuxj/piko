import 'dart:math';

import 'export_options.dart';
import 'project.dart';

/// The clips a compound clip was made from. A compound clip plays a video
/// rendered from these clips (with their effects, speed, titles and the
/// transitions between them); "Break apart" puts them back on the timeline.
class CompoundSource {
  CompoundSource({
    required List<TimelineClip> clips,
    List<VideoTransition> transitions = const [],
  }) : clips = List.unmodifiable(clips),
       transitions = List.unmodifiable(transitions);

  static const minClips = 2;

  final List<TimelineClip> clips;
  final List<VideoTransition> transitions;

  /// Every asset the inner clips use, including those of nested groups.
  Iterable<String> get assetIds sync* {
    for (final c in clips) {
      yield c.assetId;
      if (c.compound case final inner?) yield* inner.assetIds;
    }
  }

  void validate(Map<String, MediaAsset> assets) {
    if (clips.length < minClips ||
        clips.map((c) => c.id).toSet().length != clips.length) {
      throw const FormatException('A group needs two or more distinct clips.');
    }
    final ids = {for (final c in clips) c.id};
    for (final c in clips) {
      final asset = assets[c.assetId];
      if (asset == null ||
          asset.kind == MediaKind.audio ||
          c.sourceInMs < 0 ||
          c.sourceDurationMs <= 0 ||
          c.sourceOutMs > asset.durationMs) {
        throw const FormatException('A grouped clip is invalid.');
      }
      c.compound?.validate(assets);
    }
    for (final t in transitions) {
      if (!ids.contains(t.fromClipId) || !ids.contains(t.toClipId)) {
        throw const FormatException('A grouped transition is invalid.');
      }
    }
  }

  Map<String, Object?> toJson() => {
    'clips': [for (final c in clips) c.toJson()],
    if (transitions.isNotEmpty)
      'transitions': [for (final t in transitions) t.toJson()],
  };

  static CompoundSource? fromJson(Object? json) {
    if (json is! Map) return null;
    return CompoundSource(
      clips: [
        for (final c in json['clips'] as List)
          TimelineClip.fromJson(Map<String, dynamic>.from(c as Map)),
      ],
      transitions: [
        for (final t in (json['transitions'] as List? ?? const []))
          VideoTransition.fromJson(Map<String, dynamic>.from(t as Map)),
      ],
    );
  }
}

/// Grouping and ungrouping main-track clips. Pure: each returns a new project.
class Compounds {
  const Compounds._();

  /// The main-track clips [count] long from [first] can be grouped: at least
  /// two, all there, and no empty gap between them (a gap before the first
  /// stays outside the group).
  static bool canGroup(PikoProject p, int first, int count) =>
      count >= CompoundSource.minClips &&
      first >= 0 &&
      first + count <= p.clips.length &&
      [for (var i = first + 1; i < first + count; i++) p.clips[i]]
          .every((c) => c.gapBeforeMs == 0);

  /// How many clips from [first] could go in one group.
  static int maxGroup(PikoProject p, int first) {
    var n = 1;
    while (first + n < p.clips.length && p.clips[first + n].gapBeforeMs == 0) {
      n++;
    }
    return n;
  }

  /// Size to render a group at: the largest this device encodes up to 1080
  /// (the project's own size), 720 when that is not known.
  static int renderResolution(ExportSupport? support) {
    final ok = support?.resolutions[ExportCodec.h264] ?? const <int>{};
    final fit = ok.where((r) => r <= 1080);
    return fit.isEmpty ? 720 : fit.reduce(max);
  }

  static List<VideoTransition> _inner(PikoProject p, List<TimelineClip> g) {
    final ids = {for (final c in g) c.id};
    return [
      for (final t in p.transitions)
        if (ids.contains(t.fromClipId) && ids.contains(t.toClipId)) t,
    ];
  }

  /// Timeline length of the group, transitions included.
  static int groupDurationMs(PikoProject p, int first, int count) {
    final starts = p.timeline.startsMs;
    final last = first + count - 1;
    return starts[last] + p.clips[last].durationMs - starts[first];
  }

  /// A project holding only the group, to render it: the same frame and
  /// clips, no layers, music, voice, captions, stickers, looks or logo, full
  /// clip volume and no master effects (the main project still applies those
  /// to the grouped clip).
  static PikoProject renderProject(PikoProject p, int first, int count) {
    if (!canGroup(p, first, count)) {
      throw ArgumentError('Choose two or more clips that sit side by side.');
    }
    final group = p.clips.sublist(first, first + count);
    final used = <String>{
      for (final c in group) ...[c.assetId, ...?c.compound?.assetIds],
    };
    return PikoProject(
      id: p.id,
      name: p.name,
      frame: p.frame,
      createdAt: p.createdAt,
      updatedAt: p.updatedAt,
      assets: [
        for (final a in p.assets)
          if (used.contains(a.id)) a,
      ],
      clips: [group.first.copyWith(gapBeforeMs: 0), ...group.skip(1)],
      transitions: _inner(p, group),
    );
  }

  /// Replaces the group with one clip that plays [rendered]. The clips inside
  /// keep everything they had, so [breakApart] restores them exactly.
  static PikoProject group(
    PikoProject p,
    int first,
    int count,
    MediaAsset rendered, {
    required String id,
  }) {
    if (!canGroup(p, first, count)) {
      throw ArgumentError('Choose two or more clips that sit side by side.');
    }
    if (rendered.kind != MediaKind.video) {
      throw ArgumentError('A group plays a rendered video.');
    }
    final group = p.clips.sublist(first, first + count);
    final inner = _inner(p, group);
    final length = min(rendered.durationMs, groupDurationMs(p, first, count));
    final clip = TimelineClip(
      id: id,
      assetId: rendered.id,
      sourceInMs: 0,
      sourceOutMs: length,
      gapBeforeMs: group.first.gapBeforeMs,
      compound: CompoundSource(
        clips: [group.first.copyWith(gapBeforeMs: 0), ...group.skip(1)],
        transitions: inner,
      ),
    );
    final firstId = group.first.id, lastId = group.last.id;
    return p.copyWith(
      assets: [...p.assets, rendered],
      clips: [...p.clips.take(first), clip, ...p.clips.skip(first + count)],
      transitions: [
        for (final t in p.transitions)
          if (!inner.contains(t))
            t.toClipId == firstId
                ? t.copyWith(toClipId: id)
                : t.fromClipId == lastId
                ? t.copyWith(fromClipId: id)
                : t,
      ],
    );
  }

  /// Puts a group's clips back where it sits. Changes made to the group as a
  /// whole (its own effects, speed or trim) are dropped with it.
  static PikoProject breakApart(
    PikoProject p,
    String id, {
    required String Function() newId,
  }) {
    final index = p.clips.indexWhere((c) => c.id == id);
    final clip = index < 0 ? null : p.clips[index];
    final source = clip?.compound;
    if (clip == null || source == null) {
      throw ArgumentError('That clip is not a group.');
    }
    // Inner ids are restored unless something on the timeline took one since.
    final taken = {
      for (final c in p.clips)
        if (c.id != id) c.id,
    };
    final rename = <String, String>{
      for (final c in source.clips)
        if (taken.contains(c.id)) c.id: newId(),
    };
    String renamed(String old) => rename[old] ?? old;
    final inner = [
      for (final (i, c) in source.clips.indexed)
        c.copyWith(
          id: renamed(c.id),
          gapBeforeMs: i == 0 ? clip.gapBeforeMs : c.gapBeforeMs,
        ),
    ];
    final firstId = inner.first.id, lastId = inner.last.id;
    return p.copyWith(
      clips: [...p.clips.take(index), ...inner, ...p.clips.skip(index + 1)],
      transitions: [
        for (final t in p.transitions)
          t.toClipId == id
              ? t.copyWith(toClipId: firstId)
              : t.fromClipId == id
              ? t.copyWith(fromClipId: lastId)
              : t,
        for (final t in source.transitions)
          t.copyWith(
            fromClipId: renamed(t.fromClipId),
            toClipId: renamed(t.toClipId),
          ),
      ],
    );
  }
}
