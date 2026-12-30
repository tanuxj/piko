import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../application/auto_captions.dart';
import '../application/editor_controller.dart';
import '../domain/project.dart';
import '../media/native_media.dart';
import 'kit.dart';
import 'theme.dart';

/// What the sheet needs from the phone. A narrow seam so tests can run it without a device.
abstract class SpeechEngine {
  Future<List<SpeechModelInfo>> models();
  Future<void> download(String id, void Function(double) onProgress);
  Future<SpeechResult> transcribe(
    String languageId,
    String path,
    int startMs,
    int endMs,
    void Function(double) onProgress,
  );
  Future<void> cancel();
}

class NativeSpeechEngine implements SpeechEngine {
  NativeSpeechEngine(this.media);
  final NativeMedia media;
  @override
  Future<List<SpeechModelInfo>> models() => media.speechModels();
  @override
  Future<void> download(String id, void Function(double) onProgress) =>
      media.downloadSpeechModel(id, onProgress: onProgress);
  @override
  Future<SpeechResult> transcribe(
    String languageId,
    String path,
    int startMs,
    int endMs,
    void Function(double) onProgress,
  ) => media.transcribe(
    path,
    startMs,
    endMs,
    languageId: languageId,
    onProgress: onProgress,
  );
  @override
  Future<void> cancel() => media.cancelSpeech();
}

/// Auto captions: pick a language and the sound to listen to, and Piko writes the words as captions.
/// Recognition runs on the phone; a language pack is downloaded once.
class AutoCaptionsSheet extends StatefulWidget {
  const AutoCaptionsSheet({
    super.key,
    required this.editor,
    required this.engine,
  });
  final EditorController editor;
  final SpeechEngine engine;
  @override
  State<AutoCaptionsSheet> createState() => _AutoCaptionsSheetState();
}

class _AutoCaptionsSheetState extends State<AutoCaptionsSheet> {
  List<SpeechModelInfo>? _models;
  String _language = 'en-us';
  final _sources = <CaptionSource>{};
  bool _fillers = true;
  bool _replace = true;
  double? _download;
  double? _progress;
  bool _cancelling = false;
  String? _error;

  PikoProject get _project => widget.editor.project;

  @override
  void initState() {
    super.initState();
    for (final s in CaptionSource.values) {
      if (captionJobs(_project, {s}).isNotEmpty &&
          (s != CaptionSource.audio || _sources.isEmpty)) {
        _sources.add(s);
      }
    }
    _replace = _project.captions.isEmpty ? true : _replace;
    _load();
  }

  Future<void> _load() async {
    try {
      final models = await widget.engine.models();
      if (!mounted) return;
      setState(() {
        _models = models;
        final installed = models.where((m) => m.installed);
        if (installed.isNotEmpty && !installed.any((m) => m.id == _language)) {
          _language = installed.first.id;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = _plain(error));
    }
  }

  SpeechModelInfo? get _model =>
      _models?.where((m) => m.id == _language).firstOrNull;

  String _plain(Object e) => e is PlatformException
      ? (e.message ?? 'Something went wrong.')
      : e.toString().replaceFirst('Exception: ', '');

  Future<void> _downloadPack() async {
    final model = _model;
    if (model == null) return;
    setState(() {
      _download = 0;
      _error = null;
      _cancelling = false;
    });
    try {
      await widget.engine.download(model.id, (p) {
        if (mounted) setState(() => _download = p);
      });
      await _load();
    } on SpeechCancelled {
      // The user stopped it.
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'Could not download the language pack: ${_plain(error)} It needs an internet connection once.',
        );
      }
    } finally {
      if (mounted) setState(() => _download = null);
    }
  }

  Future<void> _generate() async {
    final jobs = captionJobs(_project, _sources);
    if (jobs.isEmpty) {
      setState(() => _error = 'Pick some sound to listen to first.');
      return;
    }
    setState(() {
      _progress = 0;
      _error = null;
      _cancelling = false;
    });
    try {
      final lines = await generateCaptionLines(
        jobs,
        language: _language,
        removeFillers: _fillers,
        cancelled: () => _cancelling,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        transcribe: (path, start, end, onProgress) =>
            widget.engine.transcribe(_language, path, start, end, onProgress),
      );
      if (!mounted) return;
      if (lines.isEmpty) {
        setState(
          () => _error = 'No speech was found. Check the language, or that the clip has voices in it.',
        );
        return;
      }
      final added = widget.editor.addGeneratedCaptions(
        lines,
        replace: _replace,
      );
      Navigator.pop(context);
      showMessage(
        context,
        added > 0
            ? 'Added $added captions. Tap one to fix a word or its timing.'
            : 'The captions fit nowhere: the gaps were already covered.',
      );
    } on CaptionRunCancelled {
      // Cancelled between clips.
    } on SpeechCancelled {
      // Cancelled mid-clip.
    } catch (error) {
      if (mounted) setState(() => _error = _plain(error));
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  Future<void> _cancel() async {
    _cancelling = true;
    await widget.engine.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    final busy = _progress != null || _download != null;
    return PopScope(
      canPop: !busy,
      child: SafeArea(
        top: false,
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
                      'Auto captions',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Text(
                'Listens to your video and writes the words as captions. It runs on this phone, so nothing is uploaded.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
              const SizedBox(height: sp16),
              const Text(
                'Language',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: sp8),
              if (_models == null && _error == null)
                const Padding(
                  padding: EdgeInsets.all(sp8),
                  child: LinearProgressIndicator(),
                )
              else if (_models != null)
                ChipStrip(
                  children: [
                    for (final m in _models!)
                      PickChip(
                        label: m.label,
                        selected: m.id == _language,
                        icon: m.installed ? Icons.check_circle_outline : null,
                        onTap: busy
                            ? null
                            : () => setState(() => _language = m.id),
                      ),
                  ],
                ),
              if (model != null && !model.installed) ...[
                const SizedBox(height: sp8),
                Text(
                  '${model.label} needs a ${model.sizeLabel} language pack. It downloads once and then works offline.',
                  style: const TextStyle(color: pikoMuted, fontSize: 12),
                ),
                const SizedBox(height: sp8),
                if (_download != null) ...[
                  LinearProgressIndicator(value: _download),
                  const SizedBox(height: sp8),
                  Row(
                    children: [
                      Text('Downloading ${(_download! * 100).round()}%'),
                      const Spacer(),
                      TextButton(
                        onPressed: _cancel,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ] else
                  FilledButton.icon(
                    key: const Key('speech-download'),
                    onPressed: _downloadPack,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text('Download ${model.label} (${model.sizeLabel})'),
                  ),
              ],
              const SizedBox(height: sp16),
              const Text(
                'Listen to',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: sp8),
              Wrap(
                spacing: sp8,
                runSpacing: sp4,
                children: [
                  for (final s in CaptionSource.values)
                    FilterChip(
                      label: Text(
                        '${s.label} (${captionJobs(_project, {s}).length})',
                      ),
                      selected: _sources.contains(s),
                      onSelected: busy || captionJobs(_project, {s}).isEmpty
                          ? null
                          : (v) => setState(
                              () => v ? _sources.add(s) : _sources.remove(s),
                            ),
                    ),
                ],
              ),
              SwitchListTile(
                key: const Key('speech-fillers'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Remove filler words'),
                subtitle: const Text(
                  'Leaves out "um", "uh" and similar (English).',
                ),
                value: _fillers,
                onChanged: busy ? null : (v) => setState(() => _fillers = v),
              ),
              if (!_project.captions.isEmpty)
                SwitchListTile(
                  key: const Key('speech-replace'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Replace my current captions'),
                  subtitle: Text(
                    _replace
                        ? '${_project.captions.captions.length} captions will be swapped for the new ones.'
                        : 'New lines only fill the gaps between your captions.',
                  ),
                  value: _replace,
                  onChanged: busy ? null : (v) => setState(() => _replace = v),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: sp8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: sp16),
              if (_progress != null) ...[
                LinearProgressIndicator(
                  value: _progress == 0 ? null : _progress,
                ),
                const SizedBox(height: sp8),
                Row(
                  children: [
                    Text(
                      'Listening… ${(_progress! * 100).round()}%',
                      key: const Key('speech-progress'),
                    ),
                    const Spacer(),
                    TextButton(onPressed: _cancel, child: const Text('Cancel')),
                  ],
                ),
              ] else
                FilledButton.icon(
                  key: const Key('speech-generate'),
                  onPressed: busy || model == null || !model.installed
                      ? null
                      : _generate,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text('Generate captions'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
