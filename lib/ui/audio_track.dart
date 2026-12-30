import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

class AudioTrackPanel extends StatelessWidget {
  const AudioTrackPanel({
    super.key,
    required this.project,
    required this.enabled,
    required this.onImport,
    required this.onEdit,
    required this.onRemove,
    required this.onSplit,
    required this.positionMs,
    this.voice = false,
    this.onRecord,
    this.onMixOriginal,
    this.onDucking,
  });

  final PikoProject project;
  final bool enabled;
  final VoidCallback onImport;
  final ValueChanged<AudioClip> onEdit, onRemove, onSplit;
  final int positionMs;
  final bool voice;
  final VoidCallback? onRecord, onMixOriginal;
  final VoidCallback? onDucking;

  @override
  Widget build(BuildContext context) {
    final clips = project.sounds(voice);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '${voice ? 'VOICE' : 'MUSIC'} · ${clips.length} clips',
                style: const TextStyle(
                  color: pikoMuted,
                  fontSize: 10,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (onMixOriginal != null)
                TextButton(
                  onPressed: enabled ? onMixOriginal : null,
                  child: const Text(
                    'Original sound',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              if (!voice && onDucking != null)
                TextButton.icon(
                  onPressed: enabled ? onDucking : null,
                  icon: const Icon(Icons.record_voice_over_rounded),
                  label: Text(
                    'Voice balance · ${project.ducking.enabled ? project.ducking.strength.label : 'Off'}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              if (voice)
                TextButton.icon(
                  onPressed: enabled ? onRecord : null,
                  icon: const Icon(Icons.mic_rounded),
                  label: const Text('Record voice'),
                ),
              TextButton.icon(
                onPressed: enabled ? onImport : null,
                icon: Icon(
                  voice ? Icons.audio_file_outlined : Icons.add_rounded,
                ),
                label: Text(voice ? 'Import voice' : 'Add music'),
              ),
            ],
          ),
          if (clips.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                voice ? 'Record or import a take at the playhead.' : 'Add music at the playhead. Existing clips stay in place.',
                style: const TextStyle(color: pikoMuted, fontSize: 11),
              ),
            ),
          for (var index = 0; index < clips.length; index++)
            Builder(
              builder: (context) {
                final audio = clips[index];
                final asset = project.soundAsset(audio);
                final audible = audio.audibleDurationMs(project.durationMs);
                final offset = positionMs - audio.startMs;
                return Container(
                  key: ValueKey(
                    'sound-row-${voice ? 'voice' : 'music'}-${audio.id}',
                  ),
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    color: pikoPanel,
                    border: Border.all(color: pikoBorder),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      leading: Icon(
                        audio.volume == 0
                            ? Icons.volume_off_rounded
                            : voice
                            ? Icons.mic_rounded
                            : Icons.music_note_rounded,
                        color: pikoLime,
                      ),
                      title: Text(
                        '${index + 1}. ${asset.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      subtitle: Text(
                        '${formatTime(audio.startMs, precise: true)} start · '
                        '${formatTime(audible, precise: true)} in video · '
                        '${(audio.volume * 100).round()}%${audible == 0 ? ' · Outside video' : ''}',
                        style: TextStyle(
                          color: audible == 0 ? Colors.amber : pikoMuted,
                          fontSize: 10,
                        ),
                      ),
                      onTap: enabled ? () => onEdit(audio) : null,
                      trailing: PopupMenuButton<String>(
                        enabled: enabled,
                        tooltip:
                            '${voice ? 'Voice' : 'Music'} clip ${index + 1} actions',
                        onSelected: (action) {
                          if (action == 'edit') onEdit(audio);
                          if (action == 'split') onSplit(audio);
                          if (action == 'remove') onRemove(audio);
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Trim and mix'),
                          ),
                          PopupMenuItem(
                            value: 'split',
                            enabled: offset >= 100 && offset <= audible - 100,
                            child: const Text('Split at playhead'),
                          ),
                          const PopupMenuItem(
                            value: 'remove',
                            child: Text('Remove clip'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
          Text(
            'Tap a clip to trim and mix. Overlapping clips play together.',
            style: const TextStyle(color: pikoMuted, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class AudioMixResult {
  const AudioMixResult(this.audio, this.originalVolume);
  final AudioClip? audio;
  final double originalVolume;
}

class AudioMixSheet extends StatefulWidget {
  const AudioMixSheet({
    super.key,
    required this.project,
    this.clip,
    this.originalOnly = false,
  });
  final PikoProject project;
  final AudioClip? clip;
  final bool originalOnly;
  @override
  State<AudioMixSheet> createState() => _AudioMixSheetState();
}

class _AudioMixSheetState extends State<AudioMixSheet> {
  late final _audio = widget.originalOnly
      ? null
      : widget.clip ?? widget.project.audio;
  late RangeValues _range = RangeValues(
    _audio?.sourceInMs.toDouble() ?? 0,
    _audio?.sourceOutMs.toDouble() ?? 1,
  );
  late int _startMs = _audio?.startMs ?? 0;
  late double _volume = _audio?.volume ?? .7;
  late int _fadeInMs = _audio?.fadeInMs ?? 0;
  late int _fadeOutMs = _audio?.fadeOutMs ?? 0;
  late double _originalVolume = widget.project.originalAudioVolume;

  AudioClip? get _draftAudio => _audio?.copyWith(
    sourceInMs: _range.start.round(),
    sourceOutMs: _range.end.round(),
    startMs: _startMs,
    volume: _volume,
    fadeInMs: _fadeInMs,
    fadeOutMs: _fadeOutMs,
    resetEnvelope:
        _range.start.round() != _audio.sourceInMs ||
        _range.end.round() != _audio.sourceOutMs ||
        _fadeInMs != _audio.fadeInMs ||
        _fadeOutMs != _audio.fadeOutMs,
  );

  String _fadeLabel(int ms) =>
      ms == 0 ? 'Off' : '${(ms / 1000).toStringAsFixed(1)} s';

  @override
  Widget build(BuildContext context) {
    final asset = _audio == null ? null : widget.project.soundAsset(_audio);
    final effective = _draftAudio?.effectiveFades(widget.project.durationMs);
    final fadeMax = min(
      AudioFadeTimes.maxDurationMs,
      max(
        _range.end.round() - _range.start.round(),
        max(_fadeInMs, _fadeOutMs),
      ),
    );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .87,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: const Text(
                      'Find your sound.',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.8,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel changes',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _volumeControl(
                'Original video sound',
                _originalVolume,
                (value) => setState(() => _originalVolume = value),
              ),
              if (asset != null) ...[
                const Divider(height: 28),
                Text(
                  asset.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: pikoLime, fontSize: 13),
                ),
                const SizedBox(height: 12),
                if (_draftAudio?.envelope != null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Fades continue across this split. Adjust fades or the source range to retime them for this clip.',
                      style: TextStyle(color: pikoMuted, fontSize: 11),
                    ),
                  ),
                _volumeControl(
                  'Added audio',
                  _volume,
                  (value) => setState(() => _volume = value),
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Fades'),
                  subtitle: Text(
                    'In: ${_fadeLabel(_fadeInMs)} · Out: ${_fadeLabel(_fadeOutMs)}',
                    style: const TextStyle(color: pikoMuted, fontSize: 11),
                  ),
                  initiallyExpanded: _fadeInMs > 0 || _fadeOutMs > 0,
                  children: [
                    const Text(
                      'Ease into the sound, then finish gently.',
                      style: TextStyle(color: pikoMuted, fontSize: 11),
                    ),
                    _fadeControl(
                      'Fade in',
                      _fadeInMs,
                      fadeMax,
                      (value) => setState(() => _fadeInMs = value),
                    ),
                    _fadeControl(
                      'Fade out',
                      _fadeOutMs,
                      fadeMax,
                      (value) => setState(() => _fadeOutMs = value),
                    ),
                    if (_draftAudio?.envelope == null &&
                        (effective!.fadeInMs != _fadeInMs ||
                            effective.fadeOutMs != _fadeOutMs))
                      Text(
                        'To fit the audio in this video: ${_fadeLabel(effective.fadeInMs)} in, ${_fadeLabel(effective.fadeOutMs)} out. Your chosen times are kept.',
                        style: const TextStyle(color: pikoMuted, fontSize: 11),
                      ),
                    TextButton(
                      onPressed: () => setState(() {
                        _fadeInMs = 0;
                        _fadeOutMs = 0;
                      }),
                      child: const Text('Reset fades'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'SOURCE  ${formatTime(_range.start.round(), precise: true)} → '
                  '${formatTime(_range.end.round(), precise: true)}',
                  style: const TextStyle(fontSize: 11),
                ),
                RangeSlider(
                  semanticFormatterCallback: (value) =>
                      formatTime(value.round(), precise: true),
                  values: _range,
                  max: asset.durationMs.toDouble(),
                  onChanged: (range) {
                    if (range.end - range.start >= min(100, asset.durationMs)) {
                      setState(() => _range = range);
                    }
                  },
                ),
                Text(
                  'START IN VIDEO  ${formatTime(_startMs, precise: true)}',
                  style: const TextStyle(fontSize: 11),
                ),
                Slider(
                  semanticFormatterCallback: (value) =>
                      formatTime(value.round(), precise: true),
                  value: _startMs.toDouble(),
                  max: max(
                    _startMs,
                    max(1, widget.project.durationMs - 100),
                  ).toDouble(),
                  onChanged: (value) =>
                      setState(() => _startMs = value.round()),
                ),
                const Text(
                  'Audio ends with the video. Your source file is preserved.',
                  style: TextStyle(color: pikoMuted, fontSize: 11),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(
                    context,
                    AudioMixResult(_draftAudio, _originalVolume),
                  ),
                  child: const Text('Apply sound mix'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fadeControl(
    String label,
    int value,
    int maxMs,
    ValueChanged<int> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 10),
      Text(
        '$label · ${_fadeLabel(value)}',
        style: const TextStyle(fontSize: 12),
      ),
      Semantics(
        label: label,
        child: Slider(
          key: ValueKey('audio-$label'),
          value: value.toDouble(),
          max: maxMs.toDouble(),
          divisions: max(1, (maxMs / 100).ceil()),
          semanticFormatterCallback: (value) =>
              '${(value / 1000).toStringAsFixed(1)} seconds',
          onChanged: (value) => onChanged(value.round()),
        ),
      ),
    ],
  );

  Widget _volumeControl(
    String label,
    double value,
    ValueChanged<double> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              '$label · ${(value * 100).round()}%',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          IconButton(
            tooltip: value == 0 ? 'Unmute $label' : 'Mute $label',
            onPressed: () => onChanged(value == 0 ? 1 : 0),
            icon: Icon(
              value == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              size: 20,
            ),
          ),
        ],
      ),
      Slider(
        value: value,
        divisions: 100,
        label: '${(value * 100).round()}%',
        semanticFormatterCallback: (value) =>
            '${(value * 100).round()} percent',
        onChanged: onChanged,
      ),
    ],
  );
}
