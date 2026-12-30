import 'project.dart';

/// Finding media files that have gone missing and checking a replacement before the project adopts it.
class MediaRelink {
  const MediaRelink._();

  /// Assets the project actually uses whose file is no longer there. [exists] tests one path.
  static List<MediaAsset> missing(
    PikoProject project,
    bool Function(String path) exists,
  ) => [
    for (final a in project.assets)
      if (project.usedAssetIds.contains(a.id) && !exists(a.path)) a,
  ];

  /// The longest source time any clip, sound or overlay takes from [assetId]; a replacement must cover this.
  static int requiredDurationMs(PikoProject project, String assetId) {
    var need = 0;
    for (final c in project.clips) {
      if (c.assetId == assetId && c.sourceOutMs > need) need = c.sourceOutMs;
    }
    for (final s in [...project.audioClips, ...project.voiceClips]) {
      if (s.assetId == assetId && s.sourceOutMs > need) need = s.sourceOutMs;
    }
    for (final o in project.overlays) {
      if (o.assetId == assetId && o.sourceOutMs > need) need = o.sourceOutMs;
    }
    return need;
  }

  /// Why [candidate] cannot stand in for [old], or null when it can.
  static String? problem(MediaAsset old, MediaAsset candidate, int requiredMs) {
    if (candidate.kind != old.kind) {
      return 'That is ${_kind(candidate.kind)}, but this clip needs ${_kind(old.kind)}.';
    }
    // Stills have no real length; the project decides how long they hold.
    if (old.kind != MediaKind.image && candidate.durationMs + 50 < requiredMs) {
      return 'That file is only ${_s(candidate.durationMs)} long. The project uses ${_s(requiredMs)} of it.';
    }
    return null;
  }

  /// A softer notice: the picture shape differs, so crops and framing may look different.
  static String? warning(MediaAsset old, MediaAsset candidate) {
    if (old.kind == MediaKind.audio ||
        old.width <= 0 ||
        old.height <= 0 ||
        candidate.height <= 0) {
      return null;
    }
    final a = old.width / old.height, b = candidate.width / candidate.height;
    return (a - b).abs() / a > .03
        ? 'The picture shape is different, so crops and framing may need a second look.'
        : null;
  }

  /// The old asset's identity with the replacement's file and metadata, so every clip keeps pointing at it.
  static MediaAsset adopt(MediaAsset old, MediaAsset candidate) => MediaAsset(
    id: old.id,
    name: candidate.name,
    path: candidate.path,
    durationMs: old.kind == MediaKind.image
        ? old.durationMs
        : candidate.durationMs,
    width: candidate.width,
    height: candidate.height,
    thumbnailPath: candidate.thumbnailPath,
    kind: old.kind,
  );

  static String _kind(MediaKind k) => switch (k) {
    MediaKind.video => 'a video',
    MediaKind.audio => 'an audio file',
    MediaKind.image => 'a picture',
  };

  static String _s(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';
}
