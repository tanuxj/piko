import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/project.dart';
import 'keyframe_panel.dart';
import 'kit.dart';
import 'theme.dart';

/// Adjustment layers: a look that sits over every clip for a stretch of the timeline.
/// The caller opens an editing transaction, so everything done here is one undo step.
class AdjustmentSheet extends StatefulWidget {
  const AdjustmentSheet({
    super.key,
    required this.editor,
    required this.playheadMs,
    this.position,
    this.onSeek,
  });
  final EditorController editor;
  final int playheadMs;

  /// The live playhead, for keyframes; falls back to [playheadMs].
  final ValueListenable<int>? position;

  /// Moves the playhead (timeline ms).
  final ValueChanged<int>? onSeek;
  @override
  State<AdjustmentSheet> createState() => _AdjustmentSheetState();
}

class _AdjustmentSheetState extends State<AdjustmentSheet> {
  String? _selected;
  final _autoKey = ValueNotifier(true);
  bool _showKeys = false;

  @override
  void dispose() {
    _autoKey.dispose();
    super.dispose();
  }

  EditorController get _e => widget.editor;

  String _range(AdjustmentLayer a) =>
      '${formatTime(a.startMs)}–${formatTime(a.endMs)}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _e,
        if (widget.position != null) widget.position!,
      ]),
      builder: (context, _) {
        final now = widget.position?.value ?? widget.playheadMs;
        final layers = _e.project.adjustments;
        final current =
            layers.where((a) => a.id == _selected).firstOrNull ??
            layers.firstOrNull;
        final total = _e.project.durationMs;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Adjustment layers',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              const Text(
                'A look that covers every clip for a stretch of the video, without touching each clip.',
                style: TextStyle(fontSize: 12, color: pikoMuted),
              ),
              const SizedBox(height: sp8),
              ChipStrip(
                children: [
                  for (final (i, a) in layers.indexed)
                    PickChip(
                      label: a.name.isEmpty ? 'Layer ${i + 1}' : a.name,
                      selected: a.id == current?.id,
                      onTap: () => setState(() => _selected = a.id),
                    ),
                  PickChip(
                    label: 'Add',
                    selected: false,
                    icon: Icons.add_rounded,
                    onTap: () {
                      final l = _e.addAdjustment(widget.playheadMs);
                      if (l != null) setState(() => _selected = l.id);
                    },
                  ),
                ],
              ),
              if (current == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'Tap Add to start a layer at the playhead.',
                      style: TextStyle(color: pikoMuted),
                    ),
                  ),
                )
              else ...[
                const SizedBox(height: sp8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _range(current),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete layer',
                      onPressed: () {
                        _e.removeAdjustment(current.id);
                        setState(() => _selected = null);
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    ),
                  ],
                ),
                ChipStrip(
                  children: [
                    for (final p in adjustmentPresets)
                      PickChip(
                        label: p.name,
                        selected: current.name == p.name,
                        onTap: () => _e.updateAdjustment(p.applyTo(current)),
                      ),
                  ],
                ),
                LabeledSlider(
                  label: 'Starts',
                  value: current.startMs.toDouble().clamp(
                    0,
                    (total - 100).toDouble(),
                  ),
                  min: 0,
                  max: (total - 100).toDouble().clamp(1, double.infinity),
                  display: formatTime(current.startMs, precise: true),
                  onChanged: (v) {
                    final s = v.round();
                    final len = current.durationMs;
                    _e.updateAdjustment(
                      current.copyWith(
                        startMs: s,
                        endMs: (s + len).clamp(
                          s + 100,
                          total > s + 100 ? total : s + 100,
                        ),
                      ),
                    );
                  },
                ),
                LabeledSlider(
                  label: 'Length',
                  value: current.durationMs.toDouble().clamp(
                    100,
                    (total - current.startMs).toDouble().clamp(
                      100,
                      double.infinity,
                    ),
                  ),
                  min: 100,
                  max: (total - current.startMs).toDouble().clamp(
                    101,
                    double.infinity,
                  ),
                  display:
                      '${(current.durationMs / 1000).toStringAsFixed(1)} s',
                  onChanged: (v) => _e.updateAdjustment(
                    current.copyWith(endMs: current.startMs + v.round()),
                  ),
                ),
                LabeledSlider(
                  label: 'Fade',
                  value: current.fadeMs.toDouble(),
                  min: 0,
                  max: 2000,
                  display: '${(current.fadeMs / 1000).toStringAsFixed(1)} s',
                  onChanged: (v) =>
                      _e.updateAdjustment(current.copyWith(fadeMs: v.round())),
                ),
                for (final (id, label, lo) in const [
                  ('color.exposure', 'Exposure', -2.0),
                  ('color.contrast', 'Contrast', -1.0),
                  ('color.saturation', 'Saturation', -1.0),
                  ('color.warmth', 'Warmth', -1.0),
                  ('vignette', 'Vignette', 0.0),
                ])
                  _keyedSlider(current, now, id, label, lo),
                if (!current.keys.isEmpty || _showKeys)
                  KeyframeEditor(
                    key: ValueKey('adj-keys-${current.id}'),
                    target: _keyTarget(current, now),
                    autoKey: _autoKey,
                    onSeek: (ms) => widget.onSeek?.call(current.startMs + ms),
                  )
                else if (widget.onSeek != null)
                  const Text(
                    'Tap ◆ next to a setting to animate it: move the playhead, change the value, and it eases between keys.',
                    style: TextStyle(fontSize: 12, color: pikoMuted),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Local time of the playhead in [a], kept inside the layer.
  int _local(AdjustmentLayer a, int now) =>
      (now - a.startMs).clamp(0, a.durationMs).toInt();

  Widget _keyedSlider(
    AdjustmentLayer a,
    int now,
    String id,
    String label,
    double lo,
  ) {
    final hi = id == 'color.exposure' ? 2.0 : 1.0;
    final at = _local(a, now);
    final v = a.valuesAt(a.startMs + at)[id]!;
    final keyed = a.keys.animated(id);
    final onKey = a.keys.indexAt(id, at) != null;
    return Row(
      children: [
        Expanded(
          child: LabeledSlider(
            key: ValueKey('adj-$id'),
            label: label,
            value: v.clamp(lo, hi).toDouble(),
            min: lo,
            max: hi,
            display: id == 'color.exposure'
                ? v.toStringAsFixed(2)
                : '${(v * 100).round()}',
            onChanged: (x) => _e.updateAdjustment(
              keyed
                  ? a.copyWith(keys: a.keys.withKey(id, at, x), name: '')
                  : a.withValue(id, x).copyWith(name: ''),
            ),
          ),
        ),
        if (widget.onSeek != null)
          IconButton(
            key: ValueKey('adj-key-$id'),
            tooltip: onKey ? 'Remove keyframe' : 'Add keyframe here',
            onPressed: () {
              final keys = onKey
                  ? a.keys.withTrack(id, [
                      for (final k in a.keys.keys(id))
                        if ((k.ms - at).abs() > 1) k,
                    ])
                  : a.keys.withKey(id, at, v);
              setState(() => _showKeys = true);
              _e.updateAdjustment(a.copyWith(keys: keys));
            },
            icon: Icon(
              onKey ? Icons.diamond_rounded : Icons.diamond_outlined,
              size: 20,
              color: keyed ? pikoLime : pikoMuted,
            ),
          ),
      ],
    );
  }

  KeyTarget _keyTarget(AdjustmentLayer a, int now) {
    final rest = {
      'color.exposure': a.exposure,
      'color.contrast': a.contrast,
      'color.saturation': a.saturation,
      'color.warmth': a.warmth,
      'vignette': a.vignette,
    };
    return KeyTarget(
      anim: a.keys,
      props: [
        for (final p in adjustAnimProps)
          AnimProp(p.id, p.label, p.min, p.max, rest[p.id]!, p.unit),
      ],
      inMs: 0,
      outMs: a.durationMs,
      nowMs: _local(a, now),
      base: (p) => rest[p.id] ?? p.neutral,
      onChanged: (k) => _e.updateAdjustment(a.copyWith(keys: k)),
      writeRest: (p, v) {
        _e.updateAdjustment(a.withValue(p.id, v).copyWith(name: ''));
        return true;
      },
      kind: 'adjustment',
    );
  }
}
