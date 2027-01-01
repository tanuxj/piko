import 'package:material_ui/material_ui.dart';

import '../domain/export_options.dart';
import '../domain/project.dart';
import 'theme.dart';
import 'studio_components.dart';

String qualityLabel(ExportQuality quality) => switch (quality) {
  ExportQuality.smaller => 'Smaller file',
  ExportQuality.balanced => 'Balanced',
  ExportQuality.higher => 'Higher quality',
};

class ExportSheet extends StatefulWidget {
  const ExportSheet({
    super.key,
    required this.project,
    required this.initial,
    this.support,
  });
  final PikoProject project;
  final ExportOptions initial;

  /// What this phone's encoders can produce. Options it cannot encode are greyed out.
  final Future<ExportSupport?>? support;
  @override
  State<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<ExportSheet> {
  late ExportOptions _draft = projectHasSound(widget.project)
      ? widget.initial
      : widget.initial.copyWith(audioOnly: false);
  ExportSupport? _support;
  int get _total => widget.project.durationMs;
  static String _time(int ms) {
    final s = ms / 1000;
    return '${s ~/ 60}:${(s % 60).toStringAsFixed(1).padLeft(4, '0')}';
  }

  late final bool _hasSound = projectHasSound(widget.project);
  late final List<AudioStem> _stems = stemsWithSound(widget.project);

  @override
  void initState() {
    super.initState();
    widget.support?.then((s) {
      if (!mounted || s == null) return;
      setState(() {
        _support = s;
        _draft = _fit(_draft);
      });
    }, onError: (_) {});
  }

  bool _can(ExportCodec codec, int resolution) =>
      _support == null || _support!.supports(codec, resolution);

  /// Keeps the chosen settings inside what the phone can encode.
  ExportOptions _fit(ExportOptions o) {
    final sup = _support;
    if (sup == null) return o;
    var codec = o.codec;
    if (!sup.hasCodec(codec)) {
      codec = ExportCodec.values.firstWhere(
        sup.hasCodec,
        orElse: () => ExportCodec.h264,
      );
    }
    if (sup.supports(codec, o.resolution)) return o.copyWith(codec: codec);
    final lower = exportResolutions.where(
      (r) => r <= o.resolution && sup.supports(codec, r),
    );
    final best = lower.isNotEmpty
        ? lower.last
        : (sup.resolutions[codec]?.isNotEmpty ?? false
              ? sup.resolutions[codec]!.first
              : o.resolution);
    return o.copyWith(codec: codec, resolution: best);
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.project.frame;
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
                      'Export',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel export settings',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pikoSecondary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 80,
                      height: 56,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: PikoThumbnail(
                          path: widget.project.clips.isEmpty
                              ? null
                              : widget.project
                                    .assetFor(widget.project.clips.first)
                                    .thumbnailPath,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.project.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_time(_total)} · ${frame.ratio}',
                            style: const TextStyle(
                              color: pikoMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Video'),
                    selected: !_draft.audioOnly,
                    onSelected: (_) => setState(
                      () => _draft = _draft.copyWith(audioOnly: false),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('Audio only'),
                    selected: _draft.audioOnly,
                    onSelected: _hasSound
                        ? (_) => setState(
                            () => _draft = _draft.copyWith(audioOnly: true),
                          )
                        : null,
                  ),
                ],
              ),
              if (!_hasSound)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Audio only needs some sound: music, a voice-over, or a video clip with its sound on.',
                    style: TextStyle(color: pikoMuted, fontSize: 11),
                  ),
                ),
              if (_draft.audioOnly) ...[
                const SizedBox(height: 12),
                const Text('Format', style: TextStyle(fontSize: 12)),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in AudioFormat.values)
                      ChoiceChip(
                        label: Text(value.label),
                        selected: _draft.audioFormat == value,
                        onSelected: (_) => setState(
                          () => _draft = _draft.copyWith(audioFormat: value),
                        ),
                      ),
                  ],
                ),
                Text(
                  _draft.audioFormat.note,
                  style: const TextStyle(color: pikoMuted, fontSize: 11),
                ),
                if (_stems.length >= 2) ...[
                  const SizedBox(height: 12),
                  const Text('Files', style: TextStyle(fontSize: 12)),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        key: const ValueKey('export-one-mix'),
                        label: const Text('One mix'),
                        selected: !_draft.stems,
                        onSelected: (_) => setState(
                          () => _draft = _draft.copyWith(stems: false),
                        ),
                      ),
                      ChoiceChip(
                        key: const ValueKey('export-stems'),
                        label: const Text('Stems'),
                        selected: _draft.stems,
                        onSelected: (_) => setState(
                          () => _draft = _draft.copyWith(stems: true),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    _draft.stems
                        ? 'One file each for ${_stems.map((s) => s.label.toLowerCase()).join(', ')}. They leave out the master effects, so together they add up to the mix before them.'
                        : 'Everything in one file, with the master effects.',
                    style: const TextStyle(color: pikoMuted, fontSize: 11),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              const Text('Range', style: TextStyle(fontSize: 12)),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Whole project'),
                    selected: !_draft.hasRange,
                    onSelected: (_) => setState(
                      () => _draft = _draft.copyWith(wholeProject: true),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('Part of it'),
                    selected: _draft.hasRange,
                    onSelected: _total < minExportRangeMs * 2
                        ? null
                        : (_) => setState(
                            () => _draft = _draft.copyWith(
                              rangeStartMs: _draft.rangeStartMs ?? 0,
                              rangeEndMs: _draft.rangeEndMs ?? _total,
                            ),
                          ),
                  ),
                ],
              ),
              if (_draft.hasRange) ...[
                RangeSlider(
                  values: RangeValues(
                    _draft.rangeStartMs!.toDouble(),
                    _draft.rangeEndMs!.toDouble(),
                  ),
                  min: 0,
                  max: _total.toDouble(),
                  onChanged: (v) {
                    var a = v.start.round(), b = v.end.round();
                    if (b - a < minExportRangeMs) {
                      if (a != _draft.rangeStartMs) {
                        a = (b - minExportRangeMs).clamp(0, _total);
                      } else {
                        b = (a + minExportRangeMs).clamp(0, _total);
                      }
                    }
                    setState(
                      () => _draft = _draft.copyWith(
                        rangeStartMs: a,
                        rangeEndMs: b,
                      ),
                    );
                  },
                ),
                Text(
                  '${_time(_draft.rangeStartMs!)} → ${_time(_draft.rangeEndMs!)}  (${_time(_draft.rangeEndMs! - _draft.rangeStartMs!)} long)',
                  style: const TextStyle(color: pikoLime, fontSize: 12),
                ),
              ],
              if (!_draft.audioOnly) ...[
                const SizedBox(height: 12),
                const Text(
                  'Choose a starting preset, then adjust the size if you need to.',
                  style: TextStyle(color: pikoMuted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in ExportQuality.values)
                      ChoiceChip(
                        label: Text(qualityLabel(value)),
                        selected: _draft.quality == value,
                        onSelected: (_) => setState(
                          () => _draft = _fit(
                            ExportOptions.preset(value).copyWith(
                              codec: _draft.codec,
                              audioOnly: _draft.audioOnly,
                              audioFormat: _draft.audioFormat,
                              rangeStartMs: _draft.rangeStartMs,
                              rangeEndMs: _draft.rangeEndMs,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(switch (_draft.quality) {
                  ExportQuality.smaller => 'Less detail, easier to send.',
                  ExportQuality.balanced =>
                    'A balance of detail and file size.',
                  ExportQuality.higher => 'More detail, a larger file.',
                }, style: const TextStyle(color: pikoMuted, fontSize: 12)),
                const SizedBox(height: 20),
                const Text('Resolution', style: TextStyle(fontSize: 12)),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in exportResolutions)
                      ChoiceChip(
                        label: Text(resolutionLabel(value)),
                        selected: _draft.resolution == value,
                        onSelected: _can(_draft.codec, value)
                            ? (_) => setState(
                                () =>
                                    _draft = _draft.copyWith(resolution: value),
                              )
                            : null,
                      ),
                  ],
                ),
                if (_support != null &&
                    exportResolutions.any((r) => !_can(_draft.codec, r)))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Greyed-out sizes are more than this phone can encode in ${_draft.codec.label}.',
                      style: const TextStyle(color: pikoMuted, fontSize: 11),
                    ),
                  ),
                const SizedBox(height: 12),
                const Text('Format', style: TextStyle(fontSize: 12)),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in ExportCodec.values)
                      ChoiceChip(
                        label: Text(value.label),
                        selected: _draft.codec == value,
                        onSelected:
                            _support != null && !_support!.hasCodec(value)
                            ? null
                            : (_) => setState(
                                () => _draft = _fit(
                                  _draft.copyWith(codec: value),
                                ),
                              ),
                      ),
                  ],
                ),
                Text(
                  _draft.codec.note,
                  style: const TextStyle(color: pikoMuted, fontSize: 11),
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Bitrate'),
                  subtitle: Text(
                    _draft.bitrateMbps == null
                        ? 'Automatic'
                        : '${_draft.bitrateMbps!.toStringAsFixed(1)} Mbps',
                    style: const TextStyle(fontSize: 11, color: pikoMuted),
                  ),
                  children: [
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Auto'),
                          selected: _draft.bitrateMbps == null,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(autoBitrate: true),
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value:
                                (_draft.bitrateMbps ??
                                        _draft.videoBitrate(frame) / 1e6)
                                    .clamp(2.0, 80.0)
                                    .toDouble(),
                            min: 2,
                            max: 80,
                            onChanged: (v) => setState(
                              () => _draft = _draft.copyWith(
                                bitrateMbps: double.parse(v.toStringAsFixed(1)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Text(
                      'Higher bitrate keeps more detail and makes a larger file.',
                      style: TextStyle(color: pikoMuted, fontSize: 11),
                    ),
                  ],
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Frame rate'),
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final value in <int?>[null, 24, 30, 60])
                          ChoiceChip(
                            label: Text(
                              value == null
                                  ? 'Keep source'
                                  : 'Up to $value fps',
                            ),
                            selected: _draft.maxFrameRate == value,
                            onSelected: (_) => setState(
                              () => _draft = _draft.copyWith(
                                maxFrameRate: value,
                                keepSourceRate: value == null,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const Text(
                      'A limit can drop excess frames. Footage with fewer frames keeps its original motion; extra frames are not invented.',
                      style: TextStyle(color: pikoMuted, fontSize: 11),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                _draft.audioOnly
                    ? (_draft.audioFormat == AudioFormat.wav
                          ? 'WAV • 16-bit PCM, 44.1 kHz'
                          : 'M4A • AAC 128 kbps')
                    : '${_draft.width(frame)} × ${_draft.height(frame)} • ${_draft.codec.label} • ${_draft.maxFrameRate == null ? 'Source frame rate' : 'Up to ${_draft.maxFrameRate} fps'}',
                style: const TextStyle(color: pikoLime, fontSize: 12),
              ),
              Text(
                'About ${_draft.estimatedMegabytes(frame, widget.project.durationMs).toStringAsFixed(1)} MB${_draft.audioOnly && _draft.stems && _stems.length >= 2 ? ' each' : ''}. Actual size varies with footage.',
                style: const TextStyle(color: pikoMuted, fontSize: 11),
              ),
              const SizedBox(height: 16),
              Text(
                _draft.audioOnly && _draft.stems && _stems.length >= 2
                    ? 'Saves ${_stems.length} ${_draft.audioFormat.label} files to Music/Piko. Keep Piko open until they finish.'
                    : _draft.audioOnly
                    ? 'Saves ${_draft.audioFormat == AudioFormat.wav ? 'a WAV' : 'an M4A'} to Music/Piko. Keep Piko open until it finishes.'
                    : 'Saves an MP4 to Movies/Piko. Keep Piko open until it finishes.',
                style: const TextStyle(color: pikoMuted, fontSize: 11),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  // Stems only make sense with more than one group of sounds.
                  final out = _draft.audioOnly && _stems.length >= 2
                      ? _draft
                      : _draft.copyWith(stems: false);
                  out.validate();
                  Navigator.pop(context, out);
                },
                icon: const Icon(Icons.file_upload_outlined),
                label: Text(
                  !_draft.audioOnly
                      ? 'Export video'
                      : _draft.stems && _stems.length >= 2
                      ? 'Export ${_stems.length} stems'
                      : 'Export audio',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
