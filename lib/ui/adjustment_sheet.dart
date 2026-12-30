import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/project.dart';
import 'kit.dart';
import 'theme.dart';

/// Adjustment layers: a look that sits over every clip for a stretch of the timeline.
/// The caller opens an editing transaction, so everything done here is one undo step.
class AdjustmentSheet extends StatefulWidget {
  const AdjustmentSheet({
    super.key,
    required this.editor,
    required this.playheadMs,
  });
  final EditorController editor;
  final int playheadMs;
  @override
  State<AdjustmentSheet> createState() => _AdjustmentSheetState();
}

class _AdjustmentSheetState extends State<AdjustmentSheet> {
  String? _selected;

  EditorController get _e => widget.editor;

  String _range(AdjustmentLayer a) =>
      '${formatTime(a.startMs)}–${formatTime(a.endMs)}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _e,
      builder: (context, _) {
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
                LabeledSlider(
                  label: 'Exposure',
                  value: current.exposure,
                  min: -2,
                  max: 2,
                  display: current.exposure.toStringAsFixed(2),
                  onChanged: (v) => _e.updateAdjustment(
                    current.copyWith(exposure: v, name: ''),
                  ),
                ),
                LabeledSlider(
                  label: 'Contrast',
                  value: current.contrast,
                  min: -1,
                  max: 1,
                  display: '${(current.contrast * 100).round()}',
                  onChanged: (v) => _e.updateAdjustment(
                    current.copyWith(contrast: v, name: ''),
                  ),
                ),
                LabeledSlider(
                  label: 'Saturation',
                  value: current.saturation,
                  min: -1,
                  max: 1,
                  display: '${(current.saturation * 100).round()}',
                  onChanged: (v) => _e.updateAdjustment(
                    current.copyWith(saturation: v, name: ''),
                  ),
                ),
                LabeledSlider(
                  label: 'Warmth',
                  value: current.warmth,
                  min: -1,
                  max: 1,
                  display: '${(current.warmth * 100).round()}',
                  onChanged: (v) => _e.updateAdjustment(
                    current.copyWith(warmth: v, name: ''),
                  ),
                ),
                LabeledSlider(
                  label: 'Vignette',
                  value: current.vignette,
                  min: 0,
                  max: 1,
                  display: '${(current.vignette * 100).round()}',
                  onChanged: (v) => _e.updateAdjustment(
                    current.copyWith(vignette: v, name: ''),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
