import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/audio_edit.dart';
import '../domain/project.dart';
import '../domain/video_placement.dart';
import '../media/waveforms.dart';
import 'audio_waveform.dart';
import 'theme.dart';

enum TimelineSelection { none, clip, text, overlay, sound, transition }

enum DragPhase { start, update, end }

enum _RowKind { overlay, sticker, texts, text, video, sound }

/// Stickers packed into lanes so two at the same moment sit one above the other.
List<List<Sticker>> stickerLanes(List<Sticker> stickers) {
  final lanes = <List<Sticker>>[];
  final ordered = [...stickers]..sort((a, b) => a.startMs.compareTo(b.startMs));
  for (final s in ordered) {
    final lane = lanes.where((l) => l.last.endMs <= s.startMs).firstOrNull;
    if (lane != null) {
      lane.add(s);
    } else {
      lanes.add([s]);
    }
  }
  return lanes;
}

/// One horizontal band of the timeline: a video layer track, the main video,
/// the text strip, or a music/voice track. A ghost row is the empty "new track"
/// that appears while a clip is being carried.
class _Row {
  const _Row(
    this.kind,
    this.height, {
    this.track = 0,
    this.voice = false,
    this.ghost = false,
    this.label = '',
    this.tooltip = '',
  });
  final _RowKind kind;
  final double height;
  final int track;
  final bool voice, ghost;
  final String label, tooltip;

  /// Stable across layout changes, so a row (and the clip being held in it)
  /// keeps its widgets when an empty "new track" row appears beside it.
  String get key =>
      '${kind.name}-${voice ? 'v' : 'm'}-$track${ghost ? '-new' : ''}';

  /// The [TrackLock] key of this row, or null for rows that can't be locked (text, stickers, a
  /// "new track" ghost).
  String? get lockKey => ghost
      ? null
      : switch (kind) {
          _RowKind.video => TrackLock.video,
          _RowKind.overlay => TrackLock.overlay(track),
          _RowKind.sound => TrackLock.sound(voice, track),
          _ => null,
        };
}

/// A clip held down and carried to another time or track.
class _Lift {
  _Lift({
    required this.overlay,
    required this.voice,
    required this.id,
    required this.startMs,
    required this.durationMs,
    required this.track,
    this.mainVideo = false,
    this.longPress = true,
    int? collisionDurationMs,
  }) : collisionDurationMs = collisionDurationMs ?? durationMs;
  final bool overlay, voice;
  final bool mainVideo;
  final bool longPress;
  final String id;
  final int startMs, durationMs, track;
  final int collisionDurationMs;
  bool valid = true;
  int rowIndex = 0;
  double dx = 0, dy = 0;
}

/// Video, text, overlay, music and voice share one scale, scroll position and
/// playhead. Taps select, drags trim/move/scrub, two fingers zoom.
class TimelineViewportController extends ValueNotifier<double> {
  TimelineViewportController({double scale = 55}) : super(scale.clamp(20, 260));
  void zoom(double factor) => value = (value * factor).clamp(20, 260);
}

class ProjectTimeline extends StatefulWidget {
  const ProjectTimeline({
    super.key,
    required this.project,
    required this.positionMs,
    this.position,
    required this.selection,
    required this.selectedId,
    required this.enabled,
    required this.follow,
    required this.onSelectClip,
    required this.onSelectText,
    required this.onSelectOverlay,
    required this.onSelectSound,
    required this.onSelectTransition,
    required this.onDeselect,
    required this.onScrub,
    required this.onReorder,
    required this.onMoveAudio,
    required this.onClipEdge,
    required this.onTitleEdge,
    required this.onOverlayDrag,
    required this.onAddMedia,
    this.onMoveOverlay,
    this.onLiftChanged,
    this.onMoveVideoToOverlay,
    this.onMoveOverlayToVideo,
    this.onMoveSoundTo,
    this.selectedVoice = false,
    this.selectedTransitionFrom,
    this.onBeginAudioMove,
    this.onTrimAudio,
    this.waveforms = const {},
    this.snapping = true,
    this.initialScale = 55,
    this.onToggleMarker,
    this.onMarkers,
    this.viewport,
    this.onMoveVideo,
    this.onSelectSticker,
    this.selectedStickerId,
    this.onStickerDrag,
    this.onSelectTextItem,
    this.selectedTextItemId,
    this.onTextItemDrag,
    this.picked,
    this.onToggleLock,
    this.onLockedTap,
  });
  final TimelineViewportController? viewport;

  /// A tap on a row's label (V1, V2, A1…) locks or unlocks that row ([TrackLock] key).
  final ValueChanged<String>? onToggleLock;

  /// A tap on a locked row, with the row's label: nothing on it reacts.
  final ValueChanged<String>? onLockedTap;

  /// Main-track clips ticked while several are being picked; null when not picking. While picking,
  /// a tap on a clip reports it through [onSelectClip] and clips can't be dragged.
  final Set<String>? picked;

  /// Tap a sticker tile on its row (null leaves the row read-only).
  final ValueChanged<String>? onSelectSticker;
  final String? selectedStickerId;

  /// Drag the selected sticker tile. kind: 'move', 'left', 'right'; the travel
  /// is in timeline milliseconds since the drag began.
  final void Function(String id, String kind, DragPhase, double deltaMs)?
  onStickerDrag;

  /// Tap a text item on the texts row (null leaves the row read-only).
  final ValueChanged<String>? onSelectTextItem;
  final String? selectedTextItemId;

  /// Drag the selected text item: as [onStickerDrag].
  final void Function(String id, String kind, DragPhase, double deltaMs)?
  onTextItemDrag;
  final void Function(String id, int startMs)? onMoveVideo;

  /// Tap the ruler flag: add (or remove) a marker at the playhead. Long press opens the list.
  final VoidCallback? onToggleMarker, onMarkers;
  final bool snapping;
  final double initialScale;
  final PikoProject project;
  final int positionMs;

  /// Live playhead. While playing, the position changes several times a second;
  /// listening to it here moves only the playhead instead of rebuilding every
  /// clip tile. When null, [positionMs] is used.
  final ValueListenable<int>? position;
  final TimelineSelection selection;
  final String? selectedId; // clip id (clip / text) or sound id
  final bool selectedVoice;
  final String? selectedTransitionFrom;
  final bool enabled, follow;
  final ValueChanged<String> onSelectClip, onSelectText, onSelectTransition;
  final VoidCallback onDeselect, onAddMedia;
  final ValueChanged<String> onSelectOverlay;

  /// A layer was lifted and dropped: new start and track (0 = V2). A track equal
  /// to the current track count means a new one on top.
  final void Function(String id, int startMs, int track)? onMoveOverlay;

  /// A clip was picked up (true) or put down (false); the editor frees room.
  final ValueChanged<bool>? onLiftChanged;

  /// A main-track clip was lifted onto a layer row (V2 and up).
  final void Function(String id, int startMs, int track)? onMoveVideoToOverlay;

  /// A layer was lifted down onto the main track (V1).
  final void Function(String id, int startMs)? onMoveOverlayToVideo;

  /// A sound was lifted and dropped on [track] of the music or voice lane.
  final void Function(
    bool voice,
    String id,
    int startMs,
    bool toVoice,
    int track,
  )?
  onMoveSoundTo;
  final void Function(bool voice, String id) onSelectSound;

  /// Scrub: phase + timeline position.
  final void Function(DragPhase, int) onScrub;
  final void Function(String, int) onReorder;
  final void Function(bool, String, int) onMoveAudio;

  /// Edge drags report the finger travel in timeline milliseconds since start.
  final void Function(String id, bool leading, DragPhase, double deltaMs)
  onClipEdge;
  final void Function(String id, bool leading, DragPhase, double deltaMs)
  onTitleEdge;

  /// kind: 'move', 'left', 'right'.
  final void Function(String id, String kind, DragPhase, double deltaMs)
  onOverlayDrag;
  final VoidCallback? onBeginAudioMove;
  final void Function(bool, AudioClip)? onTrimAudio;
  final Map<String, WaveformEntry> waveforms;
  @override
  State<ProjectTimeline> createState() => _ProjectTimelineState();

  /// Height the ruler and every track need, so a host can give the timeline room.
  static double heightFor(PikoProject project) =>
      _ProjectTimelineState._rulerH +
      _ProjectTimelineState._layoutRows(
        project,
        null,
      ).fold<double>(0, (a, r) => a + r.height);
}

class _ProjectTimelineState extends State<ProjectTimeline> {
  late double _scale = widget.viewport?.value ?? widget.initialScale;
  PikoProject? _linksOf;
  Set<String> _linkedClips = const {};

  /// Main-track clips whose sound was taken out and still follows them.
  Set<String> get linkedClips {
    if (!identical(_linksOf, widget.project)) {
      _linksOf = widget.project;
      _linkedClips = clipsWithLinkedSound(widget.project);
    }
    return _linkedClips;
  }

  AudioEditDraft? _draft;
  bool? _dragVoice;
  String? _dragId;
  AudioDrag? _drag;
  AudioClip? _baseClip;
  PikoProject? _baseProject;
  double _deltaMs = 0;
  final _scroll = ScrollController();
  final _vScroll = ScrollController();
  final _viewKey = GlobalKey();
  Timer? _edgeTimer;
  Offset _liftGlobal = Offset.zero;
  double _liftStartScroll = 0;
  double _liftStartHorizontal = 0;
  PikoProject? _liftBaseProject;
  final _ruler = ScrollController();
  double _viewportWidth = 0;
  final Map<int, Offset> _pointers = {};
  double _pinchStartDistance = 0, _pinchStartScale = 55;
  double _edgeTravel = 0;

  static const _rulerH = 24.0;
  static const _videoH = 52.0;
  static const _textH = 26.0;
  static const _stickerLaneH = 24.0;
  static const _overlayH = 36.0;
  static const _audioH = 42.0;
  static const _gutter = 32.0;

  /// A clip held down and dragged to another row or time.
  _Lift? _lift;
  int? _liftSnapMs;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrollChanged);
    widget.position?.addListener(_positionTick);
    widget.viewport?.addListener(_zoomRequested);
  }

  int get _pos => widget.position?.value ?? widget.positionMs;

  void _zoomRequested() => _setScale(widget.viewport!.value);

  void _setScale(double next) {
    if ((next - _scale).abs() <= .5) return;
    final anchor = _pos / 1000;
    final screenX = anchor * _scale - (_scroll.hasClients ? _scroll.offset : 0);
    setState(() => _scale = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(
        (anchor * next - screenX).clamp(0, _scroll.position.maxScrollExtent),
      );
    });
    if (widget.viewport?.value != next) widget.viewport?.value = next;
  }

  void _positionTick() {
    if (widget.follow && _lift == null && _drag == null) _followPlayhead();
  }

  void _scrollChanged() {
    if (_ruler.hasClients && _ruler.offset != _scroll.offset) {
      _ruler.jumpTo(
        _scroll.offset.clamp(0, _ruler.position.maxScrollExtent).toDouble(),
      );
    }
    // Only waveforms depend on the scroll offset (they draw the visible part),
    // and they are given a margin, so rebuild once the view has moved a little
    // rather than on every scroll frame.
    if (!mounted) return;
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    final hasWaveforms =
        widget.project.audioClips.isNotEmpty ||
        widget.project.voiceClips.isNotEmpty;
    if (hasWaveforms && (offset - _builtOffset).abs() > _waveMargin / 2) {
      setState(() {});
    }
  }

  /// Scroll offset at the last build, and how far past the view waveforms draw.
  double _builtOffset = 0;
  static const _waveMargin = 320.0;

  @override
  void dispose() {
    widget.position?.removeListener(_positionTick);
    widget.viewport?.removeListener(_zoomRequested);
    _edgeTimer?.cancel();
    _vScroll.dispose();
    _scroll.dispose();
    _ruler.dispose();
    super.dispose();
  }

  void _clearDrag() {
    _draft = null;
    _dragVoice = null;
    _dragId = null;
    _drag = null;
    _baseClip = null;
    _baseProject = null;
    _deltaMs = 0;
    if (_lift == null) {
      _edgeTimer?.cancel();
      _edgeTimer = null;
    }
  }

  @override
  void didUpdateWidget(ProjectTimeline old) {
    super.didUpdateWidget(old);
    if (old.viewport != widget.viewport) {
      old.viewport?.removeListener(_zoomRequested);
      widget.viewport?.addListener(_zoomRequested);
    }
    if (_drag != null &&
        (!widget.enabled || !identical(_baseProject, widget.project))) {
      _clearDrag();
    }
    if (_lift != null &&
        (!widget.enabled || !identical(widget.project, _liftBaseProject))) {
      _edgeTimer?.cancel();
      _edgeTimer = null;
      _lift = null;
      _liftSnapMs = null;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.onLiftChanged?.call(false),
      );
    }
    if (!identical(old.position, widget.position)) {
      old.position?.removeListener(_positionTick);
      widget.position?.addListener(_positionTick);
    }
    if (widget.follow &&
        widget.position == null &&
        old.positionMs != widget.positionMs) {
      _followPlayhead();
    }
  }

  void _followPlayhead() {
    if (!_scroll.hasClients || _viewportWidth <= 0) return;
    final x = _pos / 1000 * _scale;
    final left = _scroll.offset, right = left + _viewportWidth;
    if (x < left + 16 || x > right - 48) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        _scroll.jumpTo(
          (x - _viewportWidth * .3)
              .clamp(0, _scroll.position.maxScrollExtent)
              .toDouble(),
        );
      });
    }
  }

  bool _locked(_Row r) =>
      r.lockKey != null && widget.project.lockedTracks.contains(r.lockKey);

  static int _trackCount(Iterable<int> tracks) =>
      tracks.isEmpty ? 0 : tracks.reduce(max) + 1;

  /// Rows top to bottom: video layers (highest first), text, main video, then
  /// the music and voice tracks. While a clip is carried, an empty row is
  /// offered after the last track it may be dropped on.
  static List<_Row> _layoutRows(PikoProject p, _Lift? lift) {
    final overlays = p.overlayTrackCount;
    final newOverlay =
        lift != null &&
        (lift.overlay || lift.mainVideo) &&
        overlays < maxOverlayTracks;
    final music = _trackCount(p.audioClips.map((c) => c.track));
    final voice = _trackCount(p.voiceClips.map((c) => c.track));
    final carryingSound = lift != null && !lift.overlay && !lift.mainVideo;
    final rows = <_Row>[];
    for (var t = overlays + (newOverlay ? 1 : 0) - 1; t >= 0; t--) {
      rows.add(
        _Row(
          _RowKind.overlay,
          _overlayH,
          track: t,
          ghost: t >= overlays,
          label: 'V${t + 2}',
          tooltip: 'Overlay',
        ),
      );
    }
    if (p.stickers.isNotEmpty) {
      rows.add(
        _Row(
          _RowKind.sticker,
          stickerLanes(p.stickers).length * _stickerLaneH,
          tooltip: 'Stickers',
        ),
      );
    }
    if (p.texts.isNotEmpty) {
      rows.add(
        _Row(
          _RowKind.texts,
          textLanes(p.texts).length * _stickerLaneH,
          tooltip: 'Text',
        ),
      );
    }
    if (p.clips.any((c) => c.title != null)) {
      rows.add(const _Row(_RowKind.text, _textH, tooltip: 'Clip text'));
    }
    rows.add(
      const _Row(_RowKind.video, _videoH, label: 'V1', tooltip: 'Video'),
    );
    var n = 0;
    for (final voiceLane in [false, true]) {
      final count = voiceLane ? voice : music;
      for (var t = 0; t < count; t++) {
        rows.add(
          _Row(
            _RowKind.sound,
            _audioH,
            track: t,
            voice: voiceLane,
            label: 'A${++n}',
            tooltip: voiceLane ? 'Voice' : 'Music',
          ),
        );
      }
      if (carryingSound && count < maxSoundTracks) {
        rows.add(
          _Row(
            _RowKind.sound,
            _audioH,
            track: count,
            voice: voiceLane,
            ghost: true,
            tooltip: voiceLane ? 'voice' : 'music',
          ),
        );
      }
    }
    return rows;
  }

  double _rowTop(List<_Row> rows, int index) =>
      rows.take(index).fold<double>(0, (a, r) => a + r.height);

  void _liftBegin({
    required bool overlay,
    required bool voice,
    required String id,
    required int track,
    required int startMs,
    required int durationMs,
    bool mainVideo = false,
    bool longPress = true,
    int? collisionDurationMs,
  }) {
    if (!widget.enabled) return;
    widget.onBeginAudioMove?.call();
    HapticFeedback.mediumImpact();
    final lift = _Lift(
      overlay: overlay,
      voice: voice,
      id: id,
      track: track,
      startMs: startMs,
      durationMs: durationMs,
      mainVideo: mainVideo,
      longPress: longPress,
      collisionDurationMs: collisionDurationMs,
    );
    final rows = _layoutRows(widget.project, lift);
    lift.rowIndex = rows.indexWhere(
      (r) =>
          !r.ghost &&
          (mainVideo
              ? r.kind == _RowKind.video
              : overlay
              ? r.kind == _RowKind.overlay && r.track == track
              : r.kind == _RowKind.sound &&
                    r.voice == voice &&
                    r.track == track),
    );
    if (lift.rowIndex < 0) return;
    _liftStartScroll = _vScroll.hasClients ? _vScroll.offset : 0;
    _liftStartHorizontal = _scroll.hasClients ? _scroll.offset : 0;
    _liftBaseProject = widget.project;
    setState(() {
      _lift = lift;
      _liftSnapMs = null;
    });
    widget.onLiftChanged?.call(true);
  }

  /// Where the carried clip would land right now: its start time and the row
  /// whose centre is nearest the finger.
  ({int startMs, int rowIndex}) _liftTarget(_Lift l) {
    final rows = _layoutRows(widget.project, l);
    // The finger's travel plus however far the tracks have scrolled under it.
    final scrolled =
        (_vScroll.hasClients ? _vScroll.offset : 0) - _liftStartScroll;
    final centreY =
        _rowTop(rows, l.rowIndex) +
        rows[l.rowIndex].height / 2 +
        l.dy +
        scrolled;
    var best = l.rowIndex;
    var bestDistance = double.infinity;
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final eligible = l.mainVideo || l.overlay
          ? r.kind == _RowKind.video || r.kind == _RowKind.overlay
          : r.kind == _RowKind.sound;
      if (!eligible || _locked(r)) continue;
      // Pulling a main clip clearly upward means "put it on a layer", so V1
      // stops being a candidate and the nearest layer (or new track) wins.
      if (l.mainVideo && r.kind == _RowKind.video && l.dy + scrolled < -36) {
        continue;
      }
      final distance = (_rowTop(rows, i) + r.height / 2 - centreY).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = i;
      }
    }
    final horizontalTravel =
        l.dx + (_scroll.hasClients ? _scroll.offset : 0) - _liftStartHorizontal;
    var start = max(0, (l.startMs + horizontalTravel / _scale * 1000).round());
    final wanted = start;
    final target = rows[best];
    final points = <int>{
      0,
      _pos,
      widget.project.durationMs,
      for (var i = 0; i < widget.project.clips.length; i++) ...[
        if (!l.mainVideo || widget.project.clips[i].id != l.id) ...[
          widget.project.timeline.startsMs[i],
          widget.project.timeline.startsMs[i] +
              widget.project.clips[i].durationMs,
        ],
      ],
      if (!target.ghost && target.kind == _RowKind.overlay)
        for (final o in widget.project.overlaysOn(target.track))
          if (o.id != l.id) ...[o.startMs, o.endMs],
      if (!target.ghost && target.kind == _RowKind.sound)
        for (final c in widget.project.sounds(target.voice))
          if (c.track == target.track && c.id != l.id) ...[c.startMs, c.endMs],
    };
    int? snapped;
    if (widget.snapping) {
      var nearest = 8 / _scale * 1000;
      for (final point in points) {
        for (final edge in [0, l.durationMs]) {
          final candidate = point - edge;
          final d = (candidate - wanted).abs().toDouble();
          if (candidate >= 0 && d <= nearest) {
            nearest = d;
            start = candidate;
            snapped = point;
          }
        }
      }
    }
    l.valid = true;
    if (l.mainVideo && target.kind == _RowKind.video) {
      start = VideoPlacement.move(widget.project, l.id, start).startMs;
    } else if (l.mainVideo || l.overlay) {
      // Layers (and clips lifted onto one) are checked when they are dropped.
    } else {
      final available = freeStart(
        others: [
          for (final c in widget.project.sounds(target.voice))
            if (c.track == target.track &&
                (target.voice != l.voice || c.id != l.id))
              (c.startMs, c.endMs),
        ],
        desired: start,
        durationMs: l.collisionDurationMs,
        maxStart: max(0, widget.project.durationMs - 100),
      );
      l.valid = available != null;
      if (available != null) start = available;
    }
    if (start != wanted &&
        snapped != start &&
        snapped != start + l.durationMs) {
      snapped = null;
    }
    _liftSnapMs = snapped;
    return (startMs: start, rowIndex: best);
  }

  void _liftMove(Offset offset, Offset global) {
    final lift = _lift;
    if (lift == null) return;
    _liftGlobal = global;
    _edgeTimer ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _edgeScroll(),
    );
    setState(() {
      lift
        ..dx = offset.dx
        ..dy = offset.dy;
    });
  }

  /// Keep time and tracks moving under the finger at the viewport edges.
  void _edgeScroll() {
    if ((_lift == null && _drag == null) || !_vScroll.hasClients) return;
    final box = _viewKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final point = box.globalToLocal(_liftGlobal);
    final y = point.dy;
    const zone = 32.0;
    var step = 0.0;
    if (y > box.size.height - zone) {
      step = min(10.0, (y - (box.size.height - zone)) / 3 + 1);
    } else if (y < zone) {
      step = -min(10.0, (zone - y) / 3 + 1);
    }
    if (_scroll.hasClients) {
      final x = point.dx - _gutter;
      final horizontal = x > _viewportWidth - zone
          ? min(12.0, (x - (_viewportWidth - zone)) / 3 + 1)
          : x < zone
          ? -min(12.0, (zone - x) / 3 + 1)
          : 0.0;
      final offset = _scroll.offset;
      final next = (offset + horizontal).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (next != offset) {
        _scroll.jumpTo(next);
        if (_drag != null) {
          _update(next - offset);
        } else {
          setState(() {});
        }
      }
    }
    if (step == 0 || _drag != null) return;
    final next = (_vScroll.offset + step)
        .clamp(0.0, _vScroll.position.maxScrollExtent)
        .toDouble();
    if (next == _vScroll.offset) return;
    _vScroll.jumpTo(next);
    setState(() {});
  }

  void _liftEnd() {
    final lift = _lift;
    if (lift == null) return;
    final target = _liftTarget(lift);
    final row = _layoutRows(widget.project, lift)[target.rowIndex];
    final valid = identical(_liftBaseProject, widget.project) && lift.valid;
    _edgeTimer?.cancel();
    _edgeTimer = null;
    setState(() {
      _lift = null;
      _liftSnapMs = null;
    });
    widget.onLiftChanged?.call(false);
    if (!widget.enabled ||
        !valid ||
        (lift.dx.abs() < 3 &&
            lift.dy.abs() < 3 &&
            ((_scroll.hasClients ? _scroll.offset : 0) - _liftStartHorizontal)
                    .abs() <
                1)) {
      return;
    }
    final sameKind = lift.mainVideo
        ? row.kind == _RowKind.video
        : lift.overlay
        ? row.kind == _RowKind.overlay
        : row.kind == _RowKind.sound;
    if (sameKind &&
        target.startMs == lift.startMs &&
        row.track == lift.track &&
        (lift.mainVideo || lift.overlay || row.voice == lift.voice)) {
      return;
    }
    if (lift.mainVideo) {
      if (row.kind == _RowKind.overlay) {
        widget.onMoveVideoToOverlay?.call(lift.id, target.startMs, row.track);
      } else {
        widget.onMoveVideo?.call(lift.id, target.startMs);
      }
    } else if (lift.overlay) {
      if (row.kind == _RowKind.video) {
        widget.onMoveOverlayToVideo?.call(lift.id, target.startMs);
      } else {
        widget.onMoveOverlay?.call(lift.id, target.startMs, row.track);
      }
    } else {
      widget.onMoveSoundTo?.call(
        lift.voice,
        lift.id,
        target.startMs,
        row.voice,
        row.track,
      );
    }
    HapticFeedback.lightImpact();
  }

  void _liftCancel() {
    _edgeTimer?.cancel();
    _edgeTimer = null;
    if (_lift == null) return;
    setState(() {
      _lift = null;
      _liftSnapMs = null;
    });
    widget.onLiftChanged?.call(false);
  }

  /// Faint bands behind every row the carried clip could land on; the nearest one glows.
  List<Widget> _liftBands(List<_Row> rows, double width) {
    final lift = _lift!;
    final target = _liftTarget(lift).rowIndex;
    return [
      for (var i = 0; i < rows.length; i++)
        if (lift.mainVideo || lift.overlay
            ? rows[i].kind == _RowKind.video || rows[i].kind == _RowKind.overlay
            : rows[i].kind == _RowKind.sound)
          Positioned(
            key: ValueKey('band-${rows[i].key}'),
            left: 0,
            top: _rowTop(rows, i),
            width: width,
            height: rows[i].height,
            child: IgnorePointer(
              child: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 6),
                color: pikoLime.withValues(alpha: i == target ? .20 : .06),
                child: rows[i].ghost
                    ? Text(
                        'New track',
                        style: TextStyle(
                          fontSize: 10,
                          color: pikoLime.withValues(
                            alpha: i == target ? 1 : .6,
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          ),
    ];
  }

  Widget _liftGhost(List<_Row> rows) {
    final lift = _lift!;
    final target = _liftTarget(lift);
    final row = rows[target.rowIndex];
    return Positioned(
      key: const ValueKey('lift-ghost'),
      left: _x(target.startMs),
      top: _rowTop(rows, target.rowIndex) + 2,
      width: max(24.0, _x(lift.durationMs)),
      height: row.height - 4,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: (lift.valid ? pikoLime : pikoDanger).withValues(alpha: .35),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: lift.valid ? pikoLime : pikoDanger,
              width: 1.5,
            ),
          ),
        ),
      ),
    );
  }

  void _begin(bool voice, AudioClip clip, AudioDrag drag) {
    widget.onBeginAudioMove?.call();
    setState(() {
      _dragVoice = voice;
      _dragId = clip.id;
      _drag = drag;
      _baseClip = clip;
      _baseProject = widget.project;
      _deltaMs = 0;
      _draft = AudioEditDraft(clip);
    });
  }

  void _update(double pixels) {
    if (_drag == null || _baseClip == null) return;
    _deltaMs += pixels / _scale * 1000;
    var next = editAudio(
      project: widget.project,
      clip: _baseClip!,
      voice: _dragVoice!,
      drag: _drag!,
      deltaMs: _deltaMs,
      playheadMs: _pos,
      snapping: widget.snapping,
      toleranceMs: 8 / _scale * 1000,
    );
    if (_drag == AudioDrag.move) {
      final start = freeStart(
        others: [
          for (final c in widget.project.sounds(_dragVoice!))
            if (c.id != _baseClip!.id && c.track == _baseClip!.track)
              (c.startMs, c.endMs),
        ],
        desired: next.clip.startMs,
        durationMs: _baseClip!.durationMs,
        maxStart: max(0, widget.project.durationMs - 100),
      );
      next = start == null
          ? AudioEditDraft(_baseClip!)
          : AudioEditDraft(
              next.clip.copyWith(startMs: start),
              start == next.clip.startMs ? next.snap : null,
            );
    }
    if (next.snap != null &&
        _draft?.snap?.positionMs != next.snap!.positionMs) {
      HapticFeedback.selectionClick();
    }
    setState(() => _draft = next);
  }

  void _finish() {
    final result = _draft, base = _baseClip, mode = _drag, voice = _dragVoice;
    final valid = widget.enabled && identical(_baseProject, widget.project);
    _edgeTimer?.cancel();
    _edgeTimer = null;
    setState(_clearDrag);
    if (!valid ||
        result == null ||
        base == null ||
        voice == null ||
        identical(result.clip, base)) {
      return;
    }
    if (mode == AudioDrag.move) {
      widget.onMoveAudio(voice, base.id, result.clip.startMs);
    } else {
      widget.onTrimAudio?.call(voice, result.clip);
    }
    HapticFeedback.lightImpact();
  }

  // ---- pinch zoom: two pointers anywhere on the timeline.
  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      _liftCancel();
      _clearDrag();
      _pinchStartDistance = _distance();
      _pinchStartScale = _scale;
      setState(() {});
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2 && _pinchStartDistance > 0) {
      final next = (_pinchStartScale * _distance() / _pinchStartDistance)
          .clamp(20.0, 260.0)
          .toDouble();
      _setScale(next);
    }
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2 && mounted) setState(() {});
    if (_drag != null && e is PointerCancelEvent) setState(_clearDrag);
    if (e is PointerCancelEvent) _liftCancel();
  }

  double _distance() {
    final p = _pointers.values.toList();
    return (p[0] - p[1]).distance;
  }

  double _x(int ms) => ms / 1000 * _scale;

  /// The playhead listens to the live position itself, in its own layer, so a
  /// playing preview repaints two pixels of line, not the whole track area.
  Widget _playhead() {
    Widget line(int ms) => Positioned(
      left: _x(ms) - 1,
      top: 0,
      bottom: 0,
      child: const IgnorePointer(
        child: RepaintBoundary(
          child: SizedBox(width: 2, child: ColoredBox(color: pikoText)),
        ),
      ),
    );
    final live = widget.position;
    if (live == null) {
      return KeyedSubtree(
        key: const ValueKey('playhead'),
        child: line(widget.positionMs),
      );
    }
    return ValueListenableBuilder<int>(
      key: const ValueKey('playhead'),
      valueListenable: live,
      builder: (_, ms, _) => line(ms),
    );
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    _builtOffset = _scroll.hasClients ? _scroll.offset : 0;
    final tail = _lift == null
        ? project.durationMs + 5000
        : max(
            project.durationMs + 5000,
            _lift!.startMs +
                (_lift!.dx / _scale * 1000).round() +
                _lift!.durationMs +
                ((_scroll.hasClients ? _scroll.offset : 0) / _scale * 1000)
                    .round() +
                5000,
          );
    final width = max(_viewportWidth, tail / 1000 * _scale);
    final rows = _layoutRows(project, _lift);
    final trackHeight = rows.fold<double>(0, (sum, r) => sum + r.height);
    final pinching = _pointers.length >= 2;

    Widget gutterCell(_Row r) {
      final key = r.lockKey;
      final locked = _locked(r);
      final cell = SizedBox(
        height: r.height,
        width: _gutter,
        child: Tooltip(
          message: r.ghost
              ? 'Drop here for a new ${r.tooltip} track'
              : key == null
              ? '${r.tooltip} ${r.label}'.trim()
              : '${r.tooltip} ${r.label} · tap to ${locked ? 'unlock' : 'lock'}',
          child: Center(
            child: r.ghost
                ? const Icon(Icons.add_rounded, size: 14, color: pikoLime)
                : r.kind == _RowKind.text
                ? const Icon(Icons.title_rounded, size: 15, color: pikoFaint)
                : r.kind == _RowKind.texts
                ? const Icon(
                    Icons.text_fields_rounded,
                    size: 15,
                    color: pikoFaint,
                  )
                : r.kind == _RowKind.sticker
                ? const Icon(
                    Icons.emoji_emotions_outlined,
                    size: 15,
                    color: pikoFaint,
                  )
                : Text(
                    r.label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: r.kind == _RowKind.sound
                          ? (r.voice ? pikoVoiceTrack : pikoMusicTrack)
                          : r.kind == _RowKind.overlay
                          ? pikoOverlayTrack
                          : pikoFaint,
                    ),
                  ),
          ),
        ),
      );
      if (key == null || widget.onToggleLock == null) return cell;
      return Semantics(
        button: true,
        label: '${r.label} ${locked ? 'locked' : 'unlocked'}',
        child: GestureDetector(
          key: ValueKey('gutter-$key'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? () => widget.onToggleLock!(key) : null,
          child: Stack(
            children: [
              cell,
              if (locked)
                Positioned(
                  bottom: 2,
                  left: 0,
                  right: 0,
                  child: Icon(
                    Icons.lock_rounded,
                    key: ValueKey('lock-$key'),
                    size: 11,
                    color: pikoLime,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: LayoutBuilder(
        builder: (context, box) {
          _viewportWidth = max(0, box.maxWidth - _gutter);
          return Column(
            children: [
              // ---- ruler (scrubs)
              SizedBox(
                height: _rulerH,
                child: Row(
                  children: [
                    SizedBox(
                      width: _gutter,
                      child: Semantics(
                        button: true,
                        label: 'Add marker at playhead',
                        child: InkWell(
                          onTap: widget.enabled ? widget.onToggleMarker : null,
                          onLongPress: widget.enabled ? widget.onMarkers : null,
                          child: const Icon(
                            Icons.flag_outlined,
                            size: 15,
                            color: pikoMuted,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: widget.enabled
                            ? (d) => _scrubAt(
                                d.localPosition.dx,
                                DragPhase.start,
                                end: true,
                              )
                            : null,
                        onHorizontalDragStart: widget.enabled
                            ? (d) =>
                                  _scrubAt(d.localPosition.dx, DragPhase.start)
                            : null,
                        onHorizontalDragUpdate: widget.enabled
                            ? (d) =>
                                  _scrubAt(d.localPosition.dx, DragPhase.update)
                            : null,
                        onHorizontalDragEnd: widget.enabled
                            ? (_) => widget.onScrub(DragPhase.end, _pos)
                            : null,
                        child: SingleChildScrollView(
                          controller: _ruler,
                          scrollDirection: Axis.horizontal,
                          physics: const NeverScrollableScrollPhysics(),
                          child: CustomPaint(
                            size: Size(width, _rulerH),
                            painter: _RulerPainter(
                              scale: _scale,
                              durationMs: project.durationMs,
                              markers: project.markers,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // ---- tracks
              Expanded(
                child: ClipRect(
                  key: _viewKey,
                  child: SingleChildScrollView(
                    controller: _vScroll,
                    child: SizedBox(
                      height: max(trackHeight, 1),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            children: [for (final r in rows) gutterCell(r)],
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              controller: _scroll,
                              scrollDirection: Axis.horizontal,
                              physics:
                                  pinching || _drag != null || _lift != null
                                  ? const NeverScrollableScrollPhysics()
                                  : const ClampingScrollPhysics(),
                              child: SizedBox(
                                width: width,
                                height: trackHeight,
                                child: Stack(
                                  children: [
                                    // empty space: seek + deselect
                                    Positioned.fill(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapDown: widget.enabled
                                            ? (d) {
                                                widget.onDeselect();
                                                _scrubAt(
                                                  d.localPosition.dx - 0,
                                                  DragPhase.start,
                                                  end: true,
                                                  local: true,
                                                );
                                              }
                                            : null,
                                      ),
                                    ),
                                    if (_lift != null)
                                      ..._liftBands(rows, width),
                                    // Its own layer: the playhead and snap lines move
                                    // above it without repainting every tile.
                                    RepaintBoundary(
                                      key: const ValueKey('track-rows-layer'),
                                      child: Column(
                                        key: const ValueKey('track-rows'),
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          for (final r in rows)
                                            KeyedSubtree(
                                              key: ValueKey(r.key),
                                              child: _lockCover(r, switch (r
                                                  .kind) {
                                                _RowKind.overlay => _overlayRow(
                                                  project,
                                                  r,
                                                  width,
                                                ),
                                                _RowKind.sticker =>
                                                  _stickerTrack(project, width),
                                                _RowKind.texts =>
                                                  _textItemsTrack(
                                                    project,
                                                    width,
                                                  ),
                                                _RowKind.text => _textTrack(
                                                  project,
                                                  width,
                                                ),
                                                _RowKind.video => _videoTrack(
                                                  project,
                                                  width,
                                                ),
                                                _RowKind.sound => _audio(
                                                  r.voice,
                                                  [
                                                    for (final c
                                                        in project.sounds(
                                                          r.voice,
                                                        ))
                                                      if (c.track == r.track) c,
                                                  ],
                                                  width,
                                                  r,
                                                ),
                                              }),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (_lift != null) _liftGhost(rows),
                                    if (_liftSnapMs != null)
                                      Positioned(
                                        key: const ValueKey('lift-snap'),
                                        left: _x(_liftSnapMs!),
                                        top: 0,
                                        bottom: 0,
                                        child: IgnorePointer(
                                          child: Container(
                                            width: 1.5,
                                            color: Colors.cyanAccent,
                                          ),
                                        ),
                                      ),
                                    if (_draft?.snap != null)
                                      Positioned(
                                        key: const ValueKey('audio-snap'),
                                        left: _x(_draft!.snap!.positionMs),
                                        top: 0,
                                        bottom: 0,
                                        child: IgnorePointer(
                                          child: Container(
                                            width: 1.5,
                                            color: Colors.cyanAccent,
                                          ),
                                        ),
                                      ),
                                    _playhead(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// [row] as it is, or under a hatched cover when it is locked: a tap on it names the row, and
  /// nothing on it can be picked, dragged or trimmed. Scrolling still works through it.
  Widget _lockCover(_Row r, Widget row) {
    if (!_locked(r)) return row;
    return Stack(
      children: [
        row,
        Positioned.fill(
          child: GestureDetector(
            key: ValueKey('locked-${r.lockKey}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onLockedTap?.call(r.label),
            child: const CustomPaint(painter: _LockHatch()),
          ),
        ),
      ],
    );
  }

  /// [dx] is relative to the ruler viewport (or content when [local]).
  void _scrubAt(
    double dx,
    DragPhase phase, {
    bool end = false,
    bool local = false,
  }) {
    final offset = local ? 0.0 : (_scroll.hasClients ? _scroll.offset : 0.0);
    final ms = ((dx + offset) / _scale * 1000).round().clamp(
      0,
      widget.project.durationMs,
    );
    if (end) {
      widget.onScrub(DragPhase.start, ms);
      widget.onScrub(DragPhase.end, ms);
    } else {
      widget.onScrub(phase, ms);
    }
  }

  // ------------------------------------------------------------- video ----

  Widget _videoTrack(PikoProject project, double width) {
    if (project.clips.isEmpty) {
      return SizedBox(
        height: _videoH,
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: widget.enabled ? widget.onAddMedia : null,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add your first clip'),
          ),
        ),
      );
    }
    return SizedBox(
      height: _videoH,
      width: width,
      child: Stack(
        children: [
          for (var index = 0; index < project.clips.length; index++)
            if (project.clips[index].gapBeforeMs > 0)
              Positioned(
                key: ValueKey('video-gap-${project.clips[index].id}'),
                left: _x(
                  project.timeline.startsMs[index] -
                      project.clips[index].gapBeforeMs,
                ),
                width: _x(project.clips[index].gapBeforeMs),
                top: 3,
                bottom: 3,
                child: IgnorePointer(
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pikoSurface.withValues(alpha: .35),
                      border: Border.all(color: pikoBorder),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Gap · ${(project.clips[index].gapBeforeMs / 1000).toStringAsFixed(1)}s',
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: const TextStyle(fontSize: 10, color: pikoMuted),
                    ),
                  ),
                ),
              ),
          for (var index = 0; index < project.clips.length; index++)
            Positioned(
              left: _x(
                project.timeline.startsMs[index] +
                    project.timeline.overlapsMs[index] ~/ 2,
              ),
              top: 0,
              bottom: 0,
              child: _video(project.clips[index], index),
            ),
          for (var index = 1; index < project.clips.length; index++)
            if (project.timeline.overlapsMs[index] > 0)
              Positioned(
                left: _x(project.timeline.startsMs[index]),
                width: _x(project.timeline.overlapsMs[index]),
                top: 3,
                bottom: 3,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      color: pikoLime.withValues(alpha: .18),
                      border: Border.symmetric(
                        vertical: BorderSide(
                          color: pikoLime.withValues(alpha: .7),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          for (var index = 1; index < project.clips.length; index++)
            if (project.clips[index].gapBeforeMs == 0)
              _transitionButton(project, index),
        ],
      ),
    );
  }

  Widget _transitionButton(PikoProject project, int index) {
    final from = project.clips[index - 1];
    final t = project.transitionAfter(from.id);
    final selected =
        widget.selection == TimelineSelection.transition &&
        widget.selectedTransitionFrom == from.id;
    final cx = _x(
      project.timeline.startsMs[index] +
          project.timeline.overlapsMs[index] ~/ 2,
    );
    return Positioned(
      left: cx - 22,
      top: (_videoH - 44) / 2,
      child: Semantics(
        button: true,
        label: t == null
            ? 'Add transition between clip $index and ${index + 1}'
            : 'Edit ${t.kind.label} transition',
        child: GestureDetector(
          key: ValueKey('transition-${from.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled
              ? () => widget.onSelectTransition(from.id)
              : null,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: selected
                      ? pikoLime
                      : pikoBackground.withValues(alpha: .92),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: t != null || selected ? pikoLime : pikoBorder,
                  ),
                ),
                child: Icon(
                  t == null ? Icons.add_rounded : Icons.swap_horiz_rounded,
                  size: 15,
                  color: selected
                      ? pikoBackground
                      : t != null
                      ? pikoLime
                      : pikoMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _video(TimelineClip clip, int index) {
    final project = widget.project;
    final asset = project.assetFor(clip);
    final picking = widget.picked != null;
    final picked = widget.picked?.contains(clip.id) ?? false;
    final selected =
        !picking &&
        widget.selectedId == clip.id &&
        (widget.selection == TimelineSelection.clip ||
            widget.selection == TimelineSelection.text);
    final w = max(
      0.0,
      _x(
            (clip.durationUs / 1000 -
                    project.timeline.overlapsMs[index] / 2 -
                    (index + 1 < project.clips.length
                        ? project.timeline.overlapsMs[index + 1] / 2
                        : 0))
                .round(),
          ) -
          2,
    );
    final thumb = asset.thumbnailPath;
    final tile = Container(
      width: w,
      margin: const EdgeInsets.fromLTRB(1, 3, 1, 3),
      decoration: BoxDecoration(
        color: pikoElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected || picked ? pikoLime : pikoBorder,
          width: selected || picked ? 2.5 : 1,
        ),
        image: thumb == null
            ? null
            : DecorationImage(
                image: _thumbImage(thumb),
                fit: BoxFit.fitHeight,
                repeat: ImageRepeat.repeatX,
                alignment: Alignment.centerLeft,
                onError: (_, _) {},
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
              child: Text(
                '${(clip.durationMs / 1000).toStringAsFixed(1)}s${clip.speedCurve != null
                    ? ' · curve'
                    : clip.speed == ClipSpeed.normal
                    ? ''
                    : ' · ${clip.speed.label}'}',
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: const TextStyle(fontSize: 9, color: pikoText),
              ),
            ),
          ),
          if (asset.kind == MediaKind.image && !asset.id.startsWith('brand-'))
            const Positioned(
              right: 3,
              top: 3,
              child: Icon(
                Icons.pause_circle_outline_rounded,
                size: 12,
                color: Colors.white70,
              ),
            ),
          if (linkedClips.contains(clip.id))
            Positioned(
              right: asset.kind == MediaKind.image ? 18 : 3,
              top: 3,
              child: Icon(
                Icons.link_rounded,
                key: ValueKey('clip-link-${clip.id}'),
                size: 12,
                color: Colors.white70,
              ),
            ),
          if (picking)
            Positioned(
              left: 3,
              top: 3,
              child: Container(
                key: ValueKey('pick-${clip.id}'),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: picked ? pikoLime : Colors.black45,
                  border: Border.all(
                    color: picked ? pikoLime : Colors.white70,
                    width: 1.5,
                  ),
                ),
                child: picked
                    ? const Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: pikoBackground,
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
    final moving = _lift?.mainVideo == true && _lift?.id == clip.id;
    final body = widget.onMoveVideo != null
        ? GestureDetector(
            key: ValueKey('clip-${clip.id}'),
            dragStartBehavior: DragStartBehavior.down,
            onTap: widget.enabled ? () => widget.onSelectClip(clip.id) : null,
            onLongPressStart: widget.enabled && !picking
                ? (_) => _liftBegin(
                    mainVideo: true,
                    overlay: false,
                    voice: false,
                    id: clip.id,
                    track: 0,
                    startMs: project.timeline.startsMs[index],
                    durationMs: clip.durationMs,
                  )
                : null,
            onLongPressMoveUpdate: (d) =>
                _liftMove(d.offsetFromOrigin, d.globalPosition),
            onLongPressEnd: (_) => _liftEnd(),
            onLongPressCancel: () {
              if (_lift?.longPress == true) _liftCancel();
            },
            onHorizontalDragStart: widget.enabled && selected
                ? (_) => _liftBegin(
                    mainVideo: true,
                    longPress: false,
                    overlay: false,
                    voice: false,
                    id: clip.id,
                    track: 0,
                    startMs: project.timeline.startsMs[index],
                    durationMs: clip.durationMs,
                  )
                : null,
            onHorizontalDragUpdate: widget.enabled && selected
                ? (d) => _liftMove(
                    Offset((_lift?.dx ?? 0) + d.delta.dx, _lift?.dy ?? 0),
                    d.globalPosition,
                  )
                : null,
            onHorizontalDragEnd: widget.enabled && selected
                ? (_) => _liftEnd()
                : null,
            onHorizontalDragCancel: () {
              if (_lift?.longPress == false) _liftCancel();
            },
            // Dragging a selected clip up or down carries it to another track
            // (a new one appears above V1 or below the last audio row).
            onVerticalDragStart: widget.enabled && selected
                ? (_) => _liftBegin(
                    mainVideo: true,
                    longPress: false,
                    overlay: false,
                    voice: false,
                    id: clip.id,
                    track: 0,
                    startMs: project.timeline.startsMs[index],
                    durationMs: clip.durationMs,
                  )
                : null,
            onVerticalDragUpdate: (d) => _liftMove(
              Offset(_lift?.dx ?? 0, (_lift?.dy ?? 0) + d.delta.dy),
              d.globalPosition,
            ),
            onVerticalDragEnd: (_) => _liftEnd(),
            onVerticalDragCancel: () {
              if (_lift?.longPress == false) _liftCancel();
            },
            child: Semantics(
              label: picking
                  ? 'Video clip ${index + 1}, ${picked ? 'picked' : 'not picked'}. Tap to ${picked ? 'leave it out' : 'pick it'}'
                  : 'Video clip ${index + 1}. Hold and drag to move',
              selected: picked,
              child: Opacity(opacity: moving ? .35 : 1, child: tile),
            ),
          )
        : DragTarget<String>(
            key: ValueKey('clip-${clip.id}'),
            onWillAcceptWithDetails: (data) =>
                widget.enabled && data.data != clip.id,
            onAcceptWithDetails: (data) => widget.onReorder(data.data, index),
            builder: (_, candidates, _) => GestureDetector(
              onTap: widget.enabled ? () => widget.onSelectClip(clip.id) : null,
              child: LongPressDraggable<String>(
                data: clip.id,
                maxSimultaneousDrags: widget.enabled && !picking ? 1 : 0,
                onDragStarted: () => HapticFeedback.mediumImpact(),
                feedback: Material(
                  color: pikoLime,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      'Move clip ${index + 1}',
                      style: const TextStyle(
                        color: pikoBackground,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                child: Opacity(
                  opacity: candidates.isEmpty ? 1 : .5,
                  child: tile,
                ),
              ),
            ),
          );
    if (!selected || widget.selection != TimelineSelection.clip) return body;
    return SizedBox(
      width: w + 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: body),
          _edgeHandle(
            leading: true,
            onDrag: (phase, delta) =>
                widget.onClipEdge(clip.id, true, phase, delta),
            label: 'Trim start of clip ${index + 1}',
          ),
          _edgeHandle(
            leading: false,
            onDrag: (phase, delta) =>
                widget.onClipEdge(clip.id, false, phase, delta),
            label: 'Trim end of clip ${index + 1}',
          ),
        ],
      ),
    );
  }

  /// A 28dp-wide grab zone with a slim lime handle, usable even on short clips.
  Widget _edgeHandle({
    required bool leading,
    required void Function(DragPhase, double) onDrag,
    required String label,
    Color color = pikoLime,
  }) => Positioned(
    left: leading ? -10 : null,
    right: leading ? null : -10,
    top: 0,
    bottom: 0,
    width: 28,
    child: Semantics(
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: widget.enabled
            ? (_) {
                _edgeTravel = 0;
                onDrag(DragPhase.start, 0);
              }
            : null,
        onHorizontalDragUpdate: widget.enabled
            ? (d) {
                _edgeTravel += d.delta.dx;
                onDrag(DragPhase.update, _edgeTravel / _scale * 1000);
              }
            : null,
        onHorizontalDragEnd: widget.enabled
            ? (_) {
                onDrag(DragPhase.end, _edgeTravel / _scale * 1000);
                HapticFeedback.lightImpact();
              }
            : null,
        child: Align(
          child: Container(
            width: 9,
            height: 28,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
            child: const Icon(
              Icons.drag_indicator_rounded,
              size: 9,
              color: pikoBackground,
            ),
          ),
        ),
      ),
    ),
  );

  // -------------------------------------------------------------- text ----

  Widget _stickerTrack(PikoProject project, double width) {
    final lanes = stickerLanes(project.stickers);
    return SizedBox(
      key: const ValueKey('sticker-row'),
      height: lanes.length * _stickerLaneH,
      width: width,
      child: Stack(
        children: [
          for (var l = 0; l < lanes.length; l++)
            for (final s in lanes[l]) _stickerTile(s, l),
        ],
      ),
    );
  }

  Widget _stickerTile(Sticker s, int lane) => _laneTile(
    kind: 'sticker',
    id: s.id,
    startMs: s.startMs,
    endMs: s.endMs,
    lane: lane,
    label: s.glyph,
    color: pikoOverlayTrack.withValues(alpha: .55),
    selected: s.id == widget.selectedStickerId,
    onSelect: widget.onSelectSticker,
    drag: widget.onStickerDrag,
  );

  Widget _textItemsTrack(PikoProject project, double width) {
    final lanes = textLanes(project.texts);
    return SizedBox(
      key: const ValueKey('texts-row'),
      height: lanes.length * _stickerLaneH,
      width: width,
      child: Stack(
        children: [
          for (var l = 0; l < lanes.length; l++)
            for (final t in lanes[l])
              _laneTile(
                kind: 'text',
                id: t.id,
                startMs: t.startMs,
                endMs: t.endMs,
                lane: l,
                label: t.title.text.replaceAll('\n', ' '),
                color: pikoTextTrack.withValues(alpha: .85),
                selected: t.id == widget.selectedTextItemId,
                onSelect: widget.onSelectTextItem,
                drag: widget.onTextItemDrag,
                icon: Icons.text_fields_rounded,
              ),
        ],
      ),
    );
  }

  /// A tile on a laned row (stickers, text items): tap selects it; once selected it can be dragged
  /// along the row and trimmed at either end. Keys: '[kind]-slot-[id]', '[kind]-tile-[id]'.
  Widget _laneTile({
    required String kind,
    required String id,
    required int startMs,
    required int endMs,
    required int lane,
    required String label,
    required Color color,
    required bool selected,
    required ValueChanged<String>? onSelect,
    required void Function(String id, String kind, DragPhase, double deltaMs)?
    drag,
    IconData? icon,
  }) {
    final move = widget.enabled ? drag : null;
    final canDrag = selected && move != null;
    void report(String edge, DragPhase phase) =>
        move!(id, edge, phase, _edgeTravel / _scale * 1000);
    return Positioned(
      // Keyed so a tile that changes lane mid-drag keeps its gesture.
      key: ValueKey('$kind-slot-$id'),
      left: _x(startMs),
      top: lane * _stickerLaneH + 2,
      height: _stickerLaneH - 4,
      width: max(28.0, _x(endMs - startMs)),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              key: ValueKey('$kind-tile-$id'),
              onTap: widget.enabled && onSelect != null
                  ? () => onSelect(id)
                  : null,
              onHorizontalDragStart: canDrag
                  ? (_) {
                      _edgeTravel = 0;
                      report('move', DragPhase.start);
                    }
                  : null,
              onHorizontalDragUpdate: canDrag
                  ? (d) {
                      _edgeTravel += d.delta.dx;
                      report('move', DragPhase.update);
                    }
                  : null,
              onHorizontalDragEnd: canDrag
                  ? (_) => report('move', DragPhase.end)
                  : null,
              onHorizontalDragCancel: canDrag
                  ? () => report('move', DragPhase.end)
                  : null,
              child: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected ? pikoLime : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 11, color: Colors.white70),
                      const SizedBox(width: 3),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: icon == null
                            ? TextOverflow.clip
                            : TextOverflow.ellipsis,
                        softWrap: false,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (canDrag) ...[
            _edgeHandle(
              leading: true,
              onDrag: (p, d) => move(id, 'left', p, d),
              label: 'Trim start of $kind',
            ),
            _edgeHandle(
              leading: false,
              onDrag: (p, d) => move(id, 'right', p, d),
              label: 'Trim end of $kind',
            ),
          ],
        ],
      ),
    );
  }

  Widget _textTrack(PikoProject project, double width) => SizedBox(
    height: _textH,
    width: width,
    child: Stack(
      children: [
        for (var i = 0; i < project.clips.length; i++)
          if (project.clips[i].title case final title?)
            _textChip(project, i, title),
      ],
    ),
  );

  Widget _textChip(PikoProject project, int index, ClipTitle title) {
    final clip = project.clips[index];
    final start =
        project.timeline.startsMs[index] +
        clip.timelineUsFor((title.sourceInMs - clip.sourceInMs) * 1000) ~/ 1000;
    final len =
        clip.timelineUsSpan(title.sourceInMs, title.sourceOutMs) ~/ 1000;
    final selected =
        widget.selection == TimelineSelection.text &&
        widget.selectedId == clip.id;
    final w = max(24.0, _x(len));
    return Positioned(
      left: _x(start),
      top: 2,
      bottom: 2,
      width: w,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: widget.enabled ? () => widget.onSelectText(clip.id) : null,
              child: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: pikoTextTrack.withValues(alpha: .85),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected ? pikoLime : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  title.text.replaceAll('\n', ' '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                ),
              ),
            ),
          ),
          if (selected) ...[
            _edgeHandle(
              leading: true,
              onDrag: (p, d) => widget.onTitleEdge(clip.id, true, p, d),
              label: 'Trim start of text',
            ),
            _edgeHandle(
              leading: false,
              onDrag: (p, d) => widget.onTitleEdge(clip.id, false, p, d),
              label: 'Trim end of text',
            ),
          ],
        ],
      ),
    );
  }

  // ----------------------------------------------------------- overlay ----

  Widget _overlayRow(PikoProject project, _Row row, double width) => SizedBox(
    height: _overlayH,
    width: width,
    child: Stack(
      children: [
        if (!row.ghost)
          for (final layer in project.overlaysOn(row.track))
            _overlayTile(project, layer),
      ],
    ),
  );

  Widget _overlayTile(PikoProject project, VideoOverlay layer) {
    final visible = layer.visibleMs(project.durationMs);
    final asset = project.assetOfOverlay(layer);
    final selected =
        widget.selection == TimelineSelection.overlay &&
        widget.selectedId == layer.id;
    final lifted = _lift?.id == layer.id && (_lift?.overlay ?? false);
    if (visible <= 0) {
      return Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        child: TextButton(
          onPressed: widget.enabled
              ? () => widget.onSelectOverlay(layer.id)
              : null,
          child: const Text('Overlay starts after the end · tap to fix'),
        ),
      );
    }
    return Positioned(
      key: ValueKey('overlay-tile-${layer.id}'),
      left: _x(layer.startMs),
      top: 2,
      bottom: 2,
      width: max(24.0, _x(visible)),
      child: Opacity(
        opacity: lifted ? .35 : 1,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: widget.enabled
                    ? () => widget.onSelectOverlay(layer.id)
                    : null,
                onHorizontalDragStart: widget.enabled
                    ? (_) {
                        _edgeTravel = 0;
                        widget.onOverlayDrag(
                          layer.id,
                          'move',
                          DragPhase.start,
                          0,
                        );
                      }
                    : null,
                onHorizontalDragUpdate: widget.enabled
                    ? (d) {
                        _edgeTravel += d.delta.dx;
                        widget.onOverlayDrag(
                          layer.id,
                          'move',
                          DragPhase.update,
                          _edgeTravel / _scale * 1000,
                        );
                      }
                    : null,
                onHorizontalDragEnd: widget.enabled
                    ? (_) => widget.onOverlayDrag(
                        layer.id,
                        'move',
                        DragPhase.end,
                        _edgeTravel / _scale * 1000,
                      )
                    : null,
                onVerticalDragStart:
                    widget.enabled && selected && widget.onMoveOverlay != null
                    ? (_) => _liftBegin(
                        overlay: true,
                        voice: false,
                        id: layer.id,
                        track: layer.track,
                        startMs: layer.startMs,
                        durationMs: visible,
                        longPress: false,
                      )
                    : null,
                onVerticalDragUpdate: (d) => _liftMove(
                  Offset(_lift?.dx ?? 0, (_lift?.dy ?? 0) + d.delta.dy),
                  d.globalPosition,
                ),
                onVerticalDragEnd: (_) => _liftEnd(),
                onVerticalDragCancel: () {
                  if (_lift?.longPress == false) _liftCancel();
                },
                onLongPressStart: widget.enabled && widget.onMoveOverlay != null
                    ? (_) => _liftBegin(
                        overlay: true,
                        voice: false,
                        id: layer.id,
                        track: layer.track,
                        startMs: layer.startMs,
                        durationMs: visible,
                      )
                    : null,
                onLongPressMoveUpdate: (d) =>
                    _liftMove(d.offsetFromOrigin, d.globalPosition),
                onLongPressEnd: (_) => _liftEnd(),
                onLongPressCancel: _liftCancel,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: pikoOverlayTrack.withValues(alpha: .85),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected ? pikoLime : Colors.transparent,
                      width: 1.5,
                    ),
                    image: asset.thumbnailPath == null
                        ? null
                        : DecorationImage(
                            image: _thumbImage(asset.thumbnailPath!),
                            fit: BoxFit.fitHeight,
                            repeat: ImageRepeat.repeatX,
                            opacity: .45,
                            alignment: Alignment.centerLeft,
                            onError: (_, _) {},
                          ),
                  ),
                  child: Text(
                    asset.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                ),
              ),
            ),
            if (selected) ...[
              _edgeHandle(
                leading: true,
                onDrag: (p, d) => widget.onOverlayDrag(layer.id, 'left', p, d),
                label: 'Trim start of overlay',
              ),
              _edgeHandle(
                leading: false,
                onDrag: (p, d) => widget.onOverlayDrag(layer.id, 'right', p, d),
                label: 'Trim end of overlay',
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- audio ----

  Widget _audio(bool voice, List<AudioClip> clips, double width, _Row row) {
    return SizedBox(
      height: _audioH,
      width: width,
      child: Stack(
        children: [
          for (final clip in clips.where(
            (c) => !(voice == _dragVoice && c.id == _dragId),
          ))
            _soundTile(voice, clip),
          for (final clip in clips.where(
            (c) => voice == _dragVoice && c.id == _dragId,
          ))
            _soundTile(voice, clip),
        ],
      ),
    );
  }

  Widget _soundTile(bool voice, AudioClip original) {
    // A sound that follows its video clip is moved and trimmed through the clip, not by itself.
    final linked = !voice && linkedPlacement(widget.project, original) != null;
    final free = widget.enabled && !linked;
    final active = _dragVoice == voice && _dragId == original.id;
    final clip = active ? _draft?.clip ?? original : original;
    final asset = widget.project.soundAsset(clip);
    final index = widget.project.sounds(voice).indexOf(original);
    final start = clip.startMs.toDouble();
    final selected =
        widget.selection == TimelineSelection.sound &&
        widget.selectedVoice == voice &&
        widget.selectedId == clip.id;
    final visible = min(
      clip.durationMs,
      max(0, widget.project.durationMs - start.round()),
    );
    if (visible == 0) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: widget.enabled
              ? () => widget.onSelectSound(voice, clip.id)
              : null,
          child: Text(
            'Move inside video · ${asset.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11),
          ),
        ),
      );
    }
    final color = voice ? pikoVoiceTrack : pikoMusicTrack;
    return Positioned(
      key: ValueKey('sound-position-${voice ? 'voice' : 'music'}-${clip.id}'),
      left: _x(start.round()),
      top: 3,
      width: max(2, _x(visible)),
      height: _audioH - 6,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final handles =
              !linked &&
              widget.onTrimAudio != null &&
              (selected || active) &&
              (constraints.maxWidth >= 56 ||
                  (active && _drag != AudioDrag.move));
          return GestureDetector(
            key: ValueKey('sound-tile-${voice ? 'voice' : 'music'}-${clip.id}'),
            dragStartBehavior: DragStartBehavior.down,
            onTap: widget.enabled
                ? () => widget.onSelectSound(voice, clip.id)
                : null,
            onHorizontalDragStart: free
                ? (d) {
                    _liftGlobal = d.globalPosition;
                    _begin(voice, original, AudioDrag.move);
                  }
                : null,
            onHorizontalDragUpdate: free
                ? (e) {
                    _liftGlobal = e.globalPosition;
                    _edgeTimer ??= Timer.periodic(
                      const Duration(milliseconds: 16),
                      (_) => _edgeScroll(),
                    );
                    _update(e.delta.dx);
                  }
                : null,
            onHorizontalDragEnd: free ? (_) => _finish() : null,
            onHorizontalDragCancel: () => setState(_clearDrag),
            onVerticalDragStart:
                free && selected && widget.onMoveSoundTo != null
                ? (_) => _liftBegin(
                    overlay: false,
                    voice: voice,
                    id: clip.id,
                    track: clip.track,
                    startMs: clip.startMs,
                    durationMs: visible,
                    collisionDurationMs: clip.durationMs,
                    longPress: false,
                  )
                : null,
            onVerticalDragUpdate: (d) => _liftMove(
              Offset(_lift?.dx ?? 0, (_lift?.dy ?? 0) + d.delta.dy),
              d.globalPosition,
            ),
            onVerticalDragEnd: (_) => _liftEnd(),
            onVerticalDragCancel: () {
              if (_lift?.longPress == false) _liftCancel();
            },
            onLongPressStart: free && widget.onMoveSoundTo != null
                ? (_) => _liftBegin(
                    overlay: false,
                    voice: voice,
                    id: clip.id,
                    track: clip.track,
                    startMs: clip.startMs,
                    durationMs: visible,
                    collisionDurationMs: clip.durationMs,
                  )
                : null,
            onLongPressMoveUpdate: (d) =>
                _liftMove(d.offsetFromOrigin, d.globalPosition),
            onLongPressEnd: (_) => _liftEnd(),
            onLongPressCancel: _liftCancel,
            child: Opacity(
              opacity: _lift?.id == clip.id && !(_lift?.overlay ?? true)
                  ? .35
                  : 1,
              child: Container(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .6),
                  border: Border.all(
                    color: selected || active ? pikoLime : Colors.transparent,
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                clipBehavior: Clip.hardEdge,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: handles ? 12 : 3,
                      ),
                      child: Semantics(
                        label:
                            '${voice ? 'Voice' : 'Music'} clip ${index + 1}${linked ? ', linked to its video clip' : ''}',
                        child: AudioWaveform(
                          entry: widget.waveforms[asset.id],
                          sourceInMs: clip.sourceInMs,
                          durationMs: visible,
                          visibleFrom:
                              (_scroll.hasClients ? _scroll.offset : 0) -
                              _waveMargin -
                              _x(start.round()) -
                              (handles ? 12 : 3),
                          visibleTo:
                              (_scroll.hasClients ? _scroll.offset : 0) +
                              _waveMargin +
                              _viewportWidth -
                              _x(start.round()) -
                              (handles ? 12 : 3),
                          color: Colors.white.withValues(alpha: .75),
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _EnvelopePainter(
                          volume: clip.volume,
                          fadeInFrac: clip.fadeInMs / max(1, visible),
                          fadeOutFrac: clip.fadeOutMs / max(1, visible),
                        ),
                      ),
                    ),
                    if (handles) ...[
                      _soundHandle(voice, original, AudioDrag.start, index),
                      _soundHandle(voice, original, AudioDrag.end, index),
                    ],
                    if (linked)
                      Positioned(
                        left: 4,
                        top: 2,
                        child: Icon(
                          Icons.link_rounded,
                          key: ValueKey('sound-link-${clip.id}'),
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _soundHandle(
    bool voice,
    AudioClip clip,
    AudioDrag side,
    int index,
  ) => Positioned(
    left: side == AudioDrag.start ? 0 : null,
    right: side == AudioDrag.end ? 0 : null,
    top: 0,
    bottom: 0,
    width: 26,
    child: Semantics(
      button: true,
      label:
          'Trim ${side.name} of ${voice ? 'voice' : 'music'} clip ${index + 1}',
      value: _handleValue(voice, clip, side, 0),
      increasedValue: _handleValue(voice, clip, side, 100),
      decreasedValue: _handleValue(voice, clip, side, -100),
      onIncrease: widget.enabled ? () => _nudge(voice, clip, side, 100) : null,
      onDecrease: widget.enabled ? () => _nudge(voice, clip, side, -100) : null,
      child: GestureDetector(
        key: ValueKey(
          'trim-${side.name}-${voice ? 'voice' : 'music'}-${clip.id}',
        ),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: widget.enabled ? () {} : null,
        onHorizontalDragStart: widget.enabled
            ? (_) => _begin(voice, clip, side)
            : null,
        onHorizontalDragUpdate: widget.enabled
            ? (e) => _update(e.delta.dx)
            : null,
        onHorizontalDragEnd: widget.enabled ? (_) => _finish() : null,
        onHorizontalDragCancel: () => setState(_clearDrag),
        child: Align(
          alignment: side == AudioDrag.start
              ? Alignment.centerLeft
              : Alignment.centerRight,
          child: Container(
            width: 8,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: pikoLime,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    ),
  );

  void _nudge(bool voice, AudioClip clip, AudioDrag drag, int delta) {
    final result = editAudio(
      project: widget.project,
      clip: clip,
      voice: voice,
      drag: drag,
      deltaMs: delta.toDouble(),
      playheadMs: _pos,
      snapping: false,
    );
    if (!identical(result.clip, clip)) {
      widget.onBeginAudioMove?.call();
      widget.onTrimAudio?.call(voice, result.clip);
    }
  }

  String _handleValue(bool voice, AudioClip clip, AudioDrag side, int delta) {
    final value = delta == 0
        ? clip
        : editAudio(
            project: widget.project,
            clip: clip,
            voice: voice,
            drag: side,
            deltaMs: delta.toDouble(),
            playheadMs: _pos,
            snapping: false,
          ).clip;
    return audioEditTime(
      side == AudioDrag.start
          ? value.startMs
          : value.startMs + value.audibleDurationMs(widget.project.durationMs),
    );
  }
}

/// Shows the clip's volume as a line and its fades as ramps over the waveform.
class _EnvelopePainter extends CustomPainter {
  _EnvelopePainter({
    required this.volume,
    required this.fadeInFrac,
    required this.fadeOutFrac,
  });
  final double volume, fadeInFrac, fadeOutFrac;
  @override
  void paint(Canvas canvas, Size size) {
    final top = size.height * (1 - volume.clamp(0, 1)) + 2;
    final fi = (fadeInFrac.clamp(0, .5)) * size.width;
    final fo = (fadeOutFrac.clamp(0, .5)) * size.width;
    final base = size.height - 2;
    final path = Path()
      ..moveTo(0, fi > 0 ? base : top)
      ..lineTo(fi, top)
      ..lineTo(size.width - fo, top)
      ..lineTo(size.width, fo > 0 ? base : top);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_EnvelopePainter o) =>
      o.volume != volume ||
      o.fadeInFrac != fadeInFrac ||
      o.fadeOutFrac != fadeOutFrac;
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.scale,
    required this.durationMs,
    this.markers = const [],
  });
  final double scale;
  final int durationMs;
  final List<TimelineMarker> markers;

  @override
  void paint(Canvas canvas, Size size) {
    // Label spacing: at least ~56px between labels.
    const steps = [1, 2, 5, 10, 15, 30, 60, 120, 300];
    final step = steps.firstWhere((s) => s * scale >= 56, orElse: () => 600);
    final dot = Paint()..color = pikoDisabled;
    final seconds = max(durationMs / 1000, size.width / scale);
    final cy = size.height / 2 + 1;
    for (var s = 0; s <= seconds; s++) {
      final x = s * scale;
      if (s % step == 0) {
        final label = s >= 60
            ? '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'
            : '${s}S';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: pikoCaption.copyWith(fontSize: 10, letterSpacing: .8),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 4, cy - tp.height / 2));
      } else if (scale >= 30 || (s % step) * 2 == step) {
        canvas.drawCircle(Offset(x, cy), 1.5, dot);
      }
    }
    _paintMarkers(canvas, size);
  }

  void _paintMarkers(Canvas canvas, Size size) {
    for (final m in markers) {
      final x = m.timeMs / 1000 * scale;
      final paint = Paint()..color = Color(m.colorArgb);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        paint..strokeWidth = 1.5,
      );
      final flag = Path()
        ..moveTo(x, 0)
        ..lineTo(x + 9, 3.5)
        ..lineTo(x, 7)
        ..close();
      canvas.drawPath(flag, paint..style = PaintingStyle.fill);
    }
  }

  @override
  bool shouldRepaint(_RulerPainter o) =>
      o.scale != scale ||
      o.durationMs != durationMs ||
      !identical(o.markers, markers);
}

/// Timeline tiles are about 50 px tall; the stored thumbnail is 480 px. Decode
/// it at tile size so many clips do not each hold a full-size bitmap.
ImageProvider _thumbImage(String path) =>
    ResizeImage(FileImage(File(path)), height: 160);

/// Thin diagonal stripes over a dimmed row: the look of a locked track.
class _LockHatch extends CustomPainter {
  const _LockHatch();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: .35),
    );
    final line = Paint()
      ..color = Colors.white.withValues(alpha: .10)
      ..strokeWidth = 1.5;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var x = -size.height; x < size.width; x += 12) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LockHatch oldDelegate) => false;
}
