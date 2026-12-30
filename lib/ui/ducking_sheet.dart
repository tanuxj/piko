import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

class DuckingSheet extends StatefulWidget {
  const DuckingSheet({super.key, required this.project});
  final PikoProject project;

  @override
  State<DuckingSheet> createState() => _DuckingSheetState();
}

class _DuckingSheetState extends State<DuckingSheet> {
  late AudioDucking _draft = widget.project.ducking;

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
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
                      'Voice balance',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel voice balance',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Lower music during voice',
                  style: TextStyle(fontSize: 16),
                ),
                subtitle: const Text(
                  'Make room for your voice, then bring the music back smoothly.',
                  style: TextStyle(color: pikoMuted, fontSize: 12),
                ),
                value: _draft.enabled,
                onChanged: (value) =>
                    setState(() => _draft = _draft.copyWith(enabled: value)),
              ),
              const SizedBox(height: 16),
              const Text(
                'How much should the music drop?',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final strength in DuckingStrength.values)
                    ChoiceChip(
                      label: Text(strength.label),
                      selected: _draft.strength == strength,
                      onSelected: _draft.enabled
                          ? (_) => setState(
                              () =>
                                  _draft = _draft.copyWith(strength: strength),
                            )
                          : null,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _draft.enabled
                    ? '${_draft.strength.reductionDb} dB lower while voice clips play.'
                    : 'Off. Your music keeps its existing volume and fades.',
                style: const TextStyle(color: pikoLime, fontSize: 12),
              ),
              const SizedBox(height: 16),
              const Text(
                'Follows voice clips, including pauses within a take. Muted takes are skipped. Music stays low between nearby takes; original video sound is unchanged.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
              if (project.audioClips.isEmpty ||
                  !project.voiceClips.any(
                    (c) =>
                        c.volume > 0 &&
                        c.audibleDurationMs(project.durationMs) > 0,
                  )) ...[
                const SizedBox(height: 12),
                Text(
                  project.audioClips.isEmpty
                      ? 'Add music to hear voice balance.'
                      : 'Record or import a voice clip in the video to hear voice balance.',
                  style: const TextStyle(color: pikoMuted, fontSize: 12),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.pop(context, _draft),
                child: const Text('Apply voice balance'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
