import 'dart:math';

import 'project.dart';

/// A music clip made from a video clip's own sound (Extract audio) that stays with that clip: [clipId] is the
/// clip, [assetId] the footage it showed then. The link is active while the clip exists, still shows that
/// footage and plays at normal speed; otherwise it rests, and the sound stays where it is.
class AudioLink {
  const AudioLink(this.clipId, this.assetId);
  final String clipId, assetId;

  Map<String, Object?> toJson() => {'clip': clipId, 'asset': assetId};

  static AudioLink? fromJson(Object? json) {
    if (json is! Map) return null;
    final clip = json['clip'], asset = json['asset'];
    if (clip is! String || asset is! String || clip.isEmpty || asset.isEmpty) {
      return null;
    }
    return AudioLink(clip, asset);
  }

  @override
  bool operator ==(Object other) =>
      other is AudioLink && other.clipId == clipId && other.assetId == assetId;

  @override
  int get hashCode => Object.hash(clipId, assetId);
}

/// Where the linked [sound] belongs in [p]: its clip's used footage, starting where the clip starts. Null
/// when the link rests (no link, the clip is gone, shows other footage or plays at another speed) or
/// when none of the sound would be left.
({int sourceInMs, int sourceOutMs, int startMs})? linkedPlacement(
  PikoProject p,
  AudioClip sound,
) {
  final link = sound.link;
  if (link == null) return null;
  final clip = p.clips.where((c) => c.id == link.clipId).firstOrNull;
  if (clip == null || clip.assetId != link.assetId || clip.retimed) {
    return null;
  }
  final audio = p.assets.where((a) => a.id == sound.assetId).firstOrNull;
  if (audio == null) return null;
  final out = min(clip.sourceOutMs, audio.durationMs);
  if (out - clip.sourceInMs < 1) return null;
  return (
    sourceInMs: clip.sourceInMs,
    sourceOutMs: out,
    startMs: p.startOf(clip.id),
  );
}

/// Ids of main-track clips that have an active linked sound in [p].
Set<String> clipsWithLinkedSound(PikoProject p) => {
  for (final s in p.audioClips)
    if (linkedPlacement(p, s) != null) s.link!.clipId,
};

/// [next] (the project after an edit of [before]) with linked sounds kept with their clips:
/// - a new clip that is a piece of a linked clip (same footage, inside its old range: a split, a freeze,
///   a duplicate) gets its own linked copy of the sound;
/// - every active linked sound takes its clip's footage and place, moving to a free music row when its
///   own row is taken there.
PikoProject followLinks(PikoProject before, PikoProject next) {
  if (!next.audioClips.any((s) => s.link != null)) return next;
  final sounds = [...next.audioClips];
  final oldIds = {for (final c in before.clips) c.id};
  final newClips = [
    for (final c in next.clips)
      if (!oldIds.contains(c.id) && !c.retimed) c,
  ];
  if (newClips.isNotEmpty) {
    final linked = {
      for (final s in sounds)
        if (s.link != null) s.link!.clipId,
    };
    for (final s in [...sounds]) {
      if (linkedPlacement(before, s) == null) continue;
      final link = s.link!;
      final old = before.clips.firstWhere((c) => c.id == link.clipId);
      for (final piece in newClips) {
        if (piece.assetId != link.assetId ||
            piece.sourceInMs < old.sourceInMs ||
            piece.sourceOutMs > old.sourceOutMs ||
            !linked.add(piece.id)) {
          continue;
        }
        sounds.add(
          s.copyWith(id: newId(), link: AudioLink(piece.id, link.assetId)),
        );
      }
    }
  }
  var changed = sounds.length != next.audioClips.length;
  final withPieces = changed ? next.copyWith(audioClips: sounds) : next;
  // First every linked sound takes its clip's footage and place, then each one that moved checks its
  // row against where everything else ended up, so the two halves of a split share a row.
  final moved = <int>[];
  for (var i = 0; i < sounds.length; i++) {
    final s = sounds[i];
    final want = linkedPlacement(withPieces, s);
    if (want == null) continue;
    if (s.sourceInMs == want.sourceInMs &&
        s.sourceOutMs == want.sourceOutMs &&
        s.startMs == want.startMs &&
        !_isNewPiece(next, s)) {
      continue;
    }
    sounds[i] = s.copyWith(
      sourceInMs: want.sourceInMs,
      sourceOutMs: want.sourceOutMs,
      startMs: want.startMs,
    );
    moved.add(i);
    changed = true;
  }
  for (final i in moved) {
    final s = sounds[i];
    bool clashes(AudioClip o) =>
        o.id != s.id &&
        o.track == s.track &&
        o.startMs < s.endMs &&
        s.startMs < o.endMs;
    if (!sounds.any(clashes)) continue;
    final slot = placeOnTracks(
      spansPerTrack: [
        for (var t = 0; t < maxSoundTracks; t++)
          // Another locked row is full; the sound may stay on its own, locked or not.
          if (t != s.track &&
              next.lockedTracks.contains(TrackLock.sound(false, t)))
            const [(0, 1 << 40)]
          else
            [
              for (final o in sounds)
                if (o.track == t && o.id != s.id) (o.startMs, o.endMs),
            ],
      ],
      limit: maxSoundTracks,
      desired: s.startMs,
      durationMs: s.endMs - s.startMs,
      maxStart: 1 << 40,
      preferTrack: s.track,
    );
    if (slot != null && slot.start == s.startMs) {
      sounds[i] = s.copyWith(track: slot.track);
    }
  }
  return changed ? next.copyWith(audioClips: sounds) : next;
}

/// Whether [s] is a linked copy made by this pass (not yet in [next]).
bool _isNewPiece(PikoProject next, AudioClip s) =>
    !next.audioClips.any((o) => o.id == s.id);
