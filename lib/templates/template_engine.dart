import 'dart:math';

import '../domain/project.dart';
import 'template_models.dart';

/// The user's media for one slot. [startMs] is where the footage begins and
/// [focus] (-1..1) moves the crop window toward one side of the picture.
class SlotMedia {
  const SlotMedia(this.asset, {this.startMs = 0, this.focus = 0});
  final MediaAsset asset;
  final int startMs;
  final double focus;
  SlotMedia copyWith({int? startMs, double? focus}) => SlotMedia(
    asset,
    startMs: startMs ?? this.startMs,
    focus: focus ?? this.focus,
  );
}

class TemplateEngine {
  static const _maxCrop = .45;

  /// Spreads [media] over [slotCount] slots in order, repeating from the first
  /// when there is less media than slots. Empty input gives empty output.
  static List<SlotMedia> distribute(List<MediaAsset> media, int slotCount) =>
      media.isEmpty
      ? const []
      : [
          for (var i = 0; i < slotCount; i++)
            SlotMedia(media[i % media.length]),
        ];

  /// Crop that makes a source fill the frame instead of leaving bars, without
  /// stretching. Returns (left, right, top, bottom) as fractions of the picture.
  static ({double left, double right, double top, double bottom}) coverCrop(
    int sourceW,
    int sourceH,
    ProjectFrame frame, {
    double focus = 0,
  }) {
    if (sourceW <= 0 || sourceH <= 0) {
      return (left: 0, right: 0, top: 0, bottom: 0);
    }
    final source = sourceW / sourceH, target = frame.width / frame.height;
    final f = focus.clamp(-1.0, 1.0);
    double split(double total) {
      final t = total.clamp(0.0, _maxCrop * 2);
      return t;
    }

    if ((source - target).abs() < .01) {
      return (left: 0, right: 0, top: 0, bottom: 0);
    }
    if (source > target) {
      final total = split(1 - target / source);
      final left = (total / 2 * (1 + f)).clamp(0.0, _maxCrop);
      final right = (total - left).clamp(0.0, _maxCrop);
      return (left: left, right: right, top: 0, bottom: 0);
    }
    final total = split(1 - source / target);
    final top = (total / 2 * (1 + f)).clamp(0.0, _maxCrop);
    final bottom = (total - top).clamp(0.0, _maxCrop);
    return (left: 0, right: 0, top: top, bottom: bottom);
  }

  static ClipMotion? motionFor(SlotMotion kind, int inMs, int outMs) {
    if (kind == SlotMotion.none || outMs <= inMs) return null;
    MotionPose a, b;
    switch (kind) {
      case SlotMotion.pushIn:
        a = const MotionPose(zoom: 1);
        b = const MotionPose(zoom: 1.12);
      case SlotMotion.pullOut:
        a = const MotionPose(zoom: 1.12);
        b = const MotionPose(zoom: 1);
      case SlotMotion.panLeft:
        a = const MotionPose(zoom: 1.12, x: .05);
        b = const MotionPose(zoom: 1.12, x: -.05);
      case SlotMotion.panRight:
        a = const MotionPose(zoom: 1.12, x: -.05);
        b = const MotionPose(zoom: 1.12, x: .05);
      case SlotMotion.driftUp:
        a = const MotionPose(zoom: 1.12, y: .05);
        b = const MotionPose(zoom: 1.12, y: -.05);
      case SlotMotion.none:
        return null;
    }
    return ClipMotion(sourceInMs: inMs, sourceOutMs: outMs, start: a, end: b);
  }

  /// Builds a brand-new project. [media] must hold one entry per slot; missing
  /// entries or media that cannot be used raise a [TemplateException] that
  /// names the slot, so the caller can ask the user to replace just that one.
  static PikoProject instantiate(
    TemplateDef def,
    List<SlotMedia> media, {
    String? name,
  }) {
    def.validate();
    if (media.length < def.slotCount) {
      throw TemplateException(
        media.length,
        'Add media for slot ${media.length + 1}.',
      );
    }
    final overlap = def.overlapMs;
    final assets = <String, MediaAsset>{};
    final clips = <TimelineClip>[];
    for (var i = 0; i < def.slotCount; i++) {
      final slot = def.slots[i];
      final m = media[i];
      final a = m.asset;
      if (a.kind == MediaKind.audio) {
        throw TemplateException(i, 'Slot ${i + 1} needs a video or photo.');
      }
      final wanted = slot.durationMs + (i < def.slotCount - 1 ? overlap : 0);
      final isImage = a.kind == MediaKind.image;
      final from = isImage
          ? 0
          : m.startMs.clamp(0, max(0, a.durationMs - 400)).toInt();
      final to = min(a.durationMs, from + wanted);
      if (to - from < 200) {
        throw TemplateException(i, 'Slot ${i + 1} has too little footage.');
      }
      final crop = coverCrop(a.width, a.height, def.frame, focus: m.focus);
      final motion = motionFor(slot.motion, from, to);
      final start = motion?.start;
      var transform = ClipTransform(
        left: crop.left,
        right: crop.right,
        top: crop.top,
        bottom: crop.bottom,
        zoom: start?.zoom ?? 1,
        x: start?.x ?? 0,
        y: start?.y ?? 0,
        motion: motion,
      );
      ClipTitle? title;
      if (slot.text case final t?) {
        final inMs = from + t.delayMs;
        final out = min(to, inMs + (t.holdMs ?? (to - inMs)));
        if (out - inMs >= 300) {
          title = ClipTitle(
            text: t.text,
            sourceInMs: inMs,
            sourceOutMs: out,
            size: t.size,
            y: t.y,
            color: t.color,
            bold: t.bold,
            background: t.background,
            look: t.look,
          );
        }
      }
      assets[a.id] = a;
      clips.add(
        TimelineClip(
          id: 't${i + 1}-${newId()}',
          assetId: a.id,
          sourceInMs: from,
          sourceOutMs: to,
          transform: transform,
          color: def.grade.color,
          title: title,
        ),
      );
    }
    final transitions = <VideoTransition>[
      if (overlap > 0)
        for (var i = 0; i + 1 < clips.length; i++)
          VideoTransition(
            fromClipId: clips[i].id,
            toClipId: clips[i + 1].id,
            durationMs: overlap,
            kind: def.transitionKind,
            direction: def.transitionDir,
          ),
    ];
    final now = DateTime.now().toUtc();
    return PikoProject(
      id: newId(),
      name: (name ?? def.name).trim(),
      frame: def.frame,
      createdAt: now,
      updatedAt: now,
      assets: assets.values.toList(),
      clips: clips,
      transitions: transitions,
    );
  }
}

class TemplateException implements Exception {
  TemplateException(this.slot, this.message);
  final int slot;
  final String message;
  @override
  String toString() => message;
}
