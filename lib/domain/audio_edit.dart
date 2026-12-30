import 'dart:math';

import 'project.dart';

enum AudioDrag { move, start, end }

class AudioSnap {
  const AudioSnap(this.positionMs, this.label);
  final int positionMs;
  final String label;
}

class AudioEditDraft {
  const AudioEditDraft(this.clip, [this.snap]);
  final AudioClip clip;
  final AudioSnap? snap;
}

/// Derive every drag update from its original placement, never a snapped draft.
AudioEditDraft editAudio({
  required PikoProject project,
  required AudioClip clip,
  required bool voice,
  required AudioDrag drag,
  required double deltaMs,
  required int playheadMs,
  bool snapping = true,
  double toleranceMs = 0,
}) {
  if (!deltaMs.isFinite || !toleranceMs.isFinite || toleranceMs < 0) {
    throw ArgumentError('Invalid audio gesture.');
  }
  final visible = clip.audibleDurationMs(project.durationMs);
  if (visible <= 0) return AudioEditDraft(clip);
  final minimum = min(100, visible);
  final asset = project.soundAsset(clip);
  final anchor = switch (drag) {
    AudioDrag.move || AudioDrag.start => clip.startMs,
    AudioDrag.end => clip.startMs + visible,
  };
  final lower = switch (drag) {
    AudioDrag.move => 0,
    AudioDrag.start => max(0, clip.startMs - clip.sourceInMs),
    AudioDrag.end => clip.startMs + minimum,
  };
  final upper = switch (drag) {
    AudioDrag.move => max(0, project.durationMs - minimum),
    AudioDrag.start => clip.startMs + visible - minimum,
    AudioDrag.end => min(
      project.durationMs,
      clip.startMs + asset.durationMs - clip.sourceInMs,
    ),
  };
  var target = (anchor + deltaMs).round().clamp(lower, upper);
  AudioSnap? snapped;
  if (snapping && deltaMs != 0) {
    final points = <AudioSnap>[
      AudioSnap(playheadMs, 'playhead'),
      const AudioSnap(0, 'start'),
      AudioSnap(project.durationMs, 'video end'),
      for (final lane in [false, true])
        for (final other in project.sounds(lane))
          if ((lane != voice || other.id != clip.id) &&
              other.audibleDurationMs(project.durationMs) > 0) ...[
            AudioSnap(other.startMs, 'clip edge'),
            AudioSnap(
              other.startMs + other.audibleDurationMs(project.durationMs),
              'clip edge',
            ),
          ],
      for (var i = 0; i < project.clips.length; i++) ...[
        AudioSnap(project.timeline.startsMs[i], 'video edge'),
        AudioSnap(
          project.timeline.startsMs[i] + project.clips[i].durationMs,
          'video edge',
        ),
      ],
    ];
    var nearest = toleranceMs + 0.00001;
    int? alignment;
    for (final point in points) {
      for (final offset in [0, if (drag == AudioDrag.move) clip.durationMs]) {
        final candidate = point.positionMs - offset;
        final distance = (candidate - target).abs().toDouble();
        if (candidate >= lower &&
            candidate <= upper &&
            distance <= toleranceMs &&
            distance < nearest) {
          nearest = distance;
          snapped = point;
          alignment = candidate;
        }
      }
    }
    if (alignment != null) target = alignment;
  }
  if (target == anchor) return AudioEditDraft(clip, snapped);
  return AudioEditDraft(switch (drag) {
    AudioDrag.move => clip.copyWith(startMs: target),
    AudioDrag.start => clip.copyWith(
      startMs: target,
      sourceInMs: clip.sourceInMs + target - clip.startMs,
    ),
    AudioDrag.end => clip.copyWith(
      sourceOutMs: clip.sourceInMs + target - clip.startMs,
    ),
  }, snapped);
}

String audioEditTime(int ms) =>
    '${formatTime(ms)}.${(ms % 1000).toString().padLeft(3, '0')}';
