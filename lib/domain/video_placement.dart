import 'dart:math';

import 'project.dart';

/// A free placement keeps other clips at their time unless a collision pushes
/// them later. It never closes the space left behind by the moved clip.
class VideoPlacement {
  VideoPlacement._(this.clips, this.transitions, this.startMs, this.changed);
  final List<TimelineClip> clips;
  final List<VideoTransition> transitions;
  final int startMs;
  final bool changed;

  static VideoPlacement move(PikoProject project, String id, int desiredMs) {
    final index = project.clips.indexWhere((c) => c.id == id);
    if (index < 0) {
      return VideoPlacement._(project.clips, project.transitions, 0, false);
    }
    final wanted = desiredMs.clamp(0, TimelineClip.maxGapMs);
    if (wanted == project.timeline.startsMs[index]) {
      return VideoPlacement._(
        project.clips,
        project.transitions,
        wanted,
        false,
      );
    }
    final entries =
        [
          for (var i = 0; i < project.clips.length; i++)
            (
              clip: project.clips[i],
              startUs: i == index
                  ? wanted * 1000
                  : project.timeline.startsUs[i],
            ),
        ]..sort((a, b) {
          final time = a.startUs.compareTo(b.startUs);
          if (time != 0) return time;
          if (a.clip.id == id) return -1;
          if (b.clip.id == id) return 1;
          return 0;
        });
    final clips = <TimelineClip>[];
    final transitions = <VideoTransition>[];
    var endUs = 0;
    var movedStart = wanted;
    for (final entry in entries) {
      VideoTransition? join;
      var overlapUs = 0;
      if (clips.isNotEmpty && entry.clip.id != id && clips.last.id != id) {
        final oldIndex = project.clips.indexWhere((c) => c.id == entry.clip.id);
        final candidate = project.transitionAfter(clips.last.id);
        if (candidate?.toClipId == entry.clip.id) {
          overlapUs = project.timeline.overlapsMs[oldIndex] * 1000;
          join = candidate?.copyWith(durationMs: overlapUs ~/ 1000);
        }
      }
      final start = max(entry.startUs, endUs - overlapUs);
      final gap = ((start - endUs + overlapUs) / 1000).ceil();
      // Once a real space separates the clips, it is no longer a join.
      if (gap > 0) {
        overlapUs = 0;
        join = null;
      }
      final actualGap = ((start - endUs + overlapUs) / 1000).ceil();
      final actualStart = endUs + actualGap * 1000 - overlapUs;
      clips.add(entry.clip.copyWith(gapBeforeMs: actualGap));
      if (join != null && join.durationMs > 0) transitions.add(join);
      if (entry.clip.id == id) movedStart = (actualStart + 500) ~/ 1000;
      endUs = actualStart + entry.clip.durationUs;
    }
    final changed =
        clips.indexed.any(
          (e) =>
              e.$2.id != project.clips[e.$1].id ||
              e.$2.gapBeforeMs != project.clips[e.$1].gapBeforeMs,
        ) ||
        transitions.length != project.transitions.length;
    return VideoPlacement._(clips, transitions, movedStart, changed);
  }
}
