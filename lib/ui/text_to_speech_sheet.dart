import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart';

import '../media/native_media.dart';
import 'kit.dart';
import 'theme.dart';

/// What the sheet needs from the phone's speech engine. A narrow seam so tests run without a device.
abstract class VoiceEngine {
  Future<List<TtsVoice>> voices();
  Future<void> speak(String text, {String? voice, double rate, double pitch});
  Future<void> stop();
}

class NativeVoiceEngine implements VoiceEngine {
  NativeVoiceEngine(this.media);
  final NativeMedia media;
  @override
  Future<List<TtsVoice>> voices() => media.ttsVoices();
  @override
  Future<void> speak(
    String text, {
    String? voice,
    double rate = 1,
    double pitch = 1,
  }) => media.ttsSpeak(text, voice: voice, rate: rate, pitch: pitch);
  @override
  Future<void> stop() => media.ttsStop();
}

/// What the person asked for; the editor makes the audio and places it.
class VoiceRequest {
  const VoiceRequest({
    required this.text,
    required this.voice,
    required this.rate,
    required this.pitch,
  });
  final String text;
  final String? voice;
  final double rate, pitch;
}

const maxVoiceText = 3000;

/// Type or paste a script, pick one of the phone's voices, hear it, and add it as a voiceover.
class TextToSpeechSheet extends StatefulWidget {
  const TextToSpeechSheet({super.key, required this.engine, this.initialText});
  final VoiceEngine engine;
  final String? initialText;

  @override
  State<TextToSpeechSheet> createState() => _TextToSpeechSheetState();
}

String _reason(Object e) =>
    e is PlatformException ? (e.message ?? e.code) : e.toString();

class _TextToSpeechSheetState extends State<TextToSpeechSheet> {
  late final _text = TextEditingController(text: widget.initialText ?? '');
  List<TtsVoice>? _voices;
  String? _error;
  String? _voice;
  double _rate = 1, _pitch = 1;
  var _speaking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    widget.engine.stop();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await widget.engine.voices();
      if (!mounted) return;
      setState(() {
        _voices = list;
        _voice = list.isEmpty ? null : list.first.name;
        if (list.isEmpty) {
          _error = 'This phone has no voices installed. Install a text-to-speech engine in Android settings.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = _reason(e));
    }
  }

  bool get _valid {
    final t = _text.text.trim();
    return t.isNotEmpty && t.length <= maxVoiceText && _voice != null;
  }

  Future<void> _preview() async {
    if (_speaking) {
      await widget.engine.stop();
      return;
    }
    final text = _text.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _speaking = true;
      _error = null;
    });
    try {
      // A preview is short: the first few sentences are enough to judge a voice.
      final sample = text.length > 400 ? text.substring(0, 400) : text;
      await widget.engine.speak(
        sample,
        voice: _voice,
        rate: _rate,
        pitch: _pitch,
      );
    } catch (e) {
      if (mounted) setState(() => _error = _reason(e));
    } finally {
      if (mounted) setState(() => _speaking = false);
    }
  }

  void _add() {
    widget.engine.stop();
    Navigator.of(context).pop(
      VoiceRequest(
        text: _text.text.trim(),
        voice: _voice,
        rate: _rate,
        pitch: _pitch,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final voices = _voices;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        sp16,
        0,
        sp16,
        MediaQuery.of(context).viewInsets.bottom + sp16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Text to speech',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Write what the voice should say. It is spoken by the voices on your phone, '
              'without internet, and added as a voiceover at the playhead.',
              style: TextStyle(color: pikoMuted, fontSize: 13),
            ),
            const SizedBox(height: sp12),
            TextField(
              key: const ValueKey('tts-text'),
              controller: _text,
              minLines: 4,
              maxLines: 8,
              maxLength: maxVoiceText,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Type or paste your script…',
                border: OutlineInputBorder(),
              ),
            ),
            if (voices == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(sp16),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (voices != null && voices.isNotEmpty) ...[
              const SizedBox(height: sp8),
              DropdownButtonFormField<String>(
                key: const ValueKey('tts-voice'),
                initialValue: _voice,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Voice',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final v in voices)
                    DropdownMenuItem(
                      value: v.name,
                      child: Text(
                        '${v.label}${v.offline ? '' : ' (needs internet)'} · ${v.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _voice = v),
              ),
              LabeledSlider(
                label: 'Speed',
                value: _rate,
                min: .5,
                max: 2,
                display: '${_rate.toStringAsFixed(2)}x',
                onChanged: (v) => setState(() => _rate = v),
              ),
              LabeledSlider(
                label: 'Pitch',
                value: _pitch,
                min: .5,
                max: 2,
                display: '${_pitch.toStringAsFixed(2)}x',
                onChanged: (v) => setState(() => _pitch = v),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: sp8),
                child: Text(
                  _error!,
                  key: const ValueKey('tts-error'),
                  style: const TextStyle(color: pikoDanger, fontSize: 13),
                ),
              ),
            const SizedBox(height: sp12),
            Wrap(
              spacing: sp8,
              runSpacing: sp8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('tts-preview'),
                  onPressed: _valid || _speaking ? _preview : null,
                  icon: Icon(
                    _speaking ? Icons.stop_rounded : Icons.play_arrow_rounded,
                  ),
                  label: Text(_speaking ? 'Stop' : 'Listen'),
                ),
                FilledButton.icon(
                  key: const ValueKey('tts-add'),
                  onPressed: _valid ? _add : null,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add to timeline'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
