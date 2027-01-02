import 'dart:io';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../data/look_store.dart';
import '../domain/clip_retime.dart';
import '../domain/project.dart';
import '../domain/title_templates.dart';
import '../media/bundled_fonts.dart';
import '../media/font_import.dart';
import 'audio_fx_panel.dart';
import 'composite_panel.dart';
import 'effect_stack_panel.dart';
import 'kit.dart';
import 'look_shelf_panel.dart';
import 'speed_curve_editor.dart';
import 'studio_components.dart';
import 'font_preview.dart';
import 'effect_thumbnail.dart';
import 'title_preview.dart';
import 'theme.dart';

/// Inline editing panels. Each edits the live project through the controller
/// inside an open transaction; the shell owns Done / Cancel.

String _s(int ms) => '${(ms / 1000).toStringAsFixed(ms % 100 == 0 ? 1 : 2)} s';

// ---------------------------------------------------------------- Speed ----

class SpeedPanel extends StatelessWidget {
  const SpeedPanel({
    super.key,
    required this.editor,
    required this.clip,
    required this.onPlay,
    this.playheadSourceMs,
  });
  final EditorController editor;
  final TimelineClip clip;
  final VoidCallback onPlay;

  /// Where the playhead is in the clip's footage, shown on the curve graph.
  final int? playheadSourceMs;

  @override
  Widget build(BuildContext context) {
    final original = editor.project.clips
        .firstWhere((c) => c.id == clip.id)
        .copyWith(speed: ClipSpeed.normal, clearSpeedCurve: true)
        .durationMs;
    final curve = clip.speedCurve;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChipStrip(
          children: [
            for (final speed in ClipSpeed.values)
              PickChip(
                label: speed.label,
                selected: curve == null && speed == clip.speed,
                onTap: () => editor.updateSpeed(clip.id, speed),
              ),
          ],
        ),
        const SizedBox(height: sp12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${_s(original)}  →  ${_s(clip.durationMs)}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            TextButton.icon(
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded, size: 20),
              label: const Text('Play clip'),
            ),
          ],
        ),
        const Text(
          'Sound keeps its pitch. Later clips shift to fit.',
          style: TextStyle(fontSize: 12, color: pikoMuted),
        ),
        const SizedBox(height: sp12),
        const Text(
          'Speed curve',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        ChipStrip(
          children: [
            PickChip(
              key: const ValueKey('speed-curve-custom'),
              label: 'Custom',
              selected: false,
              onTap: () {
                if (clip.sourceDurationMs < SpeedCurve.minGapMs * 3) return;
                editor.setSpeedCurve(
                  clip.id,
                  SpeedCurve([
                    SpeedPoint(clip.sourceInMs, 1),
                    SpeedPoint(clip.sourceOutMs, 1),
                  ]),
                );
              },
            ),
            for (final preset in speedCurvePresets)
              PickChip(
                key: ValueKey('speed-curve-preset-${preset.id}'),
                label: preset.label,
                selected: false,
                onTap: () {
                  final next = preset.forRange(
                    clip.sourceInMs,
                    clip.sourceOutMs,
                  );
                  if (next == null) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text('This clip is too short for that curve.'),
                      ),
                    );
                    return;
                  }
                  editor.setSpeedCurve(clip.id, next);
                },
              ),
          ],
        ),
        if (curve != null) ...[
          const SizedBox(height: sp12),
          SpeedCurveEditor(
            clip: clip,
            playheadSourceMs: playheadSourceMs,
            onChanged: (next) => editor.setSpeedCurve(clip.id, next),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('speed-curve-remove'),
              onPressed: () => editor.setSpeedCurve(clip.id, null),
              child: const Text('Remove curve'),
            ),
          ),
        ],
        const SizedBox(height: sp12),
        const Text(
          'Speed ramps',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        ChipStrip(
          children: [
            for (final ramp in speedRamps)
              PickChip(
                label: ramp.label,
                selected: false,
                onTap: () {
                  if (!editor.applySpeedRamp(clip.id, ramp)) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'This clip is too short for a speed ramp.',
                        ),
                      ),
                    );
                  }
                },
              ),
          ],
        ),
        const Text(
          'Splits the clip into pieces at different speeds. The changes are steps, not a smooth curve.',
          style: TextStyle(fontSize: 11, color: pikoMuted),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- Motion ----

enum MotionPreset {
  zoomIn('Zoom in', Icons.zoom_in_rounded),
  zoomOut('Zoom out', Icons.zoom_out_rounded),
  panLeft('Pan left', Icons.west_rounded),
  panRight('Pan right', Icons.east_rounded),
  panUp('Pan up', Icons.north_rounded),
  panDown('Pan down', Icons.south_rounded),
  cinematic('Cinematic', Icons.movie_filter_outlined);

  const MotionPreset(this.label, this.icon);
  final String label;
  final IconData icon;

  ClipMotion build(TimelineClip clip) {
    MotionPose p(double zoom, double x, double y) =>
        MotionPose(zoom: zoom, x: x, y: y);
    final (start, end) = switch (this) {
      zoomIn => (p(1, 0, 0), p(1.25, 0, 0)),
      zoomOut => (p(1.25, 0, 0), p(1, 0, 0)),
      panLeft => (p(1.2, .15, 0), p(1.2, -.15, 0)),
      panRight => (p(1.2, -.15, 0), p(1.2, .15, 0)),
      panUp => (p(1.2, 0, .15), p(1.2, 0, -.15)),
      panDown => (p(1.2, 0, -.15), p(1.2, 0, .15)),
      cinematic => (p(1.05, -.04, .03), p(1.16, .04, -.03)),
    };
    return ClipMotion(
      sourceInMs: clip.sourceInMs,
      sourceOutMs: clip.sourceOutMs,
      start: start,
      end: end,
    );
  }
}

class MotionPanel extends StatefulWidget {
  const MotionPanel({
    super.key,
    required this.editor,
    required this.clip,
    required this.end,
    required this.onFrame,
    required this.onPlay,
  });
  final EditorController editor;
  final TimelineClip clip;
  final ValueNotifier<bool> end;

  /// Moves the playhead to the start or end of the clip.
  final ValueChanged<bool> onFrame;
  final VoidCallback onPlay;
  @override
  State<MotionPanel> createState() => _MotionPanelState();
}

class _MotionPanelState extends State<MotionPanel> {
  bool _advanced = false;
  ClipMotion get _motion =>
      widget.clip.transform.motion ?? MotionPreset.zoomIn.build(widget.clip);
  MotionPose get _pose => widget.end.value ? _motion.end : _motion.start;

  void _set(ClipMotion motion) =>
      widget.editor.updateMotion(widget.clip.id, motion);

  void _pick(MotionPreset preset) {
    _set(preset.build(widget.clip));
    widget.end.value = false;
    widget.onFrame(false);
  }

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final motion = _motion;
    final timing = RangeValues(
      motion.sourceInMs.clamp(clip.sourceInMs, clip.sourceOutMs).toDouble(),
      motion.sourceOutMs.clamp(clip.sourceInMs, clip.sourceOutMs).toDouble(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: MotionPreset.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: sp8),
            itemBuilder: (_, i) {
              final preset = MotionPreset.values[i];
              final same = clip.transform.motion == preset.build(clip);
              return PreviewTile(
                label: preset.label,
                selected: same,
                size: 52,
                onTap: () => _pick(preset),
                child: Icon(preset.icon, color: pikoText),
              );
            },
          ),
        ),
        const SizedBox(height: sp8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: sp4,
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: widget.end,
              builder: (_, end, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PickChip(
                    label: 'Start',
                    selected: !end,
                    icon: Icons.first_page_rounded,
                    onTap: () {
                      widget.end.value = false;
                      widget.onFrame(false);
                    },
                  ),
                  const SizedBox(width: sp8),
                  PickChip(
                    label: 'End',
                    selected: end,
                    icon: Icons.last_page_rounded,
                    onTap: () {
                      widget.end.value = true;
                      widget.onFrame(true);
                    },
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: widget.onPlay,
              icon: const Icon(Icons.play_arrow_rounded, size: 20),
              label: const Text('Preview motion'),
            ),
          ],
        ),
        ValueListenableBuilder<bool>(
          valueListenable: widget.end,
          builder: (_, end, _) => LabeledSlider(
            label: 'Scale',
            value: _pose.zoom,
            min: .5,
            max: 3,
            display: '${(_pose.zoom * 100).round()}%',
            onChanged: (v) => _set(
              end
                  ? motion.copyWith(end: _pose.copyWith(zoom: v))
                  : motion.copyWith(start: _pose.copyWith(zoom: v)),
            ),
          ),
        ),
        const Text(
          'Drag or pinch the video to frame this view. Motion is linear.',
          style: TextStyle(fontSize: 11, color: pikoMuted),
        ),
        const SizedBox(height: sp4),
        MotionBlurRow(editor: widget.editor, clip: clip),
        InkWell(
          onTap: () => setState(() => _advanced = !_advanced),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Text(
                  'Advanced',
                  style: TextStyle(
                    fontSize: 12,
                    color: _advanced ? pikoText : pikoMuted,
                  ),
                ),
                Icon(
                  _advanced
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                  color: pikoMuted,
                ),
              ],
            ),
          ),
        ),
        if (_advanced) ...[
          ValueListenableBuilder<bool>(
            valueListenable: widget.end,
            builder: (_, end, _) => Column(
              children: [
                LabeledSlider(
                  label: 'Horizontal',
                  value: _pose.x,
                  min: -1,
                  max: 1,
                  display: '${(_pose.x * 100).round()}',
                  onChanged: (v) => _set(
                    end
                        ? motion.copyWith(end: _pose.copyWith(x: v))
                        : motion.copyWith(start: _pose.copyWith(x: v)),
                  ),
                ),
                LabeledSlider(
                  label: 'Vertical',
                  value: _pose.y,
                  min: -1,
                  max: 1,
                  display: '${(_pose.y * 100).round()}',
                  onChanged: (v) => _set(
                    end
                        ? motion.copyWith(end: _pose.copyWith(y: v))
                        : motion.copyWith(start: _pose.copyWith(y: v)),
                  ),
                ),
              ],
            ),
          ),
          Text(
            'Timing ${_s(clip.timelineUsFor((timing.start.round() - clip.sourceInMs) * 1000) ~/ 1000)} → ${_s(clip.timelineUsFor((timing.end.round() - clip.sourceInMs) * 1000) ~/ 1000)} into the clip',
            style: const TextStyle(fontSize: 12, color: pikoMuted),
          ),
          RangeSlider(
            values: timing,
            min: clip.sourceInMs.toDouble(),
            max: clip.sourceOutMs.toDouble(),
            onChanged: (v) {
              if (v.end - v.start >= min(100, clip.sourceDurationMs)) {
                _set(
                  motion.copyWith(
                    sourceInMs: v.start.round(),
                    sourceOutMs: v.end.round(),
                  ),
                );
              }
            },
          ),
        ],
      ],
    );
  }
}

// ------------------------------------------------------------ Transform ----

/// Motion blur for a clip's moving pose, shared by the Keyframes and Motion panels.
class MotionBlurRow extends StatelessWidget {
  const MotionBlurRow({
    super.key,
    required this.editor,
    required TimelineClip this.clip,
  }) : layer = null;

  /// The same slider for a video layer (V2 and up).
  const MotionBlurRow.layer({
    super.key,
    required this.editor,
    required VideoOverlay this.layer,
  }) : clip = null;
  final EditorController editor;
  final TimelineClip? clip;
  final VideoOverlay? layer;

  @override
  Widget build(BuildContext context) {
    final clip = this.clip;
    final layer = this.layer;
    final blur = clip?.transform.blur ?? layer!.blur;
    final moves = clip?.poseMoves ?? layer!.moves;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledSlider(
          key: const ValueKey('motion-blur'),
          label: 'Motion blur',
          labelWidth: 88,
          value: blur,
          min: 0,
          max: 1,
          display: blur == 0 ? 'Off' : '${(blur * 100).round()}%',
          onChanged: (v) {
            final b = (v * 100).round() / 100;
            if (clip != null) {
              editor.updateTransform(clip.id, clip.transform.copyWith(blur: b));
            } else {
              editor.updateOverlay(layer!.copyWith(blur: b));
            }
          },
        ),
        Text(
          moves
              ? 'Smears the ${clip != null ? 'picture' : 'layer'} along its move, like a camera shutter.'
              : clip != null
              ? 'Key a move (position, scale or turn) and the picture blurs along it.'
              : 'Key a move (position, scale or turn), or pick a slide or zoom in or out, and the layer blurs along it.',
          key: const ValueKey('motion-blur-note'),
          style: const TextStyle(fontSize: 11, color: pikoMuted),
        ),
      ],
    );
  }
}

class TransformPanel extends StatelessWidget {
  const TransformPanel({super.key, required this.editor, required this.clip});
  final EditorController editor;
  final TimelineClip clip;

  @override
  Widget build(BuildContext context) {
    final t = clip.transform;
    void set(ClipTransform next) => editor.updateTransform(clip.id, next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledSlider(
          label: 'Scale',
          value: t.zoom,
          min: .5,
          max: 3,
          display: '${(t.zoom * 100).round()}%',
          onChanged: (v) => set(t.copyWith(zoom: v)),
        ),
        Wrap(
          spacing: sp8,
          runSpacing: sp4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PickChip(
              label: 'Rotate',
              selected: t.rotation != 0,
              icon: Icons.rotate_90_degrees_cw_outlined,
              onTap: () => set(t.copyWith(rotation: (t.rotation + 90) % 360)),
            ),
            PickChip(
              label: 'Flip',
              selected: t.flipHorizontal,
              icon: Icons.flip_rounded,
              onTap: () => set(t.copyWith(flipHorizontal: !t.flipHorizontal)),
            ),
            const Text(
              'Drag or pinch the video',
              style: TextStyle(fontSize: 11, color: pikoMuted),
            ),
          ],
        ),
        if (t.motion != null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'This clip has motion; position and scale follow it.',
              style: TextStyle(fontSize: 11, color: pikoMuted),
            ),
          ),
      ],
    );
  }
}

// ----------------------------------------------------------------- Crop ----

class CropPanel extends StatefulWidget {
  const CropPanel({
    super.key,
    required this.editor,
    required this.clip,
    required this.sourceAspect,
    required this.frameAspect,
  });
  final EditorController editor;
  final TimelineClip clip;
  final double sourceAspect, frameAspect;
  @override
  State<CropPanel> createState() => _CropPanelState();
}

class _CropPanelState extends State<CropPanel> {
  bool _advanced = false;

  /// Centred insets that give [ratio] (w/h) on the source frame.
  ClipTransform _fit(ClipTransform t, double? ratio) {
    if (ratio == null) {
      return t.copyWith(left: 0, right: 0, top: 0, bottom: 0);
    }
    final src = widget.sourceAspect;
    var w = 1.0, h = 1.0;
    if (ratio > src) {
      h = src / ratio;
    } else {
      w = ratio / src;
    }
    final dx = ((1 - w) / 2).clamp(0.0, .45).toDouble();
    final dy = ((1 - h) / 2).clamp(0.0, .45).toDouble();
    return t.copyWith(left: dx, right: dx, top: dy, bottom: dy);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.clip.transform;
    void set(ClipTransform next) =>
        widget.editor.updateTransform(widget.clip.id, next);
    const presets = <(String, double?)>[
      ('Original', null),
      ('9:16', 9 / 16),
      ('16:9', 16 / 9),
      ('1:1', 1),
      ('4:5', 4 / 5),
    ];
    bool matches(double? r) {
      final now = _fit(t, r);
      return (now.left - t.left).abs() < .004 &&
          (now.right - t.right).abs() < .004 &&
          (now.top - t.top).abs() < .004 &&
          (now.bottom - t.bottom).abs() < .004;
    }

    Widget edge(String label, double value, ClipTransform Function(double) f) =>
        LabeledSlider(
          label: label,
          value: value,
          min: 0,
          max: .45,
          display: '${(value * 100).round()}%',
          onChanged: (v) => set(f(v)),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final (label, ratio) in presets)
              PickChip(
                label: label,
                selected: matches(ratio),
                onTap: () => set(_fit(t, ratio)),
              ),
          ],
        ),
        const SizedBox(height: sp8),
        const Text(
          'Drag the lime handles on the video. Crop is applied to the footage, not the canvas.',
          style: TextStyle(fontSize: 11, color: pikoMuted),
        ),
        InkWell(
          onTap: () => setState(() => _advanced = !_advanced),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              _advanced ? 'Hide edges' : 'Edges',
              style: const TextStyle(fontSize: 12, color: pikoMuted),
            ),
          ),
        ),
        if (_advanced) ...[
          edge('Left', t.left, (v) => t.copyWith(left: v)),
          edge('Right', t.right, (v) => t.copyWith(right: v)),
          edge('Top', t.top, (v) => t.copyWith(top: v)),
          edge('Bottom', t.bottom, (v) => t.copyWith(bottom: v)),
        ],
      ],
    );
  }
}

// --------------------------------------------------------------- Adjust ----

class AdjustPanel extends StatefulWidget {
  const AdjustPanel({
    super.key,
    required this.editor,
    required this.clip,
    this.sourceMs,
  });
  final EditorController editor;
  final TimelineClip clip;

  /// The playhead in the clip's source time. When given, each setting has a ◆ to key it there, and a
  /// keyed setting's slider edits the key under the playhead.
  final int? sourceMs;
  @override
  State<AdjustPanel> createState() => _AdjustPanelState();
}

class _AdjustPanelState extends State<AdjustPanel> {
  int _index = 0;
  ClipColor? _hidden; // set while comparing with the original

  static const _names = ['Brightness', 'Contrast', 'Saturation', 'Warmth'];
  static const _props = [
    'color.exposure',
    'color.contrast',
    'color.saturation',
    'color.warmth',
  ];
  double _value(ClipColor c, int i) =>
      [c.exposure, c.contrast, c.saturation, c.warmth][i];
  ClipColor _with(ClipColor c, int i, double v) => switch (i) {
    0 => c.copyWith(exposure: v),
    1 => c.copyWith(contrast: v),
    2 => c.copyWith(saturation: v),
    _ => c.copyWith(warmth: v),
  };

  @override
  void didUpdateWidget(AdjustPanel old) {
    super.didUpdateWidget(old);
  }

  @override
  Widget build(BuildContext context) {
    final color = _hidden ?? widget.clip.color;
    final anim = widget.clip.anim;
    final prop = _props[_index];
    final at = widget.sourceMs;
    final keyed = at != null && anim.animated(prop) && _hidden == null;
    final onKey = at == null ? null : anim.indexAt(prop, at);
    final rest = _value(color, _index);
    final v = keyed ? anim.valueAt(prop, at.toDouble(), rest) : rest;
    final max = _index == 0 ? 2.0 : 1.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (var i = 0; i < _names.length; i++)
              PickChip(
                label: _names[i],
                icon: anim.animated(_props[i]) ? Icons.diamond_outlined : null,
                selected: i == _index,
                onTap: () => setState(() => _index = i),
              ),
          ],
        ),
        const SizedBox(height: sp8),
        Row(
          children: [
            Expanded(
              child: LabeledSlider(
                label: _names[_index],
                value: v.clamp(-max, max).toDouble(),
                min: -max,
                max: max,
                display: '${(v / max * 100).round()}',
                onChanged: _hidden != null
                    ? (_) {}
                    : keyed
                    ? (x) => widget.editor.updateAnim(
                        widget.clip.id,
                        anim.withKey(prop, at, x),
                      )
                    : (x) => widget.editor.updateColor(
                        widget.clip.id,
                        _with(widget.clip.color, _index, x),
                      ),
              ),
            ),
            if (at != null)
              IconButton(
                key: const ValueKey('adjust-key'),
                tooltip: onKey == null
                    ? 'Keyframe ${_names[_index]} here'
                    : 'Remove this keyframe',
                onPressed: _hidden != null
                    ? null
                    : () => widget.editor.updateAnim(
                        widget.clip.id,
                        onKey == null
                            ? anim.withKey(prop, at, v)
                            : anim.withTrack(
                                prop,
                                [...anim.keys(prop)]..removeAt(onKey),
                              ),
                      ),
                icon: Icon(
                  onKey == null
                      ? Icons.diamond_outlined
                      : Icons.diamond_rounded,
                  color: pikoLime,
                ),
              ),
          ],
        ),
        if (keyed)
          const Text(
            'Animated: the slider sets the value at the playhead. Fine-tune the curve in Keyframes.',
            style: TextStyle(color: pikoFaint, fontSize: 12),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              if (_hidden == null) {
                final saved = widget.clip.color;
                widget.editor.updateColor(widget.clip.id, const ClipColor());
                setState(() => _hidden = saved);
              } else {
                final saved = _hidden!;
                setState(() => _hidden = null);
                widget.editor.updateColor(widget.clip.id, saved);
              }
            },
            icon: Icon(
              _hidden == null
                  ? Icons.compare_rounded
                  : Icons.visibility_rounded,
              size: 18,
            ),
            label: Text(_hidden == null ? 'Compare original' : 'Back to edit'),
          ),
        ),
        const Text(
          'For wheels, curves and HSL, open All tools → Grade.',
          style: TextStyle(fontSize: 10, color: pikoFaint),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------- Filters ----

/// Per-look grading moves, mirroring FxLook.GRADES in FxLook.kt (a test keeps the names in step).
/// [sat, con, bri, fade, gainR, gainG, gainB, shadowR, shadowG, shadowB, highR, highG, highB, mono]
const _lookGrades = <String, List<double>>{
  'clarendon': [
    1.3,
    1.18,
    0.02,
    0.0,
    1.0,
    1.0,
    1.0,
    0.0,
    0.02,
    0.06,
    0.03,
    0.02,
    0.0,
    0.0,
  ],
  'gingham': [
    0.8,
    0.92,
    0.05,
    0.08,
    1.0,
    1.0,
    1.0,
    0.03,
    0.01,
    0.05,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'juno': [
    1.3,
    1.1,
    0.0,
    0.0,
    1.06,
    1.0,
    0.92,
    0.0,
    0.0,
    0.0,
    0.05,
    0.03,
    -0.02,
    0.0,
  ],
  'lark': [
    0.92,
    1.04,
    0.06,
    0.0,
    1.0,
    1.02,
    1.06,
    0.0,
    0.0,
    0.0,
    0.0,
    0.02,
    0.03,
    0.0,
  ],
  'ludwig': [
    0.9,
    1.08,
    0.0,
    0.0,
    1.03,
    1.0,
    0.96,
    0.0,
    0.0,
    0.0,
    0.04,
    0.02,
    0.0,
    0.0,
  ],
  'reyes': [
    0.72,
    0.94,
    0.07,
    0.12,
    1.04,
    1.0,
    0.94,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'valencia': [
    1.08,
    1.05,
    0.0,
    0.06,
    1.08,
    1.02,
    0.9,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'moon': [
    1.0,
    1.12,
    0.02,
    0.0,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.01,
    0.01,
    0.03,
    1.0,
  ],
  'slumber': [
    0.78,
    0.98,
    -0.02,
    0.08,
    1.04,
    1.0,
    0.92,
    0.04,
    0.02,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'crema': [
    0.85,
    1.02,
    0.0,
    0.05,
    1.04,
    1.0,
    0.94,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'aden': [
    0.85,
    0.96,
    0.0,
    0.08,
    1.04,
    0.98,
    1.02,
    0.04,
    0.0,
    0.05,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'perpetua': [
    1.05,
    1.0,
    0.03,
    0.0,
    0.98,
    1.03,
    1.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.03,
    0.02,
    0.0,
  ],
  'cyberpunk': [
    1.3,
    1.2,
    0.0,
    0.0,
    1.0,
    1.0,
    1.0,
    0.03,
    -0.01,
    0.08,
    -0.02,
    0.06,
    0.1,
    0.0,
  ],
  'goldenHour': [
    1.15,
    1.0,
    0.03,
    0.03,
    1.12,
    1.03,
    0.82,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'bleach': [
    0.5,
    1.35,
    -0.02,
    0.0,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'matte': [
    0.9,
    0.95,
    0.0,
    0.14,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'moody': [
    0.8,
    1.15,
    -0.06,
    0.0,
    0.95,
    1.0,
    1.05,
    0.0,
    0.02,
    0.04,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'pastel': [
    0.7,
    0.85,
    0.1,
    0.05,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'neon': [
    1.8,
    1.25,
    0.0,
    0.0,
    1.0,
    1.0,
    1.0,
    0.06,
    0.0,
    0.1,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'crossProcess': [
    1.1,
    1.2,
    0.0,
    0.0,
    1.1,
    0.98,
    0.85,
    0.0,
    0.04,
    0.1,
    0.08,
    0.04,
    -0.1,
    0.0,
  ],
  'arctic': [
    0.9,
    1.0,
    0.04,
    0.0,
    0.9,
    1.0,
    1.15,
    0.0,
    0.0,
    0.0,
    -0.02,
    0.02,
    0.06,
    0.0,
  ],
  'dream': [
    1.15,
    0.9,
    0.07,
    0.05,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.06,
    0.02,
    0.05,
    0.0,
  ],
  'retro70': [
    0.9,
    1.0,
    0.0,
    0.1,
    1.1,
    1.0,
    0.82,
    0.04,
    0.02,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'kodak': [
    1.15,
    1.1,
    0.0,
    0.0,
    1.06,
    1.01,
    0.9,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'fujiGreen': [
    1.1,
    1.08,
    0.0,
    0.0,
    0.96,
    1.04,
    0.98,
    0.0,
    0.03,
    0.02,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'sunset': [
    1.3,
    1.0,
    0.0,
    0.0,
    1.15,
    0.95,
    0.85,
    0.0,
    0.0,
    0.0,
    0.08,
    0.0,
    -0.04,
    0.0,
  ],
  'noirBlue': [
    1.0,
    1.2,
    0.0,
    0.0,
    1.0,
    1.0,
    1.0,
    0.0,
    0.02,
    0.07,
    -0.01,
    0.01,
    0.03,
    1.0,
  ],
  'drama': [
    1.1,
    1.45,
    -0.04,
    0.0,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'hdr': [
    1.4,
    1.25,
    0.0,
    0.0,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
  'lofi': [
    1.25,
    1.15,
    0.0,
    0.06,
    1.0,
    1.0,
    1.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ],
};

/// A thumbnail approximation of a graded look as one colour matrix. The real
/// look is applied natively through a lookup table.
List<double> _gradeMatrix(List<double> g) {
  final sat = g[13] == 1 ? 0.0 : g[0];
  final con = g[1], bri = g[2], fade = g[3];
  const lr = .2126, lg = .7152, lb = .0722;
  final i = 1 - sat;
  final gain = [g[4] * con, g[5] * con, g[6] * con];
  final k = .5 - .5 * con + bri;
  final tint = [for (var c = 0; c < 3; c++) (g[7 + c] + g[10 + c]) / 2];
  final rows = [
    [lr * i + sat, lg * i, lb * i],
    [lr * i, lg * i + sat, lb * i],
    [lr * i, lg * i, lb * i + sat],
  ];
  final out = <double>[];
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      out.add(rows[r][c] * gain[c] * (1 - fade));
    }
    out.add(0);
    out.add(((k + tint[r]) * (1 - fade) + fade) * 255);
  }
  return [...out, 0, 0, 0, 1, 0];
}

ColorFilter lookPreview(FilterLook look) {
  final grade = _lookGrades[look.name];
  if (grade != null) return ColorFilter.matrix(_gradeMatrix(grade));
  List<double> m(
    double r,
    double g,
    double b, [
    double ro = 0,
    double go = 0,
    double bo = 0,
  ]) => [r, 0, 0, 0, ro, 0, g, 0, 0, go, 0, 0, b, 0, bo, 0, 0, 0, 1, 0];
  List<double> sat(double s) {
    const lr = .2126, lg = .7152, lb = .0722;
    final i = 1 - s;
    return [
      lr * i + s,
      lg * i,
      lb * i,
      0,
      0,
      lr * i,
      lg * i + s,
      lb * i,
      0,
      0,
      lr * i,
      lg * i,
      lb * i + s,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  return ColorFilter.matrix(switch (look) {
    FilterLook.none => sat(1),
    FilterLook.mono => sat(0),
    FilterLook.noir => [
      .45,
      .45,
      .1,
      0,
      -25,
      .45,
      .45,
      .1,
      0,
      -25,
      .45,
      .45,
      .1,
      0,
      -25,
      0,
      0,
      0,
      1,
      0,
    ],
    FilterLook.sepia => [
      .393,
      .769,
      .189,
      0,
      0,
      .349,
      .686,
      .168,
      0,
      0,
      .272,
      .534,
      .131,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ],
    FilterLook.warm => m(1.1, 1.0, .88, 8, 0, -6),
    FilterLook.cool => m(.9, 1.0, 1.12, -6, 0, 8),
    FilterLook.tealOrange => m(1.15, 1.0, .9, 6, -2, 4),
    FilterLook.fade => [
      .85,
      0,
      0,
      0,
      30,
      0,
      .85,
      0,
      0,
      30,
      0,
      0,
      .85,
      0,
      30,
      0,
      0,
      0,
      1,
      0,
    ],
    FilterLook.vivid => sat(1.5),
    FilterLook.vintage => [
      .7,
      .3,
      .1,
      0,
      10,
      .2,
      .7,
      .1,
      0,
      5,
      .2,
      .2,
      .55,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ],
    _ => sat(1),
  });
}

class FiltersPanel extends StatefulWidget {
  const FiltersPanel({
    super.key,
    required this.editor,
    required this.clip,
    required this.thumbnail,
    this.startOnEffects = false,
    this.looks,
  });
  final bool startOnEffects;
  final EditorController editor;
  final TimelineClip clip;
  final String? thumbnail;

  /// Saved looks; without it the panel has no "My looks" tab.
  final LookStore? looks;
  @override
  State<FiltersPanel> createState() => _FiltersPanelState();
}

class _FiltersPanelState extends State<FiltersPanel> {
  late int _tab = widget.startOnEffects ? 1 : 0;
  bool get _effects => _tab == 1;
  late LookGroup _group = widget.clip.fx.look == FilterLook.none
      ? LookGroup.social
      : widget.clip.fx.look.group;
  int _effectIndex = 0;

  @override
  Widget build(BuildContext context) {
    final fx = widget.clip.fx;
    void set(ClipFx next) => widget.editor.updateFx(widget.clip.id, next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PikoCategoryTabs(
          labels: ['Filters', 'Effects', if (widget.looks != null) 'My looks'],
          selected: _tab,
          onSelected: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: sp8),
        if (_tab == 2 && widget.looks != null)
          LookShelfSection(
            editor: widget.editor,
            clip: widget.clip,
            store: widget.looks!,
            thumbnail: widget.thumbnail,
          )
        else if (!_effects) ...[
          ChipStrip(
            height: 44,
            children: [
              for (final g in LookGroup.values)
                PickChip(
                  label: g.label,
                  selected: g == _group,
                  onTap: () => setState(() => _group = g),
                ),
            ],
          ),
          Builder(
            builder: (context) {
              final looks = [
                FilterLook.none,
                for (final l in FilterLook.values)
                  if (l != FilterLook.none && l.group == _group) l,
              ];
              return SizedBox(
                // Tile, gap and a label line that grows with the text size.
                height: max(
                  92,
                  68 + MediaQuery.textScalerOf(context).scale(16),
                ),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: looks.length,
                  separatorBuilder: (_, _) => const SizedBox(width: sp8),
                  itemBuilder: (_, i) {
                    final look = looks[i];
                    return PreviewTile(
                      label: look == FilterLook.none ? 'Original' : look.label,
                      selected: fx.look == look,
                      size: 60,
                      onTap: () => set(fx.copyWith(look: look)),
                      child: widget.thumbnail == null
                          ? ColoredBox(color: pikoSurface)
                          : ColorFiltered(
                              colorFilter: lookPreview(look),
                              child: Image.file(
                                File(widget.thumbnail!),
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const ColoredBox(color: pikoSurface),
                              ),
                            ),
                    );
                  },
                ),
              );
            },
          ),
          if (fx.look != FilterLook.none)
            LabeledSlider(
              label: 'Intensity',
              value: fx.lookAmount,
              min: 0,
              max: 1,
              display: '${(fx.lookAmount * 100).round()}',
              onChanged: (v) => set(fx.copyWith(lookAmount: v)),
            ),
        ] else ...[
          SizedBox(
            height: max(100, 80 + MediaQuery.textScalerOf(context).scale(16)),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => PreviewTile(
                label: const ['Blur', 'Vignette', 'Grain'][i],
                selected: _effectIndex == i,
                size: 72,
                onTap: () => setState(() => _effectIndex = i),
                child: PikoEffectThumbnail(
                  kind: const ['Blur', 'Vignette', 'Grain'][i],
                  path: widget.thumbnail,
                ),
              ),
            ),
          ),
          LabeledSlider(
            label: const ['Blur', 'Vignette', 'Grain'][_effectIndex],
            value: [fx.blur, fx.vignette, fx.grain][_effectIndex],
            min: 0,
            max: 1,
            display:
                '${([fx.blur, fx.vignette, fx.grain][_effectIndex] * 100).round()}%',
            onChanged: (v) => set(switch (_effectIndex) {
              0 => fx.copyWith(blur: v),
              1 => fx.copyWith(vignette: v),
              _ => fx.copyWith(grain: v),
            }),
          ),
          EffectStackSection(editor: widget.editor, clip: widget.clip),
        ],
      ],
    );
  }
}

// ----------------------------------------------------------- Transition ----

IconData transitionIcon(TransitionKind k) => switch (k) {
  TransitionKind.dissolve => Icons.blur_on_rounded,
  TransitionKind.dipBlack => Icons.contrast_rounded,
  TransitionKind.swipe => Icons.swipe_rounded,
  TransitionKind.push => Icons.view_carousel_outlined,
  TransitionKind.zoom => Icons.zoom_out_map_rounded,
  TransitionKind.whipPan => Icons.fast_forward_rounded,
  TransitionKind.filmBurn => Icons.local_fire_department_outlined,
  TransitionKind.glitch => Icons.broken_image_outlined,
  TransitionKind.matchCut => Icons.content_cut_rounded,
  TransitionKind.smoothDissolve => Icons.gradient_rounded,
  TransitionKind.fadeWhite => Icons.light_mode_outlined,
  TransitionKind.dipColor => Icons.palette_outlined,
  TransitionKind.flash => Icons.flash_on_rounded,
  TransitionKind.zoomOut => Icons.zoom_in_map_rounded,
  TransitionKind.spin => Icons.rotate_right_rounded,
  TransitionKind.shake => Icons.vibration_rounded,
  TransitionKind.wipe => Icons.view_sidebar_outlined,
  TransitionKind.iris => Icons.radio_button_unchecked_rounded,
  TransitionKind.clockWipe => Icons.schedule_rounded,
  TransitionKind.blinds => Icons.view_headline_rounded,
  TransitionKind.blur => Icons.lens_blur_rounded,
  TransitionKind.rgbSplit => Icons.filter_b_and_w_rounded,
  TransitionKind.ripple => Icons.waves_rounded,
  TransitionKind.swirl => Icons.cyclone_rounded,
  TransitionKind.lightLeak => Icons.wb_twilight_rounded,
};

const _dipColors = <int>[
  0xFF0B1E5B,
  0xFFB3261E,
  0xFF1F7A4D,
  0xFFE08A4D,
  0xFF6C3FB5,
  0xFFFF7AC6,
  0xFF101010,
  0xFFFFFFFF,
];

class TransitionPanel extends StatefulWidget {
  const TransitionPanel({
    super.key,
    required this.editor,
    required this.fromId,
    required this.onReplay,
  });
  final EditorController editor;
  final String fromId;
  final VoidCallback onReplay;
  @override
  State<TransitionPanel> createState() => _TransitionPanelState();
}

class _TransitionPanelState extends State<TransitionPanel> {
  TransitionCategory _group = TransitionCategory.basic;

  @override
  void initState() {
    super.initState();
    final kind = widget.editor.project.transitionAfter(widget.fromId)?.kind;
    if (kind != null) {
      _group = kind.category;
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.editor.project;
    final i = project.clips.indexWhere((c) => c.id == widget.fromId);
    if (i < 0 || i + 1 >= project.clips.length) return const SizedBox.shrink();
    final left = project.clips[i], right = project.clips[i + 1];
    final current = project.transitionAfter(left.id);
    final cap = min(
      VideoTransition.maxDurationMs,
      min(left.durationMs, right.durationMs),
    );
    final duration = current?.durationMs ?? min(500, cap);

    void apply(
      TransitionKind kind, {
      int? ms,
      TransitionDirection? dir,
      double? intensity,
      TransitionEasing? easing,
      int? color,
    }) {
      widget.editor.updateTransition(
        left.id,
        right.id,
        ms ?? duration,
        kind: kind,
        direction: dir ?? current?.direction ?? TransitionDirection.left,
        intensity: intensity ?? current?.intensity ?? 1,
        easing: easing ?? current?.easing ?? TransitionEasing.auto,
        colorArgb: color ?? current?.colorArgb,
      );
      widget.onReplay();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final g in TransitionCategory.values)
              PickChip(
                label: g.label,
                selected: g == _group,
                onTap: () => setState(() => _group = g),
              ),
          ],
        ),
        const SizedBox(height: sp8),
        SizedBox(
          height: 78,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              PreviewTile(
                label: 'None',
                size: 52,
                selected: current == null,
                onTap: () =>
                    widget.editor.updateTransition(left.id, right.id, 0),
                child: const Icon(Icons.block_rounded, color: pikoMuted),
              ),
              for (final kind in TransitionKind.values.where(
                (k) => k.category == _group,
              )) ...[
                const SizedBox(width: sp8),
                PreviewTile(
                  label: kind.label,
                  size: 52,
                  selected: current?.kind == kind,
                  onTap: () =>
                      apply(kind, ms: current == null ? min(500, cap) : null),
                  child: _MiniTransition(
                    kind: kind,
                    active: current?.kind == kind,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (current != null) ...[
          LabeledSlider(
            label: 'Duration',
            value: min(current.durationMs, cap).toDouble(),
            min: min(100, cap).toDouble(),
            max: max(cap, 100).toDouble(),
            display: _s(current.durationMs),
            onChanged: (v) => apply(current.kind, ms: (v / 50).round() * 50),
          ),
          if (current.kind.params.contains(TransitionParam.intensity))
            LabeledSlider(
              label: 'Intensity',
              value: current.intensity,
              min: 0,
              max: 1,
              display: '${(current.intensity * 100).round()}%',
              onChanged: (v) => apply(current.kind, intensity: v),
            ),
          if (current.kind.params.contains(TransitionParam.color))
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final c in _dipColors)
                    Padding(
                      padding: const EdgeInsets.only(right: sp8),
                      child: Swatch(
                        color: Color(c),
                        label: 'Colour',
                        selected:
                            (current.colorArgb ??
                                VideoTransition.defaultColorArgb) ==
                            c,
                        onTap: () => apply(current.kind, color: c),
                      ),
                    ),
                ],
              ),
            ),
          if (current.kind.params.contains(TransitionParam.easing))
            ChipStrip(
              children: [
                for (final e in TransitionEasing.values)
                  PickChip(
                    label: e.label,
                    selected: current.easing == e,
                    onTap: () => apply(current.kind, easing: e),
                  ),
              ],
            ),
          if (current.kind.directional)
            ChipStrip(
              children: [
                for (final d in TransitionDirection.values)
                  PickChip(
                    label: d.label,
                    selected: current.direction == d,
                    icon: switch (d) {
                      TransitionDirection.left => Icons.west_rounded,
                      TransitionDirection.right => Icons.east_rounded,
                      TransitionDirection.up => Icons.north_rounded,
                      TransitionDirection.down => Icons.south_rounded,
                    },
                    onTap: () => apply(current.kind, dir: d),
                  ),
              ],
            ),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: widget.onReplay,
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: const Text('Replay'),
              ),
              if (project.clips.length > 2)
                TextButton.icon(
                  onPressed: () {
                    for (var j = 0; j + 1 < project.clips.length; j++) {
                      final a = project.clips[j], b = project.clips[j + 1];
                      final room = min(
                        current.durationMs,
                        min(a.durationMs, b.durationMs),
                      );
                      widget.editor.updateTransition(
                        a.id,
                        b.id,
                        room,
                        kind: current.kind,
                        direction: current.direction,
                        intensity: current.intensity,
                        easing: current.easing,
                        colorArgb: current.colorArgb,
                      );
                    }
                  },
                  icon: const Icon(Icons.done_all_rounded, size: 18),
                  label: const Text('Apply to all'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A small looping drawing of how each join behaves.
class _MiniTransition extends StatefulWidget {
  const _MiniTransition({required this.kind, required this.active});
  final TransitionKind kind;
  final bool active;
  @override
  State<_MiniTransition> createState() => _MiniTransitionState();
}

class _MiniTransitionState extends State<_MiniTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  void _syncAnimation() {
    if (!widget.active ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _c.stop();
      _c.value = .5;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(_MiniTransition old) {
    super.didUpdateWidget(old);
    _syncAnimation();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => CustomPaint(
      painter: _MiniPainter(widget.kind, _c.value),
      size: Size.infinite,
    ),
  );
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.kind, this.t);
  final TransitionKind kind;
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    final a = Paint()..color = const Color(0xFF5B7FD6);
    final b = Paint()..color = const Color(0xFFE08A4D);
    final p = Curves.easeInOut.transform((t * 1.3).clamp(0, 1));
    final r = Offset.zero & s;
    canvas.drawRect(r, a);
    switch (kind) {
      case TransitionKind.dissolve:
        canvas.drawRect(r, b..color = b.color.withValues(alpha: p));
      case TransitionKind.dipBlack:
        final k = p < .5 ? p * 2 : (1 - p) * 2;
        canvas.drawRect(r, p < .5 ? a : b);
        canvas.drawRect(r, Paint()..color = Colors.black.withValues(alpha: k));
      case TransitionKind.swipe:
        canvas.drawRect(Rect.fromLTWH(0, 0, s.width * p, s.height), b);
      case TransitionKind.push:
      case TransitionKind.whipPan:
        canvas
          ..drawRect(Rect.fromLTWH(-s.width * p, 0, s.width, s.height), a)
          ..drawRect(Rect.fromLTWH(s.width * (1 - p), 0, s.width, s.height), b);
      case TransitionKind.zoom:
        final z = 1 + p * 1.6;
        canvas.drawRect(r, p < .6 ? a : b);
        canvas.drawCircle(
          s.center(Offset.zero),
          s.shortestSide * .2 * z,
          Paint()..color = Colors.white.withValues(alpha: .5 * (1 - p)),
        );
      case TransitionKind.filmBurn:
        canvas.drawRect(r, p < .5 ? a : b);
        final k = p < .5 ? p * 2 : (1 - p) * 2;
        canvas.drawRect(
          r,
          Paint()..color = const Color(0xFFFFB347).withValues(alpha: k),
        );
      case TransitionKind.glitch:
        canvas.drawRect(r, p < .5 ? a : b);
        if (p > .2 && p < .8) {
          canvas.drawRect(
            Rect.fromLTWH(0, s.height * .3, s.width, s.height * .12),
            Paint()..color = const Color(0xFFFF2E93),
          );
          canvas.drawRect(
            Rect.fromLTWH(
              s.width * .2,
              s.height * .62,
              s.width * .8,
              s.height * .1,
            ),
            Paint()..color = const Color(0xFF2EE6FF),
          );
        }
      case TransitionKind.matchCut:
        canvas.drawRect(r, p < .5 ? a : b);
      case TransitionKind.smoothDissolve:
        canvas.drawRect(
          r,
          b
            ..color = b.color.withValues(
              alpha: Curves.easeInOutCubic.transform(p),
            ),
        );
      case TransitionKind.fadeWhite:
        final k = p < .5 ? p * 2 : (1 - p) * 2;
        canvas.drawRect(r, p < .5 ? a : b);
        canvas.drawRect(r, Paint()..color = Colors.white.withValues(alpha: k));
      case TransitionKind.dipColor:
        final k = p < .5 ? p * 2 : (1 - p) * 2;
        canvas.drawRect(r, p < .5 ? a : b);
        canvas.drawRect(
          r,
          Paint()..color = const Color(0xFF0B1E5B).withValues(alpha: k),
        );
      case TransitionKind.flash:
        final k = p < .5 ? p * 2 : (1 - p) * 2;
        canvas.drawRect(r, p < .5 ? a : b);
        canvas.drawRect(
          r,
          Paint()..color = Colors.white.withValues(alpha: k * k),
        );
      case TransitionKind.zoomOut:
        canvas.drawRect(r, b);
        final z = 1 - .6 * p;
        canvas.drawRect(
          Rect.fromCenter(
            center: s.center(Offset.zero),
            width: s.width * z,
            height: s.height * z,
          ),
          a..color = a.color.withValues(alpha: 1 - p),
        );
      case TransitionKind.spin:
        canvas.drawRect(r, b);
        canvas
          ..save()
          ..translate(s.width / 2, s.height / 2)
          ..rotate(p * 1.6)
          ..drawRect(
            Rect.fromCenter(
              center: Offset.zero,
              width: s.width * .8,
              height: s.height * .8,
            ),
            a..color = a.color.withValues(alpha: 1 - p),
          )
          ..restore();
      case TransitionKind.shake:
        final calm = 1 - (2 * p - 1).abs();
        canvas.save();
        canvas.translate(
          sin(p * 40) * s.width * .08 * calm,
          sin(p * 52) * s.height * .05 * calm,
        );
        canvas.drawRect(r, b);
        canvas.drawRect(r, a..color = a.color.withValues(alpha: 1 - p));
        canvas.restore();
      case TransitionKind.wipe:
        canvas.drawRect(
          Rect.fromLTWH(s.width * (1 - p), 0, s.width * p, s.height),
          b,
        );
      case TransitionKind.iris:
        canvas.drawCircle(s.center(Offset.zero), s.longestSide * .6 * p, b);
      case TransitionKind.clockWipe:
        canvas.drawArc(
          Rect.fromCircle(center: s.center(Offset.zero), radius: s.longestSide),
          -pi / 2,
          2 * pi * p,
          true,
          b,
        );
      case TransitionKind.blinds:
        for (var i = 0; i < 8; i++) {
          canvas.drawRect(
            Rect.fromLTWH(s.width / 8 * i, 0, s.width / 8 * p, s.height),
            b,
          );
        }
      case TransitionKind.blur:
        final k = p < .5 ? p * 2 : (1 - p) * 2;
        canvas.drawRect(r, p < .5 ? a : b);
        canvas.drawRect(
          r,
          Paint()
            ..color = Colors.white.withValues(alpha: .4 * k)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 8 * k + .1),
        );
      case TransitionKind.rgbSplit:
        final k = p < .5 ? p * 2 : (1 - p) * 2;
        canvas.drawRect(r, p < .5 ? a : b);
        canvas
          ..drawRect(
            Rect.fromLTWH(-s.width * .06 * k, 0, s.width, s.height),
            Paint()..color = const Color(0x55FF2E2E),
          )
          ..drawRect(
            Rect.fromLTWH(s.width * .06 * k, 0, s.width, s.height),
            Paint()..color = const Color(0x552E6BFF),
          );
      case TransitionKind.ripple:
        canvas.drawRect(r, b..color = b.color.withValues(alpha: p));
        for (var i = 1; i <= 3; i++) {
          canvas.drawCircle(
            s.center(Offset.zero),
            s.shortestSide * (.12 * i + .1 * p),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = Colors.white.withValues(alpha: .5),
          );
        }
      case TransitionKind.swirl:
        canvas.drawRect(r, b..color = b.color.withValues(alpha: p));
        final path = Path();
        for (var i = 0; i < 60; i++) {
          final f = i / 60, ang = f * 10, rad = f * s.shortestSide * .45;
          final o =
              s.center(Offset.zero) + Offset(cos(ang) * rad, sin(ang) * rad);
          i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Colors.white.withValues(alpha: .6),
        );
      case TransitionKind.lightLeak:
        canvas.drawRect(r, b..color = b.color.withValues(alpha: p));
        canvas.drawCircle(
          Offset(s.width * (-.2 + 1.4 * p), s.height * .5),
          s.shortestSide * .45,
          Paint()
            ..color = const Color(0xCCFFA040)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
        );
    }
  }

  @override
  bool shouldRepaint(_MiniPainter o) => o.t != t || o.kind != kind;
}

// ----------------------------------------------------------------- Text ----

const _textColors = <(String, int)>[
  ('White', 0xFFFFFFFF),
  ('Yellow', 0xFFFFDA69),
  ('Black', 0xFF101010),
  ('Lime', 0xFFC5F582),
  ('Red', 0xFFFF5A5F),
  ('Pink', 0xFFFF7AC6),
  ('Orange', 0xFFFF9F43),
  ('Blue', 0xFF5AA9FF),
  ('Purple', 0xFFB18CFF),
];

enum TextTab { text, templates, font, style, color, animate, keyframes, time }

class TextPanel extends StatefulWidget {
  const TextPanel({
    super.key,
    required this.editor,
    required this.clip,
    this.initialTab = TextTab.text,
    this.keyframes,
    this.onDrawPath,
    this.time,
  });
  final EditorController editor;
  final TimelineClip clip;
  final TextTab initialTab;

  /// The Duration tab's content in place of the clip-range one (text items time themselves).
  final Widget? time;

  /// Starts drawing a path for the text on the preview (null hides the button).
  final VoidCallback? onDrawPath;

  /// The Keyframes tab's content (null hides the tab).
  final Widget? keyframes;
  @override
  State<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<TextPanel> {
  late TextTab _tab = widget.initialTab;
  late final _text = _RunsController(text: widget.clip.title?.text ?? '')
    ..runs = widget.clip.title?.runs ?? const [];
  late TextEditingValue _seen = _text.value;

  /// Where the caret was when the last edit began, so letter styles move with the right letters.
  int? _editAt;
  String? _fontError;

  @override
  void initState() {
    super.initState();
    _text.addListener(_watch);
  }

  void _watch() {
    final now = _text.value;
    if (now.text != _seen.text) {
      // Only a caret says where typing went in; a replaced selection or a paste is read from the text.
      final s = _seen.selection;
      _editAt = s.isValid && s.isCollapsed ? s.start : null;
    }
    final moved = now.selection != _seen.selection;
    _seen = now;
    // The letter-style row follows the selection.
    if (moved && mounted) setState(() {});
  }

  static const _runSizes = [.5, .75, 1.0, 1.25, 1.5, 2.0];

  /// Bold, italic, underline, size and colour for the letters selected in the text box.
  Widget _letterStyles(ClipTitle title) {
    final sel = _text.selection;
    final ok = sel.isValid && !sel.isCollapsed && _text.text == title.text;
    final s = ok ? min(sel.start, sel.end) : 0;
    final e = ok ? max(sel.start, sel.end) : 0;
    final runs = title.runs;
    final picked = [for (var i = s; i < e; i++) runAt(runs, i)];
    bool all(bool Function(TextRun r) test) => ok && picked.every(test);
    void apply(TextRun Function(TextRun r) change) =>
        _set(title.copyWith(runs: styleRuns(runs, s, e, change)));
    final baseBold = (title.look.weight ?? (title.bold ? 700 : 400)) >= 600;
    final bold = all((r) => r.weight == null ? baseBold : r.isBold);
    final italic = all((r) => r.italic);
    final underline = all((r) => r.underline);
    final step = _runSizes.indexWhere(
      (z) => z >= (ok ? picked.first.scale : 1) - 1e-6,
    );
    final count = e - s;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                ok
                    ? 'Style the $count selected ${count == 1 ? 'letter' : 'letters'}'
                    : 'Select letters in the box to style them on their own',
                style: const TextStyle(fontSize: 12, color: pikoMuted),
              ),
            ),
            if (runs.isNotEmpty)
              TextButton(
                key: const ValueKey('run-clear-all'),
                onPressed: () => _set(title.copyWith(runs: const [])),
                child: const Text('Clear all'),
              ),
          ],
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final chip in [
                PickChip(
                  key: const ValueKey('run-bold'),
                  label: 'Bold',
                  icon: Icons.format_bold_rounded,
                  selected: bold,
                  onTap: !ok
                      ? null
                      : () => apply(
                          (r) => bold
                              ? (baseBold
                                    ? r.copyWith(weight: 400)
                                    : r.copyWith(clearWeight: true))
                              : (baseBold
                                    ? r.copyWith(clearWeight: true)
                                    : r.copyWith(weight: TextRun.boldWeight)),
                        ),
                ),
                PickChip(
                  key: const ValueKey('run-italic'),
                  label: 'Italic',
                  icon: Icons.format_italic_rounded,
                  selected: italic,
                  onTap: !ok
                      ? null
                      : () => apply((r) => r.copyWith(italic: !italic)),
                ),
                PickChip(
                  key: const ValueKey('run-underline'),
                  label: 'Underline',
                  icon: Icons.format_underlined_rounded,
                  selected: underline,
                  onTap: !ok
                      ? null
                      : () => apply((r) => r.copyWith(underline: !underline)),
                ),
                PickChip(
                  key: const ValueKey('run-smaller'),
                  label: 'Smaller',
                  icon: Icons.text_decrease_rounded,
                  selected: false,
                  onTap: !ok || step <= 0
                      ? null
                      : () => apply(
                          (r) => r.copyWith(scale: _runSizes[step - 1]),
                        ),
                ),
                PickChip(
                  key: const ValueKey('run-bigger'),
                  label: 'Bigger',
                  icon: Icons.text_increase_rounded,
                  selected: false,
                  onTap: !ok || step < 0 || step >= _runSizes.length - 1
                      ? null
                      : () => apply(
                          (r) => r.copyWith(scale: _runSizes[step + 1]),
                        ),
                ),
                PickChip(
                  key: const ValueKey('run-plain'),
                  label: 'Plain',
                  icon: Icons.format_clear_rounded,
                  selected: false,
                  onTap: !ok || picked.every((r) => r.isPlain)
                      ? null
                      : () => apply((_) => const TextRun(0, 1)),
                ),
              ]) ...[chip, const SizedBox(width: 6)],
              for (final (name, argb) in _textColors)
                Opacity(
                  opacity: ok ? 1 : .4,
                  child: IgnorePointer(
                    ignoring: !ok,
                    child: Swatch(
                      key: ValueKey('run-color-$argb'),
                      label: 'Selected letters $name',
                      color: Color(argb),
                      selected: all((r) => r.colorArgb == argb),
                      onTap: () => apply(
                        (r) => all((x) => x.colorArgb == argb)
                            ? r.copyWith(clearColor: true)
                            : r.copyWith(colorArgb: argb),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _importFont(ClipTitle title) async {
    try {
      final font = await importFont();
      if (font == null || !mounted) return;
      setState(() => _fontError = null);
      _set(
        title.copyWith(
          look: title.look.copyWith(fontFile: font.path, fontName: font.name),
        ),
      );
    } on FormatException catch (e) {
      if (mounted) setState(() => _fontError = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _fontError = 'Could not read that font file.');
      }
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(ClipTitle t) => widget.editor.updateTitle(widget.clip.id, t);

  @override
  Widget build(BuildContext context) {
    final title = widget.clip.title;
    if (title == null) return const SizedBox.shrink();
    final look = title.look;
    _text.runs = title.runs;
    final labels = {
      TextTab.text: 'Edit',
      TextTab.templates: 'Templates',
      TextTab.font: 'Font',
      TextTab.style: 'Style',
      TextTab.color: 'Color',
      TextTab.animate: 'Animation',
      if (widget.keyframes != null) TextTab.keyframes: 'Keyframes',
      TextTab.time: 'Duration',
    };
    Widget body() => switch (_tab) {
      TextTab.text => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _text,
            autofocus: false,
            maxLines: 3,
            minLines: 1,
            maxLength: 120,
            decoration: const InputDecoration(
              hintText: 'Type your text',
              counterText: '',
              isDense: true,
            ),
            onChanged: (v) {
              if (v.trim().isNotEmpty && v.split('\n').length <= 3) {
                _set(
                  title.copyWith(
                    text: v,
                    runs: remapRuns(title.text, v, title.runs, at: _editAt),
                  ),
                );
              }
            },
          ),
          _letterStyles(title),
          const SizedBox(height: sp8),
          _fontCarousel(title, look, height: 72),
          const SizedBox(height: 2),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final (name, argb) in _textColors)
                  Swatch(
                    label: name,
                    color: Color(argb),
                    selected: (look.colorArgb ?? title.color.argb) == argb,
                    onTap: () => _set(
                      title.copyWith(look: _look(look, colorArgb: argb)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      TextTab.templates => ChipStrip(
        height: 108,
        children: [
          for (final t in titleTemplates)
            PreviewTile(
              label: t.name,
              selected:
                  jsonEncode(t.applyTo(title).toJson()) ==
                  jsonEncode(title.toJson()),
              size: 80,
              onTap: () => _set(t.applyTo(title)),
              child: PikoTitlePreview(title: t.applyTo(title)),
            ),
        ],
      ),
      TextTab.font => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _fontCarousel(title, look, height: 84),
          const SizedBox(height: sp8),
          Wrap(
            spacing: sp8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PickChip(
                label: 'Import font',
                selected: false,
                icon: Icons.upload_file_rounded,
                onTap: () => _importFont(title),
              ),
              if (look.fontFile != null) ...[
                PickChip(
                  label: look.fontName ?? 'Custom font',
                  selected: true,
                  onTap: () {},
                ),
                PickChip(
                  label: 'Remove',
                  selected: false,
                  icon: Icons.close_rounded,
                  onTap: () => _set(
                    title.copyWith(look: look.copyWith(clearFontFile: true)),
                  ),
                ),
              ],
            ],
          ),
          if (_fontError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _fontError!,
                style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12),
              ),
            ),
        ],
      ),
      TextTab.style => Column(
        children: [
          Wrap(
            spacing: sp8,
            runSpacing: 4,
            children: [
              PickChip(
                label: 'Bold',
                selected: title.bold,
                icon: Icons.format_bold_rounded,
                onTap: () => _set(title.copyWith(bold: !title.bold)),
              ),
              PickChip(
                label: 'Background',
                selected: title.background,
                icon: Icons.rectangle_rounded,
                onTap: () =>
                    _set(title.copyWith(background: !title.background)),
              ),
            ],
          ),
          LabeledSlider(
            label: 'Size',
            value: title.size,
            min: 24,
            max: 108,
            display: title.size.round().toString(),
            onChanged: (v) => _set(title.copyWith(size: v)),
          ),
          LabeledSlider(
            label: 'Outline',
            value: look.strokeWidth,
            min: 0,
            max: 12,
            display: look.strokeWidth.toStringAsFixed(0),
            onChanged: (v) =>
                _set(title.copyWith(look: _look(look, strokeWidth: v))),
          ),
          LabeledSlider(
            label: 'Shadow',
            value: look.shadow,
            min: 0,
            max: 1,
            display: '${(look.shadow * 100).round()}',
            onChanged: (v) =>
                _set(title.copyWith(look: _look(look, shadow: v))),
          ),
          LabeledSlider(
            label: 'Outer outline',
            value: look.stroke2Width,
            min: 0,
            max: 12,
            display: look.stroke2Width.toStringAsFixed(0),
            onChanged: (v) =>
                _set(title.copyWith(look: look.copyWith(stroke2Width: v))),
          ),
          LabeledSlider(
            label: 'Glow',
            value: look.glow,
            min: 0,
            max: 1,
            display: '${(look.glow * 100).round()}',
            onChanged: (v) =>
                _set(title.copyWith(look: look.copyWith(glow: v))),
          ),
          if (look.path == null)
            LabeledSlider(
              key: const ValueKey('title-curve'),
              label: 'Curve',
              value: look.curve,
              min: -1,
              max: 1,
              display: '${(look.curve * 100).round()}',
              onChanged: (v) => _set(
                title.copyWith(
                  // Snaps to straight near the middle.
                  look: look.copyWith(
                    curve: v.abs() < .04 ? 0 : (v * 100).round() / 100,
                  ),
                ),
              ),
            ),
          if (widget.onDrawPath != null || look.path != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  if (widget.onDrawPath != null)
                    OutlinedButton.icon(
                      key: const ValueKey('title-path-draw'),
                      onPressed: widget.onDrawPath,
                      icon: const Icon(Icons.gesture_rounded, size: 18),
                      label: Text(
                        look.path == null ? 'Draw a path' : 'Redraw path',
                      ),
                    ),
                  const SizedBox(width: 8),
                  if (look.path != null)
                    TextButton(
                      key: const ValueKey('title-path-clear'),
                      onPressed: () => _set(
                        title.copyWith(look: look.copyWith(clearPath: true)),
                      ),
                      child: const Text('Straight again'),
                    ),
                ],
              ),
            ),
          if (look.path != null)
            const Text(
              'The text sits in the middle of the drawn path and reads from where you started. Drag it to move it, as before.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
          if (look.glow > 0)
            _swatchRow(
              'Glow colour',
              look.glowArgb,
              (c) => _set(title.copyWith(look: look.copyWith(glowArgb: c))),
            ),
          if (look.stroke2Width > 0)
            _swatchRow(
              'Outer outline colour',
              look.stroke2Argb,
              (c) => _set(title.copyWith(look: look.copyWith(stroke2Argb: c))),
            ),
          if (look.strokeWidth > 0)
            _swatchRow(
              'Outline colour',
              look.strokeArgb,
              (c) => _set(title.copyWith(look: look.copyWith(strokeArgb: c))),
            ),
          if (title.background)
            _swatchRow(
              'Box colour',
              look.boxArgb ?? 0xB8000000,
              (c) => _set(title.copyWith(look: look.copyWith(boxArgb: c))),
              extra: const [
                (0xB8000000, 'Dark'),
                (0x80000000, 'Light dark'),
                (0xE6FFFFFF, 'White'),
              ],
            ),
        ],
      ),
      TextTab.color => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Fill', style: TextStyle(fontSize: 12, color: pikoMuted)),
          Wrap(
            children: [
              for (final (name, argb) in _textColors)
                Swatch(
                  label: name,
                  color: Color(argb),
                  selected: (look.colorArgb ?? title.color.argb) == argb,
                  onTap: () =>
                      _set(title.copyWith(look: _look(look, colorArgb: argb))),
                ),
            ],
          ),
          const SizedBox(height: sp8),
          Row(
            children: [
              const Text(
                'Gradient to',
                style: TextStyle(fontSize: 12, color: pikoMuted),
              ),
              const SizedBox(width: sp8),
              PickChip(
                label: 'Off',
                selected: look.gradientArgb == null,
                onTap: () => _set(
                  title.copyWith(look: look.copyWith(clearGradient: true)),
                ),
              ),
            ],
          ),
          Wrap(
            children: [
              for (final (name, argb) in _textColors)
                Swatch(
                  label: 'Gradient $name',
                  color: Color(argb),
                  selected: look.gradientArgb == argb,
                  onTap: () => _set(
                    title.copyWith(look: look.copyWith(gradientArgb: argb)),
                  ),
                ),
            ],
          ),
          if (look.gradientArgb != null)
            LabeledSlider(
              label: 'Angle',
              value: look.gradientAngle,
              min: 0,
              max: 360,
              display: '${look.gradientAngle.round()}°',
              onChanged: (v) => _set(
                title.copyWith(
                  look: look.copyWith(gradientAngle: v.roundToDouble()),
                ),
              ),
            ),
        ],
      ),
      TextTab.animate => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Enter', style: TextStyle(fontSize: 12, color: pikoMuted)),
          const SizedBox(height: 4),
          ChipStrip(
            children: [
              for (final a in TitleAnimation.values)
                PickChip(
                  label: a.label,
                  selected: look.animIn == a,
                  onTap: () =>
                      _set(title.copyWith(look: _look(look, animIn: a))),
                ),
            ],
          ),
          const SizedBox(height: sp8),
          const Text('Exit', style: TextStyle(fontSize: 12, color: pikoMuted)),
          const SizedBox(height: 4),
          ChipStrip(
            children: [
              for (final a in TitleAnimation.values.where((a) => !a.inOnly))
                PickChip(
                  label: a.label,
                  selected: look.animOut == a,
                  onTap: () =>
                      _set(title.copyWith(look: _look(look, animOut: a))),
                ),
            ],
          ),
          LabeledSlider(
            label: 'Speed',
            value: look.animInMs.toDouble(),
            min: 100,
            max: 2000,
            display: _s(look.animInMs),
            onChanged: (v) => _set(
              title.copyWith(
                look: _look(
                  look,
                  animInMs: v.round(),
                  animOutMs: min(look.animOutMs == 0 ? 0 : v.round(), 2000),
                ),
              ),
            ),
          ),
        ],
      ),
      TextTab.keyframes => widget.keyframes ?? const SizedBox.shrink(),
      TextTab.time =>
        widget.time ??
            _TextTime(
              editor: widget.editor,
              clip: widget.clip,
              title: title,
              onChange: _set,
            ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final t in TextTab.values.where(labels.containsKey))
              PickChip(
                label: labels[t]!,
                selected: t == _tab,
                onTap: () => setState(() => _tab = t),
              ),
          ],
        ),
        const SizedBox(height: sp8),
        body(),
      ],
    );
  }

  /// System faces first, then the bundled display fonts, each drawn in its own
  /// typeface. Picking one sets the look at once; the preview updates live.
  Widget _fontCarousel(
    ClipTitle title,
    TitleLook look, {
    required double height,
  }) {
    final sample = title.text.replaceAll('\n', ' ');
    final custom = bundledFontFor(look.fontFile);
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: TitleFont.values.length + bundledFonts.length,
        separatorBuilder: (_, _) => const SizedBox(width: sp8),
        itemBuilder: (_, i) {
          if (i < TitleFont.values.length) {
            final f = TitleFont.values[i];
            return PikoFontTile(
              font: f,
              sample: sample,
              selected: look.fontFile == null && look.font == f,
              onTap: () => _set(
                title.copyWith(
                  look: look.copyWith(font: f, clearFontFile: true),
                ),
              ),
            );
          }
          final b = bundledFonts[i - TitleFont.values.length];
          return PikoBundledFontTile(
            font: b,
            sample: sample,
            selected: custom?.id == b.id,
            onTap: () => _pickBundled(title, b),
          );
        },
      ),
    );
  }

  Future<void> _pickBundled(ClipTitle title, BundledFont b) async {
    try {
      final path = await installBundledFont(b);
      if (!mounted) return;
      setState(() => _fontError = null);
      final current = widget.clip.title ?? title;
      _set(
        current.copyWith(
          look: current.look.copyWith(fontFile: path, fontName: b.label),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _fontError = 'Could not load ${b.label}.');
    }
  }

  TitleLook _look(
    TitleLook l, {
    TitleFont? font,
    double? strokeWidth,
    double? shadow,
    int? colorArgb,
    TitleAnimation? animIn,
    TitleAnimation? animOut,
    int? animInMs,
    int? animOutMs,
  }) => l.copyWith(
    font: font,
    strokeWidth: strokeWidth,
    shadow: shadow,
    colorArgb: colorArgb,
    animIn: animIn,
    animOut: animOut,
    animInMs: animInMs,
    animOutMs: animOutMs,
  );

  Widget _swatchRow(
    String label,
    int current,
    ValueChanged<int> onPick, {
    List<(int, String)> extra = const [],
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, color: pikoMuted),
        ),
      ),
      Wrap(
        children: [
          for (final (argb, name) in [
            ...extra,
            for (final (n, a) in _textColors) (a, n),
          ])
            Swatch(
              label: '$label $name',
              color: Color(argb),
              selected: current == argb,
              onTap: () => onPick(argb),
            ),
        ],
      ),
    ],
  );
}

/// Shows each letter's own colour, weight, slant, underline and size while the title is typed.
class _RunsController extends TextEditingController {
  _RunsController({super.text});
  List<TextRun> runs = const [];

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (runs.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final t = text;
    final children = <TextSpan>[];
    var at = 0;
    for (final r in runs) {
      if (r.start >= t.length || r.start < at) continue;
      final e = min(r.end, t.length);
      if (r.start > at) children.add(TextSpan(text: t.substring(at, r.start)));
      final c = r.colorArgb == null ? null : Color(r.colorArgb!);
      final size = style?.fontSize;
      children.add(
        TextSpan(
          text: t.substring(r.start, e),
          style: TextStyle(
            color: c,
            // A near-black colour would vanish on the dark box.
            backgroundColor: c != null && c.computeLuminance() < .08
                ? Colors.white24
                : null,
            fontWeight: r.weight == null
                ? null
                : FontWeight.values[r.weight! ~/ 100 - 1],
            fontStyle: r.italic ? FontStyle.italic : null,
            decoration: r.underline ? TextDecoration.underline : null,
            fontSize: r.scale == 1 || size == null
                ? null
                : size * r.scale.clamp(.75, 1.5),
          ),
        ),
      );
      at = e;
    }
    if (at < t.length) children.add(TextSpan(text: t.substring(at)));
    return TextSpan(style: style, children: children);
  }
}

class _TextTime extends StatelessWidget {
  const _TextTime({
    required this.editor,
    required this.clip,
    required this.title,
    required this.onChange,
  });
  final EditorController editor;
  final TimelineClip clip;
  final ClipTitle title;
  final ValueChanged<ClipTitle> onChange;
  @override
  Widget build(BuildContext context) {
    final range = RangeValues(
      title.sourceInMs.clamp(clip.sourceInMs, clip.sourceOutMs).toDouble(),
      title.sourceOutMs.clamp(clip.sourceInMs, clip.sourceOutMs).toDouble(),
    );
    final len =
        clip.timelineUsSpan(range.start.round(), range.end.round()) ~/ 1000;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Shown for ${_s(len)}', style: const TextStyle(fontSize: 13)),
        RangeSlider(
          values: range,
          min: clip.sourceInMs.toDouble(),
          max: clip.sourceOutMs.toDouble(),
          onChanged: (v) {
            if (v.end - v.start >= min(300, clip.sourceDurationMs)) {
              onChange(
                title.copyWith(
                  sourceInMs: v.start.round(),
                  sourceOutMs: v.end.round(),
                ),
              );
            }
          },
        ),
        const Text(
          'You can also drag the ends of the text bar on the timeline.',
          style: TextStyle(fontSize: 11, color: pikoMuted),
        ),
      ],
    );
  }
}

/// How long a text item stays up; moving it and trimming it from the front happen on the timeline.
class TextItemTime extends StatelessWidget {
  const TextItemTime({super.key, required this.editor, required this.item});
  final EditorController editor;
  final TextItem item;
  @override
  Widget build(BuildContext context) {
    final most = max(item.durationMs, editor.project.durationMs - item.startMs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Starts at ${_s(item.startMs)} · shown for ${_s(item.durationMs)}',
          style: const TextStyle(fontSize: 13),
        ),
        if (most > TextItem.minDurationMs)
          Slider(
            key: const ValueKey('text-item-length'),
            min: TextItem.minDurationMs.toDouble(),
            max: most.toDouble(),
            value: item.durationMs
                .clamp(TextItem.minDurationMs, most)
                .toDouble(),
            onChanged: (v) => editor.updateTextItem(
              item.spanning(item.startMs, item.startMs + v.round()),
            ),
          ),
        const Text(
          'Drag the text bar on the timeline to move it, or its ends to trim it.',
          style: TextStyle(fontSize: 11, color: pikoMuted),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------- Overlay ----

class OverlayPanel extends StatefulWidget {
  const OverlayPanel({
    super.key,
    required this.editor,
    required this.overlay,
    required this.frameAspect,
    required this.sourceAspect,
    this.initialTab = 0,
    this.keyframes,
    this.cutout,
    this.onTab,
  });
  final int initialTab;

  /// Told the tab index when the user switches tabs.
  final ValueChanged<int>? onTab;

  /// Tab index of Mask.
  static const maskTab = 5;
  final EditorController editor;
  final VideoOverlay overlay;

  /// The Keyframes tab's content (null hides the tab).
  final Widget? keyframes;

  /// The Remove BG tab's content (null hides the tab).
  final Widget? cutout;

  /// Tab index of Remove BG when both optional tabs are shown.
  static const cutoutTab = 7;
  final double frameAspect, sourceAspect;
  @override
  State<OverlayPanel> createState() => _OverlayPanelState();
}

class _OverlayPanelState extends State<OverlayPanel> {
  late int _tab = widget.initialTab;
  @override
  Widget build(BuildContext context) {
    final o = widget.overlay;
    void set(VideoOverlay v) => widget.editor.updateOverlay(v);
    final max = VideoOverlay.maxWidth(widget.frameAspect, widget.sourceAspect);
    const baseTabs = [
      'Opacity',
      'Size',
      'Animation',
      'Sound',
      'Green screen',
      'Mask',
    ];
    final tabs = [
      ...baseTabs,
      if (widget.keyframes != null) 'Keyframes',
      if (widget.cutout != null) 'Remove BG',
    ];
    final anim = o.animation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (var i = 0; i < tabs.length; i++)
              PickChip(
                label: tabs[i],
                selected: i == _tab,
                onTap: () {
                  setState(() => _tab = i);
                  widget.onTab?.call(i);
                },
              ),
          ],
        ),
        const SizedBox(height: sp8),
        if (_tab == 0)
          LabeledSlider(
            label: 'Opacity',
            value: o.opacity,
            min: 0,
            max: 1,
            display: '${(o.opacity * 100).round()}%',
            onChanged: (v) => set(o.copyWith(opacity: v)),
          ),
        if (_tab == 1)
          LabeledSlider(
            label: 'Size',
            value: o.width,
            min: min(.05, max),
            max: max,
            display: '${(o.width * 100).round()}%',
            onChanged: (v) => set(
              o.copyWith(width: v).fit(widget.frameAspect, widget.sourceAspect),
            ),
          ),
        if (_tab == 2)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter',
                style: TextStyle(fontSize: 12, color: pikoMuted),
              ),
              const SizedBox(height: 4),
              ChipStrip(
                children: [
                  for (final e in OverlayEffect.values)
                    PickChip(
                      label: e.label,
                      selected: anim.enter == e,
                      onTap: () =>
                          set(o.copyWith(animation: _anim(anim, enter: e))),
                    ),
                ],
              ),
              const SizedBox(height: sp8),
              const Text(
                'Exit',
                style: TextStyle(fontSize: 12, color: pikoMuted),
              ),
              const SizedBox(height: 4),
              ChipStrip(
                children: [
                  for (final e in OverlayEffect.values)
                    PickChip(
                      label: e.label,
                      selected: anim.exit == e,
                      onTap: () =>
                          set(o.copyWith(animation: _anim(anim, exit: e))),
                    ),
                ],
              ),
              LabeledSlider(
                label: 'Speed',
                value: anim.enterMs.toDouble(),
                min: 100,
                max: 2000,
                display: _s(anim.enterMs),
                onChanged: (v) => set(
                  o.copyWith(
                    animation: _anim(
                      anim,
                      enterMs: v.round(),
                      exitMs: v.round(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (_tab == 3)
          LabeledSlider(
            label: 'Volume',
            value: o.volume,
            min: 0,
            max: 1,
            display: '${(o.volume * 100).round()}%',
            onChanged: (v) => set(o.copyWith(volume: v)),
          ),
        if (_tab == 4)
          KeyEditor(
            keyValue: o.key,
            onChanged: (k) => set(o.copyWith(key: k, clearKey: k == null)),
          ),
        if (_tab == 5)
          MaskEditor(
            mask: o.mask,
            onChanged: (m) => set(o.copyWith(mask: m, clearMask: m == null)),
            hint: 'Animate the shape in the Keyframes tab.',
          ),
        if (_tab < tabs.length && tabs[_tab] == 'Keyframes') widget.keyframes!,
        if (_tab < tabs.length && tabs[_tab] == 'Remove BG') widget.cutout!,
      ],
    );
  }

  OverlayAnimation _anim(
    OverlayAnimation a, {
    OverlayEffect? enter,
    OverlayEffect? exit,
    int? enterMs,
    int? exitMs,
  }) => OverlayAnimation(
    enter: enter ?? a.enter,
    exit: exit ?? a.exit,
    enterMs: enterMs ?? a.enterMs,
    exitMs: exitMs ?? a.exitMs,
    enterEdge: a.enterEdge,
    exitEdge: a.exitEdge,
  );
}

// ---------------------------------------------------------------- Audio ----

class AudioPanel extends StatefulWidget {
  const AudioPanel({
    super.key,
    required this.editor,
    required this.voice,
    required this.clip,
    this.positionMs = 0,
    this.onSeek,
  });
  final EditorController editor;
  final bool voice;
  final AudioClip clip;

  /// Playhead on the project timeline, and a way to move it (for keyframe navigation).
  final int positionMs;
  final ValueChanged<int>? onSeek;

  @override
  State<AudioPanel> createState() => _AudioPanelState();
}

class _AudioPanelState extends State<AudioPanel> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final editor = widget.editor;
    final voice = widget.voice;
    final audible = clip.audibleDurationMs(editor.project.durationMs);
    final cap = max(100, min(5000, audible ~/ 2));
    void set(AudioClip c) => editor.updateSound(voice, c);
    final sourceMs =
        (clip.sourceInMs +
                (widget.positionMs - clip.startMs).clamp(0, clip.durationMs))
            .toInt();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final (i, label) in const [
              'Levels',
              'Effects',
              'Automation',
            ].indexed)
              PickChip(
                label: label,
                selected: _tab == i,
                icon:
                    (i == 1 && !clip.afx.isDefault) ||
                        (i == 2 && !clip.anim.isEmpty)
                    ? Icons.circle
                    : null,
                onTap: () => setState(() => _tab = i),
              ),
          ],
        ),
        if (_tab == 0) ...[
          LabeledSlider(
            label: 'Volume',
            value: clip.volume,
            min: 0,
            max: 1,
            display: '${(clip.volume * 100).round()}%',
            onChanged: (v) => set(clip.copyWith(volume: v)),
          ),
          LabeledSlider(
            label: 'Fade in',
            value: min(clip.fadeInMs, cap).toDouble(),
            min: 0,
            max: cap.toDouble(),
            display: clip.fadeInMs == 0 ? 'Off' : _s(clip.fadeInMs),
            onChanged: (v) =>
                set(clip.copyWith(fadeInMs: (v / 100).round() * 100)),
          ),
          LabeledSlider(
            label: 'Fade out',
            value: min(clip.fadeOutMs, cap).toDouble(),
            min: 0,
            max: cap.toDouble(),
            display: clip.fadeOutMs == 0 ? 'Off' : _s(clip.fadeOutMs),
            onChanged: (v) =>
                set(clip.copyWith(fadeOutMs: (v / 100).round() * 100)),
          ),
          ChipStrip(
            children: [
              for (final (id, label) in audioFadeCurves)
                PickChip(
                  label: label,
                  selected: clip.fadeCurve == id,
                  onTap: () => set(clip.copyWith(fadeCurve: id)),
                ),
            ],
          ),
          const Text(
            'Fade shape applies to both fades. Equal power keeps loudness steady when two sounds cross.',
            style: TextStyle(fontSize: 11, color: pikoMuted),
          ),
          const SizedBox(height: 4),
          const Text(
            'Drag the ends of the clip on the timeline to trim. Split cuts at the playhead.',
            style: TextStyle(fontSize: 11, color: pikoMuted),
          ),
        ],
        if (_tab == 1)
          AudioFxEditor(
            fx: clip.afx,
            onChanged: (fx) => set(clip.copyWith(afx: fx)),
          ),
        if (_tab == 2)
          AudioAutomation(
            anim: clip.anim,
            inMs: clip.sourceInMs,
            outMs: clip.sourceOutMs,
            sourceMs: sourceMs,
            onChanged: (a) => set(clip.copyWith(anim: a)),
            onSeekSource: (src) =>
                widget.onSeek?.call(clip.startMs + (src - clip.sourceInMs)),
          ),
      ],
    );
  }
}

/// Original sound, music and voice together, each with a volume and mute.
class MixerPanel extends StatefulWidget {
  const MixerPanel({
    super.key,
    required this.editor,
    this.levels,
    this.stripHeight = 212,
  });
  final EditorController editor;
  final double stripHeight;

  /// Live peak levels (0..1) keyed orig / music / voice / master. Null when metering is unavailable.
  final ValueListenable<Map<String, double>>? levels;
  @override
  State<MixerPanel> createState() => _MixerPanelState();
}

class _MixerPanelState extends State<MixerPanel> {
  final Map<String, double> _remember = {};
  bool _master = false;

  Widget _meters(PikoProject p) {
    final rows = <(String, String)>[
      ('orig', 'Video'),
      if (p.audioClips.isNotEmpty) ('music', 'Music'),
      if (p.voiceClips.isNotEmpty) ('voice', 'Voice'),
      ('master', 'Master'),
    ];
    return ValueListenableBuilder<Map<String, double>>(
      valueListenable: widget.levels!,
      builder: (_, levels, _) => Column(
        children: [
          for (final (id, label) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(
                      label,
                      style: const TextStyle(fontSize: 11, color: pikoMuted),
                    ),
                  ),
                  Expanded(
                    child: LevelBar(
                      key: ValueKey('meter-$id'),
                      level: levels[id] ?? 0,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.editor.project;
    Widget row(
      String id,
      String label,
      IconData icon,
      double volume,
      ValueChanged<double> set,
    ) {
      final muted = volume == 0;
      return SizedBox(
        width: 84,
        child: Column(
          children: [
            Text(
              '${(volume * 100).round()}%',
              style: const TextStyle(
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            Expanded(
              child: RotatedBox(
                quarterTurns: 3,
                child: Semantics(
                  label: '$label volume',
                  child: Slider(
                    value: volume,
                    min: 0,
                    max: 1,
                    label: '${(volume * 100).round()}%',
                    onChanged: set,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: muted ? 'Unmute $label' : 'Mute $label',
              onPressed: () {
                if (muted) {
                  set(_remember[id] ?? .7);
                } else {
                  _remember[id] = volume;
                  set(0);
                }
              },
              icon: Icon(
                muted ? Icons.volume_off_outlined : icon,
                size: 20,
                color: muted ? pikoFaint : pikoText,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: pikoMuted),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        if (widget.levels != null) ...[_meters(p), const SizedBox(height: 6)],
        SizedBox(
          height: widget.stripHeight,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                row(
                  'orig',
                  'Video',
                  Icons.videocam_outlined,
                  p.originalAudioVolume,
                  widget.editor.setOriginalAudioVolume,
                ),
                for (final (i, c) in p.audioClips.indexed)
                  row(
                    c.id,
                    'Music ${i + 1}',
                    Icons.music_note_rounded,
                    c.volume,
                    (v) =>
                        widget.editor.updateSound(false, c.copyWith(volume: v)),
                  ),
                for (final (i, c) in p.voiceClips.indexed)
                  row(
                    c.id,
                    'Voice ${i + 1}',
                    Icons.mic_none_rounded,
                    c.volume,
                    (v) =>
                        widget.editor.updateSound(true, c.copyWith(volume: v)),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ChipStrip(
          children: [
            if (p.voiceClips.isNotEmpty)
              PickChip(
                label: 'Lower music under voice',
                selected: p.ducking.enabled,
                onTap: () => widget.editor.setDucking(
                  p.ducking.copyWith(enabled: !p.ducking.enabled),
                ),
              ),
            PickChip(
              label: 'Master effects',
              selected: _master,
              icon: p.masterAudio.isDefault ? null : Icons.circle,
              onTap: () => setState(() => _master = !_master),
            ),
          ],
        ),
        if (_master)
          AudioFxEditor(
            master: true,
            fx: p.masterAudio,
            onChanged: widget.editor.setMasterAudio,
          ),
      ],
    );
  }
}

// ----------------------------------------------------------------- Trim ----

/// A neighbouring clip with its media, for roll and slide edits.
typedef ClipAndAsset = (TimelineClip, MediaAsset);

enum TrimMode { trim, slip, roll, slide }

class TrimPanel extends StatefulWidget {
  const TrimPanel({
    super.key,
    required this.editor,
    required this.clip,
    required this.asset,
    this.previous,
    this.next,
  });
  final EditorController editor;
  final TimelineClip clip;
  final MediaAsset asset;
  final ClipAndAsset? previous, next;
  @override
  State<TrimPanel> createState() => _TrimPanelState();
}

class _TrimPanelState extends State<TrimPanel> {
  TrimMode _mode = TrimMode.trim;

  /// The clips as they were when the current mode was chosen; a slider position is always relative to this.
  late List<TimelineClip> _base = widget.editor.project.clips;
  double _delta = 0;

  void _pick(TrimMode m) => setState(() {
    _mode = m;
    _base = widget.editor.project.clips;
    _delta = 0;
  });

  TimelineClip _was(String id) =>
      _base.firstWhere((c) => c.id == id, orElse: () => widget.clip);

  /// Shortest a clip may become: its transitions must still fit, or the timeline would change length.
  int _minFor(TimelineClip clip) {
    var t = 0;
    for (final tr in widget.editor.project.transitions) {
      if (tr.fromClipId == clip.id || tr.toClipId == clip.id) {
        t += tr.durationMs;
      }
    }
    return max(ClipRetime.minPieceMs, (t * clip.fastestSpeed).ceil());
  }

  (int, int)? get _bounds {
    final c = _was(widget.clip.id);
    final a = widget.asset;
    switch (_mode) {
      case TrimMode.trim:
        return null;
      case TrimMode.slip:
        return a.kind == MediaKind.video ? ClipRetime.slipBounds(c, a) : null;
      case TrimMode.roll:
        final n = widget.next;
        return n == null
            ? null
            : ClipRetime.rollBounds(
                c,
                _was(n.$1.id),
                a,
                n.$2,
                leftMin: _minFor(c),
                rightMin: _minFor(n.$1),
              );
      case TrimMode.slide:
        final p = widget.previous, n = widget.next;
        return p == null || n == null
            ? null
            : ClipRetime.slideBounds(
                _was(p.$1.id),
                _was(n.$1.id),
                p.$2,
                n.$2,
                previousMin: _minFor(p.$1),
                nextMin: _minFor(n.$1),
              );
    }
  }

  void _apply(double v) {
    final d = v.round();
    final c = _was(widget.clip.id);
    final a = widget.asset;
    final next = widget.next, prev = widget.previous;
    bool ok;
    switch (_mode) {
      case TrimMode.trim:
        return;
      case TrimMode.slip:
        final r = ClipRetime.slip(c, a, d);
        ok = r != null && widget.editor.setSourceRanges({c.id: r});
      case TrimMode.roll:
        final r = next == null
            ? null
            : ClipRetime.roll(
                c,
                _was(next.$1.id),
                a,
                next.$2,
                d,
                leftMin: _minFor(c),
                rightMin: _minFor(next.$1),
              );
        ok =
            r != null &&
            widget.editor.setSourceRanges({c.id: r.left, next!.$1.id: r.right});
      case TrimMode.slide:
        final r = prev == null || next == null
            ? null
            : ClipRetime.slide(
                _was(prev.$1.id),
                _was(next.$1.id),
                prev.$2,
                next.$2,
                d,
                previousMin: _minFor(prev.$1),
                nextMin: _minFor(next.$1),
              );
        ok =
            r != null &&
            widget.editor.setSourceRanges({
              prev!.$1.id: r.previous,
              next!.$1.id: r.next,
            });
    }
    if (ok) setState(() => _delta = v);
  }

  static const _hints = {
    TrimMode.slip: 'Shows different footage in the same spot. The clip keeps its place and length.',
    TrimMode.roll: 'Moves the cut between this clip and the next. One gets longer, the other shorter, and the video keeps its length.',
    TrimMode.slide: 'Moves this clip earlier or later. The clips on either side give up or take the time.',
  };

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final asset = widget.asset;
    final total = max(asset.durationMs, clip.sourceOutMs);
    final video = asset.kind == MediaKind.video;
    final modes = [
      TrimMode.trim,
      if (video) TrimMode.slip,
      if (widget.next != null) TrimMode.roll,
      if (widget.previous != null && widget.next != null) TrimMode.slide,
    ];
    final labels = {
      TrimMode.trim: 'Trim',
      TrimMode.slip: 'Slip',
      TrimMode.roll: 'Roll',
      TrimMode.slide: 'Slide',
    };
    final bounds = _bounds;
    Widget body;
    if (_mode == TrimMode.trim) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Keeping ${_s(clip.sourceDurationMs)} of ${_s(total)}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          RangeSlider(
            values: RangeValues(
              clip.sourceInMs.toDouble(),
              clip.sourceOutMs.toDouble(),
            ),
            min: 0,
            max: total.toDouble(),
            onChanged: (v) {
              if (v.end - v.start >= min(100, total)) {
                widget.editor.trim(clip.id, v.start.round(), v.end.round());
              }
            },
          ),
          const Text(
            'You can also drag the lime handles on the selected clip.',
            style: TextStyle(fontSize: 11, color: pikoMuted),
          ),
        ],
      );
    } else if (bounds == null) {
      body = const Text(
        'These clips cannot be adjusted this way. Both need to be video at the same speed.',
        style: TextStyle(fontSize: 12, color: pikoMuted),
      );
    } else {
      final (lo, hi) = bounds;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _hints[_mode]!,
            style: const TextStyle(fontSize: 12, color: pikoMuted),
          ),
          if (lo == hi)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'There is no spare footage to move into.',
                style: TextStyle(fontSize: 12),
              ),
            )
          else
            LabeledSlider(
              label: switch (_mode) {
                TrimMode.slip => 'Footage shift',
                TrimMode.roll => 'Cut position',
                _ => 'Clip position',
              },
              value: _delta.clamp(lo.toDouble(), hi.toDouble()),
              min: lo.toDouble(),
              max: hi.toDouble(),
              display:
                  '${_delta >= 0 ? '+' : '−'}${(_delta.abs() / 1000).toStringAsFixed(2)} s',
              onChanged: _apply,
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (modes.length > 1) ...[
          ChipStrip(
            children: [
              for (final m in modes)
                PickChip(
                  label: labels[m]!,
                  selected: _mode == m,
                  onTap: () => _pick(m),
                ),
            ],
          ),
          const SizedBox(height: sp8),
        ],
        body,
      ],
    );
  }
}
