import 'project.dart' show MediaKind, PikoProject, ProjectFrame;

enum ExportQuality { smaller, balanced, higher }

/// Sound-only output: AAC in an M4A (small) or 16-bit PCM WAV (uncompressed).
enum AudioFormat {
  m4a('M4A', 'Small file, works everywhere'),
  wav('WAV', 'Uncompressed, large; for editing elsewhere');

  const AudioFormat(this.label, this.note);
  final String label, note;
}

const minExportRangeMs = 500;

/// One group of sounds, saved on its own when exporting stems.
enum AudioStem {
  clips('Clip sound'),
  layers('Layer sound'),
  music('Music'),
  voice('Voice');

  const AudioStem(this.label);
  final String label;
}

enum ExportCodec {
  h264('H.264', 'Works everywhere, including Instagram'),
  h265('H.265', 'About a third smaller; not accepted by every site');

  const ExportCodec(this.label, this.note);
  final String label, note;
}

const exportResolutions = [720, 1080, 1440, 2160];

String resolutionLabel(int r) => r == 2160 ? '4K' : '${r}p';

/// Resolutions this phone can encode per codec, from the native encoder list.
class ExportSupport {
  const ExportSupport(this.resolutions);
  final Map<ExportCodec, Set<int>> resolutions;
  bool supports(ExportCodec codec, int resolution) =>
      resolutions[codec]?.contains(resolution) ?? false;
  bool hasCodec(ExportCodec codec) =>
      (resolutions[codec] ?? const {}).isNotEmpty;
  factory ExportSupport.fromJson(Map<dynamic, dynamic> json) => ExportSupport({
    for (final c in ExportCodec.values)
      c: {
        for (final r in (json[c.name] as List? ?? const [])) (r as num).toInt(),
      },
  });
}

enum PreviewQuality { fast, clear }

/// What the phone offers, read once from the system.
class DeviceProfile {
  const DeviceProfile({
    this.lowRam = false,
    this.memoryClassMb = 256,
    this.cores = 8,
  });
  final bool lowRam;

  /// Per-app memory budget the system gives Piko.
  final int memoryClassMb;
  final int cores;

  /// A phone that struggles to decode several videos at once.
  bool get modest => lowRam || memoryClassMb < 192 || cores <= 4;

  /// The preview quality that stays smooth for a project with [peakVideoLayers]
  /// videos playing at the same moment. Decoding and compositing several
  /// full-size streams is what makes a preview stutter, so busy projects and
  /// modest phones preview at the smaller size. Export is unaffected.
  PreviewQuality previewFor(int peakVideoLayers) {
    if (lowRam) return PreviewQuality.fast;
    if (modest && peakVideoLayers >= 2) return PreviewQuality.fast;
    if (peakVideoLayers >= 4) return PreviewQuality.fast;
    return PreviewQuality.clear;
  }
}

class ExportOptions {
  const ExportOptions({
    this.resolution = 1080,
    this.quality = ExportQuality.balanced,
    this.maxFrameRate,
    this.codec = ExportCodec.h264,
    this.bitrateMbps,
    this.audioOnly = false,
    this.audioFormat = AudioFormat.m4a,
    this.rangeStartMs,
    this.rangeEndMs,
    this.stems = false,
    this.stem,
  });
  final int resolution;

  /// Save each group of sounds (clip sound, layers, music, voice) as its own file instead of one mix.
  final bool stems;

  /// The one group a single stem render keeps; set for each file of a stems export.
  final AudioStem? stem;

  /// Save only the sound mix as an M4A file; picture settings are ignored.
  final bool audioOnly;
  final AudioFormat audioFormat;

  /// Optional part of the project to export, in project milliseconds. Both or neither.
  final int? rangeStartMs, rangeEndMs;
  bool get hasRange => rangeStartMs != null && rangeEndMs != null;
  int durationFor(int projectMs) =>
      hasRange ? rangeEndMs! - rangeStartMs! : projectMs;
  final ExportCodec codec;

  /// Explicit video bitrate; null lets the quality preset decide.
  final double? bitrateMbps;
  final ExportQuality quality;
  final int? maxFrameRate;

  factory ExportOptions.preset(ExportQuality quality) => ExportOptions(
    resolution: quality == ExportQuality.smaller ? 720 : 1080,
    quality: quality,
    maxFrameRate: quality == ExportQuality.smaller ? 30 : null,
  );
  void validate({int? projectDurationMs}) {
    if ((rangeStartMs == null) != (rangeEndMs == null)) {
      throw const FormatException('An export range needs a start and an end.');
    }
    if (hasRange &&
        (rangeStartMs! < 0 ||
            rangeEndMs! - rangeStartMs! < minExportRangeMs ||
            (projectDurationMs != null && rangeEndMs! > projectDurationMs))) {
      throw const FormatException(
        'The export range must be at least half a second and inside the project.',
      );
    }
    if (!exportResolutions.contains(resolution) ||
        (maxFrameRate != null && ![24, 30, 60].contains(maxFrameRate))) {
      throw const FormatException(
        'Invalid export resolution or frame-rate limit.',
      );
    }
    if (bitrateMbps != null && !(bitrateMbps! >= 1 && bitrateMbps! <= 120)) {
      throw const FormatException('Bitrate must be 1 to 120 Mbps.');
    }
    if ((stems || stem != null) && !audioOnly) {
      throw const FormatException('Stems are sound only.');
    }
  }

  int width(ProjectFrame frame) => frame.width * resolution ~/ 1080;
  int height(ProjectFrame frame) => frame.height * resolution ~/ 1080;
  int videoBitrate(ProjectFrame frame) => bitrateMbps != null
      ? (bitrateMbps! * 1000000).round()
      : (width(frame) *
                height(frame) *
                (maxFrameRate ?? 30) *
                switch (quality) {
                  ExportQuality.smaller => .08,
                  ExportQuality.balanced => .14,
                  ExportQuality.higher => .22,
                } *
                (codec == ExportCodec.h265 ? .65 : 1))
            .round()
            .clamp(500000, resolution > 1080 ? 80000000 : 28000000);
  double estimatedMegabytes(ProjectFrame frame, int durationMs) =>
      audioOnly && audioFormat == AudioFormat.wav
      ? 44100 * 2 * 2 * durationFor(durationMs) / 1000 / 1000000
      : ((audioOnly ? 0 : videoBitrate(frame)) + 128000) *
            durationFor(durationMs) /
            8000 /
            1000000;
  ExportOptions copyWith({
    int? resolution,
    ExportQuality? quality,
    int? maxFrameRate,
    bool keepSourceRate = false,
    ExportCodec? codec,
    double? bitrateMbps,
    bool autoBitrate = false,
    bool? audioOnly,
    AudioFormat? audioFormat,
    int? rangeStartMs,
    int? rangeEndMs,
    bool wholeProject = false,
    bool? stems,
    AudioStem? stem,
  }) => ExportOptions(
    resolution: resolution ?? this.resolution,
    quality: quality ?? this.quality,
    maxFrameRate: keepSourceRate ? null : maxFrameRate ?? this.maxFrameRate,
    codec: codec ?? this.codec,
    bitrateMbps: autoBitrate ? null : bitrateMbps ?? this.bitrateMbps,
    audioOnly: audioOnly ?? this.audioOnly,
    audioFormat: audioFormat ?? this.audioFormat,
    rangeStartMs: wholeProject ? null : rangeStartMs ?? this.rangeStartMs,
    rangeEndMs: wholeProject ? null : rangeEndMs ?? this.rangeEndMs,
    // Stems only exist for a sound export, so a switch to video drops them.
    stems: (audioOnly ?? this.audioOnly) && (stems ?? this.stems),
    stem: (audioOnly ?? this.audioOnly) ? stem ?? this.stem : null,
  );
  Map<String, Object?> toJson() => {
    'resolution': resolution,
    'quality': quality.name,
    'maxFrameRate': maxFrameRate,
    'codec': codec.name,
    'bitrateMbps': bitrateMbps,
    if (audioOnly) 'audioOnly': true,
    if (audioOnly && audioFormat != AudioFormat.m4a)
      'audioFormat': audioFormat.name,
    if (hasRange) 'rangeStartMs': rangeStartMs,
    if (hasRange) 'rangeEndMs': rangeEndMs,
    if (audioOnly && stem != null) 'stem': stem!.name,
  };
}

/// The groups of sounds that make a sound in [project], in the order stems are saved.
List<AudioStem> stemsWithSound(PikoProject project) {
  final byId = {for (final a in project.assets) a.id: a};
  bool video(String assetId) => byId[assetId]?.kind == MediaKind.video;
  return [
    if (project.originalAudioVolume > 0 &&
        project.clips.any((c) => !c.muted && video(c.assetId)))
      AudioStem.clips,
    if (project.overlays.any((o) => o.volume > 0 && video(o.assetId)))
      AudioStem.layers,
    if (project.audioClips.any((a) => a.volume > 0)) AudioStem.music,
    if (project.voiceClips.any((a) => a.volume > 0)) AudioStem.voice,
  ];
}

/// Whether the project makes any sound, so an audio-only export has something to save.
/// Stills are silent; a video clip counts unless the original sound is turned off.
bool projectHasSound(PikoProject project) {
  if (project.audioClips.isNotEmpty || project.voiceClips.isNotEmpty) {
    return true;
  }
  final byId = {for (final a in project.assets) a.id: a};
  if (project.originalAudioVolume > 0 &&
      project.clips.any((c) => byId[c.assetId]?.kind == MediaKind.video)) {
    return true;
  }
  return project.overlays.any((o) => o.volume > 0);
}
