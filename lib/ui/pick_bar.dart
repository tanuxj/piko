import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'kit.dart';
import 'studio_components.dart';
import 'theme.dart';

/// The dock while several main-track clips are being picked: how many are picked and what can be done
/// to all of them at once. Each action is one undo step.
class PickBar extends StatelessWidget {
  const PickBar({
    super.key,
    required this.count,
    required this.total,
    required this.allMuted,
    required this.canGroup,
    required this.enabled,
    required this.onAll,
    required this.onDone,
    required this.onDelete,
    required this.onDuplicate,
    required this.onMove,
    required this.onMute,
    required this.onSpeed,
    required this.onMatchLook,
    required this.onGroup,
  });

  /// Clips picked, and clips on the main track.
  final int count, total;

  /// True when every picked video is already muted (the button then unmutes).
  final bool allMuted;

  /// True when the picked clips sit next to each other with no gaps, so they can become one group.
  final bool canGroup;
  final bool enabled;
  final VoidCallback onAll, onDone, onDelete, onDuplicate, onMute, onSpeed;

  /// Moves the picked clips together to the cut nearest the playhead.
  final VoidCallback onMove;
  final VoidCallback onMatchLook, onGroup;

  @override
  Widget build(BuildContext context) {
    final any = enabled && count > 0;
    final items = [
      DockButton(
        key: const ValueKey('pick-duplicate'),
        icon: Icons.copy_rounded,
        label: 'Duplicate',
        onTap: any ? onDuplicate : null,
      ),
      DockButton(
        key: const ValueKey('pick-move'),
        icon: Icons.low_priority_rounded,
        label: 'Move here',
        onTap: any && count < total ? onMove : null,
      ),
      DockButton(
        key: const ValueKey('pick-speed'),
        icon: Icons.speed_rounded,
        label: 'Speed',
        onTap: any ? onSpeed : null,
      ),
      DockButton(
        key: const ValueKey('pick-mute'),
        icon: allMuted ? Icons.volume_up_rounded : Icons.volume_off_rounded,
        label: allMuted ? 'Unmute' : 'Mute',
        onTap: any ? onMute : null,
      ),
      DockButton(
        key: const ValueKey('pick-look'),
        icon: Icons.palette_outlined,
        label: 'Match look',
        onTap: enabled && count > 1 ? onMatchLook : null,
      ),
      DockButton(
        key: const ValueKey('pick-group'),
        icon: Icons.library_add_rounded,
        label: 'Group',
        onTap: enabled && canGroup ? onGroup : null,
      ),
      DockButton(
        key: const ValueKey('pick-delete'),
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        danger: true,
        onTap: any ? onDelete : null,
      ),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: pikoPanel,
        border: Border(top: BorderSide(color: pikoBorder)),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    count == 0
                        ? 'Tap clips to pick them'
                        : '$count of $total picked · tap to add or remove',
                    key: const ValueKey('pick-count'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: pikoCaption,
                  ),
                ),
                TextButton(
                  key: const ValueKey('pick-all'),
                  onPressed: enabled && count < total ? onAll : null,
                  child: const Text('All'),
                ),
                PikoIconButton(
                  key: const ValueKey('pick-done'),
                  label: 'Stop picking',
                  icon: Icons.close_rounded,
                  onPressed: onDone,
                ),
              ],
            ),
          ),
          SizedBox(
            height: 88,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 2),
              itemBuilder: (_, i) => items[i],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for one speed for several clips.
Future<ClipSpeed?> showPickSpeed(BuildContext context, {int photos = 0}) =>
    showModalBottomSheet<ClipSpeed>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Speed for the picked clips',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: pikoText,
              ),
            ),
            const SizedBox(height: sp8),
            Text(
              photos == 0 ? 'Any speed curve on them is replaced.' : 'Any speed curve on them is replaced. Photos keep their length.',
              style: pikoCaption,
            ),
            const SizedBox(height: sp12),
            Row(
              children: [
                for (final s in ClipSpeed.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: sp4),
                      child: PickChip(
                        key: ValueKey('pick-speed-${s.name}'),
                        label: s.label,
                        selected: false,
                        onTap: () => Navigator.pop(context, s),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
