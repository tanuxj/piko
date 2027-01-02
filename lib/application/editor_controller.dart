import 'dart:convert';
import 'dart:io';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart';

import '../data/project_repository.dart';
import '../domain/clip_retime.dart';
import '../domain/relink.dart';
import '../domain/project.dart';
import '../domain/look_preset.dart';
import '../domain/clip_cut.dart';
import '../domain/video_placement.dart';
import '../domain/freeze_frame.dart';
import '../domain/silence.dart';
import '../domain/transcript.dart';
import 'auto_captions.dart';
import '../domain/beats.dart';
import '../ai/edit_plan.dart';

class EditorController extends ChangeNotifier {
  EditorController(this.project, this.repository) {
    selectedId = project.clips.firstOrNull?.id;
  }

  PikoProject project;
  final ProjectRepository repository;
  String? selectedId;
  final List<PikoProject> _undo = [];
  final List<PikoProject> _redo = [];
  Future<void> _pending = Future.value();
  Object? saveError;
  bool saving = false;
  bool _disposed = false;
  int _revision = 0;

  /// Why the last refused edit was refused (a locked row), and how many edits have been refused, so
  /// the screen can say so once per refusal.
  String? refusal;
  int refusals = 0;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  TimelineClip? get selected =>
      project.clips.where((clip) => clip.id == selectedId).firstOrNull;

  void select(String id) {
    if (!project.clips.any((clip) => clip.id == id)) return;
    selectedId = id;
    notifyListeners();
  }

  void _persist() {
    final revision = ++_revision;
    saving = true;
    saveError = null;
    _pending = repository
        .save(project)
        .then(
          (_) {
            if (!_disposed && revision == _revision) {
              saving = false;
              notifyListeners();
            }
          },
          onError: (Object error) {
            if (!_disposed && revision == _revision) {
              saving = false;
              saveError = error;
              notifyListeners();
            }
          },
        );
  }

  Future<void> flush() async {
    await _pending;
    if (saveError != null) throw saveError!;
  }

  void retrySave() {
    _persist();
    notifyListeners();
  }

  // --- Editing transactions -------------------------------------------------
  // A tool panel opens a transaction, drags sliders freely (each change
  // updates [project] so the preview follows), then either commits ONE undo
  // step or restores the project exactly as it was.
  PikoProject? _txBase;
  bool get inTransaction => _txBase != null;

  /// True when the open transaction already differs from where it began.
  bool get transactionDirty => _txBase != null && !identical(_txBase, project);

  void beginTransaction() {
    _txBase ??= project;
  }

  /// Keeps the changes as a single undo step. Returns false if nothing changed.
  bool commitTransaction() {
    final base = _txBase;
    if (base == null) return false;
    _txBase = null;
    if (identical(base, project)) return false;
    _undo.add(base);
    if (_undo.length > 50) _undo.removeAt(0);
    _redo.clear();
    _persist();
    notifyListeners();
    return true;
  }

  /// Puts the project back to what it was when the transaction began.
  void cancelTransaction() {
    final base = _txBase;
    if (base == null) return;
    _txBase = null;
    if (identical(base, project)) return;
    project = base;
    _repairSelection();
    notifyListeners();
  }

  void _commit(PikoProject next) {
    // A locked row refuses the edit. Linked sounds follow afterwards, even on a locked row: they are
    // part of their clip.
    final check = TrackLock.check(project, next);
    final locked = check.refused;
    if (locked != null) {
      final label = TrackLock.label(project, locked);
      refusal =
          '$label is locked. Tap $label at the left of the timeline to unlock it.';
      refusals++;
      notifyListeners();
      return;
    }
    if (!identical(check.locks, next.lockedTracks)) {
      next = next.copyWith(lockedTracks: check.locks);
    }
    next = followLinks(project, next);
    final kept = TrackLock.prune(next, next.lockedTracks);
    if (!identical(kept, next.lockedTracks)) {
      next = next.copyWith(lockedTracks: kept);
    }
    if (_txBase != null) {
      project = next;
      _repairSelection();
      notifyListeners();
      return;
    }
    _undo.add(project);
    if (_undo.length > 50) _undo.removeAt(0);
    _redo.clear();
    project = next;
    _repairSelection();
    _persist();
    notifyListeners();
  }

  void _repairSelection() {
    if (!project.clips.any((clip) => clip.id == selectedId)) {
      selectedId = project.clips.firstOrNull?.id;
    }
  }

  /// How long a photo is shown when first added.
  static const photoDefaultMs = 4000;

  void addAssets(List<MediaAsset> assets) {
    if (assets.isEmpty) return;
    final clips = assets
        .map(
          (asset) => TimelineClip(
            id: newId(),
            assetId: asset.id,
            sourceInMs: 0,
            sourceOutMs: asset.kind == MediaKind.image
                ? min(asset.durationMs, photoDefaultMs)
                : asset.durationMs,
          ),
        )
        .toList();
    selectedId = clips.first.id;
    _commit(
      project.copyWith(
        assets: [...project.assets, ...assets],
        clips: [...project.clips, ...clips],
      ),
    );
  }

  // --- Video overlay tracks (V2, V3, ...) -------------------------------------

  List<TrackSpan> _overlaySpans(int track, {String? except}) => [
    for (final o in project.overlays)
      if (o.track == track && o.id != except) (o.startMs, o.endMs),
  ];

  /// Spans per layer track. A locked track counts as full, so nothing new lands on it.
  List<List<TrackSpan>> _overlaySpansByTrack({String? except}) => [
    for (var t = 0; t < maxOverlayTracks; t++)
      project.lockedTracks.contains(TrackLock.overlay(t))
          ? const [(0, 1 << 40)]
          : _overlaySpans(t, except: except),
  ];

  /// Closes gaps in the track numbers so no empty row is left behind.
  List<VideoOverlay> _compactOverlays(List<VideoOverlay> layers) {
    final tracks = compactTracks([for (final o in layers) o.track]);
    return [
      for (var i = 0; i < layers.length; i++)
        layers[i].track == tracks[i]
            ? layers[i]
            : layers[i].copyWith(track: tracks[i]),
    ];
  }

  /// Adds [asset] as a video layer on the first track with room at [startMs].
  VideoOverlay addOverlay(MediaAsset asset, int startMs, {int? track}) {
    if (asset.kind == MediaKind.audio) {
      throw ArgumentError('Choose a video or a picture.');
    }
    if (project.assets.any((a) => a.id == asset.id)) {
      throw ArgumentError('Asset identity already exists.');
    }
    // A picture is shown for a few seconds by default; its length can be changed afterwards.
    final shown = asset.kind == MediaKind.image
        ? min(asset.durationMs, photoDefaultMs)
        : asset.durationMs;
    if (project.overlays.length >= maxOverlays) {
      throw ArgumentError(
        'This project already has $maxOverlays video layers.',
      );
    }
    final aspect = project.frame.width / project.frame.height;
    final sourceAspect = asset.width / asset.height;
    final maximum = VideoOverlay.maxWidth(aspect, sourceAspect);
    final width = maximum < .35 ? maximum * .45 : .35;
    final at = startMs.clamp(
      0,
      project.durationMs > 0 ? project.durationMs - 1 : 0,
    );
    final slot = placeOnTracks(
      spansPerTrack: _overlaySpansByTrack(),
      limit: maxOverlayTracks,
      desired: at,
      durationMs: shown,
      maxStart: project.durationMs > 0 ? project.durationMs - 1 : 0,
      preferTrack: track ?? 0,
    );
    if (slot == null) {
      throw ArgumentError(
        'Every video track is busy there. Move the playhead to a free spot or remove a layer.',
      );
    }
    final layer = VideoOverlay(
      id: newId(),
      track: slot.track,
      assetId: asset.id,
      sourceInMs: 0,
      sourceOutMs: shown,
      width: width,
      x: 1 - width - .04,
      y: 1 - width * aspect / sourceAspect - .04,
      startMs: slot.start,
    ).fit(aspect, sourceAspect);
    _commit(
      project.copyWith(
        assets: [...project.assets, asset],
        overlays: _compactOverlays([...project.overlays, layer]),
      ),
    );
    return project.overlayById(layer.id)!;
  }

  /// Changes a layer's look, trim or timing. A change that would make it
  /// overlap another layer on its track is ignored.
  bool updateOverlay(VideoOverlay overlay) {
    final current = project.overlayById(overlay.id);
    if (current == null || current.assetId != overlay.assetId) return false;
    if (current == overlay) return true;
    final clash = _overlaySpans(
      overlay.track,
      except: overlay.id,
    ).any((s) => overlay.startMs < s.$2 && overlay.endMs > s.$1);
    if (clash) return false;
    _commit(
      project.copyWith(
        overlays: _compactOverlays([
          for (final o in project.overlays) o.id == overlay.id ? overlay : o,
        ]),
      ),
    );
    return true;
  }

  void removeOverlay([String? id]) {
    final target = id ?? project.overlay?.id;
    if (target == null || project.overlayById(target) == null) return;
    _commit(
      project.copyWith(
        overlays: _compactOverlays([
          for (final o in project.overlays)
            if (o.id != target) o,
        ]),
      ),
    );
  }

  /// Moves a layer to [startMs] on [track]. If something is in the way it lands
  /// in the nearest free spot of that track; false when the track has no room.
  bool moveOverlay(String id, {int? startMs, int? track}) {
    final layer = project.overlayById(id);
    if (layer == null) return false;
    final target = (track ?? layer.track).clamp(0, maxOverlayTracks - 1);
    final start = freeStart(
      others: _overlaySpans(target, except: id),
      desired: startMs ?? layer.startMs,
      durationMs: layer.durationMs,
      maxStart: project.durationMs > 0 ? project.durationMs - 1 : 0,
    );
    if (start == null) return false;
    if (start == layer.startMs && target == layer.track) return true;
    final next = _compactOverlays([
      for (final o in project.overlays)
        o.id == id ? o.copyWith(startMs: start, track: target) : o,
    ]);
    // Dropping on a new track that the move itself empties changes nothing.
    if (listEquals(next, project.overlays)) return true;
    _commit(project.copyWith(overlays: next));
    return true;
  }

  /// Lifts a main-track clip onto overlay [track] (0 = V2) at [startMs]. The
  /// space it leaves on V1 is kept so everything else stays where it is.
  /// Returns an error message, or null when it worked. Grade, effects and
  /// keyframes belong to V1 clips and are not carried to a layer.
  /// Id of the layer made by the last [liftClipToOverlay].
  String? liftedOverlayId;

  String? liftClipToOverlay(String clipId, int startMs, int track) {
    final index = project.clips.indexWhere((c) => c.id == clipId);
    if (index < 0) return 'That clip is no longer on the timeline.';
    final clip = project.clips[index];
    final asset = project.assetFor(clip);
    if (asset.kind != MediaKind.video) return 'Only videos can become layers.';
    if (clip.retimed) {
      return 'Set this clip back to normal speed before moving it to a layer.';
    }
    if (project.clips.length < 2) {
      return 'Keep at least one clip on the main track.';
    }
    if (project.overlays.length >= maxOverlays) {
      return 'This project already has $maxOverlays video layers.';
    }
    final starts = project.timeline.startsMs;
    final clips = [...project.clips]..removeAt(index);
    if (index < clips.length) {
      final prevEnd = index == 0
          ? 0
          : starts[index - 1] + project.clips[index - 1].durationMs;
      clips[index] = clips[index].copyWith(
        gapBeforeMs: max(0, starts[index + 1] - prevEnd),
      );
    }
    final rest = project.copyWith(
      clips: clips,
      transitions: [
        for (final t in project.transitions)
          if (t.fromClipId != clipId && t.toClipId != clipId) t,
      ],
    );
    final target = track.clamp(0, maxOverlayTracks - 1);
    final at = freeStart(
      others: _overlaySpans(target),
      desired: startMs,
      durationMs: clip.durationMs,
      maxStart: rest.durationMs > 0 ? rest.durationMs - 1 : 0,
    );
    if (at == null) return 'There is no room for it on that track.';
    final aspect = project.frame.width / project.frame.height;
    final sourceAspect = asset.width / asset.height;
    final width = VideoOverlay.maxWidth(aspect, sourceAspect);
    final layer = VideoOverlay(
      id: newId(),
      track: target,
      assetId: asset.id,
      sourceInMs: clip.sourceInMs,
      sourceOutMs: clip.sourceOutMs,
      startMs: at,
      width: width,
      x: (1 - width) / 2,
      y: (1 - width * aspect / sourceAspect) / 2,
      volume: 1,
      mask: clip.mask,
      key: clip.key,
      blur: clip.transform.blur,
    ).fit(aspect, sourceAspect);
    selectedId = clips[min(index, clips.length - 1)].id;
    liftedOverlayId = layer.id;
    _commit(
      rest.copyWith(overlays: _compactOverlays([...project.overlays, layer])),
    );
    return null;
  }

  /// Drops a layer onto the main track at [startMs]; clips in the way are
  /// pushed along. Returns an error message, or null when it worked.
  String? dropOverlayToMain(String overlayId, int startMs) {
    final layer = project.overlayById(overlayId);
    if (layer == null) return 'That layer is no longer on the timeline.';
    final clip = TimelineClip(
      id: newId(),
      assetId: layer.assetId,
      sourceInMs: layer.sourceInMs,
      sourceOutMs: layer.sourceOutMs,
      mask: layer.mask,
      key: layer.key,
      transform: ClipTransform(blur: layer.blur),
    );
    final staged = project.copyWith(
      clips: [...project.clips, clip],
      overlays: _compactOverlays([
        for (final o in project.overlays)
          if (o.id != overlayId) o,
      ]),
    );
    final placement = VideoPlacement.move(staged, clip.id, startMs);
    selectedId = clip.id;
    _commit(
      staged.copyWith(
        clips: placement.clips,
        transitions: placement.transitions,
      ),
    );
    return null;
  }

  /// Cuts a layer in two at [positionMs]; the new right-hand half is returned.
  VideoOverlay? splitOverlay(String id, int positionMs) {
    final layer = project.overlayById(id);
    if (layer == null) return null;
    final offset = positionMs - layer.startMs;
    if (offset < 100 || offset > layer.durationMs - 100) return null;
    final anim = layer.animation;
    final left = layer.copyWith(
      sourceOutMs: layer.sourceInMs + offset,
      animation: anim.copyWith(exit: OverlayEffect.none),
    );
    final right = layer.copyWith(
      id: newId(),
      startMs: positionMs,
      sourceInMs: layer.sourceInMs + offset,
      animation: anim.copyWith(enter: OverlayEffect.none),
    );
    _commit(
      project.copyWith(
        overlays: [
          for (final o in project.overlays)
            if (o.id != id) o else ...[left, right],
        ],
      ),
    );
    return right;
  }

  /// Puts a copy straight after the layer, on the same track if it fits.
  VideoOverlay? duplicateOverlay(String id) {
    final layer = project.overlayById(id);
    if (layer == null || project.overlays.length >= maxOverlays) return null;
    final slot = placeOnTracks(
      spansPerTrack: _overlaySpansByTrack(),
      limit: maxOverlayTracks,
      desired: layer.endMs,
      durationMs: layer.durationMs,
      maxStart: project.durationMs > 0 ? project.durationMs - 1 : 0,
      preferTrack: layer.track,
    );
    if (slot == null) return null;
    final copy = layer.copyWith(
      id: newId(),
      startMs: slot.start,
      track: slot.track,
    );
    _commit(
      project.copyWith(overlays: _compactOverlays([...project.overlays, copy])),
    );
    return project.overlayById(copy.id);
  }

  /// Swaps the video or picture of a layer, keeping its place, size and
  /// animation. A video plays from its start for as long as it fits; a
  /// picture keeps the layer's current length.
  bool replaceOverlayAsset(String id, MediaAsset asset) {
    final layer = project.overlayById(id);
    if (layer == null || asset.kind == MediaKind.audio) return false;
    if (project.assets.any((a) => a.id == asset.id)) return false;
    final aspect = project.frame.width / project.frame.height;
    final sourceAspect = asset.width / asset.height;
    final room = _overlaySpans(layer.track, except: id)
        .where((s) => s.$1 >= layer.startMs)
        .fold<int?>(null, (m, s) => m == null ? s.$1 : min(m, s.$1));
    final wanted = asset.kind == MediaKind.image
        ? min(layer.durationMs, asset.durationMs)
        : asset.durationMs;
    final length = min(wanted, room == null ? wanted : room - layer.startMs);
    if (length < 100) return false;
    final next = layer
        .copyWith(sourceInMs: 0, sourceOutMs: length)
        .fit(aspect, sourceAspect);
    _commit(
      project.copyWith(
        assets: [...project.assets, asset],
        overlays: [
          for (final o in project.overlays)
            o.id == id
                ? VideoOverlay(
                    id: next.id,
                    track: next.track,
                    assetId: asset.id,
                    sourceInMs: next.sourceInMs,
                    sourceOutMs: next.sourceOutMs,
                    startMs: next.startMs,
                    x: next.x,
                    y: next.y,
                    width: next.width,
                    opacity: next.opacity,
                    volume: next.volume,
                    animation: next.animation,
                    mask: next.mask,
                    key: next.key,
                    blur: next.blur,
                  )
                : o,
        ],
      ),
    );
    return true;
  }

  AudioClip addAudio(MediaAsset asset, {int startMs = 0}) =>
      _addSound(false, asset, startMs);
  AudioClip addVoice(MediaAsset asset, int startMs) =>
      _addSound(true, asset, startMs);

  /// Why the clip's sound cannot be moved to its own track, or null when it can.
  String? extractAudioProblem(TimelineClip clip) {
    final asset = project.assetFor(clip);
    if (asset.kind != MediaKind.video) {
      return 'Only a video has sound to extract.';
    }
    if (clip.muted) {
      return 'This clip is already silent. Restore its sound first.';
    }
    if (clip.retimed) {
      return 'Set the speed back to normal before extracting its sound.';
    }
    return null;
  }

  /// Moves a video clip's own sound onto a music track, in step with the clip,
  /// and silences the clip. [audio] is the extracted track (see NativeMedia.extractAudio).
  /// One undo step; the picture, effects and cuts of the clip are untouched.
  AudioClip extractAudio(String clipId, MediaAsset audio) {
    final clip = project.clips.firstWhere((c) => c.id == clipId);
    final problem = extractAudioProblem(clip);
    if (problem != null) throw ArgumentError(problem);
    if (audio.kind != MediaKind.audio ||
        project.assets.any((a) => a.id == audio.id)) {
      throw ArgumentError('Choose a new extracted audio track.');
    }
    final out = min(clip.sourceOutMs, audio.durationMs);
    if (out - clip.sourceInMs < 1) {
      throw ArgumentError('This clip has no sound in the part that is used.');
    }
    final slot = placeOnTracks(
      spansPerTrack: _soundSpansByTrack(false),
      limit: maxSoundTracks,
      desired: project.startOf(clip.id),
      durationMs: out - clip.sourceInMs,
      maxStart: 1 << 40,
    );
    if (slot == null) {
      throw ArgumentError(
        'Every music track is busy there. Remove a sound or move the clip first.',
      );
    }
    final sound = AudioClip(
      id: newId(),
      assetId: audio.id,
      sourceInMs: clip.sourceInMs,
      sourceOutMs: out,
      startMs: slot.start,
      track: slot.track,
      volume: project.originalAudioVolume.clamp(.05, 1).toDouble(),
      afx: clip.afx,
      link: AudioLink(clip.id, clip.assetId),
    );
    _commit(
      project.copyWith(
        assets: [...project.assets, audio],
        audioClips: _compactSounds([...project.audioClips, sound]),
        clips: [
          for (final c in project.clips)
            c.id == clipId ? c.copyWith(muted: true, afx: const AudioFx()) : c,
        ],
      ),
    );
    return sound;
  }

  /// The longest part of a clip that can be reversed in one go (matches ClipReverser.MAX_MS).
  static const maxReverseMs = 60000;

  /// A clip's title moved onto new footage: [map] turns an old source time into the new one (it may run
  /// backwards), [keys] moves its keyframes the same way. Null when nothing of the title is left.
  ClipTitle? _titleOnNewSource(
    ClipTitle? title,
    int lengthMs,
    int Function(int) map,
    ClipAnim Function(ClipAnim) keys,
  ) {
    if (title == null) return null;
    final a = map(title.sourceInMs), b = map(title.sourceOutMs);
    final lo = min(a, b).clamp(0, lengthMs).toInt();
    final hi = max(a, b).clamp(0, lengthMs).toInt();
    if (hi - lo < 100) return null;
    return title.copyWith(
      sourceInMs: lo,
      sourceOutMs: hi,
      keys: keys(title.keys),
    );
  }

  /// Why the clip cannot be reversed, or null when it can.
  String? reverseProblem(TimelineClip clip) {
    if (project.assetFor(clip).kind != MediaKind.video) {
      return 'Only a video clip can be reversed.';
    }
    if (clip.retimed) {
      return 'Set the speed back to normal before reversing.';
    }
    if (clip.sourceDurationMs > maxReverseMs) {
      return 'Reverse works on up to ${maxReverseMs ~/ 1000} seconds at a time. Split the clip first.';
    }
    return null;
  }

  /// Swaps a clip onto a reversed copy of the part it uses ([reversed] comes from NativeMedia.reverseClip).
  /// Its place on the timeline, length, look and effects stay; keyframes are mirrored so animation also
  /// plays backwards. One undo step. Trimming can no longer reach footage outside the reversed part.
  TimelineClip reverseClip(String clipId, MediaAsset reversed) {
    final clip = project.clips.firstWhere((c) => c.id == clipId);
    final problem = reverseProblem(clip);
    if (problem != null) throw ArgumentError(problem);
    if (reversed.kind != MediaKind.video ||
        project.assets.any((a) => a.id == reversed.id)) {
      throw ArgumentError('Choose a new reversed video.');
    }
    final length = clip.sourceDurationMs;
    if ((reversed.durationMs - length).abs() > 500) {
      throw ArgumentError('The reversed video has the wrong length.');
    }
    final title = _titleOnNewSource(
      clip.title,
      min(length, reversed.durationMs),
      (ms) => clip.sourceOutMs - ms,
      (keys) => keys.mirrored(clip.sourceOutMs),
    );
    final next = clip.copyWith(
      assetId: reversed.id,
      sourceInMs: 0,
      sourceOutMs: min(length, reversed.durationMs),
      anim: clip.anim.mirrored(clip.sourceOutMs),
      gradeKeys: mirroredGradeKeys(clip.gradeKeys, clip.sourceOutMs),
      title: title,
      removeTitle: title == null,
      // The matte and the measured shake were made for the old footage.
      clearCutout: true,
      clearSteady: true,
    );
    _commit(
      project.copyWith(
        assets: [...project.assets, reversed],
        clips: [for (final c in project.clips) c.id == clipId ? next : c],
      ),
    );
    return next;
  }

  /// Swaps the footage of a clip for [asset] (a new import of the same kind: video for video, photo for
  /// photo). The clip keeps its place on the timeline, its look, effects, speed, text and cuts around it;
  /// it starts at the beginning of the new footage and is as long as before, or as long as the new
  /// footage if that is shorter. Keyframes move with the clip's start. One undo step.
  TimelineClip replaceClipMedia(String clipId, MediaAsset asset) {
    final clip = project.clips.firstWhere((c) => c.id == clipId);
    final old = project.assetFor(clip);
    if (asset.kind != old.kind) {
      throw ArgumentError(
        old.kind == MediaKind.image
            ? 'Choose a photo to replace a photo.'
            : 'Choose a video to replace a video.',
      );
    }
    if (project.assets.any((a) => a.id == asset.id)) {
      throw ArgumentError('Choose a new import.');
    }
    final length = min(clip.sourceDurationMs, asset.durationMs);
    if (length < 100) throw ArgumentError('That file is too short to use.');
    final title = _titleOnNewSource(
      clip.title,
      length,
      (ms) => ms - clip.sourceInMs,
      (keys) => keys.shifted(-clip.sourceInMs),
    );
    final next = clip.copyWith(
      assetId: asset.id,
      sourceInMs: 0,
      sourceOutMs: length,
      anim: clip.anim.shifted(-clip.sourceInMs),
      gradeKeys: shiftedGradeKeys(clip.gradeKeys, -clip.sourceInMs),
      title: title,
      removeTitle: title == null,
      clearCompound: true,
      clearCutout: true,
      clearSteady: true,
    );
    _commit(
      project.copyWith(
        assets: [...project.assets, asset],
        clips: [for (final c in project.clips) c.id == clipId ? next : c],
      ),
    );
    return next;
  }

  /// Replaces [count] main-track clips starting at index [first] with one clip
  /// that plays [rendered] (made from [Compounds.renderProject]). One undo step.
  TimelineClip groupClips(int first, int count, MediaAsset rendered) {
    if (project.assets.any((a) => a.id == rendered.id)) {
      throw ArgumentError('Choose a new render.');
    }
    final id = newId();
    _commit(Compounds.group(project, first, count, rendered, id: id));
    selectedId = id;
    notifyListeners();
    return project.clips.firstWhere((c) => c.id == id);
  }

  /// Puts a group's clips back on the timeline. One undo step.
  bool breakApart(String id) {
    final index = project.clips.indexWhere((c) => c.id == id);
    if (index < 0 || project.clips[index].compound == null) return false;
    _commit(Compounds.breakApart(project, id, newId: newId));
    // The first clip that was inside now sits where the group was.
    selectedId = project.clips[index].id;
    notifyListeners();
    return true;
  }

  /// Turns a clip's own sound off or on.
  void setClipMuted(String clipId, bool muted) {
    final clip = project.clips.firstWhere((c) => c.id == clipId);
    if (clip.muted == muted) return;
    _commit(
      project.copyWith(
        clips: [
          for (final c in project.clips)
            c.id == clipId ? c.copyWith(muted: muted) : c,
        ],
      ),
    );
  }

  PikoProject _withSounds(
    bool voice,
    List<AudioClip> clips, {
    List<MediaAsset>? assets,
    double? originalAudioVolume,
  }) => project.copyWith(
    assets: assets,
    audioClips: voice ? null : _compactSounds(clips),
    voiceClips: voice ? _compactSounds(clips) : null,
    originalAudioVolume: originalAudioVolume,
  );

  /// Closes gaps in a lane's track numbers so no empty row is left behind.
  List<AudioClip> _compactSounds(List<AudioClip> clips) {
    final tracks = compactTracks([for (final c in clips) c.track]);
    return [
      for (var i = 0; i < clips.length; i++)
        clips[i].track == tracks[i]
            ? clips[i]
            : clips[i].copyWith(track: tracks[i]),
    ];
  }

  /// Spans per sound row. A locked row counts as full, so nothing new lands on it.
  List<List<TrackSpan>> _soundSpansByTrack(bool voice, {String? except}) => [
    for (var t = 0; t < maxSoundTracks; t++)
      if (project.lockedTracks.contains(TrackLock.sound(voice, t)))
        const [(0, 1 << 40)]
      else
        [
          for (final c in project.sounds(voice))
            if (c.track == t && c.id != except) (c.startMs, c.endMs),
        ],
  ];

  AudioClip _addSound(bool voice, MediaAsset asset, int startMs) {
    if (asset.kind != MediaKind.audio) {
      throw ArgumentError('Choose an audio asset.');
    }
    final existing = project.assets.where((a) => a.id == asset.id).firstOrNull;
    if (existing != null && !mapEquals(existing.toJson(), asset.toJson())) {
      throw ArgumentError(
        'This asset identity already belongs to different media.',
      );
    }
    final slot = placeOnTracks(
      spansPerTrack: _soundSpansByTrack(voice),
      limit: maxSoundTracks,
      desired: startMs,
      durationMs: asset.durationMs,
      maxStart: 1 << 40,
    );
    if (slot == null) {
      throw ArgumentError(
        'Every ${voice ? 'voice' : 'music'} track is busy there. Move the playhead or remove a clip.',
      );
    }
    final clip = AudioClip(
      id: newId(),
      assetId: asset.id,
      sourceInMs: 0,
      sourceOutMs: asset.durationMs,
      startMs: slot.start,
      track: slot.track,
      volume: voice ? 1 : .7,
    );
    _commit(
      _withSounds(
        voice,
        [...project.sounds(voice), clip],
        assets: existing == null ? [...project.assets, asset] : project.assets,
      ),
    );
    return clip;
  }

  void updateAudio(AudioClip clip, double originalAudioVolume) {
    updateSound(false, clip, originalAudioVolume: originalAudioVolume);
  }

  void setOriginalAudioVolume(double volume) {
    if (volume == project.originalAudioVolume) return;
    _commit(project.copyWith(originalAudioVolume: volume));
  }

  void setDucking(AudioDucking ducking) {
    if (ducking == project.ducking) return;
    _commit(project.copyWith(ducking: ducking));
  }

  void removeAudio() {
    if (project.audio != null) removeSound(false, project.audio!.id);
  }

  void updateVoice(AudioClip clip, {double? originalAudioVolume}) {
    updateSound(true, clip, originalAudioVolume: originalAudioVolume);
  }

  void removeVoice() {
    if (project.voice != null) removeSound(true, project.voice!.id);
  }

  void moveAudio(bool voice, int startMs) {
    final clip = project.sounds(voice).firstOrNull;
    if (clip != null) moveSound(voice, clip.id, startMs);
  }

  void updateSound(bool voice, AudioClip clip, {double? originalAudioVolume}) {
    final current = project
        .sounds(voice)
        .where((c) => c.id == clip.id)
        .firstOrNull;
    if (current == null || current.assetId != clip.assetId) {
      throw ArgumentError('This audio clip is no longer in the project.');
    }
    final next = clip.copyWith(
      resetEnvelope:
          current.sourceInMs != clip.sourceInMs ||
          current.sourceOutMs != clip.sourceOutMs ||
          current.fadeInMs != clip.fadeInMs ||
          current.fadeOutMs != clip.fadeOutMs,
    );
    if (mapEquals(
          current.toJson()..remove('envelope'),
          next.toJson()..remove('envelope'),
        ) &&
        identical(current.envelope, next.envelope) &&
        (originalAudioVolume == null ||
            originalAudioVolume == project.originalAudioVolume)) {
      return;
    }
    _commit(
      _withSounds(
        voice,
        project.sounds(voice).map((c) => c.id == next.id ? next : c).toList(),
        originalAudioVolume: originalAudioVolume,
      ),
    );
  }

  void moveSound(bool voice, String id, int startMs) {
    final clip = project.sounds(voice).where((c) => c.id == id).firstOrNull;
    if (clip == null || clip.startMs == startMs) return;
    moveSoundTo(voice, id, startMs: startMs);
  }

  /// Moves a sound to [startMs] on a track of the music or voice lane. If
  /// something is in the way it lands in the nearest free spot of that track;
  /// false when the track has no room.
  bool moveSoundTo(
    bool voice,
    String id, {
    int? startMs,
    int? track,
    bool? toVoice,
  }) {
    final clip = project.sounds(voice).where((c) => c.id == id).firstOrNull;
    if (clip == null) return false;
    final lane = toVoice ?? voice;
    final target = (track ?? clip.track).clamp(0, maxSoundTracks - 1);
    final start = freeStart(
      others: _soundSpansByTrack(
        lane,
        except: lane == voice ? id : null,
      )[target],
      desired: startMs ?? clip.startMs,
      durationMs: clip.durationMs,
      maxStart: max(0, project.durationMs - 100),
    );
    if (start == null) return false;
    if (start == clip.startMs && target == clip.track && lane == voice) {
      return true;
    }
    final moved = clip.copyWith(startMs: start, track: target);
    if (lane == voice) {
      final next = _compactSounds([
        for (final c in project.sounds(voice)) c.id == id ? moved : c,
      ]);
      // Dropping on a new track that the move itself empties changes nothing.
      if (jsonEncode([for (final c in next) c.toJson()]) ==
          jsonEncode([for (final c in project.sounds(voice)) c.toJson()])) {
        return true;
      }
      _commit(_withSounds(voice, next));
    } else {
      _commit(
        project.copyWith(
          audioClips: _compactSounds(
            lane
                ? [
                    for (final c in project.audioClips)
                      if (c.id != id) c,
                  ]
                : [...project.audioClips, moved],
          ),
          voiceClips: _compactSounds(
            lane
                ? [...project.voiceClips, moved]
                : [
                    for (final c in project.voiceClips)
                      if (c.id != id) c,
                  ],
          ),
        ),
      );
    }
    return true;
  }

  void removeSound(bool voice, String id) {
    if (!project.sounds(voice).any((c) => c.id == id)) return;
    _commit(
      _withSounds(
        voice,
        project.sounds(voice).where((c) => c.id != id).toList(),
      ),
    );
  }

  bool splitSound(bool voice, String id, int positionMs) {
    final clip = project.sounds(voice).where((c) => c.id == id).firstOrNull;
    if (clip == null) return false;
    final offset = positionMs - clip.startMs;
    final audible = clip.audibleDurationMs(project.durationMs);
    if (offset < 100 || offset > audible - 100) return false;
    final fades = clip.effectiveFades(project.durationMs);
    final envelope =
        clip.envelope ??
        (clip.fadeInMs == 0 && clip.fadeOutMs == 0
            ? null
            : AudioEnvelope(
                sourceInMs: clip.sourceInMs,
                sourceOutMs: clip.sourceInMs + audible,
                fadeInMs: fades.fadeInMs,
                fadeOutMs: fades.fadeOutMs,
              ));
    final source = clip.sourceInMs + offset;
    _commit(
      _withSounds(voice, [
        for (final c in project.sounds(voice))
          if (c.id != id)
            c
          else ...[
            // A linked sound would snap back over both halves, so the halves go their own way.
            c.copyWith(
              sourceOutMs: source,
              envelope: envelope,
              clearLink: true,
            ),
            c.copyWith(
              id: newId(),
              sourceInMs: source,
              startMs: positionMs,
              envelope: envelope,
              clearLink: true,
            ),
          ],
      ]),
    );
    return true;
  }

  void placeClip(String id, int startMs) {
    final placement = VideoPlacement.move(project, id, startMs);
    if (!placement.changed) return;
    selectedId = id;
    _commit(
      project.copyWith(
        clips: placement.clips,
        transitions: placement.transitions,
      ),
    );
  }

  void moveClipTo(String id, int destination) {
    final clips = [...project.clips];
    final index = clips.indexWhere((clip) => clip.id == id);
    if (index < 0 ||
        destination < 0 ||
        destination >= clips.length ||
        index == destination) {
      return;
    }
    final clip = clips.removeAt(index);
    clips.insert(destination, clip);
    selectedId = id;
    _commit(project.copyWith(clips: clips));
  }

  void updateTransition(
    String fromId,
    String toId,
    int durationMs, {
    TransitionKind kind = TransitionKind.dissolve,
    TransitionDirection direction = TransitionDirection.left,
    double intensity = 1,
    TransitionEasing easing = TransitionEasing.auto,
    int? colorArgb,
  }) {
    if (!intensity.isFinite || intensity < 0 || intensity > 1) {
      throw ArgumentError('Intensity must be between 0 and 1.');
    }
    final index = project.clips.indexWhere((clip) => clip.id == fromId);
    if (index < 0 ||
        index + 1 >= project.clips.length ||
        project.clips[index + 1].id != toId ||
        durationMs < 0 ||
        durationMs > VideoTransition.maxDurationMs) {
      throw ArgumentError('Choose an adjacent clip pair and a valid duration.');
    }
    if (durationMs > 0 && project.clips[index + 1].gapBeforeMs > 0) return;
    final existing = project.transitionAfter(fromId);
    if ((existing?.durationMs ?? 0) == durationMs &&
        (durationMs == 0 ||
            (existing?.kind == kind &&
                existing?.intensity == intensity &&
                existing?.easing == easing &&
                existing?.colorArgb == colorArgb &&
                (!kind.directional || existing?.direction == direction)))) {
      return;
    }
    _commit(
      project.copyWith(
        transitions: [
          ...project.transitions.where((t) => t.fromClipId != fromId),
          if (durationMs > 0)
            VideoTransition(
              fromClipId: fromId,
              toClipId: toId,
              durationMs: durationMs,
              kind: kind,
              direction: direction,
              intensity: intensity,
              easing: easing,
              colorArgb: colorArgb,
            ),
        ],
      ),
    );
  }

  void updateColor(String id, ClipColor color) {
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (mapEquals(clip.color.toJson(), color.toJson())) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map((clip) => clip.id == id ? clip.copyWith(color: color) : clip)
            .toList(),
      ),
    );
  }

  /// Changes the canvas shape (for example Reels 9:16 to Feed 4:5) as one undo
  /// step. The renderer fits clips inside the new shape (Fill frame zooms them to cover it).
  bool setFrame(ProjectFrame frame) {
    if (frame == project.frame) return false;
    _commit(project.copyWith(frame: frame));
    return true;
  }

  /// Puts [kit] on the whole project as ONE undo step: branded titles, the
  /// logo, and (re)generated intro/outro cards. Earlier brand cards are
  /// replaced, so applying twice never stacks them.
  void applyBrandKit(
    BrandKit kit, {
    MediaAsset? intro,
    MediaAsset? outro,
    bool titles = true,
    bool logo = true,
  }) {
    kit.validate();
    if ((intro != null && !kit.hasIntro) || (outro != null && !kit.hasOutro)) {
      throw ArgumentError('The brand kit has no text for that card.');
    }
    bool isCard(TimelineClip c) =>
        c.id.startsWith(BrandKit.introPrefix) ||
        c.id.startsWith(BrandKit.outroPrefix);
    final body = [
      for (final c in project.clips)
        if (!isCard(c))
          titles && c.title != null
              ? c.copyWith(title: kit.styleTitle(c.title!))
              : c,
    ];
    TimelineClip card(MediaAsset asset, String prefix, String text, int ms) =>
        TimelineClip(
          id: '$prefix${newId()}',
          assetId: asset.id,
          sourceInMs: 0,
          sourceOutMs: ms,
          title: kit.cardTitle(text, ms),
        );
    final introClip = intro == null
        ? null
        : card(intro, BrandKit.introPrefix, kit.introText, BrandKit.introMs);
    final outroClip = outro == null
        ? null
        : card(outro, BrandKit.outroPrefix, kit.outroText, BrandKit.outroMs);
    final clips = [?introClip, ...body, ?outroClip];
    final keep = {for (final c in clips) c.assetId};
    final assets = [
      for (final a in project.assets)
        if (!a.id.startsWith(BrandKit.introPrefix) &&
                !a.id.startsWith(BrandKit.outroPrefix) ||
            keep.contains(a.id))
          a,
      ?intro,
      ?outro,
    ];
    var next = project.copyWith(
      assets: assets,
      clips: clips,
      logo: logo && kit.hasLogo && File(kit.logoPath!).existsSync()
          ? ProjectLogo(
              path: kit.logoPath!,
              corner: kit.logoCorner,
              scale: kit.logoScale,
            )
          : null,
      removeLogo: !(logo && kit.hasLogo && File(kit.logoPath!).existsSync()),
    );
    // Soften the card edges with a short dissolve into/out of the footage.
    final joins = [...next.transitions];
    if (introClip != null && body.isNotEmpty && body.first.gapBeforeMs == 0) {
      joins.add(
        VideoTransition(
          fromClipId: introClip.id,
          toClipId: body.first.id,
          durationMs: 500,
        ),
      );
    }
    if (outroClip != null && body.isNotEmpty) {
      joins.add(
        VideoTransition(
          fromClipId: body.last.id,
          toClipId: outroClip.id,
          durationMs: 500,
        ),
      );
    }
    next = next.copyWith(transitions: joins);
    _commit(next);
  }

  /// Applies an AI/assistant plan as ONE undo step. Returns false (and changes
  /// nothing) when the plan would not alter the project.
  bool applyEditPlan(EditPlan plan) {
    if (plan.isEmpty) return false;
    final next = EditPlanExecutor.apply(project, plan);
    if (jsonEncode(next.toJson()..remove('updatedAt')) ==
        jsonEncode(project.toJson()..remove('updatedAt'))) {
      return false;
    }
    _commit(next);
    return true;
  }

  void updateFx(String id, ClipFx fx) {
    fx.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (mapEquals(clip.fx.toJson(), fx.toJson())) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map((clip) => clip.id == id ? clip.copyWith(fx: fx) : clip)
            .toList(),
      ),
    );
  }

  /// Replaces a clip's effect stack (add, remove, reorder, edit and toggle all go through here).
  ///
  /// [origin] says which old entry each new entry came from (null for a new one), so the animation
  /// of an effect's settings follows it when the stack is reordered, duplicated or trimmed.
  void updateStack(
    String id,
    List<EffectInstance> stack, {
    List<int?>? origin,
  }) {
    validateEffectStack(stack);
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (listEquals(clip.stack, stack) && origin == null) return;
    var anim = clip.anim;
    if (origin != null) {
      assert(origin.length == stack.length);
      final fx = RegExp(r'^fx(\d)\.([ab])$');
      final tracks = {
        for (final e in anim.tracks.entries)
          if (!fx.hasMatch(e.key)) e.key: e.value,
      };
      for (final (n, o) in origin.indexed) {
        if (o == null) continue;
        for (final part in ['a', 'b']) {
          final t = anim.tracks['fx$o.$part'];
          if (t != null) tracks['fx$n.$part'] = t;
        }
      }
      anim = ClipAnim(tracks);
    }
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) => clip.id == id
                  ? clip.copyWith(stack: stack, anim: anim)
                  : clip,
            )
            .toList(),
      ),
    );
  }

  /// Replaces a clip's keyframes. One call is one undo step (or part of the open transaction).
  void updateAnim(String id, ClipAnim anim) {
    anim.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.anim == anim) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map((clip) => clip.id == id ? clip.copyWith(anim: anim) : clip)
            .toList(),
      ),
    );
  }

  /// Applies a motion preset as ordinary keyframes over the clip's source window.
  void applyMotionPreset(
    String id,
    String presetId, {
    double intensity = 1,
    int durationMs = 600,
  }) {
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    updateAnim(
      id,
      _animWithPreset(
        clip,
        presetId,
        intensity: intensity,
        durationMs: durationMs,
      ),
    );
  }

  ClipAnim _animWithPreset(
    TimelineClip clip,
    String presetId, {
    double intensity = 1,
    int durationMs = 600,
  }) {
    var anim = clip.anim;
    final tracks = presetTracks(
      presetId,
      clip.sourceInMs,
      clip.sourceOutMs,
      intensity: intensity,
      durationMs: durationMs,
    );
    for (final e in tracks.entries) {
      // An entry/exit preset keeps keys of the same property outside its own window.
      final keep = anim
          .keys(e.key)
          .where((k) => k.ms < e.value.first.ms || k.ms > e.value.last.ms);
      final merged = [...keep, ...e.value]
        ..sort((a, b) => a.ms.compareTo(b.ms));
      anim = anim.withTrack(e.key, merged);
    }
    return anim;
  }

  /// The slow camera moves a slideshow cycles through, one per photo.
  static const slideshowMoves = [
    'kenBurns',
    'slowZoomOut',
    'slowZoomIn',
    'panLeft',
  ];

  /// How many photo clips sit in a run of two or more neighbours (the ones a slideshow changes).
  int get slideshowPhotoCount {
    var n = 0;
    for (final run in _photoRuns()) {
      n += run.length;
    }
    return n;
  }

  /// Runs of neighbouring photo clips on the main track, joined without a gap.
  List<List<int>> _photoRuns() {
    bool photo(int i) =>
        project.assets
            .where((a) => a.id == project.clips[i].assetId)
            .firstOrNull
            ?.kind ==
        MediaKind.image;
    final runs = <List<int>>[];
    var current = <int>[];
    for (var i = 0; i < project.clips.length; i++) {
      final joined = current.isNotEmpty && project.clips[i].gapBeforeMs == 0;
      if (photo(i) && (current.isEmpty || joined)) {
        current.add(i);
      } else {
        if (current.length >= 2) runs.add(current);
        current = photo(i) ? [i] : <int>[];
      }
    }
    if (current.length >= 2) runs.add(current);
    return runs;
  }

  /// Turns every run of neighbouring photos into a slideshow: [kind] between each pair and, when
  /// [moves] is true, a slow camera move on every photo. One undo step. Returns how many photos
  /// it changed (0 when there is no run of two or more photos).
  int applySlideshow({
    TransitionKind kind = TransitionKind.dissolve,
    int transitionMs = 600,
    TransitionDirection direction = TransitionDirection.left,
    bool moves = true,
  }) {
    if (transitionMs < 0 || transitionMs > VideoTransition.maxDurationMs) {
      throw ArgumentError('Choose a transition length up to 2 seconds.');
    }
    final runs = _photoRuns();
    if (runs.isEmpty) return 0;
    final clips = [...project.clips];
    final joins = [...project.transitions];
    var changed = 0;
    for (final run in runs) {
      for (var j = 0; j < run.length; j++) {
        final i = run[j];
        changed++;
        if (moves) {
          clips[i] = clips[i].copyWith(
            anim: _animWithPreset(
              clips[i],
              slideshowMoves[j % slideshowMoves.length],
            ),
          );
        }
        if (j + 1 < run.length) {
          joins.removeWhere((t) => t.fromClipId == clips[i].id);
          if (transitionMs > 0) {
            joins.add(
              VideoTransition(
                fromClipId: clips[i].id,
                toClipId: clips[run[j + 1]].id,
                durationMs: transitionMs,
                kind: kind,
                direction: direction,
              ),
            );
          }
        }
      }
    }
    _commit(project.copyWith(clips: clips, transitions: joins));
    return changed;
  }

  void updateMask(String id, ClipMask? mask) {
    mask?.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.mask == mask) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) => clip.id == id
                  ? clip.copyWith(mask: mask, clearMask: mask == null)
                  : clip,
            )
            .toList(),
      ),
    );
  }

  void updateQualifier(String id, ClipQualifier? qual) {
    qual?.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.qual == qual) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) => clip.id == id
                  ? clip.copyWith(qual: qual, clearQual: qual == null)
                  : clip,
            )
            .toList(),
      ),
    );
  }

  /// The longest part of a clip whose background can be removed in one go (matches MatteMaker.MAX_MS).
  static const maxCutoutMs = 180000;

  /// Why the background of a clip or layer showing [asset] between [inMs] and [outMs] cannot be
  /// removed, or null when it can.
  String? cutoutProblem(MediaAsset asset, int inMs, int outMs) {
    if (asset.kind != MediaKind.video) {
      return 'Remove background works on videos. For a photo, use Mask or Green screen.';
    }
    if (outMs - inMs > maxCutoutMs) {
      return 'Remove background works on up to ${maxCutoutMs ~/ 1000} seconds at a time. Split the clip first.';
    }
    return null;
  }

  /// Turns background removal on, changes its settings, or (with null) turns it off.
  void updateCutout(String id, ClipCutout? cutout) {
    cutout?.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.cutout == cutout) return;
    _commit(
      project.copyWith(
        clips: [
          for (final c in project.clips)
            c.id == id
                ? c.copyWith(cutout: cutout, clearCutout: cutout == null)
                : c,
        ],
      ),
    );
  }

  /// [updateCutout] for an overlay layer.
  void updateOverlayCutout(String id, ClipCutout? cutout) {
    cutout?.validate();
    final layer = project.overlays.firstWhere((o) => o.id == id);
    if (layer.cutout == cutout) return;
    updateOverlay(layer.copyWith(cutout: cutout, clearCutout: cutout == null));
  }

  void updateChromaKey(String id, ChromaKey? key) {
    key?.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.key == key) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) => clip.id == id
                  ? clip.copyWith(key: key, clearKey: key == null)
                  : clip,
            )
            .toList(),
      ),
    );
  }

  void updateClipAudioFx(String id, AudioFx afx) {
    afx.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.afx == afx) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map((clip) => clip.id == id ? clip.copyWith(afx: afx) : clip)
            .toList(),
      ),
    );
  }

  void setMasterAudio(AudioFx fx) {
    fx.validate();
    if (fx == project.masterAudio) return;
    _commit(project.copyWith(masterAudio: fx));
  }

  /// Puts a saved look on clip [id], or on every clip when [all] is set, as one undo step.
  /// Returns how many clips changed.
  int applyLook(String id, LookPreset look, {bool all = false}) {
    look.validate();
    var changed = 0;
    final clips = [
      for (final clip in project.clips)
        if (all || clip.id == id)
          () {
            final next = look.applyTo(clip);
            if (sameLook(clip, next)) return clip;
            changed++;
            return next;
          }()
        else
          clip,
    ];
    if (changed > 0) _commit(project.copyWith(clips: clips));
    return changed;
  }

  /// True when [a] and [b] have the same filter, effects, colour and grade.
  static bool sameLook(TimelineClip a, TimelineClip b) =>
      mapEquals(a.fx.toJson(), b.fx.toJson()) &&
      listEquals(a.stack, b.stack) &&
      mapEquals(a.color.toJson(), b.color.toJson()) &&
      jsonEncode(a.grade.toJson()) == jsonEncode(b.grade.toJson()) &&
      listEquals(a.gradeKeys, b.gradeKeys) &&
      a.anim.tracks.length == b.anim.tracks.length;

  /// Why clip [clip] can't be stabilized, or null when it can.
  String? steadyProblem(TimelineClip clip) {
    if (project.assetFor(clip).kind != MediaKind.video) {
      return 'Stabilize works on videos.';
    }
    if (clip.sourceDurationMs > ClipSteady.maxMs) {
      return 'Stabilize works on up to ${ClipSteady.maxMs ~/ 1000} seconds of a clip. Split it first.';
    }
    return null;
  }

  /// Sets or removes (null) clip [id]'s stabilization, as one undo step.
  void updateSteady(String id, ClipSteady? steady) {
    steady?.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.steady == steady) return;
    _commit(
      project.copyWith(
        clips: [
          for (final c in project.clips)
            c.id == id
                ? c.copyWith(steady: steady, clearSteady: steady == null)
                : c,
        ],
      ),
    );
  }

  /// Gives clip [id] one grade for its whole length; any keyed looks go.
  void updateGrade(String id, ClipGrade grade) {
    grade.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (mapEquals(clip.grade.toJson(), grade.toJson()) &&
        clip.gradeKeys.isEmpty) {
      return;
    }
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) => clip.id == id
                  ? clip.copyWith(grade: grade, gradeKeys: const [])
                  : clip,
            )
            .toList(),
      ),
    );
  }

  /// Sets clip [id]'s keyed looks ([keys] in time order), as one undo step. While there are keys the
  /// clip's resting grade follows the first one; with none left it becomes [rest] when given.
  void updateGradeKeys(String id, List<GradeKey> keys, {ClipGrade? rest}) {
    validateGradeKeys(keys);
    rest?.validate();
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    final grade = keys.isNotEmpty ? keys.first.grade : rest ?? clip.grade;
    if (listEquals(clip.gradeKeys, keys) &&
        mapEquals(clip.grade.toJson(), grade.toJson())) {
      return;
    }
    _commit(
      project.copyWith(
        clips: [
          for (final c in project.clips)
            c.id == id
                ? c.copyWith(gradeKeys: List.unmodifiable(keys), grade: grade)
                : c,
        ],
      ),
    );
  }

  void updateSpeed(String id, ClipSpeed speed) {
    final clip = project.clips.firstWhere((c) => c.id == id);
    if (project.assetFor(clip).kind != MediaKind.video) {
      throw ArgumentError('Use hold duration for a frozen frame.');
    }
    if (clip.speed == speed && clip.speedCurve == null) return;
    _commit(
      project.copyWith(
        clips: [
          for (final current in project.clips)
            current.id == id
                ? current.copyWith(speed: speed, clearSpeedCurve: true)
                : current,
        ],
      ),
    );
  }

  /// Sets (or, with null, removes) the smooth speed curve of a video clip. One undo step. A curve
  /// replaces the fixed speed. Returns the clip's new length in milliseconds.
  int setSpeedCurve(String id, SpeedCurve? curve) {
    final clip = project.clips.firstWhere((c) => c.id == id);
    if (project.assetFor(clip).kind != MediaKind.video) {
      throw ArgumentError('Use hold duration for a frozen frame.');
    }
    if (curve == null) {
      if (clip.speedCurve != null) {
        _commit(
          project.copyWith(
            clips: [
              for (final c in project.clips)
                c.id == id ? c.copyWith(clearSpeedCurve: true) : c,
            ],
          ),
        );
      }
      return project.clips.firstWhere((c) => c.id == id).durationMs;
    }
    curve.validate();
    if (clip.speedCurve == curve && clip.speed == ClipSpeed.normal) {
      return clip.durationMs;
    }
    _commit(
      project.copyWith(
        clips: [
          for (final c in project.clips)
            c.id == id
                ? c.copyWith(speed: ClipSpeed.normal, speedCurve: curve)
                : c,
        ],
      ),
    );
    return project.clips.firstWhere((c) => c.id == id).durationMs;
  }

  /// Splits a video clip into pieces that play at different speeds (one undo step). Returns false
  /// when the clip is not a video or is too short for the ramp.
  bool applySpeedRamp(String id, SpeedRamp ramp) {
    final clip = project.clips.firstWhere((c) => c.id == id);
    if (project.assetFor(clip).kind != MediaKind.video) return false;
    final bounds = ramp.bounds(clip.sourceInMs, clip.sourceOutMs);
    if (bounds == null) return false;
    final pieces = [
      for (final (i, step) in ramp.steps.indexed)
        clip.copyWith(
          id: i == 0 ? clip.id : newId(),
          sourceInMs: bounds[i],
          gapBeforeMs: i == 0 ? clip.gapBeforeMs : 0,
          sourceOutMs: bounds[i + 1],
          speed: step.$2,
          clearSpeedCurve: true,
        ),
    ];
    final clips = [...project.clips];
    final index = clips.indexWhere((c) => c.id == id);
    clips.replaceRange(index, index + 1, pieces);
    _commit(
      project.copyWith(
        clips: clips,
        transitions: [
          for (final t in project.transitions)
            t.fromClipId == id ? t.copyWith(fromClipId: pieces.last.id) : t,
        ],
      ),
    );
    return true;
  }

  TimelineClip insertFreeze(
    String id,
    int timelineMs,
    int durationMs,
    MediaAsset frame,
  ) {
    final clip = project.clips.firstWhere((c) => c.id == id);
    final cut = FreezeFrame.cutAt(project, clip, timelineMs);
    if (cut == null) {
      throw ArgumentError(
        'Choose a point inside the clip, outside dissolves, with 0.1 seconds on either side.',
      );
    }
    FreezeFrame.validateDuration(durationMs);
    if (frame.kind != MediaKind.image ||
        frame.durationMs != FreezeFrame.maxDurationMs ||
        project.assets.any((a) => a.id == frame.id)) {
      throw ArgumentError('Choose a new extracted freeze frame.');
    }
    final hold = FreezeFrame.heldClip(clip, cut, frame, durationMs);
    final right = clip.copyWith(
      id: newId(),
      sourceInMs: cut.sourceMs,
      gapBeforeMs: 0,
    );
    final index = project.clips.indexOf(clip);
    final clips = [...project.clips]
      ..replaceRange(index, index + 1, [
        clip.copyWith(sourceOutMs: cut.sourceMs),
        hold,
        right,
      ]);
    // Keep the visible join lengths. Retaining overbooked requests can grow
    // other dissolves when one clip is divided into separate pieces.
    final transitions = <VideoTransition>[
      for (var i = 1; i < project.clips.length; i++)
        if (project.timeline.overlapsMs[i] > 0)
          (project.transitionAfter(project.clips[i - 1].id) ??
                  VideoTransition(
                    fromClipId: project.clips[i - 1].id,
                    toClipId: project.clips[i].id,
                    durationMs: 1,
                  ))
              .copyWith(
                fromClipId: project.clips[i - 1].id == clip.id
                    ? right.id
                    : project.clips[i - 1].id,
                toClipId: project.clips[i].id,
                durationMs: project.timeline.overlapsMs[i],
              ),
    ];
    final next = project.copyWith(
      assets: [...project.assets, frame],
      clips: clips,
      transitions: transitions,
    );
    selectedId = hold.id;
    _commit(next);
    return hold;
  }

  void updateFreezeDuration(String id, int durationMs) {
    final clip = project.clips.firstWhere((c) => c.id == id);
    final asset = project.assetFor(clip);
    if (asset.kind != MediaKind.image) {
      throw ArgumentError('Choose a frozen frame.');
    }
    FreezeFrame.validateDuration(
      durationMs,
      asset.durationMs - clip.sourceInMs,
    );
    trim(id, clip.sourceInMs, clip.sourceInMs + durationMs);
  }

  /// The zoom at which this clip covers the whole frame with no black bars (capped at the 3x the
  /// transform allows, so a very tall photo in a wide frame is only partly filled).
  double fillZoomOf(String id) {
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    final asset = project.assets.firstWhere((a) => a.id == clip.assetId);
    if (asset.width <= 0 || asset.height <= 0) return 1;
    final turned =
        clip.transform.rotation == 90 || clip.transform.rotation == 270;
    final source = turned
        ? asset.height / asset.width
        : asset.width / asset.height;
    final frame = project.frame.width / project.frame.height;
    final zoom = source > frame ? source / frame : frame / source;
    return zoom.clamp(1.0, 3.0).toDouble();
  }

  /// Zooms the clip to fill the frame (cropping the overflow), or back to fit when it already does.
  /// Keeps the clip's position and any crop. Returns true when it now fills.
  bool toggleFillFrame(String id) {
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    final fill = fillZoomOf(id);
    final filled = (clip.transform.zoom - fill).abs() < .005;
    updateTransform(id, clip.transform.copyWith(zoom: filled ? 1 : fill));
    return !filled;
  }

  void updateTransform(String id, ClipTransform transform) {
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (mapEquals(
          clip.transform.toJson()..remove('motion'),
          transform.toJson()..remove('motion'),
        ) &&
        clip.transform.motion == transform.motion) {
      return;
    }
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) =>
                  clip.id == id ? clip.copyWith(transform: transform) : clip,
            )
            .toList(),
      ),
    );
  }

  void updateMotion(String id, ClipMotion? motion) {
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    final start = motion?.start;
    updateTransform(
      id,
      clip.transform.copyWith(
        zoom: start?.zoom,
        x: start?.x,
        y: start?.y,
        motion: motion,
        removeMotion: motion == null,
      ),
    );
  }

  /// Sets (or with null removes) a clip's title, or the title of the text item [id] names.
  void updateTitle(String id, ClipTitle? title) {
    if (textItem(id) case final item?) {
      if (title == null) {
        removeTextItem(id);
      } else {
        updateTextItem(item.copyWith(title: title));
      }
      return;
    }
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (mapEquals(clip.title?.toJson(), title?.toJson())) return;
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) => clip.id == id
                  ? clip.copyWith(title: title, removeTitle: title == null)
                  : clip,
            )
            .toList(),
      ),
    );
  }

  // --- Text items: titles on their own timeline row, over any clips. ---

  /// Adds a text item at [startMs] (kept inside the video) and returns it, or null when there is no
  /// video yet or the project holds [TextItem.maxItems] already. A new one lands a little lower than
  /// the last so two at the same moment do not hide each other.
  TextItem? addTextItem(
    int startMs, {
    String text = 'Your text',
    int durationMs = TextItem.defaultDurationMs,
  }) {
    if (project.texts.length >= TextItem.maxItems) return null;
    final end = project.durationMs;
    if (end < TextItem.minDurationMs) return null;
    final start = startMs
        .clamp(0, max(0, end - TextItem.minDurationMs))
        .toInt();
    final stop = min(end, start + durationMs);
    final n = project.texts
        .where((t) => t.startMs < stop && t.endMs > start)
        .length;
    final item = TextItem(
      id: newId(),
      startMs: start,
      title: ClipTitle(
        text: text,
        sourceInMs: 0,
        sourceOutMs: stop - start,
        y: (.7 - (n % 6) * .22).clamp(-1.0, 1.0),
      ),
    );
    item.validate();
    _commit(project.copyWith(texts: [...project.texts, item]));
    return item;
  }

  TextItem? textItem(String? id) =>
      project.texts.where((t) => t.id == id).firstOrNull;

  /// Replaces a text item. Returns false (changing nothing) when it is unknown or invalid.
  bool updateTextItem(TextItem next) {
    final i = project.texts.indexWhere((t) => t.id == next.id);
    if (i < 0) return false;
    if (project.texts[i] == next) return true;
    try {
      next.validate();
    } on FormatException {
      return false;
    }
    _commit(
      project.copyWith(
        texts: [for (final t in project.texts) t.id == next.id ? next : t],
      ),
    );
    return true;
  }

  /// Moves or trims a text item from where it was when a timeline drag began.
  /// [kind] is 'move', 'left' or 'right'; [deltaMs] is the finger travel. The result stays inside the
  /// video (an item already past its end may keep its place) and at least [TextItem.minDurationMs]
  /// long. Trimming the start keeps keyframes on the same moments of the timeline.
  bool dragTextItem(TextItem base, String kind, int deltaMs) {
    final end = project.durationMs;
    final len = base.durationMs;
    final (int start, int stop) = switch (kind) {
      'left' => (
        (base.startMs + deltaMs)
            .clamp(0, base.endMs - TextItem.minDurationMs)
            .toInt(),
        base.endMs,
      ),
      'right' => (
        base.startMs,
        (base.endMs + deltaMs)
            .clamp(base.startMs + TextItem.minDurationMs, max(end, base.endMs))
            .toInt(),
      ),
      'move' => () {
        final s = (base.startMs + deltaMs).clamp(0, max(0, end - len)).toInt();
        return (s, s + len);
      }(),
      _ => throw ArgumentError.value(kind, 'kind'),
    };
    if (kind == 'move') {
      return updateTextItem(base.copyWith(startMs: start));
    }
    return updateTextItem(base.spanning(start, stop));
  }

  void removeTextItem(String id) {
    if (!project.texts.any((t) => t.id == id)) return;
    _commit(
      project.copyWith(
        texts: [
          for (final t in project.texts)
            if (t.id != id) t,
        ],
      ),
    );
  }

  /// A copy of a text item right after it (on the next free moment of the same lane when it fits in
  /// the video, else on top of it, a little lower). Returns null when the project is full.
  TextItem? duplicateTextItem(String id) {
    final t = textItem(id);
    if (t == null || project.texts.length >= TextItem.maxItems) return null;
    final after = t.endMs + t.durationMs <= project.durationMs;
    final copy = TextItem(
      id: newId(),
      startMs: after ? t.endMs : t.startMs,
      title: after
          ? t.title
          : t.title.copyWith(
              y: (t.title.y - .22).clamp(-1.0, 1.0),
              keys: t.title.keys.offset('y', -.22, -1, 1),
            ),
    );
    _commit(project.copyWith(texts: [...project.texts, copy]));
    return copy;
  }

  /// Splits a text item at timeline [atMs] into two that look the same as the one before.
  /// Returns the second half, or null when [atMs] is not at least [TextItem.minDurationMs] inside it.
  TextItem? splitTextItem(String id, int atMs) {
    final t = textItem(id);
    if (t == null ||
        project.texts.length >= TextItem.maxItems ||
        atMs - t.startMs < TextItem.minDurationMs ||
        t.endMs - atMs < TextItem.minDurationMs) {
      return null;
    }
    final look = t.title.look;
    // The first half keeps the in-animation, the second the out-animation, so the pair plays as one.
    final first = t.spanning(t.startMs, atMs);
    final second = t.spanning(atMs, t.endMs);
    final a = first.copyWith(
      title: first.title.copyWith(
        look: look.copyWith(animOut: TitleAnimation.none),
      ),
    );
    final b = TextItem(
      id: newId(),
      startMs: second.startMs,
      title: second.title.copyWith(
        look: look.copyWith(animIn: TitleAnimation.none),
      ),
    );
    _commit(
      project.copyWith(
        texts: [for (final x in project.texts) x.id == id ? a : x, b],
      ),
    );
    return b;
  }

  // --- Stickers: emoji, symbols and word labels on the picture. ---

  /// Adds a sticker at [startMs] for [durationMs] and returns it, or null when the project is full.
  Sticker? addSticker(
    String glyph,
    int startMs, {
    int durationMs = 3000,
    bool tint = false,
    bool label = false,
  }) {
    if (project.stickers.length >= Sticker.maxStickers) return null;
    final end = project.durationMs;
    if (end <= 0) return null;
    final start = startMs.clamp(0, max(0, end - Sticker.minDurationMs)).toInt();
    final stop = min(end, start + durationMs);
    if (stop - start < Sticker.minDurationMs) return null;
    // A new sticker lands a little off-centre so a second one does not hide the first.
    final n = project.stickers.length;
    final sticker = Sticker(
      id: newId(),
      glyph: glyph,
      startMs: start,
      endMs: stop,
      x: ((n % 5) - 2) * .12,
      y: ((n % 3) - 1) * .12,
      size: label ? 180 : 260,
      label: label,
    );
    sticker.validate();
    _commit(project.copyWith(stickers: [...project.stickers, sticker]));
    return sticker;
  }

  /// Replaces a sticker. Returns false (changing nothing) when it is unknown or invalid.
  bool updateSticker(Sticker next) {
    final i = project.stickers.indexWhere((s) => s.id == next.id);
    if (i < 0) return false;
    if (project.stickers[i] == next) return true;
    try {
      next.validate();
    } on FormatException {
      return false;
    }
    if (next.endMs > project.durationMs && project.durationMs > 0) return false;
    _commit(
      project.copyWith(
        stickers: [
          for (final s in project.stickers) s.id == next.id ? next : s,
        ],
      ),
    );
    return true;
  }

  /// Moves or trims a sticker from where it was when a timeline drag began.
  /// [kind] is 'move', 'left' or 'right'; [deltaMs] is the finger travel.
  /// The result stays inside the project and at least [Sticker.minDurationMs] long.
  bool dragSticker(Sticker base, String kind, int deltaMs) {
    final end = project.durationMs;
    final len = base.endMs - base.startMs;
    final (int start, int stop) = switch (kind) {
      'left' => (
        (base.startMs + deltaMs)
            .clamp(0, base.endMs - Sticker.minDurationMs)
            .toInt(),
        base.endMs,
      ),
      'right' => (
        base.startMs,
        (base.endMs + deltaMs)
            .clamp(base.startMs + Sticker.minDurationMs, max(end, base.endMs))
            .toInt(),
      ),
      'move' => () {
        final s = (base.startMs + deltaMs).clamp(0, max(0, end - len)).toInt();
        return (s, s + len);
      }(),
      _ => throw ArgumentError.value(kind, 'kind'),
    };
    return updateSticker(
      kind == 'left'
          ? base.trimmedStart(start)
          : base.copyWith(startMs: start, endMs: stop),
    );
  }

  void removeSticker(String id) {
    if (!project.stickers.any((s) => s.id == id)) return;
    _commit(
      project.copyWith(
        stickers: [
          for (final s in project.stickers)
            if (s.id != id) s,
        ],
      ),
    );
  }

  Sticker? duplicateSticker(String id) {
    final i = project.stickers.indexWhere((s) => s.id == id);
    if (i < 0 || project.stickers.length >= Sticker.maxStickers) return null;
    final s = project.stickers[i];
    final copy = Sticker(
      id: newId(),
      glyph: s.glyph,
      startMs: s.startMs,
      endMs: s.endMs,
      x: (s.x + .15).clamp(-1, 1).toDouble(),
      y: (s.y + .1).clamp(-1, 1).toDouble(),
      size: s.size,
      rotation: s.rotation,
      colorArgb: s.colorArgb,
      anim: s.anim,
      label: s.label,
      keys: s.keys.offset('x', .15, -1, 1).offset('y', .1, -1, 1),
    );
    _commit(project.copyWith(stickers: [...project.stickers, copy]));
    return copy;
  }

  // --- Captions: one project-level track, each change is one undo step. ---
  void _setCaptions(CaptionTrack next) {
    if (mapEquals(project.captions.toJson(), next.toJson())) return;
    _commit(project.copyWith(captions: next));
  }

  /// Adds a caption at [startMs], ending at [endMs] or the next free gap.
  /// Returns the new caption, or null when the spot is already covered.
  Caption? addCaption(String text, int startMs, {int? endMs}) {
    final limit = project.durationMs;
    final free = project.captions.freeUntil(startMs, limit);
    if (free == null) return null;
    final end = (endMs ?? startMs + 2000).clamp(startMs, free).toInt();
    if (end - startMs < Caption.minDurationMs) return null;
    final caption = Caption(
      id: newId(),
      startMs: startMs,
      endMs: end,
      text: text,
    );
    _setCaptions(
      project.captions.replace([...project.captions.captions, caption]),
    );
    return caption;
  }

  /// Returns false (changing nothing) when the edit is invalid or overlaps.
  bool updateCaption(
    String id, {
    String? text,
    int? startMs,
    int? endMs,
    String? translation,
    bool clearTranslation = false,
  }) {
    final list = project.captions.captions;
    final index = list.indexWhere((c) => c.id == id);
    if (index < 0) return false;
    try {
      final next = [...list]
        ..[index] = list[index].copyWith(
          text: text,
          startMs: startMs,
          endMs: endMs,
          translation: translation,
          clearTranslation: clearTranslation,
        );
      _setCaptions(project.captions.replace(next));
      return true;
    } on FormatException {
      return false;
    }
  }

  void removeCaption(String id) => _setCaptions(
    project.captions.replace([
      for (final c in project.captions.captions)
        if (c.id != id) c,
    ]),
  );

  /// Adds caption lines made by speech recognition as one undo step; returns how many were added.
  int addGeneratedCaptions(List<CaptionLine> lines, {required bool replace}) {
    final next = captionTrackFromLines(
      project.captions,
      lines,
      project.durationMs,
      newId,
      replace: replace,
    );
    final before = replace ? 0 : project.captions.captions.length;
    _setCaptions(next);
    return next.captions.length - before;
  }

  void clearCaptions() => _setCaptions(project.captions.replace(const []));

  void updateCaptionStyle(CaptionStyle style) =>
      _setCaptions(project.captions.withStyle(style));

  /// Replaces the whole track with SRT cues; returns how many were skipped.
  int importSrt(String source, {int offsetMs = 0}) {
    final result = Srt.parse(
      source,
      durationMs: project.durationMs,
      newId: newId,
      offsetMs: offsetMs,
    );
    if (result.captions.isEmpty) return result.skipped;
    _setCaptions(project.captions.replace(result.captions));
    return result.skipped;
  }

  /// Reads a second-language SRT and puts each cue under the caption it overlaps. Returns how many captions got one.
  int importTranslationSrt(String source) {
    final cues = Srt.parse(
      source,
      durationMs: project.durationMs,
      newId: newId,
    ).captions;
    final result = attachTranslations(project.captions.captions, cues);
    if (result.matched == 0) return 0;
    _setCaptions(project.captions.replace(result.captions));
    return result.matched;
  }

  void clearTranslations() => _setCaptions(
    project.captions.replace([
      for (final c in project.captions.captions)
        c.translation == null ? c : c.copyWith(clearTranslation: true),
    ]),
  );

  String exportSrt() => Srt.write(project.captions.captions);

  /// Replaces a clip by its [keeps] ranges (source ms). The first piece keeps
  /// the clip's identity (and incoming transition), the last carries the
  /// outgoing one. Returns false when the ranges do not describe a real cut.
  bool keepOnly(String id, List<SourceRange> keeps) {
    final clip = project.clips.where((c) => c.id == id).firstOrNull;
    if (clip == null ||
        keeps.isEmpty ||
        project.assetFor(clip).kind != MediaKind.video) {
      return false;
    }
    var previous = clip.sourceInMs;
    for (final r in keeps) {
      if (r.startMs < previous ||
          r.durationMs < 100 ||
          r.endMs > clip.sourceOutMs) {
        return false;
      }
      previous = r.endMs;
    }
    if (keeps.length == 1 &&
        keeps.single.startMs == clip.sourceInMs &&
        keeps.single.endMs == clip.sourceOutMs) {
      return false;
    }
    final pieces = [
      for (var i = 0; i < keeps.length; i++)
        clip.copyWith(
          id: i == 0 ? clip.id : newId(),
          gapBeforeMs: i == 0 ? clip.gapBeforeMs : 0,
          sourceInMs: keeps[i].startMs,
          sourceOutMs: keeps[i].endMs,
        ),
    ];
    final clips = [...project.clips];
    final index = clips.indexOf(clip);
    clips.replaceRange(index, index + 1, pieces);
    selectedId = pieces.first.id;
    _commit(
      project.copyWith(
        clips: clips,
        transitions: [
          for (final t in project.transitions)
            t.fromClipId == clip.id
                ? t.copyWith(fromClipId: pieces.last.id)
                : t,
        ],
      ),
    );
    return true;
  }

  /// Moves clip boundaries onto the beats of [grid] (already in timeline time),
  /// keeping each clip's start point and changing only how long it plays. One
  /// undo step. Returns how many cuts moved, or -1 when the edit is not
  /// possible (changed-speed clips make a boundary's time ambiguous).
  int syncCutsToBeats(BeatGrid grid, {int toleranceMs = 350}) {
    final clips = project.clips;
    if (clips.length < 2 || !grid.usable) return 0;
    if (clips.any((c) => c.retimed)) return -1;
    final starts = [for (final c in clips) project.startOf(c.id)];
    final cuts = starts.skip(1).toList();
    final snapped = BeatSync.snapCuts(
      cuts,
      grid,
      totalMs: project.durationMs,
      toleranceMs: toleranceMs,
    );
    var moved = 0;
    for (var i = 0; i < cuts.length; i++) {
      if (cuts[i] != snapped[i]) moved++;
    }
    if (moved == 0) return 0;
    final next = <TimelineClip>[];
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      if (i == clips.length - 1) {
        next.add(clip);
        continue;
      }
      final slotStart = i == 0 ? clips.first.gapBeforeMs : snapped[i - 1];
      final overlap = project.transitionAfter(clip.id)?.durationMs ?? 0;
      final length =
          snapped[i] - slotStart + overlap - clips[i + 1].gapBeforeMs;
      final asset = project.assetFor(clip);
      final out = (clip.sourceInMs + length)
          .clamp(clip.sourceInMs + 100, asset.durationMs)
          .toInt();
      next.add(clip.copyWith(sourceOutMs: out));
    }
    _commit(project.copyWith(clips: next));
    return moved;
  }

  void trim(String id, int sourceInMs, int sourceOutMs) {
    final clip = project.clips.firstWhere((clip) => clip.id == id);
    if (clip.sourceInMs == sourceInMs && clip.sourceOutMs == sourceOutMs) {
      return;
    }
    _commit(
      project.copyWith(
        clips: project.clips
            .map(
              (clip) => clip.id == id
                  ? clip.copyWith(
                      sourceInMs: sourceInMs,
                      sourceOutMs: sourceOutMs,
                    )
                  : clip,
            )
            .toList(),
      ),
    );
  }

  /// Sets several clips' source ranges in one step (slip, roll and slide edits). False when the result is not a valid project.
  bool setSourceRanges(Map<String, SourceRange2> ranges) {
    if (ranges.isEmpty) return false;
    try {
      final next = project.copyWith(
        clips: [
          for (final c in project.clips)
            ranges[c.id] == null
                ? c
                : c.copyWith(
                    sourceInMs: ranges[c.id]!.inMs,
                    sourceOutMs: ranges[c.id]!.outMs,
                  ),
        ],
      );
      if (project.clips.every(
        (c) =>
            ranges[c.id] == null ||
            (ranges[c.id]!.inMs == c.sourceInMs &&
                ranges[c.id]!.outMs == c.sourceOutMs),
      )) {
        return true;
      }
      _commit(next);
      return true;
    } on FormatException {
      return false;
    }
  }

  /// Points an asset at a new file after the original went missing. Returns the reason it cannot be used, or null on success.
  String? relinkAsset(String assetId, MediaAsset candidate) {
    final old = project.assets.where((a) => a.id == assetId).firstOrNull;
    if (old == null) return 'That media is not part of this project.';
    final problem = MediaRelink.problem(
      old,
      candidate,
      MediaRelink.requiredDurationMs(project, assetId),
    );
    if (problem != null) return problem;
    final adopted = MediaRelink.adopt(old, candidate);
    try {
      _commit(
        project.copyWith(
          assets: [
            for (final a in project.assets) a.id == assetId ? adopted : a,
          ],
        ),
      );
    } on FormatException {
      return 'That file does not fit this project.';
    }
    return null;
  }

  // ---- adjustment layers

  /// Adds a layer over [startMs]..[startMs]+[lengthMs], clamped to the timeline. Null when there is no room or too many.
  AdjustmentLayer? addAdjustment(
    int startMs, {
    int lengthMs = 3000,
    AdjustmentPreset? preset,
  }) {
    if (project.adjustments.length >= AdjustmentLayer.maxLayers ||
        project.durationMs < 200) {
      return null;
    }
    final start = startMs.clamp(0, project.durationMs - 100);
    final end = min(project.durationMs, start + lengthMs);
    var layer = AdjustmentLayer(id: newId(), startMs: start, endMs: end);
    if (preset != null) layer = preset.applyTo(layer);
    _commit(project.copyWith(adjustments: [...project.adjustments, layer]));
    return layer;
  }

  void updateAdjustment(AdjustmentLayer layer) {
    try {
      layer.validate();
    } on FormatException {
      return;
    }
    _commit(
      project.copyWith(
        adjustments: [
          for (final a in project.adjustments) a.id == layer.id ? layer : a,
        ],
      ),
    );
  }

  void removeAdjustment(String id) => _commit(
    project.copyWith(
      adjustments: [
        for (final a in project.adjustments)
          if (a.id != id) a,
      ],
    ),
  );

  // ---- markers

  /// Drops a marker at [timeMs]. Tapping again within ~0.1 s removes it instead, so the button toggles.
  TimelineMarker? toggleMarker(int timeMs) {
    final near = Markers.near(project.markers, timeMs);
    if (near != null) {
      _commit(
        project.copyWith(
          markers: [
            for (final m in project.markers)
              if (m.id != near.id) m,
          ],
        ),
      );
      return null;
    }
    if (project.markers.length >= TimelineMarker.maxMarkers) return null;
    final marker = TimelineMarker(
      id: newId(),
      timeMs: timeMs.clamp(0, max(0, project.durationMs)),
    );
    _commit(project.copyWith(markers: [...project.markers, marker]));
    return marker;
  }

  void updateMarker(String id, {String? label, int? timeMs, int? colorArgb}) {
    final label0 = label?.trim();
    if (label0 != null && label0.length > TimelineMarker.maxLabel) return;
    _commit(
      project.copyWith(
        markers: [
          for (final m in project.markers)
            m.id == id
                ? m.copyWith(
                    label: label0,
                    timeMs: timeMs?.clamp(0, max(0, project.durationMs)),
                    colorArgb: colorArgb,
                  )
                : m,
        ],
      ),
    );
  }

  void removeMarker(String id) => _commit(
    project.copyWith(
      markers: [
        for (final m in project.markers)
          if (m.id != id) m,
      ],
    ),
  );

  bool split(int timelineMs) {
    final clip = selected;
    if (clip == null) return false;
    final cut = ClipCut.at(project, clip, timelineMs);
    if (cut == null) return false;
    final sourceCut = cut.sourceMs;
    final clips = [...project.clips];
    final index = clips.indexOf(clip);
    // A cut group becomes two plain clips: each half could not restore
    // only its own share of the clips inside.
    final right = clip.copyWith(
      id: newId(),
      sourceInMs: sourceCut,
      gapBeforeMs: 0,
      clearCompound: true,
    );
    clips.replaceRange(index, index + 1, [
      clip.copyWith(sourceOutMs: sourceCut, clearCompound: true),
      right,
    ]);
    selectedId = right.id;
    _commit(
      project.copyWith(
        clips: clips,
        transitions: [
          for (final t in project.transitions)
            t.fromClipId == clip.id ? t.copyWith(fromClipId: right.id) : t,
        ],
      ),
    );
    return true;
  }

  void removeSelected() {
    if (selected == null) return;
    _commit(
      _withoutLinkedSounds(
        project.copyWith(
          clips: project.clips.where((clip) => clip.id != selectedId).toList(),
        ),
        {selectedId!},
      ),
    );
  }

  /// [p] without the sounds linked to the deleted clips [ids].
  PikoProject _withoutLinkedSounds(PikoProject p, Set<String> ids) =>
      p.audioClips.any((s) => ids.contains(s.link?.clipId))
      ? p.copyWith(
          audioClips: [
            for (final s in p.audioClips)
              if (!ids.contains(s.link?.clipId)) s,
          ],
        )
      : p;

  /// Locks or unlocks the timeline row [key] (a [TrackLock] key), as one undo step. Returns whether
  /// it is locked now (a row with nothing on it can't stay locked).
  bool toggleTrackLock(String key) {
    if (!TrackLock.valid(key)) throw ArgumentError('Unknown timeline row.');
    final locked = {...project.lockedTracks};
    if (!locked.remove(key)) locked.add(key);
    _commit(project.copyWith(lockedTracks: locked));
    return project.lockedTracks.contains(key);
  }

  /// Lets a linked sound go its own way (one undo step).
  void unlinkSound(String id) {
    final sound = project.audioClips.where((s) => s.id == id).firstOrNull;
    if (sound?.link == null) return;
    _commit(
      project.copyWith(
        audioClips: [
          for (final s in project.audioClips)
            s.id == id ? s.copyWith(clearLink: true) : s,
        ],
      ),
    );
  }

  /// Gives a muted clip its own sound back and removes the sounds taken out of it (one undo step), so
  /// the sound is not heard twice. Returns how many sounds went.
  int restoreClipSound(String clipId) {
    final clip = project.clips.firstWhere((c) => c.id == clipId);
    final linked = [
      for (final s in project.audioClips)
        if (s.link?.clipId == clipId && linkedPlacement(project, s) != null)
          s.id,
    ];
    if (!clip.muted && linked.isEmpty) return 0;
    _commit(
      project.copyWith(
        clips: [
          for (final c in project.clips)
            c.id == clipId ? c.copyWith(muted: false) : c,
        ],
        audioClips: [
          for (final s in project.audioClips)
            if (!linked.contains(s.id)) s,
        ],
      ),
    );
    return linked.length;
  }

  // ------------------------------------------------ several clips at once ----

  /// [ids] that are main-track clips, in timeline order.
  List<String> inTimelineOrder(Iterable<String> ids) {
    final set = ids.toSet();
    return [
      for (final c in project.clips)
        if (set.contains(c.id)) c.id,
    ];
  }

  /// Deletes every clip in [ids] as one undo step. Returns how many went.
  int removeClips(Iterable<String> ids) {
    final set = ids.toSet();
    final kept = project.clips.where((c) => !set.contains(c.id)).toList();
    final gone = project.clips.length - kept.length;
    if (gone == 0) return 0;
    if (set.contains(selectedId)) {
      final first = project.clips.indexWhere((c) => set.contains(c.id));
      selectedId = kept.isEmpty ? null : kept[min(first, kept.length - 1)].id;
    }
    _commit(_withoutLinkedSounds(project.copyWith(clips: kept), set));
    return gone;
  }

  /// Moves the clips [ids], in timeline order, as one block to the cut nearest [atMs] (the start of a
  /// clip or the end). Inside the block there are no gaps; joins between picked neighbours stay, other
  /// joins of the moved clips go. Returns false when the clips are already there.
  bool moveClips(Iterable<String> ids, int atMs) {
    final order = inTimelineOrder(ids);
    if (order.isEmpty || order.length == project.clips.length) return false;
    final picked = order.toSet();
    final starts = project.timeline.startsMs;
    final cuts = [...starts, project.durationMs];
    var nearest = 0;
    for (var k = 1; k < cuts.length; k++) {
      if ((cuts[k] - atMs).abs() < (cuts[nearest] - atMs).abs()) nearest = k;
    }
    final before = [
      for (var k = 0; k < nearest; k++)
        if (!picked.contains(project.clips[k].id)) k,
    ].length;
    final rest = [
      for (final c in project.clips)
        if (!picked.contains(c.id)) c,
    ];
    final block = [
      for (final c in project.clips)
        if (picked.contains(c.id))
          c.gapBeforeMs == 0 ? c : c.copyWith(gapBeforeMs: 0),
    ];
    final clips = [...rest]..insertAll(before, block);
    final same = [
      for (var k = 0; k < clips.length; k++) clips[k].id == project.clips[k].id,
    ].every((v) => v);
    if (same &&
        block.every(
          (c) => identical(c, project.clips.firstWhere((o) => o.id == c.id)),
        )) {
      return false;
    }
    _commit(project.copyWith(clips: clips));
    return true;
  }

  /// Puts copies of the clips in [ids], in timeline order, straight after the last of them, as one undo
  /// step. Transitions between neighbours in the set are copied too. Returns the copies' ids.
  List<String> duplicateClips(Iterable<String> ids) {
    final order = inTimelineOrder(ids);
    if (order.isEmpty) return const [];
    final copyOf = {for (final id in order) id: newId()};
    final byId = {for (final c in project.clips) c.id: c};
    final last = project.clips.indexWhere((c) => c.id == order.last);
    final copies = [
      for (final id in order)
        byId[id]!.copyWith(id: copyOf[id], gapBeforeMs: 0),
    ];
    final clips = [...project.clips]..insertAll(last + 1, copies);
    final transitions = [
      ...project.transitions,
      for (var i = 0; i + 1 < order.length; i++)
        ...project.transitions
            .where(
              (t) => t.fromClipId == order[i] && t.toClipId == order[i + 1],
            )
            .map(
              (t) => t.copyWith(
                fromClipId: copyOf[order[i]],
                toClipId: copyOf[order[i + 1]],
              ),
            ),
    ];
    _commit(project.copyWith(clips: clips, transitions: transitions));
    return [for (final id in order) copyOf[id]!];
  }

  /// Turns the own sound of the clips in [ids] off or on (photos have none) as one undo step.
  /// Returns how many changed.
  int setClipsMuted(Iterable<String> ids, bool muted) {
    final set = ids.toSet();
    var changed = 0;
    final clips = [
      for (final c in project.clips)
        if (set.contains(c.id) &&
            c.muted != muted &&
            project.assetFor(c).kind == MediaKind.video)
          () {
            changed++;
            return c.copyWith(muted: muted);
          }()
        else
          c,
    ];
    if (changed > 0) _commit(project.copyWith(clips: clips));
    return changed;
  }

  /// Gives the videos in [ids] one speed (ending any speed curve) as one undo step. Photos are left as
  /// they are. Returns how many changed.
  int setClipsSpeed(Iterable<String> ids, ClipSpeed speed) {
    final set = ids.toSet();
    var changed = 0;
    final clips = [
      for (final c in project.clips)
        if (set.contains(c.id) &&
            project.assetFor(c).kind == MediaKind.video &&
            (c.speed != speed || c.speedCurve != null))
          () {
            changed++;
            return c.copyWith(speed: speed, clearSpeedCurve: true);
          }()
        else
          c,
    ];
    if (changed > 0) _commit(project.copyWith(clips: clips));
    return changed;
  }

  /// Gives the clips in [ids] the filter, effects, colour and grade (with its LUT) of clip [fromId], as
  /// one undo step. As with a saved look, their effect keys and keyed grades go. Returns how many changed.
  int matchLook(String fromId, Iterable<String> ids) {
    final from = project.clips.firstWhere((c) => c.id == fromId);
    final look = LookPreset.of(from, 'match', id: 'match');
    final set = ids.toSet()..remove(fromId);
    var changed = 0;
    final clips = [
      for (final c in project.clips)
        if (set.contains(c.id))
          () {
            final next = look.applyTo(c).copyWith(grade: from.grade);
            if (sameLook(c, next) &&
                jsonEncode(c.grade.toJson()) ==
                    jsonEncode(next.grade.toJson())) {
              return c;
            }
            changed++;
            return next;
          }()
        else
          c,
    ];
    if (changed > 0) _commit(project.copyWith(clips: clips));
    return changed;
  }

  /// The first index and count of [ids] when they are neighbours on the main track with no gaps
  /// between them, so they can become one group; null otherwise.
  (int, int)? groupRun(Iterable<String> ids) {
    final order = inTimelineOrder(ids);
    if (order.length < CompoundSource.minClips) return null;
    final first = project.clips.indexWhere((c) => c.id == order.first);
    for (var i = 0; i < order.length; i++) {
      if (project.clips[first + i].id != order[i]) return null;
    }
    return Compounds.canGroup(project, first, order.length)
        ? (first, order.length)
        : null;
  }

  /// Inserts a copy of the selected clip right after it (one undo step).
  void duplicateSelected() {
    final clip = selected;
    if (clip == null) return;
    final index = project.clips.indexOf(clip);
    final copy = clip.copyWith(id: newId(), gapBeforeMs: 0);
    final clips = [...project.clips]..insert(index + 1, copy);
    _commit(project.copyWith(clips: clips));
    selectedId = copy.id;
    notifyListeners();
  }

  /// Puts a copy of a music or voice clip straight after the original.
  void duplicateSound(bool voice, String id) {
    final clip = project.sounds(voice).where((c) => c.id == id).firstOrNull;
    if (clip == null) return;
    final slot = placeOnTracks(
      spansPerTrack: _soundSpansByTrack(voice),
      limit: maxSoundTracks,
      desired: clip.endMs,
      durationMs: clip.durationMs,
      maxStart: 1 << 40,
      preferTrack: clip.track,
    );
    if (slot == null) return;
    final copy = clip.copyWith(
      id: newId(),
      startMs: slot.start,
      track: slot.track,
      clearLink: true,
    );
    _commit(_withSounds(voice, [...project.sounds(voice), copy]));
  }

  /// Renaming is not an editing step: it is saved but not put on the undo list.
  void rename(String name) {
    final clean = name.trim();
    if (clean.isEmpty || clean == project.name) return;
    final next = project.copyWith(name: clean);
    for (var i = 0; i < _undo.length; i++) {
      _undo[i] = _undo[i].copyWith(name: clean);
    }
    for (var i = 0; i < _redo.length; i++) {
      _redo[i] = _redo[i].copyWith(name: clean);
    }
    project = next;
    _persist();
    notifyListeners();
  }

  void moveSelected(int delta) {
    final clip = selected;
    if (clip == null) return;
    final clips = [...project.clips];
    final index = clips.indexOf(clip);
    final destination = index + delta;
    if (destination < 0 || destination >= clips.length) return;
    clips.removeAt(index);
    clips.insert(destination, clip);
    _commit(project.copyWith(clips: clips));
  }

  void undo() {
    if (!canUndo || _txBase != null) return;
    _redo.add(project);
    project = _undo.removeLast().copyWith();
    _repairSelection();
    _persist();
    notifyListeners();
  }

  void redo() {
    if (!canRedo || _txBase != null) return;
    _undo.add(project);
    project = _redo.removeLast().copyWith();
    _repairSelection();
    _persist();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
