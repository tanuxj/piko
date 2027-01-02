import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/item_keys.dart';
import '../domain/project.dart';
import 'key_graph.dart';
import 'kit.dart';
import 'panels.dart' show MotionBlurRow;
import 'theme.dart';

/// Animatable properties of [clip]: transform, opacity and the settings of its effect stack.
List<AnimProp> animatablePropsFor(TimelineClip clip) {
  final out = [...animProps];
  final m = clip.mask;
  if (m != null) {
    final neutral = {
      'mask.x': m.x,
      'mask.y': m.y,
      'mask.w': m.w,
      'mask.h': m.h,
      'mask.rot': m.rotation,
      'mask.feather': m.feather,
    };
    for (final p in maskAnimProps) {
      out.add(AnimProp(p.id, p.label, p.min, p.max, neutral[p.id]!, p.unit));
    }
  }
  final c = clip.color;
  final colorRest = {
    'color.exposure': c.exposure,
    'color.contrast': c.contrast,
    'color.saturation': c.saturation,
    'color.warmth': c.warmth,
  };
  for (final p in colorAnimProps) {
    out.add(AnimProp(p.id, p.label, p.min, p.max, colorRest[p.id]!, p.unit));
  }
  // Only a clip with a grade has something to fade; keys left from a removed grade still show.
  if (!clip.grade.isDefault || clip.anim.animated(gradeAmountProp.id)) {
    out.add(gradeAmountProp);
  }
  for (final (i, e) in clip.stack.indexed) {
    final def = effectDef(e.id);
    if (def == null) continue;
    out.add(
      AnimProp(
        'fx$i.a',
        '${def.label} · ${def.amountLabel}',
        0,
        1,
        e.amount,
        '',
      ),
    );
    if (def.p2Label != null) {
      out.add(
        AnimProp('fx$i.b', '${def.label} · ${def.p2Label}', 0, 1, e.p2, ''),
      );
    }
  }
  return out;
}

/// What the keyframe editor works on: a clip, a text, a sticker or an overlay layer. Key times are in
/// the item's own time base ([inMs]..[outMs]; [nowMs] is the playhead in it).
class KeyTarget {
  const KeyTarget({
    required this.anim,
    required this.props,
    required this.inMs,
    required this.outMs,
    required this.nowMs,
    required this.base,
    required this.onChanged,
    this.writeRest,
    this.kind = 'clip',
  });
  final ClipAnim anim;

  /// 'clip', 'text', 'sticker' or 'layer', for pasting animations between items.
  final String kind;
  final List<AnimProp> props;
  final int inMs, outMs, nowMs;

  /// The value a property has when it is not animated.
  final double Function(AnimProp p) base;
  final ValueChanged<ClipAnim> onChanged;

  /// Sets the resting value of a property that is not animated (used when auto-key is off). Returns
  /// false when the property has no resting value of its own; then a key is written instead.
  final bool Function(AnimProp p, double v)? writeRest;

  double value(AnimProp p) => anim.valueAt(p.id, nowMs.toDouble(), base(p));
}

/// Keyframe editing for the selected clip: pick a property, move the playhead, change the value,
/// and a diamond marks the key. Everything is written through the editor's open transaction.
class KeyframePanel extends StatefulWidget {
  const KeyframePanel({
    super.key,
    required this.editor,
    required this.clip,
    required this.sourceMs,
    required this.autoKey,
    required this.onSeekSource,
  });
  final EditorController editor;
  final TimelineClip clip;

  /// Playhead position expressed in the clip's source time.
  final int sourceMs;
  final ValueNotifier<bool> autoKey;
  final ValueChanged<int> onSeekSource;
  @override
  State<KeyframePanel> createState() => _KeyframePanelState();
}

/// The keyframe target for a clip: transform, opacity, mask and effect settings in source time.
KeyTarget clipKeyTarget(
  EditorController editor,
  TimelineClip clip,
  int sourceMs,
) {
  double base(AnimProp p) {
    final t = clip.transform;
    final pose = t.motion?.at(sourceMs);
    return switch (p.id) {
      'x' => pose?.x ?? t.x,
      'y' => pose?.y ?? t.y,
      'scale' => pose?.zoom ?? t.zoom,
      _ => p.neutral,
    };
  }

  // Resting values for mask, colour and effect settings come from the property list.
  final props = animatablePropsFor(clip);
  double rest(AnimProp p) => switch (p.id) {
    'x' || 'y' || 'scale' => base(p),
    _ => props.where((q) => q.id == p.id).firstOrNull?.neutral ?? p.neutral,
  };

  return KeyTarget(
    kind: 'clip',
    anim: clip.anim,
    props: props,
    inMs: clip.sourceInMs,
    outMs: clip.sourceOutMs,
    nowMs: sourceMs,
    base: rest,
    onChanged: (a) => editor.updateAnim(clip.id, a),
    writeRest: (p, v) {
      if (p.id.startsWith('color.')) {
        final c = clip.color;
        editor.updateColor(clip.id, switch (p.id) {
          'color.exposure' => c.copyWith(exposure: v),
          'color.contrast' => c.copyWith(contrast: v),
          'color.saturation' => c.copyWith(saturation: v),
          _ => c.copyWith(warmth: v),
        });
        return true;
      }
      if (p.id != 'x' && p.id != 'y' && p.id != 'scale') return false;
      final t = clip.transform;
      editor.updateTransform(clip.id, switch (p.id) {
        'x' => t.copyWith(x: v.clamp(-1.0, 1.0).toDouble()),
        'y' => t.copyWith(y: v.clamp(-1.0, 1.0).toDouble()),
        _ => t.copyWith(zoom: v.clamp(.5, 3.0).toDouble()),
      });
      return true;
    },
  );
}

/// Keys for a sticker: times count from its start; position, turn and size have resting values.
KeyTarget stickerKeyTarget(EditorController editor, Sticker s, int positionMs) {
  final rest = {
    'x': s.x,
    'y': s.y,
    'scale': 1.0,
    'rotation': s.rotation.toDouble(),
    'opacity': 1.0,
  };
  return KeyTarget(
    kind: 'sticker',
    anim: s.keys,
    props: itemAnimProps(rest),
    inMs: 0,
    outMs: s.durationMs,
    nowMs: (positionMs - s.startMs).clamp(0, s.durationMs).toInt(),
    base: (p) => rest[p.id] ?? p.neutral,
    onChanged: (a) => editor.updateSticker(s.copyWith(keys: a)),
    writeRest: (p, v) => switch (p.id) {
      'x' => editor.updateSticker(s.copyWith(x: v.clamp(-1.0, 1.0).toDouble())),
      'y' => editor.updateSticker(s.copyWith(y: v.clamp(-1.0, 1.0).toDouble())),
      'rotation' => editor.updateSticker(
        s.copyWith(rotation: v.round().clamp(-180, 180).toInt()),
      ),
      _ => false,
    },
  );
}

/// Keys for a clip's text, in the clip's source time.
KeyTarget titleKeyTarget(
  EditorController editor,
  TimelineClip clip,
  int sourceMs,
) {
  final t = clip.title!;
  final rest = {
    'x': t.x,
    'y': t.y,
    'scale': 1.0,
    'rotation': 0.0,
    'opacity': 1.0,
  };
  return KeyTarget(
    kind: 'text',
    anim: t.keys,
    props: itemAnimProps(rest),
    inMs: t.sourceInMs,
    outMs: t.sourceOutMs,
    nowMs: sourceMs.clamp(t.sourceInMs, t.sourceOutMs).toInt(),
    base: (p) => rest[p.id] ?? p.neutral,
    onChanged: (a) => editor.updateTitle(clip.id, t.copyWith(keys: a)),
    writeRest: (p, v) {
      if (p.id != 'x' && p.id != 'y') return false;
      final c = v.clamp(-1.0, 1.0).toDouble();
      editor.updateTitle(
        clip.id,
        p.id == 'x' ? t.copyWith(x: c) : t.copyWith(y: c),
      );
      return true;
    },
  );
}

/// Keys for an overlay layer, in its source time. Position is the layer's centre.
KeyTarget overlayKeyTarget(
  EditorController editor,
  VideoOverlay o,
  int positionMs,
  double projectAspect,
  double sourceAspect,
) {
  final rest = {
    'x': o.centerX(),
    'y': o.centerY(projectAspect, sourceAspect),
    'scale': 1.0,
    'rotation': 0.0,
    'opacity': o.opacity,
  };
  final m = o.mask;
  final maskRest = m == null
      ? const <String, double>{}
      : {
          'mask.x': m.x,
          'mask.y': m.y,
          'mask.w': m.w,
          'mask.h': m.h,
          'mask.rot': m.rotation,
          'mask.feather': m.feather,
        };
  return KeyTarget(
    kind: 'layer',
    anim: o.keys,
    props: [
      ...itemAnimProps(rest),
      for (final p in maskAnimProps)
        if (maskRest.containsKey(p.id))
          AnimProp(p.id, p.label, p.min, p.max, maskRest[p.id]!, p.unit),
    ],
    inMs: o.sourceInMs,
    outMs: o.sourceOutMs,
    nowMs: (o.sourceInMs + positionMs - o.startMs)
        .clamp(o.sourceInMs, o.sourceOutMs)
        .toInt(),
    base: (p) => rest[p.id] ?? maskRest[p.id] ?? p.neutral,
    onChanged: (a) => editor.updateOverlay(o.copyWith(keys: a)),
    writeRest: (p, v) {
      if (p.id == 'opacity') {
        return editor.updateOverlay(
          o.copyWith(opacity: v.clamp(0.0, 1.0).toDouble()),
        );
      }
      if (p.id == 'x') {
        final left = (v + 1) / 2 - o.width / 2;
        return editor.updateOverlay(
          o.copyWith(x: left.clamp(0.0, 1 - o.width).toDouble()),
        );
      }
      if (p.id == 'y') {
        final h = o.height(projectAspect, sourceAspect);
        final top = (v + 1) / 2 - h / 2;
        return editor.updateOverlay(
          o.copyWith(y: top.clamp(0.0, max(0.0, 1 - h)).toDouble()),
        );
      }
      return false;
    },
  );
}

class _KeyframePanelState extends State<KeyframePanel> {
  PresetGroup _group = PresetGroup.entry;
  double _intensity = 1;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      KeyframeEditor(
        target: clipKeyTarget(widget.editor, widget.clip, widget.sourceMs),
        autoKey: widget.autoKey,
        onSeek: widget.onSeekSource,
      ),
      const Divider(height: sp16, color: pikoBorder),
      MotionBlurRow(editor: widget.editor, clip: widget.clip),
      const SizedBox(height: sp8),
      ChipStrip(
        children: [
          for (final g in PresetGroup.values)
            PickChip(
              label: g.label,
              selected: g == _group,
              onTap: () => setState(() => _group = g),
            ),
        ],
      ),
      Wrap(
        spacing: sp8,
        children: [
          for (final p in motionPresets.where((p) => p.group == _group))
            ActionChip(
              label: Text(p.label),
              onPressed: () => widget.editor.applyMotionPreset(
                widget.clip.id,
                p.id,
                intensity: _intensity,
              ),
            ),
        ],
      ),
      LabeledSlider(
        label: 'Intensity',
        value: _intensity,
        min: 0,
        max: 1,
        display: '${(_intensity * 100).round()}%',
        onChanged: (v) => setState(() => _intensity = v),
      ),
    ],
  );
}

/// The animation last copied with "Copy animation"; it stays while the editor is open, so it can be
/// pasted on another clip, text, sticker or layer.
final animClipboard = ValueNotifier<AnimCopy?>(null);

/// Graph, value slider, key strip and key buttons for any [KeyTarget].
class KeyframeEditor extends StatefulWidget {
  const KeyframeEditor({
    super.key,
    required this.target,
    required this.autoKey,
    required this.onSeek,
  });
  final KeyTarget target;
  final ValueNotifier<bool> autoKey;

  /// Moves the playhead to a time in the target's time base.
  final ValueChanged<int> onSeek;
  @override
  State<KeyframeEditor> createState() => _KeyframeEditorState();
}

class _KeyframeEditorState extends State<KeyframeEditor> {
  String _prop = 'x';
  int? _sel;
  Keyframe? _clipboard;

  /// Keys picked for a group edit; null when not picking.
  Set<int>? _marked;

  /// Time zoom of the graph and strip: 1 shows the whole item, 2/4/8 a window that follows the playhead.
  int _zoom = 1;

  /// Whether the other animated properties are drawn behind the one being edited.
  bool _showOthers = true;
  static const _maxZoom = 8;

  /// The visible stretch of the item's time for the current zoom, centred on the playhead.
  (int, int) _window() {
    final a = _t.inMs, b = _t.outMs;
    if (_zoom <= 1) return (a, b);
    final span = max(200, (b - a) ~/ _zoom);
    if (span >= b - a) return (a, b);
    final start = (_t.nowMs - span ~/ 2).clamp(a, b - span).toInt();
    return (start, start + span);
  }

  KeyTarget get _t => widget.target;
  ClipAnim get _anim => _t.anim;
  void _set(ClipAnim a) => _t.onChanged(a);

  /// The other animated properties: a switch to show them on the graph, and a colour key whose
  /// names open that property.
  Widget _ghostLegend(List<KeyGhost> ghosts) => Padding(
    padding: const EdgeInsets.only(top: sp4),
    child: Wrap(
      spacing: sp8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          key: const ValueKey('key-ghosts'),
          onPressed: () => setState(() => _showOthers = !_showOthers),
          icon: Icon(
            _showOthers
                ? Icons.stacked_line_chart_rounded
                : Icons.show_chart_rounded,
            size: 18,
          ),
          label: Text(_showOthers ? 'Hide other curves' : 'Show other curves'),
        ),
        if (_showOthers)
          for (final g in ghosts)
            InkWell(
              key: ValueKey('key-ghost-${g.prop.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() {
                _prop = g.prop.id;
                _sel = null;
                if (_marked != null) _marked = {};
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: sp4,
                  vertical: sp8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: g.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      g.prop.label,
                      style: const TextStyle(fontSize: 12, color: pikoMuted),
                    ),
                  ],
                ),
              ),
            ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final props = _t.props;
    final prop = props.firstWhere(
      (p) => p.id == _prop,
      orElse: () => props.first,
    );
    final now = _t.nowMs;
    final keys = _anim.keys(prop.id);
    final onKey = _anim.indexAt(prop.id, now);
    if (onKey != null) _sel = onKey;
    if (_sel != null && _sel! >= keys.length) _sel = null;
    final selKey = _sel == null ? null : keys[_sel!];
    final value = _t.value(prop);
    final (winIn, winOut) = _window();
    _marked?.removeWhere((i) => i >= keys.length);
    final multi = _marked != null;
    final others = [
      for (final p in props)
        if (p.id != prop.id && _anim.animated(p.id)) p,
    ];
    final ghosts = [
      for (final (i, p) in others.indexed)
        KeyGhost(p, _t.base(p), keyGhostColors[i % keyGhostColors.length]),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            for (final p in props)
              PickChip(
                key: ValueKey('key-prop-${p.id}'),
                label: p.label,
                selected: p.id == prop.id,
                icon: _anim.animated(p.id) ? Icons.diamond_outlined : null,
                onTap: () => setState(() {
                  _prop = p.id;
                  _sel = null;
                  if (_marked != null) _marked = {};
                }),
              ),
          ],
        ),
        const SizedBox(height: sp8),
        KeyGraph(
          anim: _anim,
          prop: prop,
          fallback: _t.base(prop),
          inMs: winIn,
          outMs: winOut,
          originMs: _t.inMs,
          sourceMs: now,
          selected: multi ? null : _sel,
          marked: _marked ?? const {},
          ghosts: _showOthers ? ghosts : const [],
          format: (v) => _fmt(prop, v),
          onSeek: widget.onSeek,
          onSelect: (i) => multi ? _pick(i) : setState(() => _sel = i),
          onMove: (i, ms, v) {
            if (multi && _marked!.contains(i)) {
              _moveGroup(prop, keys, ms - keys[i].ms, v - keys[i].value);
              return;
            }
            final k = [...keys];
            k[i] = k[i].copyWith(ms: ms, value: v);
            _set(_anim.withTrack(prop.id, k));
            setState(() => _sel = i);
          },
          onAdd: (ms, v) {
            _set(_anim.withKey(prop.id, ms, v));
            widget.onSeek(ms);
          },
          onBezier: (i, bz) => _set(
            _anim.withTrack(prop.id, [...keys]..[i] = keys[i].copyWith(bz: bz)),
          ),
        ),
        if (ghosts.isNotEmpty) _ghostLegend(ghosts),
        LabeledSlider(
          label: prop.label.length > 12 ? 'Value' : prop.label,
          value: value.clamp(prop.min, prop.max).toDouble(),
          min: prop.min,
          max: prop.max,
          display: _fmt(prop, value),
          onChanged: (v) => _writeValue(prop, v),
        ),
        KeyStrip(
          anim: _anim,
          inMs: winIn,
          outMs: winOut,
          prop: prop.id,
          sourceMs: now,
          selected: multi ? null : _sel,
          marked: _marked ?? const {},
          multi: multi,
          onSeek: widget.onSeek,
          onSelect: (i) => multi ? _pick(i) : setState(() => _sel = i),
          onMove: (i, ms) {
            if (multi) {
              if (_marked!.contains(i)) {
                _moveGroup(prop, keys, ms - keys[i].ms, 0);
              }
              return;
            }
            final k = [...keys];
            k[i] = k[i].copyWith(ms: ms);
            k.sort((a, b) => a.ms.compareTo(b.ms));
            _set(_anim.withTrack(prop.id, k));
            setState(() => _sel = k.indexWhere((e) => e.ms == ms));
          },
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous keyframe',
              onPressed: keys.any((k) => k.ms < now - 1)
                  ? () => _jump(keys, -1)
                  : null,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton.filled(
              key: const ValueKey('key-toggle'),
              tooltip: onKey == null ? 'Add keyframe' : 'Remove keyframe',
              onPressed: () => _toggleKey(prop, onKey),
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
              onPressed: keys.any((k) => k.ms > now + 1)
                  ? () => _jump(keys, 1)
                  : null,
              icon: const Icon(Icons.skip_next_rounded),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: widget.autoKey,
              builder: (_, on, _) => FilterChip(
                label: const Text('Auto-key'),
                selected: on,
                onSelected: (v) => widget.autoKey.value = v,
              ),
            ),
            IconButton(
              tooltip: 'Copy keyframe',
              onPressed: selKey == null
                  ? null
                  : () => setState(() => _clipboard = selKey),
              icon: const Icon(Icons.copy_rounded, size: 20),
            ),
            IconButton(
              tooltip: 'Paste keyframe',
              onPressed: _clipboard == null
                  ? null
                  : () {
                      final c = _clipboard!;
                      final v = c.value.clamp(prop.min, prop.max).toDouble();
                      _set(_anim.withKey(prop.id, now, v, interp: c.interp));
                    },
              icon: const Icon(Icons.content_paste_rounded, size: 20),
            ),
            IconButton(
              key: const ValueKey('key-multi'),
              tooltip: multi ? 'Stop selecting keys' : 'Select several keys',
              isSelected: multi,
              onPressed: keys.length < 2
                  ? null
                  : () => setState(() => _marked = multi ? null : {?_sel}),
              icon: const Icon(Icons.checklist_rounded, size: 20),
              selectedIcon: const Icon(
                Icons.checklist_rounded,
                size: 20,
                color: pikoLime,
              ),
            ),
            IconButton(
              key: const ValueKey('key-zoom-out'),
              tooltip: 'Show more time',
              onPressed: _zoom > 1 ? () => setState(() => _zoom ~/= 2) : null,
              icon: const Icon(Icons.zoom_out_rounded, size: 20),
            ),
            IconButton(
              key: const ValueKey('key-zoom-in'),
              tooltip: 'Zoom in on the playhead',
              onPressed: _zoom < _maxZoom && _t.outMs - _t.inMs > 400
                  ? () => setState(() => _zoom *= 2)
                  : null,
              icon: const Icon(Icons.zoom_in_rounded, size: 20),
            ),
            IconButton(
              tooltip: 'Delete all keys of ${prop.label}',
              onPressed: keys.isEmpty
                  ? null
                  : () {
                      setState(() => _sel = null);
                      _set(_anim.withTrack(prop.id, const []));
                    },
              icon: const Icon(Icons.delete_sweep_outlined, size: 20),
            ),
          ],
        ),
        _AnimCopyRow(target: _t),
        if (multi)
          ..._groupControls(prop, keys)
        else if (selKey != null) ...[
          Text(
            'Keyframe at ${_time(selKey.ms - _t.inMs)} · ${_fmt(prop, selKey.value)} · easing to the next key',
            style: const TextStyle(color: pikoMuted, fontSize: 12),
          ),
          ChipStrip(
            children: [
              for (final i in Interp.values)
                PickChip(
                  label: i.label,
                  selected: selKey.interp == i,
                  onTap: () => _set(
                    _anim.withTrack(
                      prop.id,
                      [...keys]..[_sel!] = selKey.copyWith(interp: i),
                    ),
                  ),
                ),
            ],
          ),
          if (keys.length > 2 && keys.any((k) => k.interp != selKey.interp))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('key-ease-all'),
                onPressed: () => _set(
                  _anim.withTrack(prop.id, [
                    for (final k in keys)
                      k.copyWith(interp: selKey.interp, bz: selKey.bz),
                  ]),
                ),
                icon: const Icon(Icons.done_all_rounded, size: 18),
                label: Text('Use ${selKey.interp.label} on every key'),
              ),
            ),
          if (selKey.interp == Interp.bezier)
            const Text(
              'Drag the two round handles on the graph to shape the curve.',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            )
          else if (keys.length > 1)
            Center(child: _CurvePreview(interp: selKey.interp)),
        ] else
          const Padding(
            padding: EdgeInsets.symmetric(vertical: sp4),
            child: Text(
              'Drag a point on the graph to change its time and value. Press and hold the graph to add a point, tap a point to change its easing.',
              style: TextStyle(color: pikoFaint, fontSize: 12),
            ),
          ),
      ],
    );
  }

  String _fmt(AnimProp p, double v) => switch (p.id) {
    'rotation' => '${v.toStringAsFixed(0)}°',
    'scale' => '${v.toStringAsFixed(2)}×',
    'opacity' => '${(v * 100).round()}%',
    _ => v.toStringAsFixed(2),
  };

  String _time(int ms) => '${(ms / 1000).toStringAsFixed(2)}s';

  void _pick(int? i) {
    if (i == null) return;
    setState(() {
      final m = _marked!;
      if (!m.remove(i)) m.add(i);
    });
  }

  void _moveGroup(AnimProp prop, List<Keyframe> keys, int deltaMs, double dv) {
    final m = _marked!;
    if (m.isEmpty) return;
    _set(
      _anim.withTrack(
        prop.id,
        moveKeys(keys, m, deltaMs, dv: dv, p: prop, lo: _t.inMs, hi: _t.outMs),
      ),
    );
  }

  void _stretchGroup(AnimProp prop, List<Keyframe> keys, double factor) {
    final next = stretchKeys(keys, _marked!, factor, lo: _t.inMs, hi: _t.outMs);
    if (next == null) {
      showMessage(
        context,
        factor > 1
            ? 'No room to spread these keys further.'
            : 'These keys are already as close as they can be.',
      );
      return;
    }
    _set(_anim.withTrack(prop.id, next));
  }

  /// Buttons for the keys picked with "Select several keys".
  List<Widget> _groupControls(AnimProp prop, List<Keyframe> keys) {
    final m = _marked!;
    final n = m.length;
    final first = n == 0 ? null : keys[m.reduce(min)];
    return [
      Text(
        n == 0
            ? 'Tap keys in the strip or on the graph to pick them.'
            : '$n key${n == 1 ? '' : 's'} picked · drag one to move them all',
        style: const TextStyle(color: pikoMuted, fontSize: 12),
      ),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
            key: const ValueKey('key-multi-all'),
            onPressed: () => setState(
              () => _marked = {for (var i = 0; i < keys.length; i++) i},
            ),
            child: const Text('All'),
          ),
          IconButton(
            key: const ValueKey('key-multi-earlier'),
            tooltip: 'Earlier by 0.1 s',
            onPressed: n == 0 ? null : () => _moveGroup(prop, keys, -100, 0),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          IconButton(
            key: const ValueKey('key-multi-later'),
            tooltip: 'Later by 0.1 s',
            onPressed: n == 0 ? null : () => _moveGroup(prop, keys, 100, 0),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
          TextButton(
            key: const ValueKey('key-multi-faster'),
            onPressed: n < 2 ? null : () => _stretchGroup(prop, keys, .8),
            child: const Text('Faster'),
          ),
          TextButton(
            key: const ValueKey('key-multi-slower'),
            onPressed: n < 2 ? null : () => _stretchGroup(prop, keys, 1.25),
            child: const Text('Slower'),
          ),
          IconButton(
            key: const ValueKey('key-multi-delete'),
            tooltip: 'Delete the picked keys',
            onPressed: n == 0
                ? null
                : () {
                    _set(
                      _anim.withTrack(prop.id, [
                        for (final (i, k) in keys.indexed)
                          if (!m.contains(i)) k,
                      ]),
                    );
                    setState(() => _marked = {});
                  },
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          ),
        ],
      ),
      if (first != null)
        ChipStrip(
          children: [
            for (final i in Interp.values)
              PickChip(
                label: i.label,
                selected: m.every((j) => keys[j].interp == i),
                onTap: () => _set(
                  _anim.withTrack(prop.id, [
                    for (final (j, k) in keys.indexed)
                      m.contains(j) ? k.copyWith(interp: i) : k,
                  ]),
                ),
              ),
          ],
        ),
    ];
  }

  void _jump(List<Keyframe> keys, int dir) {
    final now = _t.nowMs;
    final ms = dir < 0
        ? keys.lastWhere((k) => k.ms < now - 1).ms
        : keys.firstWhere((k) => k.ms > now + 1).ms;
    widget.onSeek(ms);
  }

  void _toggleKey(AnimProp prop, int? onKey) {
    if (onKey != null) {
      final k = [..._anim.keys(prop.id)]..removeAt(onKey);
      setState(() => _sel = null);
      _set(_anim.withTrack(prop.id, k));
    } else {
      _set(
        _anim.withKey(
          prop.id,
          _t.nowMs,
          _t.value(prop).clamp(prop.min, prop.max).toDouble(),
        ),
      );
    }
  }

  void _writeValue(AnimProp prop, double v) {
    if (_anim.animated(prop.id) || widget.autoKey.value) {
      _set(_anim.withKey(prop.id, _t.nowMs, v));
      return;
    }
    if (_t.writeRest?.call(prop, v) ?? false) return;
    _set(_anim.withKey(prop.id, _t.nowMs, v));
  }
}

/// A strip covering the clip's source range with diamonds for the selected property and dots for the others.
/// Diamond strip over a source-time window. Used for clip keyframes and audio automation.
class KeyStrip extends StatelessWidget {
  const KeyStrip({
    super.key,
    required this.anim,
    required this.inMs,
    required this.outMs,
    required this.prop,
    required this.sourceMs,
    required this.selected,
    required this.onSeek,
    required this.onSelect,
    required this.onMove,
    this.marked = const {},
    this.multi = false,
  });
  final ClipAnim anim;
  final int inMs, outMs;
  final String prop;
  final int sourceMs;
  final int? selected;

  /// Keys picked for a group edit.
  final Set<int> marked;

  /// Group editing: a drag reports the raw time and the caller keeps the group in order.
  final bool multi;
  final ValueChanged<int> onSeek;
  final ValueChanged<int?> onSelect;
  final void Function(int index, int ms) onMove;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth;
      final range = max(1, outMs - inMs);
      double xOf(int ms) => (ms - inMs) / range * w;
      int msOf(double x) => (inMs + (x / w).clamp(0.0, 1.0) * range).round();
      final keys = anim.keys(prop);
      int? nearest(double x) {
        int? best;
        var d = 22.0;
        for (var i = 0; i < keys.length; i++) {
          if (keys[i].ms < inMs || keys[i].ms > outMs) continue;
          final dd = (xOf(keys[i].ms) - x).abs();
          if (dd < d) {
            d = dd;
            best = i;
          }
        }
        return best;
      }

      int? dragging;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final i = nearest(d.localPosition.dx);
          if (i != null) {
            onSelect(i);
            onSeek(keys[i].ms);
          } else {
            onSelect(null);
            onSeek(msOf(d.localPosition.dx));
          }
        },
        onHorizontalDragStart: (d) => dragging = nearest(d.localPosition.dx),
        onHorizontalDragUpdate: (d) {
          final i = dragging;
          if (i == null) {
            onSeek(msOf(d.localPosition.dx));
            return;
          }
          if (multi) {
            onMove(i, msOf(d.localPosition.dx));
            return;
          }
          final lo = i == 0 ? inMs : keys[i - 1].ms + 20;
          final hi = i == keys.length - 1 ? outMs : keys[i + 1].ms - 20;
          onMove(i, msOf(d.localPosition.dx).clamp(lo, max(lo, hi)));
        },
        child: CustomPaint(
          size: Size(w, 44),
          painter: _StripPainter(
            anim,
            prop,
            sourceMs,
            selected,
            inMs,
            range,
            marked,
          ),
        ),
      );
    },
  );
}

class _StripPainter extends CustomPainter {
  _StripPainter(
    this.anim,
    this.prop,
    this.sourceMs,
    this.selected,
    this.start,
    this.range, [
    this.marked = const {},
  ]);
  final ClipAnim anim;
  final String prop;
  final int sourceMs, start, range;
  final int? selected;
  final Set<int> marked;

  void diamond(Canvas canvas, Offset c, double r, Paint paint) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy - r)
        ..lineTo(c.dx + r, c.dy)
        ..lineTo(c.dx, c.dy + r)
        ..lineTo(c.dx - r, c.dy)
        ..close(),
      paint,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    // A zoomed strip shows part of the item; keys outside it are not drawn past its edges.
    canvas.clipRect(Offset.zero & size);
    final mid = size.height / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, mid - 10, size.width, 20),
        const Radius.circular(6),
      ),
      Paint()..color = pikoElevated,
    );
    double xOf(int ms) => (ms - start) / range * size.width;
    for (final e in anim.tracks.entries) {
      if (e.key == prop) continue;
      for (final k in e.value) {
        canvas.drawCircle(
          Offset(xOf(k.ms), mid),
          2.5,
          Paint()..color = pikoFaint,
        );
      }
    }
    final keys = anim.keys(prop);
    for (final (i, k) in keys.indexed) {
      final isSel = i == selected || marked.contains(i);
      final c = Offset(xOf(k.ms), mid);
      diamond(
        canvas,
        c,
        isSel ? 10 : 8,
        Paint()..color = isSel ? pikoLime : pikoText,
      );
      diamond(
        canvas,
        c,
        isSel ? 10 : 8,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = pikoBackground
          ..strokeWidth = 1.5,
      );
    }
    final px = xOf(sourceMs.clamp(start, start + range));
    canvas.drawLine(
      Offset(px, 2),
      Offset(px, size.height - 2),
      Paint()
        ..color = pikoText
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_StripPainter o) =>
      o.anim != anim ||
      o.prop != prop ||
      o.sourceMs != sourceMs ||
      o.selected != selected;
}

/// Small plot of an easing curve.
class _CurvePreview extends StatelessWidget {
  const _CurvePreview({required this.interp});
  final Interp interp;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(120, 72),
    painter: _CurvePainter(interp, null, const []),
  );
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.interp, this.bz, this.handles);
  final Interp interp;
  final List<double>? bz;
  final List<Offset> handles;
  static const lo = -.4, hi = 1.4;

  Offset at(Size s, double t, double v) =>
      Offset(t * s.width, s.height - (v - lo) / (hi - lo) * s.height);

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(8)),
      Paint()..color = pikoElevated,
    );
    final guide = Paint()..color = pikoBorder;
    canvas.drawLine(at(s, 0, 0), at(s, 1, 0), guide);
    canvas.drawLine(at(s, 0, 1), at(s, 1, 1), guide);
    final path = Path();
    for (var i = 0; i <= 80; i++) {
      final t = i / 80;
      final p = at(s, t, easeValue(interp, bz, t));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = pikoLime,
    );
    if (bz != null) {
      final p0 = at(s, 0, 0), p1 = at(s, 1, 1);
      final h1 = at(s, bz![0], bz![1]), h2 = at(s, bz![2], bz![3]);
      final line = Paint()
        ..color = pikoMuted
        ..strokeWidth = 1.5;
      canvas.drawLine(p0, h1, line);
      canvas.drawLine(p1, h2, line);
      for (final h in [h1, h2]) {
        canvas.drawCircle(h, 7, Paint()..color = pikoText);
      }
    }
  }

  @override
  bool shouldRepaint(_CurvePainter o) => o.interp != interp || o.bz != bz;
}

/// Drag the two handles to shape a custom cubic Bézier easing.
class BezierEditor extends StatelessWidget {
  const BezierEditor({
    super.key,
    required this.handles,
    required this.onChanged,
  });
  final List<double> handles;
  final ValueChanged<List<double>> onChanged;
  static const _size = Size(160, 140);

  Offset _pos(int i) {
    final x = handles[i * 2], y = handles[i * 2 + 1];
    return Offset(
      x * _size.width,
      _size.height -
          (y - _CurvePainter.lo) /
              (_CurvePainter.hi - _CurvePainter.lo) *
              _size.height,
    );
  }

  @override
  Widget build(BuildContext context) {
    var active = -1;
    return GestureDetector(
      onPanStart: (d) {
        final d0 = (_pos(0) - d.localPosition).distance,
            d1 = (_pos(1) - d.localPosition).distance;
        active = min(d0, d1) < 30 ? (d0 <= d1 ? 0 : 1) : -1;
      },
      onPanUpdate: (d) {
        if (active < 0) return;
        final x = (d.localPosition.dx / _size.width).clamp(0.0, 1.0).toDouble();
        final y =
            (_CurvePainter.lo +
                    (1 - d.localPosition.dy / _size.height) *
                        (_CurvePainter.hi - _CurvePainter.lo))
                .clamp(_CurvePainter.lo, _CurvePainter.hi)
                .toDouble();
        final next = [...handles];
        next[active * 2] = double.parse(x.toStringAsFixed(3));
        next[active * 2 + 1] = double.parse(y.toStringAsFixed(3));
        onChanged(next);
      },
      onPanEnd: (_) => active = -1,
      child: CustomPaint(
        size: _size,
        painter: _CurvePainter(Interp.bezier, handles, const []),
      ),
    );
  }
}

/// "Copy animation" / "Paste animation": every keyed property of one item onto another.
class _AnimCopyRow extends StatelessWidget {
  const _AnimCopyRow({required this.target});
  final KeyTarget target;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AnimCopy?>(
    valueListenable: animClipboard,
    builder: (context, copied, _) {
      final t = target;
      final n = copied?.countFor(t.props, t.kind) ?? 0;
      return Wrap(
        spacing: sp8,
        children: [
          TextButton.icon(
            key: const ValueKey('anim-copy'),
            onPressed: t.anim.isEmpty
                ? null
                : () {
                    final c = AnimCopy.of(
                      t.anim,
                      t.props,
                      t.inMs,
                      t.outMs,
                      t.kind,
                    );
                    animClipboard.value = c;
                    showMessage(
                      context,
                      c == null
                          ? 'No keyframes inside this ${t.kind} to copy.'
                          : 'Animation copied. Select another item and tap Paste animation.',
                    );
                  },
            icon: const Icon(Icons.copy_all_rounded, size: 18),
            label: const Text('Copy animation'),
          ),
          TextButton.icon(
            key: const ValueKey('anim-paste'),
            onPressed: n == 0
                ? null
                : () => t.onChanged(
                    copied!.pasteOn(t.anim, t.props, t.inMs, t.outMs, t.kind),
                  ),
            icon: const Icon(Icons.content_paste_go_rounded, size: 18),
            label: Text(
              copied == null || n == 0
                  ? 'Paste animation'
                  : 'Paste animation ($n)',
            ),
          ),
        ],
      );
    },
  );
}
