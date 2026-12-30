import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/project.dart';
import 'key_graph.dart';
import 'keyframe_panel.dart' show KeyStrip;
import 'kit.dart';
import 'theme.dart';

String _fmt(AudioParam p, double v) =>
    '${v.toStringAsFixed(p.decimals)}${p.unit}';

/// Presets, equaliser, dynamics, space, pan and pitch for one audio source (or the master bus).
class AudioFxEditor extends StatefulWidget {
  const AudioFxEditor({
    super.key,
    required this.fx,
    required this.onChanged,
    this.master = false,
  });
  final AudioFx fx;
  final ValueChanged<AudioFx> onChanged;

  /// The master bus has no pan or pitch.
  final bool master;
  @override
  State<AudioFxEditor> createState() => _AudioFxEditorState();
}

class _AudioFxEditorState extends State<AudioFxEditor> {
  int _tab = 0;

  AudioFx get fx => widget.fx;

  Widget _section(String id) {
    final s = audioSection(id);
    final on = fx.has(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                s.label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Switch(
              key: ValueKey('fx-$id'),
              value: on,
              onChanged: (v) => widget.onChanged(
                v ? fx.withSectionOn(id) : fx.withSection(id, null),
              ),
            ),
          ],
        ),
        if (on)
          for (final p in s.params)
            LabeledSlider(
              key: ValueKey('fx-$id-${p.key}'),
              label: p.label,
              labelWidth: 112,
              value: fx.value(id, p.key).clamp(p.min, p.max).toDouble(),
              min: p.min,
              max: p.max,
              display: _fmt(p, fx.value(id, p.key)),
              onChanged: (v) => widget.onChanged(
                fx.withValue(
                  id,
                  p.key,
                  double.parse(
                    v.toStringAsFixed(p.decimals == 0 ? 0 : p.decimals + 1),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      'Presets',
      'Clean-up',
      'EQ',
      'Dynamics',
      'Space',
      if (!widget.master) 'Pan & pitch',
    ];
    if (_tab >= tabs.length) _tab = 0;
    final page = tabs[_tab];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final (i, label) in tabs.indexed)
              PickChip(
                label: label,
                selected: _tab == i,
                onTap: () => setState(() => _tab = i),
              ),
          ],
        ),
        if (page == 'Presets') ...[
          for (final group in audioPresetGroups) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 2),
              child: Text(
                group,
                style: const TextStyle(fontSize: 11, color: pikoMuted),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final p in audioPresets.where((p) => p.group == group))
                  PickChip(
                    label: p.label,
                    selected: fx == p.fx,
                    onTap: () => widget.onChanged(
                      widget.master ? p.fx.copyWith(pan: 0, pitch: 0) : p.fx,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Presets are starting points. Open the other tabs to fine-tune.',
                  style: TextStyle(fontSize: 11, color: pikoMuted),
                ),
              ),
              TextButton(
                onPressed: fx.isDefault
                    ? null
                    : () => widget.onChanged(const AudioFx()),
                child: const Text('Reset'),
              ),
            ],
          ),
        ],
        if (page == 'Clean-up') ...[
          _section('denoise'),
          _section('hum'),
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Noise reduction learns the background noise by itself. It works best on speech with pauses; '
              'use a low strength on music.',
              style: TextStyle(fontSize: 11, color: pikoMuted),
            ),
          ),
        ],
        if (page == 'EQ') ...[
          LabeledSlider(
            label: 'Low cut',
            labelWidth: 112,
            value: fx.highPass,
            min: 0,
            max: 1000,
            display: fx.highPass == 0 ? 'Off' : '${fx.highPass.round()} Hz',
            onChanged: (v) => widget.onChanged(
              fx.copyWith(highPass: v < 30 ? 0 : v.roundToDouble()),
            ),
          ),
          LabeledSlider(
            label: 'High cut',
            labelWidth: 112,
            value: fx.lowPass == 0
                ? 20000
                : fx.lowPass.clamp(1000, 20000).toDouble(),
            min: 1000,
            max: 20000,
            display: fx.lowPass == 0
                ? 'Off'
                : '${(fx.lowPass / 1000).toStringAsFixed(1)} kHz',
            onChanged: (v) => widget.onChanged(
              fx.copyWith(lowPass: v > 19000 ? 0 : v.roundToDouble()),
            ),
          ),
          _section('eq'),
        ],
        if (page == 'Dynamics') ...[
          _section('gate'),
          _section('comp'),
          _section('limiter'),
        ],
        if (page == 'Space') ...[
          _section('chorus'),
          _section('echo'),
          _section('reverb'),
        ],
        if (page == 'Pan & pitch') ...[
          LabeledSlider(
            label: 'Pan',
            labelWidth: 112,
            value: fx.pan,
            min: -1,
            max: 1,
            display: fx.pan.abs() < .02
                ? 'Centre'
                : '${fx.pan < 0 ? 'L' : 'R'} ${(fx.pan.abs() * 100).round()}',
            onChanged: (v) => widget.onChanged(
              fx.copyWith(
                pan: v.abs() < .04 ? 0 : double.parse(v.toStringAsFixed(2)),
              ),
            ),
          ),
          LabeledSlider(
            label: 'Pitch',
            labelWidth: 112,
            value: fx.pitch,
            min: -12,
            max: 12,
            divisions: 48,
            display:
                '${fx.pitch >= 0 ? '+' : ''}${fx.pitch.toStringAsFixed(1)} st',
            onChanged: (v) => widget.onChanged(fx.copyWith(pitch: v)),
          ),
          const Text(
            'Pitch changes the note, not the length. Large shifts sound processed.',
            style: TextStyle(fontSize: 11, color: pikoMuted),
          ),
        ],
      ],
    );
  }
}

/// Volume and pan keyframes over a source window (video clip or an audio clip).
class AudioAutomation extends StatefulWidget {
  const AudioAutomation({
    super.key,
    required this.anim,
    required this.inMs,
    required this.outMs,
    required this.sourceMs,
    required this.onChanged,
    required this.onSeekSource,
  });
  final ClipAnim anim;
  final int inMs, outMs;
  final int sourceMs;
  final ValueChanged<ClipAnim> onChanged;
  final ValueChanged<int> onSeekSource;
  @override
  State<AudioAutomation> createState() => _AudioAutomationState();
}

class _AudioAutomationState extends State<AudioAutomation> {
  String _prop = 'volume';
  int? _sel;

  static const _easings = [
    Interp.linear,
    Interp.hold,
    Interp.easeInOut,
    Interp.smooth,
  ];

  @override
  Widget build(BuildContext context) {
    final anim = widget.anim;
    final prop = audioAnimProps.firstWhere((p) => p.id == _prop);
    final keys = anim.keys(prop.id);
    final onKey = anim.indexAt(prop.id, widget.sourceMs);
    if (onKey != null) _sel = onKey;
    if (_sel != null && _sel! >= keys.length) _sel = null;
    final value = anim.valueAt(
      prop.id,
      widget.sourceMs.toDouble(),
      prop.neutral,
    );
    final selKey = _sel == null ? null : keys[_sel!];
    String shown(double v) => prop.id == 'pan'
        ? (v.abs() < .02
              ? 'Centre'
              : '${v < 0 ? 'L' : 'R'} ${(v.abs() * 100).round()}')
        : '${(v * 100).round()}%';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final p in audioAnimProps)
              PickChip(
                label: p.label,
                selected: p.id == prop.id,
                icon: anim.animated(p.id) ? Icons.diamond_outlined : null,
                onTap: () => setState(() {
                  _prop = p.id;
                  _sel = null;
                }),
              ),
          ],
        ),
        LabeledSlider(
          key: ValueKey('auto-${prop.id}'),
          label: prop.label,
          value: value.clamp(prop.min, prop.max).toDouble(),
          min: prop.min,
          max: prop.max,
          display: shown(value),
          onChanged: (v) {
            final nv = prop.id == 'pan' && v.abs() < .03
                ? 0.0
                : double.parse(v.toStringAsFixed(2));
            if (anim.animated(prop.id)) {
              widget.onChanged(anim.withKey(prop.id, widget.sourceMs, nv));
            }
          },
        ),
        if (!anim.animated(prop.id))
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              'Move the playhead and tap the diamond to add the first key, then move it and add another.',
              style: TextStyle(fontSize: 11, color: pikoMuted),
            ),
          ),
        KeyGraph(
          anim: anim,
          prop: prop,
          fallback: prop.neutral,
          inMs: widget.inMs,
          outMs: widget.outMs,
          sourceMs: widget.sourceMs,
          selected: _sel,
          format: shown,
          onSeek: widget.onSeekSource,
          onSelect: (i) => setState(() => _sel = i),
          onMove: (i, ms, v) {
            final k = [...keys];
            k[i] = k[i].copyWith(ms: ms, value: v);
            widget.onChanged(anim.withTrack(prop.id, k));
            setState(() => _sel = i);
          },
          onAdd: (ms, v) {
            widget.onChanged(anim.withKey(prop.id, ms, v));
            widget.onSeekSource(ms);
          },
          onBezier: (i, bz) => widget.onChanged(
            anim.withTrack(prop.id, [...keys]..[i] = keys[i].copyWith(bz: bz)),
          ),
        ),
        KeyStrip(
          anim: anim,
          inMs: widget.inMs,
          outMs: widget.outMs,
          prop: prop.id,
          sourceMs: widget.sourceMs,
          selected: _sel,
          onSeek: widget.onSeekSource,
          onSelect: (i) => setState(() => _sel = i),
          onMove: (i, ms) {
            final k = [...keys];
            k[i] = k[i].copyWith(ms: ms);
            k.sort((a, b) => a.ms.compareTo(b.ms));
            widget.onChanged(anim.withTrack(prop.id, k));
            setState(() => _sel = k.indexWhere((e) => e.ms == ms));
          },
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous keyframe',
              onPressed: keys.any((k) => k.ms < widget.sourceMs - 1)
                  ? () => widget.onSeekSource(
                      keys.lastWhere((k) => k.ms < widget.sourceMs - 1).ms,
                    )
                  : null,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton.filled(
              tooltip: onKey == null ? 'Add keyframe' : 'Remove keyframe',
              onPressed: () {
                if (onKey != null) {
                  final k = [...keys]..removeAt(onKey);
                  setState(() => _sel = null);
                  widget.onChanged(anim.withTrack(prop.id, k));
                } else {
                  widget.onChanged(
                    anim.withKey(
                      prop.id,
                      widget.sourceMs,
                      value.clamp(prop.min, prop.max).toDouble(),
                    ),
                  );
                }
              },
              style: IconButton.styleFrom(
                backgroundColor: onKey == null ? pikoSurface : pikoLime,
                foregroundColor: onKey == null ? pikoLime : pikoBackground,
              ),
              icon: Icon(
                onKey == null ? Icons.diamond_outlined : Icons.diamond_rounded,
              ),
            ),
            IconButton(
              tooltip: 'Next keyframe',
              onPressed: keys.any((k) => k.ms > widget.sourceMs + 1)
                  ? () => widget.onSeekSource(
                      keys.firstWhere((k) => k.ms > widget.sourceMs + 1).ms,
                    )
                  : null,
              icon: const Icon(Icons.skip_next_rounded),
            ),
            IconButton(
              tooltip: 'Delete all keys of ${prop.label}',
              onPressed: keys.isEmpty
                  ? null
                  : () {
                      setState(() => _sel = null);
                      widget.onChanged(anim.withTrack(prop.id, const []));
                    },
              icon: const Icon(Icons.delete_sweep_outlined, size: 20),
            ),
          ],
        ),
        if (selKey != null) ...[
          Text(
            'Key at ${((selKey.ms - widget.inMs) / 1000).toStringAsFixed(2)} s · easing to the next key',
            style: const TextStyle(fontSize: 11, color: pikoMuted),
          ),
          ChipStrip(
            children: [
              for (final i in _easings)
                PickChip(
                  label: i.label,
                  selected: selKey.interp == i,
                  onTap: () => widget.onChanged(
                    anim.withTrack(
                      prop.id,
                      [...keys]..[_sel!] = selKey.copyWith(interp: i),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A meter bar for the mixer: shows a 0..1 level.
class LevelBar extends StatelessWidget {
  const LevelBar({super.key, required this.level});
  final double level;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      height: 6,
      child: LayoutBuilder(
        builder: (_, c) => Stack(
          children: [
            Container(color: pikoElevated),
            Container(
              width: c.maxWidth * level.clamp(0.0, 1.0),
              color: level > .92
                  ? pikoDanger
                  : (level > .7 ? const Color(0xFFE8B84A) : pikoLime),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Polls native peak levels while [playing] and smooths them so bars fall instead of flickering.
class MeterHost extends StatefulWidget {
  const MeterHost({
    super.key,
    required this.read,
    required this.playing,
    required this.builder,
  });
  final Future<Map<String, double>> Function() read;
  final bool playing;
  final Widget Function(BuildContext, ValueListenable<Map<String, double>>)
  builder;
  @override
  State<MeterHost> createState() => _MeterHostState();
}

class _MeterHostState extends State<MeterHost> {
  final _levels = ValueNotifier<Map<String, double>>(const {});
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 70), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final fresh = widget.playing
          ? await widget.read()
          : const <String, double>{};
      if (!mounted) return;
      final next = <String, double>{};
      for (final k in {..._levels.value.keys, ...fresh.keys}) {
        final decayed = (_levels.value[k] ?? 0) * .82;
        final v = max(decayed, fresh[k] ?? 0);
        if (v > .01) next[k] = v;
      }
      if (next.length != _levels.value.length ||
          next.entries.any((e) => (_levels.value[e.key] ?? -1) != e.value)) {
        _levels.value = next;
      }
    } catch (_) {
      // Metering is optional; ignore platform errors.
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _levels.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _levels);
}

/// Audio of the selected video clip: effects, and volume / pan keyframes.
class ClipAudioPanel extends StatefulWidget {
  const ClipAudioPanel({
    super.key,
    required this.editor,
    required this.clip,
    required this.sourceMs,
    required this.onSeekSource,
  });
  final EditorController editor;
  final TimelineClip clip;
  final int sourceMs;
  final ValueChanged<int> onSeekSource;
  @override
  State<ClipAudioPanel> createState() => _ClipAudioPanelState();
}

class _ClipAudioPanelState extends State<ClipAudioPanel> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            PickChip(
              label: 'Effects',
              selected: _tab == 0,
              icon: clip.afx.isDefault ? null : Icons.circle,
              onTap: () => setState(() => _tab = 0),
            ),
            PickChip(
              label: 'Automation',
              selected: _tab == 1,
              icon: clip.anim.animated('volume') || clip.anim.animated('pan')
                  ? Icons.circle
                  : null,
              onTap: () => setState(() => _tab = 1),
            ),
          ],
        ),
        if (_tab == 0)
          AudioFxEditor(
            fx: clip.afx,
            onChanged: (fx) => widget.editor.updateClipAudioFx(clip.id, fx),
          ),
        if (_tab == 1)
          AudioAutomation(
            anim: clip.anim,
            inMs: clip.sourceInMs,
            outMs: clip.sourceOutMs,
            sourceMs: widget.sourceMs,
            onChanged: (a) => widget.editor.updateAnim(clip.id, a),
            onSeekSource: widget.onSeekSource,
          ),
      ],
    );
  }
}
