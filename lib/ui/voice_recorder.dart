import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../domain/project.dart';
import 'theme.dart';

/// Inline recorder shown in the editing workspace. The video keeps playing
/// while recording (use headphones so the mic does not pick it up).
class VoiceRecorderPanel extends StatefulWidget {
  const VoiceRecorderPanel({
    super.key,
    required this.remainingMs,
    required this.onResult,
    this.onRecordingChanged,
  });
  final int remainingMs;

  /// The finished take, or null when the user cancelled.
  final ValueChanged<String?> onResult;

  /// Lets the editor play the video while the mic is open.
  final ValueChanged<bool>? onRecordingChanged;
  @override
  State<VoiceRecorderPanel> createState() => _VoiceRecorderPanelState();
}

class _VoiceRecorderPanelState extends State<VoiceRecorderPanel>
    with WidgetsBindingObserver {
  final _recorder = AudioRecorder();
  final _clock = Stopwatch();
  Timer? _timer;
  bool _recording = false;
  bool _working = false;
  String? _path;
  String? _error;
  double _level = 0;
  StreamSubscription<Amplitude>? _levels;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _start() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      if (!await _recorder.hasPermission()) {
        throw StateError(
          'Microphone access is needed. Allow it in Android app settings, then try again.',
        );
      }
      final directory = await getTemporaryDirectory();
      _path = '${directory.path}/piko-voice-${newId()}.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 48000,
          numChannels: 1,
          bitRate: 128000,
        ),
        path: _path!,
      );
      _clock
        ..reset()
        ..start();
      _recording = true;
      widget.onRecordingChanged?.call(true);
      _levels = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 100))
          .listen((a) {
            // dBFS (-60..0) to 0..1
            final v = ((a.current + 60) / 60).clamp(0.0, 1.0);
            if (mounted) setState(() => _level = v);
          });
      _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!mounted) return;
        if (_clock.elapsedMilliseconds >= widget.remainingMs) {
          unawaited(_stop());
        } else {
          setState(() {});
        }
      });
    } catch (error) {
      try {
        await _recorder.cancel();
      } catch (_) {}
      _path = null;
      _error = '$error';
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _stop() async {
    if (!_recording || _working) return;
    setState(() => _working = true);
    _timer?.cancel();
    _clock.stop();
    await _levels?.cancel();
    _levels = null;
    _level = 0;
    try {
      final stoppedPath = await _recorder.stop();
      _path = stoppedPath ?? _path;
      if (_path == null || !await File(_path!).exists()) {
        throw StateError(
          'No recording was produced. Please discard this take and retry.',
        );
      }
    } catch (error) {
      _error = '$error';
      _path = null;
    } finally {
      _recording = false;
      widget.onRecordingChanged?.call(false);
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _discard() async {
    setState(() => _working = true);
    _timer?.cancel();
    try {
      await _recorder.cancel();
      if (_path != null && await File(_path!).exists()) {
        await File(_path!).delete();
      }
      if (_recording) widget.onRecordingChanged?.call(false);
      _recording = false;
      widget.onResult(null);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _working = false;
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _recording) unawaited(_stop());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _clock.stop();
    unawaited(_levels?.cancel());
    unawaited(_recorder.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _recording
        ? 'Recording'
        : _path == null
        ? 'Ready to record'
        : 'Take ready';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              _recording
                  ? Icons.fiber_manual_record_rounded
                  : Icons.mic_none_rounded,
              size: 20,
              color: _recording ? pikoDanger : pikoMuted,
            ),
            const SizedBox(width: 8),
            Text(
              status,
              style: const TextStyle(fontSize: 13, color: pikoMuted),
            ),
            const Spacer(),
            Text(
              formatTime(_clock.elapsedMilliseconds, precise: true),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Semantics(
          label: 'Microphone level',
          value: '${(_level * 100).round()} percent',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: _recording ? _level : 0,
              minHeight: 6,
              color: _level > .9 ? pikoDanger : pikoLime,
              backgroundColor: pikoSurface,
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.amber, fontSize: 12),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_working)
              const SizedBox(
                height: 44,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_recording)
              FilledButton.icon(
                onPressed: _stop,
                style: FilledButton.styleFrom(
                  backgroundColor: pikoDanger,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Stop'),
              )
            else if (_path == null)
              FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.mic_rounded),
                label: const Text('Record'),
              )
            else
              FilledButton.icon(
                onPressed: () => widget.onResult(_path),
                icon: const Icon(Icons.check_rounded),
                label: const Text('Use this take'),
              ),
            OutlinedButton(
              onPressed: _working ? null : _discard,
              child: Text(_path == null && !_recording ? 'Cancel' : 'Discard'),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'The video plays while you record. Use headphones. Recording stops at the end of the video or if you leave the app.',
            style: TextStyle(color: pikoMuted, fontSize: 11),
          ),
        ),
      ],
    );
  }
}
