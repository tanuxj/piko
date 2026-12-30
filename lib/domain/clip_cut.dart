import 'project.dart';

/// A source-millisecond boundary with enough audible footage on either side.
class ClipCut {
  const ClipCut(this.sourceMs, this.leftUs);
  final int sourceMs, leftUs;

  static ClipCut? at(PikoProject project, TimelineClip clip, int timelineMs) {
    final index = project.clips.indexOf(clip);
    if (index < 0) return null;
    final offsetUs = timelineMs * 1000 - project.timeline.startsUs[index];
    if (offsetUs < 100000 || offsetUs > clip.durationUs - 100000) return null;
    final source = clip.sourceInMs + clip.sourceOffsetMsAt(offsetUs);
    final left = clip.timelineUsFor((source - clip.sourceInMs) * 1000);
    // A fixed speed is the same everywhere in the clip; a curve is not, so the right side is what is left.
    final right = clip.speedCurve == null
        ? clip.speed.timelineUs((clip.sourceOutMs - source) * 1000)
        : clip.durationUs - left;
    final incoming = project.timeline.overlapsMs[index] * 1000;
    final outgoing = index + 1 < project.clips.length
        ? project.timeline.overlapsMs[index + 1] * 1000
        : 0;
    if (offsetUs < incoming ||
        offsetUs > clip.durationUs - outgoing ||
        left < 100000 ||
        right < 100000 ||
        left < incoming ||
        left > clip.durationUs - outgoing) {
      return null;
    }
    return ClipCut(source, left);
  }
}
