import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

class SpeedSheet extends StatefulWidget {
  const SpeedSheet({super.key, required this.project, required this.clip});
  final PikoProject project;
  final TimelineClip clip;
  @override
  State<SpeedSheet> createState() => _SpeedSheetState();
}

class _SpeedSheetState extends State<SpeedSheet> {
  late ClipSpeed _draft = widget.clip.speed;
  String _duration(int ms) => '${(ms / 1000).toStringAsFixed(2)} s';

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip.copyWith(speed: _draft);
    final project = widget.project.copyWith(
      clips: [
        for (final current in widget.project.clips)
          current.id == clip.id ? clip : current,
      ],
    );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .87,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Clip speed',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel speed changes',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Slow a moment down or move through it faster.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final speed in ClipSpeed.values)
                    ChoiceChip(
                      label: Text(speed.label),
                      selected: speed == _draft,
                      onSelected: (_) => setState(() => _draft = speed),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Clip: ${_duration(widget.clip.durationMs)} → ${_duration(clip.durationMs)}',
                style: const TextStyle(color: pikoLime, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Text(
                'Video length: ${_duration(project.durationMs)}',
                style: const TextStyle(color: pikoMuted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              const Text(
                'Original sound follows the new speed while keeping its pitch. Slow motion uses the frames in your footage.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              const Text(
                'Later video clips move with this change. Titles and motion follow their footage. Music and voice keep their start positions and stop with the video; short dissolves fit the available clip length.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _draft = ClipSpeed.normal),
                  child: const Text('Reset to 1×'),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => Navigator.pop(context, _draft),
                child: const Text('Apply speed'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
