import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/project.dart';

class WaveformData {
  WaveformData({
    required this.durationUs,
    required this.binUs,
    required List<double> peaks,
  }) : peaks = Float32List.fromList(peaks).asUnmodifiableView() {
    if (durationUs <= 0 ||
        binUs <= 0 ||
        peaks.isEmpty ||
        peaks.length > 60000 ||
        (durationUs - 1) ~/ binUs + 1 != peaks.length ||
        peaks.any((v) => !v.isFinite || v < 0 || v > 1)) {
      throw const FormatException('Invalid waveform data.');
    }
    maximum = this.peaks.fold(0.0, max);
  }
  final int durationUs, binUs;
  final Float32List peaks;
  late final double maximum;
  factory WaveformData.fromMap(Map<String, dynamic> json) => WaveformData(
    durationUs: json['durationUs'] as int,
    binUs: json['binUs'] as int,
    peaks: (json['peaks'] as List).map((v) => (v as num).toDouble()).toList(),
  );
  double peakBetween(int startUs, int endUs) {
    if (endUs <= startUs || endUs <= 0 || startUs >= durationUs) return 0;
    final first = (max(0, startUs) ~/ binUs).clamp(0, peaks.length - 1);
    final last = ((min(durationUs, endUs) - 1) ~/ binUs).clamp(
      first,
      peaks.length - 1,
    );
    var peak = 0.0;
    for (var i = first; i <= last; i++) {
      peak = max(peak, peaks[i]);
    }
    return peak;
  }
}

class WaveformEntry {
  const WaveformEntry({this.data, this.unavailable = false});
  final WaveformData? data;
  final bool unavailable;
}

/// Sequential source requests, outside build; view events never re-decode a clip.
class WaveformStore extends ChangeNotifier {
  WaveformStore(this.load, this.cancel);
  final Future<WaveformData> Function(MediaAsset) load;
  final Future<void> Function() cancel;
  final Map<String, WaveformEntry> _entries = {};
  final Map<String, String> _identities = {};
  Map<String, MediaAsset> _wanted = {};
  Map<String, WaveformEntry> get entries => Map.unmodifiable(_entries);
  bool _enabled = false, _running = false, _disposed = false;
  int _generation = 0;
  void synchronize(Iterable<MediaAsset> assets, {required bool enabled}) {
    _wanted = {for (final asset in assets) asset.id: asset};
    for (final asset in _wanted.values) {
      final key = '${asset.path}\n${asset.durationMs}';
      if (_identities[asset.id] != key) {
        _identities[asset.id] = key;
        _entries.remove(asset.id);
      }
    }
    if (_enabled != enabled) {
      _enabled = enabled;
      _generation++;
    }
    if (enabled) scheduleMicrotask(_pump);
  }

  void pause() {
    if (_enabled) {
      _enabled = false;
      _generation++;
    }
  }

  void retry() {
    _entries.removeWhere((_, entry) => entry.unavailable);
    if (_enabled) scheduleMicrotask(_pump);
  }

  Future<void> _pump() async {
    if (_running || !_enabled || _disposed) return;
    _running = true;
    try {
      while (_enabled && !_disposed) {
        final asset = _wanted.values
            .where((a) => !_entries.containsKey(a.id))
            .firstOrNull;
        if (asset == null) break;
        final revision = _generation, key = _identities[asset.id];
        _entries[asset.id] = const WaveformEntry();
        notifyListeners();
        try {
          final data = await load(asset);
          if (!_disposed &&
              revision == _generation &&
              key == _identities[asset.id]) {
            _entries[asset.id] = WaveformEntry(data: data);
          } else if (!_disposed) {
            _entries.remove(asset.id);
          }
        } catch (error) {
          if (!_disposed) {
            if (revision != _generation ||
                error is PlatformException &&
                    error.code == 'WAVEFORM_CANCELLED') {
              _entries.remove(asset.id);
            } else {
              _entries[asset.id] = const WaveformEntry(unavailable: true);
            }
          }
        }
        if (!_disposed) notifyListeners();
      }
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _enabled = false;
    _generation++;
    unawaited(cancel().catchError((Object _) {}));
    super.dispose();
  }
}
