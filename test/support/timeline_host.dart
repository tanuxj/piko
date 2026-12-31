import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/ui/timeline.dart';

/// A [ProjectTimeline] with every callback defaulted, so a test only wires the
/// ones it cares about.
Widget timelineHost(
  PikoProject project, {
  int positionMs = 0,
  TimelineSelection selection = TimelineSelection.none,
  String? selectedId,
  bool selectedVoice = false,
  bool enabled = true,
  bool snapping = true,
  double initialScale = 55,
  ValueChanged<String>? onSelectClip,
  void Function(bool, String)? onSelectSound,
  ValueChanged<String>? onSelectTransition,
  VoidCallback? onDeselect,
  void Function(DragPhase, int)? onScrub,
  void Function(bool, String, int)? onMoveAudio,
  void Function(bool, AudioClip)? onTrimAudio,
  void Function(String, bool, DragPhase, double)? onClipEdge,
  VoidCallback? onAddMedia,
  void Function(String, int, int)? onMoveOverlay,
  void Function(bool, String, int, bool, int)? onMoveSoundTo,
  ValueChanged<String>? onSelectOverlay,
  ValueListenable<int>? position,
  void Function(String, int)? onMoveVideo,
  void Function(String, int, int)? onMoveVideoToOverlay,
  void Function(String, int)? onMoveOverlayToVideo,
  ValueChanged<String>? onSelectSticker,
  String? selectedStickerId,
}) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      height: 260,
      child: ProjectTimeline(
        project: project,
        positionMs: positionMs,
        position: position,
        selection: selection,
        selectedId: selectedId,
        selectedVoice: selectedVoice,
        enabled: enabled,
        snapping: snapping,
        initialScale: initialScale,
        follow: false,
        onSelectClip: onSelectClip ?? (_) {},
        onSelectText: (_) {},
        onSelectOverlay: onSelectOverlay ?? (_) {},
        onSelectSticker: onSelectSticker,
        selectedStickerId: selectedStickerId,
        onSelectSound: onSelectSound ?? (_, _) {},
        onSelectTransition: onSelectTransition ?? (_) {},
        onDeselect: onDeselect ?? () {},
        onScrub: onScrub ?? (_, _) {},
        onReorder: (_, _) {},
        onMoveVideo: onMoveVideo,
        onMoveAudio: onMoveAudio ?? (_, _, _) {},
        onClipEdge: onClipEdge ?? (_, _, _, _) {},
        onTitleEdge: (_, _, _, _) {},
        onOverlayDrag: (_, _, _, _) {},
        onMoveOverlay: onMoveOverlay,
        onMoveVideoToOverlay: onMoveVideoToOverlay,
        onMoveOverlayToVideo: onMoveOverlayToVideo,
        onMoveSoundTo: onMoveSoundTo,
        onAddMedia: onAddMedia ?? () {},
        onTrimAudio: onTrimAudio,
      ),
    ),
  ),
);
