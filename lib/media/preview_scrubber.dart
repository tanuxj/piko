import 'dart:async';

/// Limit drag traffic; ending a gesture cancels its last delayed request.
class PreviewScrubber {
  PreviewScrubber(
    this.onSeek, {
    this.interval = const Duration(milliseconds: 80),
  });
  final void Function(int) onSeek;
  final Duration interval;
  Timer? _timer;
  int? _latest;
  void request(int positionMs) {
    _latest = positionMs;
    _timer ??= Timer(interval, () {
      _timer = null;
      final value = _latest;
      _latest = null;
      if (value != null) onSeek(value);
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _latest = null;
  }
}
