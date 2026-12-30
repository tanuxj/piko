import 'dart:typed_data';

/// One analysed preview frame from the native scope tap. Every plane is 0..255 density; row 0 is the top of the plot.
class ScopeData {
  const ScopeData({
    required this.seq,
    required this.hist,
    required this.wave,
    required this.parade,
    required this.vector,
    this.histBins = 64,
    this.waveCols = 64,
    this.waveRows = 48,
    this.paradeCols = 32,
    this.vectorSize = 64,
  });

  final int seq;
  final Uint8List hist; // luma, red, green, blue, each histBins long
  final Uint8List wave; // waveRows x waveCols
  final Uint8List parade; // 3 planes of waveRows x paradeCols (R, G, B)
  final Uint8List vector; // vectorSize x vectorSize, Cb right / Cr up
  final int histBins, waveCols, waveRows, paradeCols, vectorSize;

  /// Reads the map the native side returns, or null when it is malformed (so the UI keeps the last good frame).
  static ScopeData? fromMap(Map<Object?, Object?>? m) {
    if (m == null) return null;
    int i(String k, int d) => (m[k] is num) ? (m[k] as num).toInt() : d;
    Uint8List? b(String k) => m[k] is Uint8List ? m[k] as Uint8List : null;
    final hist = b('hist'),
        wave = b('wave'),
        parade = b('parade'),
        vector = b('vector');
    if (hist == null || wave == null || parade == null || vector == null) {
      return null;
    }
    final bins = i('histBins', 64),
        cols = i('waveCols', 64),
        rows = i('waveRows', 48);
    final pc = i('paradeCols', 32), vs = i('vectorSize', 64);
    if (hist.length != bins * 4 ||
        wave.length != cols * rows ||
        parade.length != pc * rows * 3 ||
        vector.length != vs * vs) {
      return null;
    }
    return ScopeData(
      seq: i('seq', 0),
      hist: hist,
      wave: wave,
      parade: parade,
      vector: vector,
      histBins: bins,
      waveCols: cols,
      waveRows: rows,
      paradeCols: pc,
      vectorSize: vs,
    );
  }
}

/// Which scope is showing.
enum ScopeKind { waveform, parade, vectorscope, histogram }

extension ScopeKindLabel on ScopeKind {
  String get label => switch (this) {
    ScopeKind.waveform => 'Waveform',
    ScopeKind.parade => 'RGB parade',
    ScopeKind.vectorscope => 'Vectorscope',
    ScopeKind.histogram => 'Histogram',
  };
}
