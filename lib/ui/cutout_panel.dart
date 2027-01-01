import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'kit.dart';
import 'theme.dart';

/// Colours offered behind a cut-out person.
const cutoutColors = [
  0xFF101014,
  0xFFFFFFFF,
  0xFF00B140,
  0xFF1E63FF,
  0xFFFFC83D,
  0xFFFF5A7A,
  0xFF8E5CFF,
  0xFFB8F24A,
];

/// Remove background: one tap finds the people (on the phone), then choose what shows behind them.
class CutoutPanel extends StatelessWidget {
  const CutoutPanel({
    super.key,
    required this.cutout,
    required this.progress,
    required this.stale,
    required this.onStart,
    required this.onCancel,
    required this.onChanged,
    this.onMain = true,
  });
  final ClipCutout? cutout;

  /// 0..1 while the people are being found, otherwise null.
  final double? progress;

  /// The clip now uses footage outside the part that was processed.
  final bool stale;

  /// Finds the people (again).
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final ValueChanged<ClipCutout?> onChanged;

  /// On the main track transparent means black; on a layer the clip below shows through.
  final bool onMain;

  @override
  Widget build(BuildContext context) {
    final c = cutout;
    final p = progress;
    if (p != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Finding people… ${(p * 100).round()}%',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: sp8),
          LinearProgressIndicator(value: p, color: pikoLime),
          const SizedBox(height: sp8),
          const Text(
            'This runs on your phone; nothing is uploaded. Keep Piko open.',
            style: TextStyle(color: pikoMuted, fontSize: 12),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const ValueKey('cutout-cancel'),
              onPressed: onCancel,
              child: const Text('Cancel'),
            ),
          ),
        ],
      );
    }
    if (c == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            key: const ValueKey('cutout-start'),
            onPressed: onStart,
            icon: const Icon(Icons.person_rounded),
            label: const Text('Remove background'),
          ),
          const SizedBox(height: sp8),
          const Text(
            'Keeps the people in this clip and removes everything behind them. It runs on your phone, so nothing is uploaded; it takes a moment per second of video.',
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
                    'The clip now uses footage that was not processed.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(
                  key: const ValueKey('cutout-update'),
                  onPressed: onStart,
                  child: const Text('Update'),
                ),
              ],
            ),
          ),
        const Text(
          'Behind the person',
          style: TextStyle(color: pikoMuted, fontSize: 12),
        ),
        ChipStrip(
          children: [
            for (final b in CutoutBackground.values)
              PickChip(
                key: ValueKey('cutout-bg-${b.name}'),
                label: b == CutoutBackground.none
                    ? (onMain ? 'Black' : 'See-through')
                    : b.label,
                selected: c.background == b,
                onTap: () => onChanged(c.copyWith(background: b)),
              ),
          ],
        ),
        if (c.background == CutoutBackground.color)
          Wrap(
            children: [
              for (final argb in cutoutColors)
                Swatch(
                  color: Color(argb),
                  label: '#${argb.toRadixString(16).substring(2)}',
                  selected: c.color == argb,
                  onTap: () => onChanged(c.copyWith(color: argb)),
                ),
            ],
          ),
        LabeledSlider(
          key: const ValueKey('cutout-feather'),
          label: 'Soft edge',
          labelWidth: 96,
          value: c.feather,
          min: 0,
          max: 1,
          display: '${(c.feather * 100).round()}%',
          onChanged: (v) => onChanged(c.copyWith(feather: v)),
        ),
        SwitchListTile(
          key: const ValueKey('cutout-invert'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Remove the person instead'),
          value: c.invert,
          onChanged: (v) => onChanged(c.copyWith(invert: v)),
        ),
        Row(
          children: [
            TextButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Find again'),
            ),
            const Spacer(),
            TextButton.icon(
              key: const ValueKey('cutout-off'),
              onPressed: () => onChanged(null),
              icon: const Icon(Icons.close_rounded, size: 18),
              label: const Text('Turn off'),
            ),
          ],
        ),
        if (onMain && c.background == CutoutBackground.none)
          const Text(
            'Tip: to put the person over another video, use Overlay (Add layer) and remove the background there.',
            style: TextStyle(color: pikoMuted, fontSize: 12),
          ),
      ],
    );
  }
}
