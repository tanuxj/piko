import 'project.dart';

/// A clip's new source range.
typedef SourceRange2 = ({int inMs, int outMs});

/// Slip, roll and slide edits on the main track. Each keeps the timeline length of the edited clips unchanged,
/// which is what separates them from a plain trim.
///
/// All three work in *source* milliseconds on clips with the same playback speed, so a shift of N source ms is
/// the same number of timeline ms on both sides of a cut.
class ClipRetime {
  const ClipRetime._();

  /// Shortest piece an edit may leave behind.
  static const minPieceMs = 300;

  static bool _isVideo(MediaAsset a) => a.kind == MediaKind.video;

  /// Slip: the clip keeps its place and length, but shows different footage. Returns null when nothing can move.
  static SourceRange2? slip(TimelineClip clip, MediaAsset asset, int delta) {
    if (!_isVideo(asset) || clip.speedCurve != null) return null;
    final (lo, hi) = slipBounds(clip, asset);
    final d = delta.clamp(lo, hi);
    if (d == 0 && delta != 0) return null;
    return (inMs: clip.sourceInMs + d, outMs: clip.sourceOutMs + d);
  }

  /// Smallest and largest slip (negative = show earlier footage).
  static (int, int) slipBounds(TimelineClip clip, MediaAsset asset) {
    // A curve is tied to the footage, so moving the window would change the clip's length.
    if (clip.speedCurve != null) return (0, 0);
    final total = asset.durationMs;
    return (-clip.sourceInMs, (total - clip.sourceOutMs).clamp(0, total));
  }

  /// Roll and slide trade source time one for one, which only holds at a fixed, equal speed.
  static bool _sameSpeed(TimelineClip a, TimelineClip b) =>
      a.speedCurve == null &&
      b.speedCurve == null &&
      a.speed.multiplier == b.speed.multiplier;

  /// Roll: the cut between [left] and [right] moves. [left] gains what [right] loses.
  /// Positive [delta] moves the cut later in time. Returns null when the clips cannot be rolled.
  static ({SourceRange2 left, SourceRange2 right})? roll(
    TimelineClip left,
    TimelineClip right,
    MediaAsset leftAsset,
    MediaAsset rightAsset,
    int delta, {
    int leftMin = minPieceMs,
    int rightMin = minPieceMs,
  }) {
    final bounds = rollBounds(
      left,
      right,
      leftAsset,
      rightAsset,
      leftMin: leftMin,
      rightMin: rightMin,
    );
    if (bounds == null) return null;
    final d = delta.clamp(bounds.$1, bounds.$2);
    return (
      left: (inMs: left.sourceInMs, outMs: left.sourceOutMs + d),
      right: (inMs: right.sourceInMs + d, outMs: right.sourceOutMs),
    );
  }

  /// Range of legal roll deltas, or null when rolling is not possible for this pair.
  ///
  /// [leftMin] and [rightMin] are the shortest each side may become. Callers raise them to cover the transitions
  /// on that clip, because a transition cannot be longer than the clip it sits on without changing the timeline.
  static (int, int)? rollBounds(
    TimelineClip left,
    TimelineClip right,
    MediaAsset leftAsset,
    MediaAsset rightAsset, {
    int leftMin = minPieceMs,
    int rightMin = minPieceMs,
  }) {
    if (!_isVideo(leftAsset) ||
        !_isVideo(rightAsset) ||
        !_sameSpeed(left, right)) {
      return null;
    }
    // left.out + d within [left.in + min, asset end]; right.in + d within [0, right.out - min].
    final lo = [
      left.sourceInMs + leftMin - left.sourceOutMs,
      -right.sourceInMs,
    ].reduce((a, b) => a > b ? a : b);
    final hi = [
      leftAsset.durationMs - left.sourceOutMs,
      right.sourceOutMs - rightMin - right.sourceInMs,
    ].reduce((a, b) => a < b ? a : b);
    return lo > hi ? null : (lo, hi);
  }

  /// Slide: [clip] moves later (positive) or earlier, and its neighbours give up or take the time.
  /// The clip keeps its own footage and length. Either neighbour may be missing only if the clip is first or last,
  /// in which case there is nothing to slide against and null is returned.
  static ({SourceRange2 previous, SourceRange2 next})? slide(
    TimelineClip previous,
    TimelineClip next,
    MediaAsset previousAsset,
    MediaAsset nextAsset,
    int delta, {
    int previousMin = minPieceMs,
    int nextMin = minPieceMs,
  }) {
    final bounds = slideBounds(
      previous,
      next,
      previousAsset,
      nextAsset,
      previousMin: previousMin,
      nextMin: nextMin,
    );
    if (bounds == null) return null;
    final d = delta.clamp(bounds.$1, bounds.$2);
    return (
      previous: (inMs: previous.sourceInMs, outMs: previous.sourceOutMs + d),
      next: (inMs: next.sourceInMs + d, outMs: next.sourceOutMs),
    );
  }

  /// The legal range is the same as rolling both cuts together by one delta.
  static (int, int)? slideBounds(
    TimelineClip previous,
    TimelineClip next,
    MediaAsset previousAsset,
    MediaAsset nextAsset, {
    int previousMin = minPieceMs,
    int nextMin = minPieceMs,
  }) {
    if (!_isVideo(previousAsset) ||
        !_isVideo(nextAsset) ||
        !_sameSpeed(previous, next)) {
      return null;
    }
    return rollBounds(
      previous,
      next,
      previousAsset,
      nextAsset,
      leftMin: previousMin,
      rightMin: nextMin,
    );
  }
}
