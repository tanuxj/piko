import 'dart:math';

import 'adjustment.dart';
import 'audio_layout.dart';
import 'audio_link.dart';
export 'audio_link.dart';
import 'track_lock.dart';
export 'track_lock.dart';
import 'text_items.dart';
export 'text_items.dart';
import 'track_layout.dart';
export 'track_layout.dart';
import 'audio_ducking.dart';
import 'audio_fx.dart';
import 'clip_composite.dart';
import 'brand_kit.dart';
import 'captions.dart';
import 'compound.dart';
export 'compound.dart';
import 'markers.dart';
import 'stickers.dart';
export 'markers.dart';
export 'stickers.dart';
export 'adjustment.dart';
import 'video_overlay.dart';
export 'video_overlay.dart';
import 'clip_speed.dart';
import 'grade_keys.dart';
export 'grade_keys.dart';
import 'clip_steady.dart';
export 'clip_steady.dart';
import 'speed_curve.dart';
import 'visual_edits.dart';
import 'transitions.dart';
export 'audio_ducking.dart';
export 'audio_fx.dart';
export 'clip_composite.dart';
export 'brand_kit.dart';
export 'captions.dart';
export 'clip_speed.dart';
export 'speed_curve.dart';
export 'visual_edits.dart';
export 'transitions.dart';

final _random = Random();
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-${_random.nextInt(0x7fffffff).toRadixString(16)}';

enum ProjectFrame {
  landscape('Landscape', '16:9', 1920, 1080),
  portrait('Portrait', '9:16', 1080, 1920),
  square('Square', '1:1', 1080, 1080),
  feed('Feed', '4:5', 1080, 1350);

  const ProjectFrame(this.label, this.ratio, this.width, this.height);
  final String label;
  final String ratio;
  final int width;
  final int height;
}

enum MediaKind { video, audio, image }

class MediaAsset {
  static const maxImageDurationMs = 10000;
  const MediaAsset({
    required this.id,
    required this.name,
    required this.path,
    required this.durationMs,
    required this.width,
    required this.height,
    this.thumbnailPath,
    this.kind = MediaKind.video,
  });

  final String id;
  final String name;
  final String path;
  final int durationMs;
  final int width;
  final int height;
  final String? thumbnailPath;
  final MediaKind kind;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'path': path,
    'durationMs': durationMs,
    'width': width,
    'height': height,
    'thumbnailPath': thumbnailPath,
    'kind': kind.name,
  };

  factory MediaAsset.fromJson(Map<String, dynamic> json) => MediaAsset(
    id: json['id'] as String,
    name: json['name'] as String,
    path: json['path'] as String,
    durationMs: json['durationMs'] as int,
    width: json['width'] as int,
    height: json['height'] as int,
    thumbnailPath: json['thumbnailPath'] as String?,
    kind: MediaKind.values.byName(json['kind'] as String? ?? 'video'),
  );
}

/// An independent music/voice placement. Video determines project length.
class AudioClip {
  const AudioClip({
    String? id,
    required this.assetId,
    required this.sourceInMs,
    required this.sourceOutMs,
    this.startMs = 0,
    this.volume = 0.7,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    this.envelope,
    this.afx = const AudioFx(),
    this.anim = const ClipAnim(),
    this.fadeCurve = 'linear',
    this.track = 0,
    this.link,
  }) : id = id ?? assetId;

  /// Set on a sound taken out of a video clip: it moves, trims and splits with that clip.
  final AudioLink? link;

  final String id;
  final String assetId;

  /// Which row of its lane (music or voice) the clip sits on; 0 is the first.
  final int track;
  final int sourceInMs;
  final int sourceOutMs;
  final int startMs;
  final double volume;
  final int fadeInMs, fadeOutMs;
  final AudioEnvelope? envelope;

  /// Effects, volume/pan keyframes (source ms) and the shape of the fades.
  final AudioFx afx;
  final ClipAnim anim;
  final String fadeCurve;
  int get durationMs => sourceOutMs - sourceInMs;
  int get endMs => startMs + durationMs;
  int audibleDurationMs(int videoDurationMs) =>
      min(durationMs, max(0, videoDurationMs - startMs));

  AudioFadeTimes effectiveFades(int videoDurationMs) => AudioFadeTimes.fit(
    audibleDurationMs(videoDurationMs),
    fadeInMs,
    fadeOutMs,
  );

  AudioClip copyWith({
    String? id,
    int? sourceInMs,
    int? sourceOutMs,
    int? startMs,
    double? volume,
    int? fadeInMs,
    int? fadeOutMs,
    AudioEnvelope? envelope,
    bool resetEnvelope = false,
    AudioFx? afx,
    ClipAnim? anim,
    String? fadeCurve,
    int? track,
    AudioLink? link,
    bool clearLink = false,
  }) => AudioClip(
    link: clearLink ? null : link ?? this.link,
    track: track ?? this.track,
    id: id ?? this.id,
    assetId: assetId,
    sourceInMs: sourceInMs ?? this.sourceInMs,
    sourceOutMs: sourceOutMs ?? this.sourceOutMs,
    startMs: startMs ?? this.startMs,
    volume: volume ?? this.volume,
    fadeInMs: fadeInMs ?? this.fadeInMs,
    fadeOutMs: fadeOutMs ?? this.fadeOutMs,
    envelope: resetEnvelope ? null : envelope ?? this.envelope,
    afx: afx ?? this.afx,
    anim: anim ?? this.anim,
    fadeCurve: fadeCurve ?? this.fadeCurve,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'assetId': assetId,
    'sourceInMs': sourceInMs,
    'sourceOutMs': sourceOutMs,
    'startMs': startMs,
    'volume': volume,
    'fadeInMs': fadeInMs,
    'fadeOutMs': fadeOutMs,
    'envelope': envelope?.toJson(),
    if (!afx.isDefault) 'afx': afx.toJson(),
    if (!anim.isEmpty) 'anim': anim.toJson(),
    if (fadeCurve != 'linear') 'fadeCurve': fadeCurve,
    if (track != 0) 'track': track,
    if (link != null) 'link': link!.toJson(),
  };

  factory AudioClip.fromJson(Map<String, dynamic> json) => AudioClip(
    id: json['id'] as String?,
    assetId: json['assetId'] as String,
    sourceInMs: json['sourceInMs'] as int,
    sourceOutMs: json['sourceOutMs'] as int,
    startMs: json['startMs'] as int,
    volume: (json['volume'] as num).toDouble(),
    fadeInMs: json['fadeInMs'] as int? ?? 0,
    fadeOutMs: json['fadeOutMs'] as int? ?? 0,
    envelope: json['envelope'] == null
        ? null
        : AudioEnvelope.fromJson(
            Map<String, dynamic>.from(json['envelope'] as Map),
          ),
    afx: AudioFx.fromJson(json['afx']),
    anim: ClipAnim.fromJson(json['anim']),
    fadeCurve: audioFadeCurves.any((c) => c.$1 == json['fadeCurve'])
        ? json['fadeCurve'] as String
        : 'linear',
    track: json['track'] as int? ?? 0,
    link: AudioLink.fromJson(json['link']),
  );
}

/// Source anchors retain the audible fade curve when a placement is split.
class AudioEnvelope {
  const AudioEnvelope({
    required this.sourceInMs,
    required this.sourceOutMs,
    required this.fadeInMs,
    required this.fadeOutMs,
  });
  final int sourceInMs, sourceOutMs, fadeInMs, fadeOutMs;
  void validate(int assetDurationMs) {
    if (sourceInMs < 0 ||
        sourceOutMs <= sourceInMs ||
        sourceOutMs > assetDurationMs ||
        fadeInMs < 0 ||
        fadeOutMs < 0 ||
        fadeInMs > AudioFadeTimes.maxDurationMs ||
        fadeOutMs > AudioFadeTimes.maxDurationMs ||
        fadeInMs + fadeOutMs > sourceOutMs - sourceInMs) {
      throw const FormatException('Invalid split audio fade envelope.');
    }
  }

  double gainAt(int sourceMs) => min(
    fadeInMs == 0
        ? (sourceMs < sourceInMs ? 0.0 : 1.0)
        : (sourceMs - sourceInMs) / fadeInMs,
    fadeOutMs == 0
        ? (sourceMs >= sourceOutMs ? 0.0 : 1.0)
        : (sourceOutMs - sourceMs) / fadeOutMs,
  ).clamp(0.0, 1.0);
  Map<String, Object?> toJson() => {
    'sourceInMs': sourceInMs,
    'sourceOutMs': sourceOutMs,
    'fadeInMs': fadeInMs,
    'fadeOutMs': fadeOutMs,
  };
  factory AudioEnvelope.fromJson(Map<String, dynamic> json) => AudioEnvelope(
    sourceInMs: json['sourceInMs'] as int,
    sourceOutMs: json['sourceOutMs'] as int,
    fadeInMs: json['fadeInMs'] as int,
    fadeOutMs: json['fadeOutMs'] as int,
  );
}

/// Millisecond fades never overlap. Requested times remain stored on the clip.
class AudioFadeTimes {
  const AudioFadeTimes(this.fadeInMs, this.fadeOutMs);
  final int fadeInMs, fadeOutMs;
  static const maxDurationMs = 10000;

  factory AudioFadeTimes.fit(int audibleMs, int fadeInMs, int fadeOutMs) {
    if (audibleMs < 0 ||
        [fadeInMs, fadeOutMs].any((v) => v < 0 || v > maxDurationMs)) {
      throw const FormatException('Invalid audio fade duration.');
    }
    final total = fadeInMs + fadeOutMs;
    if (total <= audibleMs) return AudioFadeTimes(fadeInMs, fadeOutMs);
    final fadeIn = audibleMs * fadeInMs ~/ total;
    return AudioFadeTimes(fadeIn, audibleMs - fadeIn);
  }
}

class TimelineClip {
  static const maxGapMs = 24 * 60 * 60 * 1000;
  const TimelineClip({
    required this.id,
    required this.assetId,
    required this.sourceInMs,
    required this.sourceOutMs,
    this.gapBeforeMs = 0,
    this.transform = const ClipTransform(),
    this.color = const ClipColor(),
    this.title,
    this.speed = ClipSpeed.normal,
    this.speedCurve,
    this.fx = const ClipFx(),
    this.grade = const ClipGrade(),
    this.gradeKeys = const [],
    this.stack = const [],
    this.anim = const ClipAnim(),
    this.afx = const AudioFx(),
    this.mask,
    this.key,
    this.cutout,
    this.qual,
    this.muted = false,
    this.compound,
    this.steady,
  });
  final String id, assetId;

  /// Stabilization (measured camera path and strength); null when off.
  final ClipSteady? steady;

  /// Set when this clip is a group of clips rendered into one video.
  final CompoundSource? compound;
  final int sourceInMs, sourceOutMs;

  /// The clip's own sound is off (for example after Extract audio moved it to its own track).
  final bool muted;

  /// Empty timeline time before this clip, independent of its source range.
  final int gapBeforeMs;
  final ClipTransform transform;
  final ClipColor color;
  final ClipTitle? title;
  final ClipSpeed speed;

  /// A smooth speed curve over the footage; when set, [speed] is [ClipSpeed.normal].
  final SpeedCurve? speedCurve;
  final ClipFx fx;
  final ClipGrade grade;

  /// Whole grades keyed at moments of the source, in time order. While there are any they replace
  /// [grade] in the picture, and [grade] follows the first key (so saved looks and copies read it).
  final List<GradeKey> gradeKeys;

  /// Ordered GPU effects; the order is the render order.
  final List<EffectInstance> stack;

  /// Keyframed properties (position, scale, rotation, opacity, effect settings).
  final ClipAnim anim;

  /// Effects on this clip's own sound (EQ, dynamics, pitch, space).
  final AudioFx afx;

  /// Shape mask and chroma key (green screen); null when off.
  final ClipMask? mask;
  final ChromaKey? key;

  /// Background removal (a person matte made on this phone); null when off.
  final ClipCutout? cutout;

  /// Secondary colour correction (change only a chosen range of colours); null when off.
  final ClipQualifier? qual;
  int get sourceDurationMs => sourceOutMs - sourceInMs;
  int get durationUs => speedCurve == null
      ? speed.timelineUs(sourceDurationMs * 1000)
      : _curveMap().durationUs;

  /// True when the clip plays at anything but its natural speed (a fixed speed or a curve).
  bool get retimed => speed != ClipSpeed.normal || speedCurve != null;

  /// True when the picture's place changes over the clip (a Motion preset or keyed position, scale or turn):
  /// the only clips motion blur touches.
  bool get poseMoves =>
      transform.motion != null ||
      const ['x', 'y', 'scale', 'rotation'].any(anim.animated);

  static final _maps = Expando<SpeedMap>('clip speed maps');
  SpeedMap _curveMap() =>
      _maps[this] ??= speedCurve!.map(sourceInMs, sourceOutMs);

  /// Timeline time (microseconds into the clip) at which the footage [sourceOffsetUs] after
  /// the in-point plays. The one place that turns source time into timeline time.
  int timelineUsFor(int sourceOffsetUs) => speedCurve == null
      ? speed.timelineUs(sourceOffsetUs)
      : _curveMap().timelineUs(sourceOffsetUs);

  /// Source milliseconds after the in-point playing [localTimelineUs] into the clip.
  int sourceOffsetMsAt(int localTimelineUs) => speedCurve == null
      ? speed.sourceMsAt(localTimelineUs)
      : (_curveMap().sourceUs(localTimelineUs.toDouble()) / 1000).round();

  /// Timeline microseconds that the footage between source times [fromMs] and [toMs] takes.
  int timelineUsSpan(int fromMs, int toMs) => speedCurve == null
      ? speed.timelineUs((toMs - fromMs) * 1000)
      : timelineUsFor((toMs - sourceInMs) * 1000) -
            timelineUsFor((fromMs - sourceInMs) * 1000);

  /// Source milliseconds that play per timeline millisecond at source time [ms].
  double speedAtSourceMs(int ms) =>
      speedCurve == null ? speed.multiplier : speedCurve!.at(ms.toDouble());

  /// The fastest the clip ever plays (its fixed speed, or the curve's peak).
  double get fastestSpeed => speedCurve?.fastest ?? speed.multiplier;

  /// How many source milliseconds play per timeline millisecond right at [localTimelineMs] into the clip.
  double speedAtLocalMs(int localTimelineMs) {
    final curve = speedCurve;
    if (curve == null) return speed.multiplier;
    final map = _curveMap();
    return map.speedAt(map.sourceUs(localTimelineMs * 1000.0).floor());
  }

  int get durationMs => max(1, (durationUs + 500) ~/ 1000);
  TimelineClip copyWith({
    String? id,
    String? assetId,
    int? sourceInMs,
    int? sourceOutMs,
    int? gapBeforeMs,
    ClipTransform? transform,
    ClipColor? color,
    ClipTitle? title,
    bool removeTitle = false,
    ClipSpeed? speed,
    SpeedCurve? speedCurve,
    bool clearSpeedCurve = false,
    ClipFx? fx,
    ClipGrade? grade,
    List<GradeKey>? gradeKeys,
    List<EffectInstance>? stack,
    ClipAnim? anim,
    AudioFx? afx,
    ClipMask? mask,
    ChromaKey? key,
    ClipCutout? cutout,
    bool clearCutout = false,
    ClipQualifier? qual,
    bool clearQual = false,
    bool clearMask = false,
    bool clearKey = false,
    bool? muted,
    CompoundSource? compound,
    bool clearCompound = false,
    ClipSteady? steady,
    bool clearSteady = false,
  }) => TimelineClip(
    id: id ?? this.id,
    assetId: assetId ?? this.assetId,
    sourceInMs: sourceInMs ?? this.sourceInMs,
    sourceOutMs: sourceOutMs ?? this.sourceOutMs,
    gapBeforeMs: gapBeforeMs ?? this.gapBeforeMs,
    transform: transform ?? this.transform,
    color: color ?? this.color,
    title: removeTitle ? null : title ?? this.title,
    speed: speed ?? this.speed,
    speedCurve: clearSpeedCurve ? null : speedCurve ?? this.speedCurve,
    fx: fx ?? this.fx,
    grade: grade ?? this.grade,
    gradeKeys: gradeKeys ?? this.gradeKeys,
    stack: stack ?? this.stack,
    anim: anim ?? this.anim,
    afx: afx ?? this.afx,
    mask: clearMask ? null : mask ?? this.mask,
    key: clearKey ? null : key ?? this.key,
    cutout: clearCutout ? null : cutout ?? this.cutout,
    qual: clearQual ? null : qual ?? this.qual,
    muted: muted ?? this.muted,
    compound: clearCompound ? null : compound ?? this.compound,
    steady: clearSteady ? null : steady ?? this.steady,
  );
  Map<String, Object?> toJson() => {
    'id': id,
    'assetId': assetId,
    'sourceInMs': sourceInMs,
    'sourceOutMs': sourceOutMs,
    if (gapBeforeMs != 0) 'gapBeforeMs': gapBeforeMs,
    if (muted) 'muted': true,
    'transform': transform.toJson(),
    'color': color.toJson(),
    'title': title?.toJson(),
    'speed': speed.multiplier,
    if (speedCurve != null) 'speedCurve': speedCurve!.toJson(),
    if (!fx.isDefault) 'fx': fx.toJson(),
    if (!grade.isDefault) 'grade': grade.toJson(),
    if (gradeKeys.isNotEmpty)
      'gradeKeys': gradeKeys.map((k) => k.toJson()).toList(),
    if (stack.isNotEmpty) 'stack': stack.map((e) => e.toJson()).toList(),
    if (!anim.isEmpty) 'anim': anim.toJson(),
    if (!afx.isDefault) 'afx': afx.toJson(),
    if (mask != null) 'mask': mask!.toJson(),
    if (key != null) 'key': key!.toJson(),
    if (cutout != null) 'cutout': cutout!.toJson(),
    if (qual != null) 'qual': qual!.toJson(),
    if (compound != null) 'compound': compound!.toJson(),
    if (steady != null) 'steady': steady!.toJson(),
  };
  factory TimelineClip.fromJson(Map<String, dynamic> json) => TimelineClip(
    id: json['id'] as String,
    assetId: json['assetId'] as String,
    sourceInMs: json['sourceInMs'] as int,
    sourceOutMs: json['sourceOutMs'] as int,
    gapBeforeMs: json['gapBeforeMs'] as int? ?? 0,
    speed: json.containsKey('speed')
        ? ClipSpeed.fromValue(json['speed'])
        : ClipSpeed.normal,
    speedCurve: json['speedCurve'] == null
        ? null
        : SpeedCurve.fromJson(
            Map<String, dynamic>.from(json['speedCurve'] as Map),
          ),
    color: json['color'] == null
        ? const ClipColor()
        : ClipColor.fromJson(Map<String, dynamic>.from(json['color'] as Map)),
    transform: json['transform'] == null
        ? const ClipTransform()
        : ClipTransform.fromJson(
            Map<String, dynamic>.from(json['transform'] as Map),
          ),
    title: json['title'] == null
        ? null
        : ClipTitle.fromJson(Map<String, dynamic>.from(json['title'] as Map)),
    fx: ClipFx.fromJson(json['fx']),
    grade: ClipGrade.fromJson(json['grade']),
    gradeKeys: gradeKeysFromJson(json['gradeKeys']),
    stack: effectStackFromJson(json['stack']),
    anim: ClipAnim.fromJson(json['anim']),
    afx: AudioFx.fromJson(json['afx']),
    mask: ClipMask.fromJson(json['mask']),
    key: ChromaKey.fromJson(json['key']),
    cutout: ClipCutout.fromJson(json['cutout']),
    qual: ClipQualifier.fromJson(json['qual']),
    muted: json['muted'] == true,
    compound: CompoundSource.fromJson(json['compound']),
    steady: ClipSteady.fromJson(json['steady']),
  );
}

class PikoProject {
  PikoProject({
    required this.id,
    required this.name,
    required this.frame,
    required this.createdAt,
    required this.updatedAt,
    List<MediaAsset> assets = const [],
    List<TimelineClip> clips = const [],
    List<VideoTransition> transitions = const [],
    AudioClip? audio,
    AudioClip? voice,
    List<AudioClip>? audioClips,
    List<AudioClip>? voiceClips,
    this.originalAudioVolume = 1,
    this.ducking = const AudioDucking(),
    this.masterAudio = const AudioFx(),
    VideoOverlay? overlay,
    List<VideoOverlay>? overlays,
    CaptionTrack? captions,
    this.logo,
    List<TimelineMarker> markers = const [],
    List<AdjustmentLayer> adjustments = const [],
    List<Sticker> stickers = const [],
    Set<String> lockedTracks = const {},
    List<TextItem> texts = const [],
  }) : captions = captions ?? CaptionTrack(),
       texts = List.unmodifiable(texts),
       lockedTracks = Set.unmodifiable(lockedTracks),
       adjustments = List.unmodifiable(adjustments),
       stickers = List.unmodifiable(stickers),
       markers = List.unmodifiable(Markers.sorted(markers)),
       overlays = List.unmodifiable(overlays ?? [?overlay]),
       audioClips = List.unmodifiable(audioClips ?? [?audio]),
       voiceClips = List.unmodifiable(voiceClips ?? [?voice]),
       assets = List.unmodifiable(assets),
       transitions = List.unmodifiable(transitions),
       clips = List.unmodifiable(clips) {
    validate();
  }

  factory PikoProject.create(String name, ProjectFrame frame) {
    final now = DateTime.now().toUtc();
    return PikoProject(
      id: newId(),
      name: name.trim(),
      frame: frame,
      createdAt: now,
      updatedAt: now,
    );
  }

  final String id;
  final String name;
  final ProjectFrame frame;

  /// Flags on the ruler, sorted by time. Not part of the render.
  final List<TimelineMarker> markers;

  /// Time-ranged looks that sit over every clip (and the overlay), under titles and the logo.
  final List<AdjustmentLayer> adjustments;
  final List<Sticker> stickers;

  /// Timeline rows the user locked ([TrackLock] keys). Not part of the render.
  final Set<String> lockedTracks;

  /// Text placed on its own on the timeline, over any clips (titles on a clip live on the clip).
  final List<TextItem> texts;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<MediaAsset> assets;
  final List<TimelineClip> clips;
  final ProjectLogo? logo;
  final List<VideoTransition> transitions;
  final List<AudioClip> audioClips;
  final List<AudioClip> voiceClips;
  // First-clip conveniences for earlier integrations. Editing uses lane + ID.
  AudioClip? get audio => audioClips.firstOrNull;
  AudioClip? get voice => voiceClips.firstOrNull;
  List<AudioClip> sounds(bool voice) => voice ? voiceClips : audioClips;
  MediaAsset soundAsset(AudioClip clip) =>
      assets.firstWhere((a) => a.id == clip.assetId);
  final double originalAudioVolume;
  final AudioDucking ducking;

  /// Effects on the final mix (EQ, compressor, limiter...). Pan and pitch are not offered here.
  final AudioFx masterAudio;

  /// Video layers above the main track. A layer on a higher [VideoOverlay.track] covers a lower one.
  final List<VideoOverlay> overlays;

  /// First overlay, kept for callers that only ever dealt with one.
  VideoOverlay? get overlay => overlays.firstOrNull;
  final CaptionTrack captions;
  MediaAsset? get overlayAsset =>
      overlay == null ? null : assetOfOverlay(overlay!);
  MediaAsset assetOfOverlay(VideoOverlay layer) =>
      assets.firstWhere((a) => a.id == layer.assetId);
  VideoOverlay? overlayById(String id) =>
      overlays.where((o) => o.id == id).firstOrNull;

  /// Overlays on [track], earliest first.
  /// The most videos that play at the same moment: the main track plus every
  /// overlay layer that overlaps in time. Each one needs its own decoder.
  int get peakVideoLayers {
    final events = <(int, int)>[];
    for (final o in overlays) {
      final shown = o.visibleMs(durationMs);
      if (shown <= 0 || o.opacity <= 0) continue;
      events
        ..add((o.startMs, 1))
        ..add((o.startMs + shown, -1));
    }
    // Ends sort before starts at the same instant so touching layers do not count twice.
    events.sort(
      (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
    );
    var now = 0, peak = 0;
    for (final e in events) {
      now += e.$2;
      peak = max(peak, now);
    }
    return 1 + peak;
  }

  List<VideoOverlay> overlaysOn(int track) =>
      overlays.where((o) => o.track == track).toList()
        ..sort((a, b) => a.startMs.compareTo(b.startMs));

  /// How many overlay rows the timeline shows.
  int get overlayTrackCount =>
      overlays.isEmpty ? 0 : overlays.map((o) => o.track).reduce(max) + 1;
  late final timeline = TimelineLayout(
    clips.map((clip) => clip.durationMs).toList(),
    [
      for (var i = 0; i < clips.length; i++)
        i == 0 ? 0 : transitionAfter(clips[i - 1].id)?.durationMs ?? 0,
    ],
    preciseDurationsUs: clips.map((clip) => clip.durationUs).toList(),
    gapsBeforeMs: clips.map((clip) => clip.gapBeforeMs).toList(),
  );
  int get durationMs => timeline.durationMs;
  VideoTransition? transitionAfter(String clipId) =>
      transitions.where((t) => t.fromClipId == clipId).firstOrNull;
  Set<String> get usedAssetIds => {
    for (final c in clips) ...[c.assetId, ...?c.compound?.assetIds],
    for (final c in [...audioClips, ...voiceClips]) c.assetId,
    for (final o in overlays) o.assetId,
  };
  List<MediaAsset> get unusedAssets =>
      assets.where((a) => !usedAssetIds.contains(a.id)).toList();
  MediaAsset assetFor(TimelineClip clip) =>
      assets.firstWhere((asset) => asset.id == clip.assetId);
  MediaAsset? get audioAsset => audio == null
      ? null
      : assets.firstWhere((asset) => asset.id == audio!.assetId);

  MediaAsset? get voiceAsset => voice == null
      ? null
      : assets.firstWhere((asset) => asset.id == voice!.assetId);

  int startOf(String clipId) {
    final index = clips.indexWhere((clip) => clip.id == clipId);
    if (index >= 0) return timeline.startsMs[index];
    throw ArgumentError('Clip is not in this project.');
  }

  void validate() {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(id) ||
        name.trim().isEmpty ||
        name.length > 80) {
      throw const FormatException('Invalid project identity or name.');
    }
    masterAudio.validate();
    if (texts.length > TextItem.maxItems ||
        texts.map((t) => t.id).toSet().length != texts.length) {
      throw const FormatException('Too many text items, or a duplicate one.');
    }
    for (final t in texts) {
      t.validate();
    }
    final assetMap = {for (final asset in assets) asset.id: asset};
    if (assetMap.length != assets.length ||
        clips.map((clip) => clip.id).toSet().length != clips.length) {
      throw const FormatException('Duplicate asset or clip identity.');
    }
    for (final asset in assets) {
      if (asset.durationMs <= 0 ||
          (asset.kind == MediaKind.image &&
              asset.durationMs > MediaAsset.maxImageDurationMs) ||
          (asset.kind != MediaKind.audio &&
              (asset.width <= 0 || asset.height <= 0)) ||
          asset.path.isEmpty) {
        throw const FormatException('Invalid media metadata.');
      }
    }
    for (final clip in clips) {
      final asset = assetMap[clip.assetId];
      if (asset == null ||
          asset.kind == MediaKind.audio ||
          clip.sourceInMs < 0 ||
          clip.sourceDurationMs <= 0 ||
          clip.gapBeforeMs < 0 ||
          clip.gapBeforeMs > TimelineClip.maxGapMs ||
          clip.sourceOutMs > asset.durationMs) {
        throw const FormatException('Clip source range is invalid.');
      }
      if (asset.kind == MediaKind.image && clip.retimed) {
        throw const FormatException(
          'Use hold duration to change a frozen frame length.',
        );
      }
      if (clip.speedCurve != null) {
        if (clip.speed != ClipSpeed.normal) {
          throw const FormatException(
            'A speed curve replaces the fixed clip speed.',
          );
        }
        clip.speedCurve!.validate();
      }
      clip.transform.validate(asset.durationMs);
      clip.color.validate();
      clip.fx.validate();
      clip.grade.validate();
      validateGradeKeys(clip.gradeKeys);
      validateEffectStack(clip.stack);
      clip.anim.validate();
      clip.afx.validate();
      clip.mask?.validate();
      clip.key?.validate();
      clip.cutout?.validate();
      clip.qual?.validate();
      clip.steady?.validate();
      clip.title?.validate(asset.durationMs);
      clip.compound?.validate(assetMap);
    }
    if (overlays.length > maxOverlays ||
        overlays.map((o) => o.id).toSet().length != overlays.length) {
      throw const FormatException('Too many or duplicate video overlays.');
    }
    for (final layer in overlays) {
      final asset = assetMap[layer.assetId];
      if (asset == null || asset.kind == MediaKind.audio) {
        throw const FormatException(
          'An overlay needs a video or picture asset.',
        );
      }
      layer.validate(
        durationMs: asset.durationMs,
        projectAspect: frame.width / frame.height,
        sourceAspect: asset.width / asset.height,
      );
    }
    logo?.validate();
    if (markers.length > TimelineMarker.maxMarkers ||
        markers.map((m) => m.id).toSet().length != markers.length) {
      throw const FormatException('Too many or duplicate markers.');
    }
    for (final m in markers) {
      m.validate();
    }
    if (adjustments.length > AdjustmentLayer.maxLayers ||
        adjustments.map((a) => a.id).toSet().length != adjustments.length) {
      throw const FormatException('Too many or duplicate adjustment layers.');
    }
    validateStickers(stickers);
    for (final a in adjustments) {
      a.validate();
    }
    final boundaries = <String>{};
    for (final transition in transitions) {
      final index = clips.indexWhere(
        (clip) => clip.id == transition.fromClipId,
      );
      if (index < 0 ||
          index + 1 >= clips.length ||
          clips[index + 1].id != transition.toClipId ||
          clips[index + 1].gapBeforeMs != 0 ||
          transition.durationMs <= 0 ||
          transition.durationMs > VideoTransition.maxDurationMs ||
          !boundaries.add(transition.fromClipId)) {
        throw const FormatException(
          'Transition must join two adjacent clips once.',
        );
      }
    }
    if (!originalAudioVolume.isFinite ||
        originalAudioVolume < 0 ||
        originalAudioVolume > 1) {
      throw const FormatException('Original audio volume must be from 0 to 1.');
    }
    for (final lane in [audioClips, voiceClips]) {
      if (lane.map((c) => c.id).toSet().length != lane.length ||
          lane.any((c) => c.id.isEmpty)) {
        throw const FormatException('Duplicate or empty audio clip identity.');
      }
    }
    for (final audio in [...audioClips, ...voiceClips]) {
      final asset = assetMap[audio.assetId];
      if (asset == null ||
          asset.kind != MediaKind.audio ||
          audio.sourceInMs < 0 ||
          audio.durationMs <= 0 ||
          audio.sourceOutMs > asset.durationMs ||
          audio.startMs < 0 ||
          audio.track < 0 ||
          audio.track >= maxSoundTracks ||
          !audio.volume.isFinite ||
          audio.volume < 0 ||
          audio.volume > 1 ||
          [audio.fadeInMs, audio.fadeOutMs].any(
            (v) =>
                v < 0 ||
                v > AudioFadeTimes.maxDurationMs ||
                v > asset.durationMs,
          )) {
        throw const FormatException(
          'Audio source range, placement, volume, or fades are invalid.',
        );
      }
      audio.envelope?.validate(asset.durationMs);
      audio.afx.validate();
      audio.anim.validate();
    }
  }

  PikoProject copyWith({
    String? name,
    ProjectFrame? frame,
    List<MediaAsset>? assets,
    List<TimelineClip>? clips,
    List<VideoTransition>? transitions,
    AudioClip? audio,
    AudioClip? voice,
    List<AudioClip>? audioClips,
    List<AudioClip>? voiceClips,
    bool removeVoice = false,
    bool removeAudio = false,
    double? originalAudioVolume,
    AudioDucking? ducking,
    AudioFx? masterAudio,
    VideoOverlay? overlay,
    List<VideoOverlay>? overlays,
    bool removeOverlay = false,
    CaptionTrack? captions,
    ProjectLogo? logo,
    bool removeLogo = false,
    List<TimelineMarker>? markers,
    List<AdjustmentLayer>? adjustments,
    List<Sticker>? stickers,
    Set<String>? lockedTracks,
    List<TextItem>? texts,
  }) => PikoProject(
    id: id,
    name: name ?? this.name,
    frame: frame ?? this.frame,
    createdAt: createdAt,
    updatedAt: DateTime.now().toUtc(),
    assets: assets ?? this.assets,
    clips: clips ?? this.clips,
    transitions:
        transitions ??
        (clips == null ? this.transitions : _retainedTransitions(clips)),
    audioClips:
        audioClips ??
        (removeAudio
            ? this.audioClips.skip(1).toList()
            : audio == null
            ? this.audioClips
            : [audio, ...this.audioClips.skip(1)]),
    voiceClips:
        voiceClips ??
        (removeVoice
            ? this.voiceClips.skip(1).toList()
            : voice == null
            ? this.voiceClips
            : [voice, ...this.voiceClips.skip(1)]),
    originalAudioVolume: originalAudioVolume ?? this.originalAudioVolume,
    ducking: ducking ?? this.ducking,
    masterAudio: masterAudio ?? this.masterAudio,
    overlays:
        overlays ??
        (removeOverlay
            ? this.overlays.skip(1).toList()
            : overlay == null
            ? this.overlays
            : [overlay, ...this.overlays.skip(1)]),
    captions: captions ?? this.captions,
    logo: removeLogo ? null : logo ?? this.logo,
    markers: markers ?? this.markers,
    adjustments: adjustments ?? this.adjustments,
    stickers: stickers ?? this.stickers,
    lockedTracks: lockedTracks ?? this.lockedTracks,
    texts: texts ?? this.texts,
  );

  Map<String, Object?> toJson() => {
    'schemaVersion': 17,
    'id': id,
    'name': name,
    'frame': frame.name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'assets': assets.map((asset) => asset.toJson()).toList(),
    'clips': clips.map((clip) => clip.toJson()).toList(),
    'transitions': transitions.map((t) => t.toJson()).toList(),
    'audioClips': audioClips.map((c) => c.toJson()).toList(),
    'voiceClips': voiceClips.map((c) => c.toJson()).toList(),
    'originalAudioVolume': originalAudioVolume,
    'ducking': ducking.toJson(),
    if (!masterAudio.isDefault) 'masterAudio': masterAudio.toJson(),
    'overlays': overlays.map((o) => o.toJson()).toList(),
    'captions': captions.toJson(),
    if (logo != null) 'logo': logo!.toJson(),
    if (markers.isNotEmpty) 'markers': markers.map((m) => m.toJson()).toList(),
    if (adjustments.isNotEmpty)
      'adjustments': adjustments.map((a) => a.toJson()).toList(),
    if (stickers.isNotEmpty)
      'stickers': stickers.map((s) => s.toJson()).toList(),
    if (lockedTracks.isNotEmpty) 'lockedTracks': [...lockedTracks]..sort(),
    if (texts.isNotEmpty) 'texts': [for (final t in texts) t.toJson()],
  };

  factory PikoProject.fromJson(Map<String, dynamic> json) {
    final version = json['schemaVersion'];
    if (version is! int || version < 1 || version > 17) {
      throw const FormatException('Unsupported Piko project version.');
    }
    List<AudioClip> sounds(String key, String legacy, int since) {
      if (version >= 9) {
        return (json[key] as List).map((value) {
          final map = Map<String, dynamic>.from(value as Map);
          if (map['id'] is! String || (map['id'] as String).isEmpty) {
            throw const FormatException('Missing audio clip identity.');
          }
          return AudioClip.fromJson(map);
        }).toList();
      }
      if (version < since || json[legacy] == null) return [];
      return [
        AudioClip.fromJson({
          ...Map<String, dynamic>.from(json[legacy] as Map),
          'id': 'legacy-$legacy',
        }),
      ];
    }

    VideoOverlay readOverlay(Object? value) {
      final map = Map<String, dynamic>.from(value as Map);
      if (version < 14) {
        map['animation'] = null;
      } else if (map['animation'] is! Map) {
        throw const FormatException('Missing overlay animation settings.');
      }
      return VideoOverlay.fromJson(map);
    }

    List<VideoOverlay> readOverlays() {
      if (version >= 16) {
        return [for (final o in json['overlays'] as List) readOverlay(o)];
      }
      if (version < 13 || json['overlay'] == null) return const [];
      return [readOverlay(json['overlay'])];
    }

    // Before tracks existed, overlapping sounds were stacked on screen
    // automatically. Give each one the row it was drawn on.
    List<AudioClip> placed(List<AudioClip> lane) {
      if (version >= 16 || lane.length < 2) return lane;
      final rows = audioRows(lane, 1 << 40);
      return [
        for (var r = 0; r < rows.length; r++)
          for (final c in rows[r])
            c.copyWith(track: min(r, maxSoundTracks - 1)),
      ];
    }

    return PikoProject(
      id: json['id'] as String,
      name: json['name'] as String,
      frame: ProjectFrame.values.byName(json['frame'] as String),
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      transitions: version < 7
          ? const []
          : (json['transitions'] as List)
                .map(
                  (t) => VideoTransition.fromJson(
                    Map<String, dynamic>.from(t as Map),
                  ),
                )
                .toList(),
      overlays: readOverlays(),
      captions: version < 15
          ? CaptionTrack()
          : CaptionTrack.fromJson(
              Map<String, dynamic>.from(json['captions'] as Map),
            ),
      logo: json['logo'] == null
          ? null
          : ProjectLogo.fromJson(
              Map<String, dynamic>.from(json['logo'] as Map),
            ),
      adjustments: json['adjustments'] == null
          ? const []
          : (json['adjustments'] as List)
                .map(
                  (a) => AdjustmentLayer.fromJson(
                    Map<String, dynamic>.from(a as Map),
                  ),
                )
                .toList(),
      texts: [
        for (final t in json['texts'] as List? ?? const [])
          TextItem.fromJson(Map<String, dynamic>.from(t as Map)),
      ],
      lockedTracks: {
        for (final k in json['lockedTracks'] as List? ?? const [])
          if (k is String && TrackLock.valid(k)) k,
      },
      stickers: json['stickers'] == null
          ? const []
          : (json['stickers'] as List)
                .map(
                  (v) => Sticker.fromJson(Map<String, dynamic>.from(v as Map)),
                )
                .toList(),
      markers: json['markers'] == null
          ? const []
          : (json['markers'] as List)
                .map(
                  (m) => TimelineMarker.fromJson(
                    Map<String, dynamic>.from(m as Map),
                  ),
                )
                .toList(),
      audioClips: placed(sounds('audioClips', 'audio', 2)),
      voiceClips: placed(sounds('voiceClips', 'voice', 3)),
      ducking: version < 10
          ? const AudioDucking()
          : AudioDucking.fromJson(json['ducking']),
      masterAudio: AudioFx.fromJson(json['masterAudio']),
      originalAudioVolume: version == 1
          ? 1
          : (json['originalAudioVolume'] as num).toDouble(),
      assets: (json['assets'] as List).map((asset) {
        final value = MediaAsset.fromJson(
          Map<String, dynamic>.from(asset as Map),
        );
        if (version < 12 && value.kind == MediaKind.image) {
          throw const FormatException('Still frames require schema 12.');
        }
        return value;
      }).toList(),
      clips: (json['clips'] as List).map((clip) {
        final map = Map<String, dynamic>.from(clip as Map);
        if (version < 11) {
          map['speed'] = 1;
        } else if (!map.containsKey('speed')) {
          throw const FormatException('Missing clip speed.');
        }
        return TimelineClip.fromJson(map);
      }).toList(),
    );
  }

  List<VideoTransition> _retainedTransitions(List<TimelineClip> nextClips) =>
      transitions.where((t) {
        final index = nextClips.indexWhere((clip) => clip.id == t.fromClipId);
        return index >= 0 &&
            index + 1 < nextClips.length &&
            nextClips[index + 1].id == t.toClipId &&
            nextClips[index + 1].gapBeforeMs == 0;
      }).toList();
}

String formatTime(int milliseconds, {bool precise = false}) {
  final duration = Duration(milliseconds: milliseconds.clamp(0, 1 << 53));
  final minutes = duration.inMinutes.toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  final tenths = (duration.inMilliseconds % 1000 ~/ 100);
  return '$minutes:$seconds${precise ? '.$tenths' : ''}';
}
