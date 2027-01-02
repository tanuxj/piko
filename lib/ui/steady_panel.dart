import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'kit.dart';
import 'theme.dart';

/// Stabilize: one tap measures how the camera shakes (on the phone), then choose how steady.
class SteadyPanel extends StatelessWidget {
  const SteadyPanel({
    super.key,
    required this.steady,
    required this.progress,
    required this.stale,
    required this.onStart,
    required this.onCancel,
    required this.onChanged,
  });
  final ClipSteady? steady;

  /// 0..1 while the shake is being measured, otherwise null.
  final double? progress;

  /// The clip now uses footage outside the part that was measured.
  final bool stale;

  /// Measures the shake (again).
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final ValueChanged<ClipSteady?> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = steady;
    final p = progress;
    if (p != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Measuring the shake… ${(p * 100).round()}%',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: sp8),
          LinearProgressIndicator(value: p, color: pikoLime),
          const SizedBox(height: sp8),
          const Text(
            'This runs on your phone and takes about as long as the clip plays. Keep Piko open.',
            style: TextStyle(color: pikoMuted, fontSize: 12),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const ValueKey('steady-cancel'),
              onPressed: onCancel,
              child: const Text('Cancel'),
            ),
          ),
        ],
      );
    }
    if (s == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            key: const ValueKey('steady-start'),
            onPressed: onStart,
            icon: const Icon(Icons.video_stable_rounded),
            label: const Text('Stabilize'),
          ),
          const SizedBox(height: sp8),
          const Text(
            'Smooths out shaky hand-held footage. Piko measures how the camera moves, then steadies each frame and zooms in a little so the edges stay hidden.',
            style: TextStyle(color: pikoMuted, fontSize: 12),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stale)
          Container(
            margin: const EdgeInsets.only(bottom: sp8),
            padding: const EdgeInsets.all(sp8),
            decoration: BoxDecoration(
              color: pikoSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pikoBorder),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'The clip now uses footage that was not measured.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(
                  key: const ValueKey('steady-update'),
                  onPressed: onStart,
                  child: const Text('Update'),
                ),
              ],
            ),
          ),
        const Text(
          'How steady',
          style: TextStyle(color: pikoMuted, fontSize: 12),
        ),
        ChipStrip(
          children: [
            for (final l in SteadyLevel.values)
              PickChip(
                key: ValueKey('steady-${l.name}'),
                label: l.label,
                selected: s.level == l,
                onTap: () => onChanged(s.copyWith(level: l)),
              ),
          ],
        ),
        const SizedBox(height: sp4),
        Text(
          '${s.level.hint} Zooms in ${((s.zoom - 1) * 100).round()}% to hide the moving edges.',
          key: const ValueKey('steady-note'),
          style: const TextStyle(color: pikoFaint, fontSize: 12),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('steady-off'),
            onPressed: () => onChanged(null),
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('Turn off'),
          ),
        ),
      ],
    );
  }
}
