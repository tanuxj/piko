import 'clip_cut.dart';
import 'project.dart';

class FreezeFrame {
  static const minDurationMs = 100;
  static const maxDurationMs = MediaAsset.maxImageDurationMs;
  static const defaultDurationMs = 2000;

  static ClipCut? cutAt(
    PikoProject project,
    TimelineClip clip,
    int timelineMs,
  ) => project.assetFor(clip).kind == MediaKind.video
      ? ClipCut.at(project, clip, timelineMs)
      : null;

  static void validateDuration(int durationMs, [int maximum = maxDurationMs]) {
    if (durationMs < minDurationMs ||
        durationMs > maximum ||
        durationMs > maxDurationMs) {
      throw ArgumentError(
        'Choose a freeze duration from 0.1 to ${maximum / 1000} seconds.',
      );
    }
  }

  static TimelineClip heldClip(
    TimelineClip source,
    ClipCut cut,
    MediaAsset frame,
    int durationMs,
  ) {
    validateDuration(durationMs);
    final pose = source.transform.poseAt(cut.sourceMs);
    final title = source.title;
    final visibleTitle =
        title != null &&
        cut.sourceMs >= title.sourceInMs &&
        cut.sourceMs < title.sourceOutMs;
    return TimelineClip(
      id: newId(),
      assetId: frame.id,
      sourceInMs: 0,
      sourceOutMs: durationMs,
      transform: source.transform.copyWith(
        zoom: pose.zoom,
        x: pose.x,
        y: pose.y,
        removeMotion: true,
      ),
      color: source.color,
      title: visibleTitle
          ? title.copyWith(sourceInMs: 0, sourceOutMs: frame.durationMs)
          : null,
    );
  }
}
