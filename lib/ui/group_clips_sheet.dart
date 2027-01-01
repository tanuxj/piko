import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Picks how many clips (from the selected one on) go into a group, and
/// returns that count (null = closed).
class GroupClipsSheet extends StatefulWidget {
  const GroupClipsSheet({
    super.key,
    required this.most,
    required this.durationMsFor,
  });

  /// Clips available from the selected one (2 or more).
  final int most;

  /// Timeline length of a group of n clips.
  final int Function(int n) durationMsFor;

  @override
  State<GroupClipsSheet> createState() => _GroupClipsSheetState();
}

class _GroupClipsSheetState extends State<GroupClipsSheet> {
  late int _count = widget.most < 3 ? widget.most : 2;

  String _time(int ms) {
    final s = ms / 1000;
    return s < 60
        ? '${s.toStringAsFixed(1)} s'
        : '${s ~/ 60}:${(s % 60).floor().toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(sp20, 0, sp20, sp20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Group clips', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: sp8),
          const Text(
            'The selected clip and the ones after it become one clip, with their effects, speed, text and transitions. Cut it, speed it up or add effects to the whole group. Break apart brings the clips back (changes made to the group itself are dropped then).',
            style: pikoCaption,
          ),
          const SizedBox(height: sp16),
          Row(
            children: [
              IconButton.outlined(
                key: const ValueKey('group-less'),
                tooltip: 'One clip fewer',
                onPressed: _count > 2 ? () => setState(() => _count--) : null,
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                child: Text(
                  '$_count clips · ${_time(widget.durationMsFor(_count))}',
                  key: const ValueKey('group-count'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton.outlined(
                key: const ValueKey('group-more'),
                tooltip: 'One clip more',
                onPressed: _count < widget.most
                    ? () => setState(() => _count++)
                    : null,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          const SizedBox(height: sp16),
          FilledButton.icon(
            key: const ValueKey('group-apply'),
            onPressed: () => Navigator.pop(context, _count),
            icon: const Icon(Icons.library_add_rounded),
            label: Text('Group $_count clips'),
          ),
          const SizedBox(height: sp8),
          const Text(
            'The group is rendered once, so this takes about as long as exporting that part.',
            style: pikoCaption,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}
