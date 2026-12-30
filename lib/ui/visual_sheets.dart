import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

/// What the transition sheet returns: [durationMs] 0 means a plain cut.
class TransitionChoice {
  const TransitionChoice(
    this.durationMs, {
    this.kind = TransitionKind.dissolve,
    this.direction = TransitionDirection.left,
  });
  final int durationMs;
  final TransitionKind kind;
  final TransitionDirection direction;
}

class TransitionSheet extends StatefulWidget {
  const TransitionSheet({
    super.key,
    required this.project,
    required this.fromClipId,
  });
  final PikoProject project;
  final String fromClipId;
  @override
  State<TransitionSheet> createState() => _TransitionSheetState();
}

class _TransitionSheetState extends State<TransitionSheet> {
  late final _index = widget.project.clips.indexWhere(
    (c) => c.id == widget.fromClipId,
  );
  late final _left = widget.project.clips[_index];
  late final _right = widget.project.clips[_index + 1];
  late final _cap = min(
    VideoTransition.maxDurationMs,
    min(_left.durationMs, _right.durationMs),
  );
  late bool _dissolve = widget.project.transitionAfter(_left.id) != null;
  late TransitionKind _kind =
      widget.project.transitionAfter(_left.id)?.kind ?? TransitionKind.dissolve;
  late TransitionDirection _direction =
      widget.project.transitionAfter(_left.id)?.direction ??
      TransitionDirection.left;
  late int _duration =
      widget.project.transitionAfter(_left.id)?.durationMs ??
      min(500, max(1, _cap));
  String _seconds(int ms) =>
      '${(ms / 1000).toStringAsFixed(ms % 100 == 0 ? 1 : 3)} s';
  @override
  Widget build(BuildContext context) {
    final draft = widget.project.copyWith(
      transitions: [
        ...widget.project.transitions.where((t) => t.fromClipId != _left.id),
        if (_dissolve)
          VideoTransition(
            fromClipId: _left.id,
            toClipId: _right.id,
            durationMs: _duration,
            kind: _kind,
            direction: _direction,
          ),
      ],
    );
    final effective = draft.timeline.overlapsMs[_index + 1];
    final nextDuration = draft.durationMs;
    final sliderMax = max(_duration, max(1, _cap));
    final sliderMin = min(100, min(_duration, sliderMax));
    return _Sheet(
      title: 'Between your clips.',
      children: [
        Text(
          '${widget.project.assetFor(_left).name} → ${widget.project.assetFor(_right).name}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: pikoMuted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Cut'),
              selected: !_dissolve,
              onSelected: (_) => setState(() => _dissolve = false),
            ),
            for (final kind in TransitionKind.values)
              ChoiceChip(
                label: Text(kind.label),
                selected: _dissolve && _kind == kind,
                onSelected: _cap == 0
                    ? null
                    : (_) => setState(() {
                        _dissolve = true;
                        _kind = kind;
                      }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          _dissolve ? _kind.help : 'Switch straight to the next clip.',
          style: const TextStyle(fontSize: 12),
        ),
        if (_dissolve && _kind.directional) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final d in TransitionDirection.values)
                ChoiceChip(
                  label: Text(d.label),
                  selected: _direction == d,
                  onSelected: (_) => setState(() => _direction = d),
                ),
            ],
          ),
        ],
        if (_dissolve) ...[
          const SizedBox(height: 16),
          Text(
            'Duration · ${_seconds(_duration)}',
            style: const TextStyle(fontSize: 12),
          ),
          Slider(
            key: const ValueKey('transition-duration'),
            value: _duration.toDouble(),
            min: sliderMin.toDouble(),
            max: sliderMax.toDouble(),
            divisions: max(1, (sliderMax - sliderMin) ~/ 50),
            semanticFormatterCallback: (value) => _seconds(value.round()),
            onChanged: (value) => setState(() => _duration = value.round()),
          ),
          if (effective != _duration)
            Text(
              'Uses ${_seconds(effective)} to fit these clips. Your chosen duration stays saved.',
              style: const TextStyle(color: pikoMuted, fontSize: 11),
            ),
        ],
        if (_cap == 0)
          const Text(
            'These clips are too short for a dissolve.',
            style: TextStyle(color: pikoMuted),
          ),
        const SizedBox(height: 16),
        Text(
          'Timeline: ${_seconds(nextDuration)}${effective > 0 ? ' · ${_seconds(effective)} of overlap' : ''}',
          style: const TextStyle(color: pikoLime, fontSize: 12),
        ),
        const SizedBox(height: 8),
        const Text(
          'Music and voice keep their start times and end with the video. Apply to update preview.',
          style: TextStyle(color: pikoMuted, fontSize: 11),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => setState(() => _dissolve = false),
          child: const Text('Reset to Cut'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _dissolve
                ? TransitionChoice(
                    _duration,
                    kind: _kind,
                    direction: _direction,
                  )
                : const TransitionChoice(0),
          ),
          child: const Text('Apply transition'),
        ),
      ],
    );
  }
}

class EffectsSheet extends StatefulWidget {
  const EffectsSheet({super.key, required this.initial});
  final ClipFx initial;
  @override
  State<EffectsSheet> createState() => _EffectsSheetState();
}

class _EffectsSheetState extends State<EffectsSheet> {
  late ClipFx _draft = widget.initial;
  @override
  Widget build(BuildContext context) => _Sheet(
    title: 'Give it a look.',
    children: [
      const Text(
        'Filters and film effects for this clip. Apply to update the video.',
        style: TextStyle(color: pikoMuted, fontSize: 12),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [
          for (final look in FilterLook.values)
            ChoiceChip(
              label: Text(look.label),
              selected: _draft.look == look,
              onSelected: (_) =>
                  setState(() => _draft = _draft.copyWith(look: look)),
            ),
        ],
      ),
      _Adjust(
        label: 'Filter strength',
        value: _draft.lookAmount,
        display: '${(_draft.lookAmount * 100).round()}%',
        onChanged: _draft.look == FilterLook.none
            ? null
            : (v) => setState(() => _draft = _draft.copyWith(lookAmount: v)),
      ),
      _Adjust(
        label: 'Film grain',
        value: _draft.grain,
        display: '${(_draft.grain * 100).round()}%',
        onChanged: (v) => setState(() => _draft = _draft.copyWith(grain: v)),
      ),
      _Adjust(
        label: 'Vignette',
        value: _draft.vignette,
        display: '${(_draft.vignette * 100).round()}%',
        onChanged: (v) => setState(() => _draft = _draft.copyWith(vignette: v)),
      ),
      _Adjust(
        label: 'Blur',
        value: _draft.blur,
        display: '${(_draft.blur * 100).round()}%',
        onChanged: (v) => setState(() => _draft = _draft.copyWith(blur: v)),
      ),
      const SizedBox(height: 8),
      const Text(
        'Reverse playback is not available: the video engine cannot play a clip backwards without re-encoding it.',
        style: TextStyle(color: pikoMuted, fontSize: 11),
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: () => setState(() => _draft = const ClipFx()),
        child: const Text('Reset effects'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _draft),
        child: const Text('Apply effects'),
      ),
    ],
  );
}

class ColorSheet extends StatefulWidget {
  const ColorSheet({super.key, required this.initial});
  final ClipColor initial;
  @override
  State<ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<ColorSheet> {
  late ClipColor _draft = widget.initial;
  void _change(ClipColor value) => setState(() => _draft = value);
  double _step(double value) => (value * 100).round() / 100;
  String _signed(double value) =>
      '${value > 0 ? '+' : ''}${(value * 100).round()}';

  @override
  Widget build(BuildContext context) => _Sheet(
    title: 'Color your clip.',
    children: [
      const Text(
        'Adjust this clip, then Apply to update the video.',
        style: TextStyle(color: pikoMuted, fontSize: 12),
      ),
      _Adjust(
        label: 'Exposure',
        value: _draft.exposure,
        min: -2,
        max: 2,
        display:
            '${_draft.exposure > 0 ? '+' : ''}${_draft.exposure.toStringAsFixed(2)}',
        onChanged: (v) =>
            _change(_draft.copyWith(exposure: (v * 20).round() / 20)),
      ),
      const Text(
        'Darker to brighter',
        style: TextStyle(color: pikoMuted, fontSize: 11),
      ),
      _Adjust(
        label: 'Contrast',
        value: _draft.contrast,
        min: -1,
        max: 1,
        display: _signed(_draft.contrast),
        onChanged: (v) => _change(_draft.copyWith(contrast: _step(v))),
      ),
      const Text(
        'Softer to stronger light and dark',
        style: TextStyle(color: pikoMuted, fontSize: 11),
      ),
      _Adjust(
        label: 'Saturation',
        value: _draft.saturation,
        min: -1,
        max: 1,
        display: _signed(_draft.saturation),
        onChanged: (v) => _change(_draft.copyWith(saturation: _step(v))),
      ),
      const Text(
        'Black and white to richer color',
        style: TextStyle(color: pikoMuted, fontSize: 11),
      ),
      _Adjust(
        label: 'Warmth',
        value: _draft.warmth,
        min: -1,
        max: 1,
        display: _signed(_draft.warmth),
        onChanged: (v) => _change(_draft.copyWith(warmth: _step(v))),
      ),
      const Text(
        'Cooler blues to warmer reds',
        style: TextStyle(color: pikoMuted, fontSize: 11),
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: () => _change(const ClipColor()),
        child: const Text('Reset color'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _draft),
        child: const Text('Apply color'),
      ),
    ],
  );
}

class TransformSheet extends StatefulWidget {
  const TransformSheet({super.key, required this.initial});
  final ClipTransform initial;
  @override
  State<TransformSheet> createState() => _TransformSheetState();
}

class _TransformSheetState extends State<TransformSheet> {
  late ClipTransform _draft = widget.initial;
  void _change(ClipTransform value) => setState(() => _draft = value);
  @override
  Widget build(BuildContext context) => _Sheet(
    title: 'Frame your shot.',
    children: [
      const Text(
        'Changes apply to this clip. Your original footage is preserved.',
        style: TextStyle(color: pikoMuted, fontSize: 12),
      ),
      if (_draft.motion != null)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Zoom and position are animated. Open Motion to edit their Start and End views.',
            style: TextStyle(color: pikoLime, fontSize: 12),
          ),
        ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _change(
                _draft.copyWith(rotation: (_draft.rotation + 270) % 360),
              ),
              icon: const Icon(Icons.rotate_left),
              label: const Text('Rotate left'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _change(
                _draft.copyWith(rotation: (_draft.rotation + 90) % 360),
              ),
              icon: const Icon(Icons.rotate_right),
              label: const Text('Rotate right'),
            ),
          ),
        ],
      ),
      Text(
        '${_draft.rotation}° clockwise',
        textAlign: TextAlign.center,
        style: const TextStyle(color: pikoMuted, fontSize: 11),
      ),
      _Adjust(
        label: 'Zoom',
        value: _draft.zoom,
        min: .5,
        max: 3,
        display: '${(_draft.zoom * 100).round()}%',
        onChanged: _draft.motion == null
            ? (v) => _change(_draft.copyWith(zoom: v))
            : null,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Flip horizontally'),
        value: _draft.flipHorizontal,
        onChanged: (v) => _change(_draft.copyWith(flipHorizontal: v)),
      ),
      ExpansionTile(
        title: const Text('More controls'),
        tilePadding: EdgeInsets.zero,
        children: [
          _Adjust(
            label: 'Horizontal position',
            value: _draft.x,
            min: -1,
            max: 1,
            onChanged: _draft.motion == null
                ? (v) => _change(_draft.copyWith(x: v))
                : null,
          ),
          _Adjust(
            label: 'Vertical position',
            value: _draft.y,
            min: -1,
            max: 1,
            onChanged: _draft.motion == null
                ? (v) => _change(_draft.copyWith(y: v))
                : null,
          ),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Crop edges before rotation',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            ),
          ),
          _Adjust(
            label: 'Crop left',
            value: _draft.left,
            max: .45,
            onChanged: (v) => _change(_draft.copyWith(left: v)),
          ),
          _Adjust(
            label: 'Crop right',
            value: _draft.right,
            max: .45,
            onChanged: (v) => _change(_draft.copyWith(right: v)),
          ),
          _Adjust(
            label: 'Crop top',
            value: _draft.top,
            max: .45,
            onChanged: (v) => _change(_draft.copyWith(top: v)),
          ),
          _Adjust(
            label: 'Crop bottom',
            value: _draft.bottom,
            max: .45,
            onChanged: (v) => _change(_draft.copyWith(bottom: v)),
          ),
        ],
      ),
      TextButton(
        onPressed: () => _change(const ClipTransform()),
        child: const Text('Reset transform'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _draft),
        child: const Text('Apply transform'),
      ),
    ],
  );
}

class TitleEdit {
  const TitleEdit(this.title);
  final ClipTitle? title;
}

class TitleSheet extends StatefulWidget {
  const TitleSheet({super.key, required this.clip});
  final TimelineClip clip;
  @override
  State<TitleSheet> createState() => _TitleSheetState();
}

class _TitleSheetState extends State<TitleSheet> {
  late final _text = TextEditingController(text: widget.clip.title?.text ?? '');
  late double _size = widget.clip.title?.size ?? 54;
  late double _x = widget.clip.title?.x ?? 0;
  late double _y = widget.clip.title?.y ?? .7;
  late TitleColor _color = widget.clip.title?.color ?? TitleColor.white;
  late bool _bold = widget.clip.title?.bold ?? true;
  late bool _background = widget.clip.title?.background ?? true;
  late TitleLook _look = widget.clip.title?.look ?? const TitleLook();
  late RangeValues _range = _initialRange();
  RangeValues _initialRange() {
    final clip = widget.clip;
    final start = max(
      clip.sourceInMs,
      clip.title?.sourceInMs ?? clip.sourceInMs,
    );
    final end = min(
      clip.sourceOutMs,
      clip.title?.sourceOutMs ?? clip.sourceOutMs,
    );
    return end > start
        ? RangeValues(start.toDouble(), end.toDouble())
        : RangeValues(clip.sourceInMs.toDouble(), clip.sourceOutMs.toDouble());
  }

  bool get _valid =>
      _text.text.trim().isNotEmpty &&
      _text.text.length <= 120 &&
      _text.text.split('\n').length <= 3;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    title: 'Say it on screen.',
    children: [
      TextField(
        controller: _text,
        maxLines: 3,
        maxLength: 120,
        decoration: const InputDecoration(
          labelText: 'Title text',
          hintText: 'Write a title or caption',
        ),
        onChanged: (_) => setState(() {}),
      ),
      if (_text.text.isNotEmpty && !_valid)
        const Text(
          'Use up to 120 characters across three lines.',
          style: TextStyle(color: Colors.amber, fontSize: 12),
        ),
      const SizedBox(height: 12),
      const Text(
        'Style preview',
        style: TextStyle(color: pikoMuted, fontSize: 11),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(top: 6, bottom: 12),
        color: _background ? Colors.black : const Color(0xFF525952),
        child: Text(
          _text.text.isEmpty ? 'Your title' : _text.text,
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: _size / 2,
            color: Color(_look.colorArgb ?? _color.argb),
            fontFamily: _look.font.family,
            letterSpacing: _look.letterSpacing * _size / 2,
            height: _look.lineSpacing,
            fontWeight: _look.weight != null
                ? FontWeight.values[(_look.weight! ~/ 100) - 1]
                : _bold
                ? FontWeight.bold
                : FontWeight.normal,
            shadows: _look.shadow > 0
                ? [
                    Shadow(
                      blurRadius: 4 + 10 * _look.shadow,
                      offset: const Offset(0, 3),
                      color: Colors.black.withValues(alpha: _look.shadow * .8),
                    ),
                  ]
                : null,
          ),
        ),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final color in TitleColor.values)
            ChoiceChip(
              label: Text(color.label),
              selected: _color == color,
              onSelected: (_) => setState(() => _color = color),
            ),
        ],
      ),
      _Adjust(
        label: 'Text size',
        value: _size,
        min: 24,
        max: 108,
        display: _size.round().toString(),
        onChanged: (v) => setState(() => _size = v),
      ),
      Row(
        children: [
          Expanded(
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Bold'),
              value: _bold,
              onChanged: (v) => setState(() => _bold = v!),
            ),
          ),
          Expanded(
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dark background'),
              value: _background,
              onChanged: (v) => setState(() => _background = v!),
            ),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton(
            onPressed: () => setState(() {
              _x = 0;
              _y = -.7;
            }),
            child: const Text('Top'),
          ),
          OutlinedButton(
            onPressed: () => setState(() {
              _x = 0;
              _y = 0;
            }),
            child: const Text('Center'),
          ),
          OutlinedButton(
            onPressed: () => setState(() {
              _x = 0;
              _y = .7;
            }),
            child: const Text('Bottom'),
          ),
        ],
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Font and effects'),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final f in TitleFont.values)
                ChoiceChip(
                  label: Text(f.label, style: TextStyle(fontFamily: f.family)),
                  selected: _look.font == f,
                  onSelected: (_) =>
                      setState(() => _look = _look.copyWith(font: f)),
                ),
            ],
          ),
          _Adjust(
            label: 'Weight',
            value: ((_look.weight ?? (_bold ? 700 : 400)) / 100).toDouble(),
            min: 1,
            max: 9,
            display: '${_look.weight ?? (_bold ? 700 : 400)}',
            onChanged: (v) =>
                setState(() => _look = _look.copyWith(weight: v.round() * 100)),
          ),
          _Adjust(
            label: 'Letter spacing',
            value: _look.letterSpacing,
            min: -.1,
            max: .6,
            display: _look.letterSpacing.toStringAsFixed(2),
            onChanged: (v) =>
                setState(() => _look = _look.copyWith(letterSpacing: v)),
          ),
          _Adjust(
            label: 'Line spacing',
            value: _look.lineSpacing,
            min: .8,
            max: 2,
            display: _look.lineSpacing.toStringAsFixed(2),
            onChanged: (v) =>
                setState(() => _look = _look.copyWith(lineSpacing: v)),
          ),
          _Adjust(
            label: 'Outline',
            value: _look.strokeWidth,
            min: 0,
            max: 12,
            display: _look.strokeWidth.toStringAsFixed(1),
            onChanged: (v) =>
                setState(() => _look = _look.copyWith(strokeWidth: v)),
          ),
          _Adjust(
            label: 'Shadow',
            value: _look.shadow,
            display: _look.shadow.toStringAsFixed(2),
            onChanged: (v) => setState(() => _look = _look.copyWith(shadow: v)),
          ),
        ],
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Animation'),
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('In', style: TextStyle(color: pikoMuted, fontSize: 11)),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final a in TitleAnimation.values)
                ChoiceChip(
                  label: Text(a.label),
                  selected: _look.animIn == a,
                  onSelected: (_) =>
                      setState(() => _look = _look.copyWith(animIn: a)),
                ),
            ],
          ),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Out',
              style: TextStyle(color: pikoMuted, fontSize: 11),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final a in TitleAnimation.values.where(
                (a) => a == TitleAnimation.none || !a.inOnly,
              ))
                ChoiceChip(
                  label: Text(a.label),
                  selected: _look.animOut == a,
                  onSelected: (_) =>
                      setState(() => _look = _look.copyWith(animOut: a)),
                ),
            ],
          ),
          _Adjust(
            label: 'In duration',
            value: _look.animInMs.toDouble(),
            min: 100,
            max: 3000,
            display: '${_look.animInMs} ms',
            onChanged: _look.animIn == TitleAnimation.none
                ? null
                : (v) => setState(
                    () => _look = _look.copyWith(animInMs: v.round()),
                  ),
          ),
          _Adjust(
            label: 'Out duration',
            value: _look.animOutMs.toDouble(),
            min: 100,
            max: 3000,
            display: '${_look.animOutMs} ms',
            onChanged: _look.animOut == TitleAnimation.none
                ? null
                : (v) => setState(
                    () => _look = _look.copyWith(animOutMs: v.round()),
                  ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final e in TitleEasing.values)
                ChoiceChip(
                  label: Text(e.label),
                  selected: _look.easing == e,
                  onSelected: (_) =>
                      setState(() => _look = _look.copyWith(easing: e)),
                ),
            ],
          ),
        ],
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Timing and position'),
        children: [
          _Adjust(
            label: 'Text horizontal position',
            value: _x,
            min: -1,
            max: 1,
            onChanged: (v) => setState(() => _x = v),
          ),
          _Adjust(
            label: 'Text vertical position',
            value: _y,
            min: -1,
            max: 1,
            onChanged: (v) => setState(() => _y = v),
          ),
          Text(
            'SHOW  ${formatTime(widget.clip.timelineUsFor((_range.start.round() - widget.clip.sourceInMs) * 1000) ~/ 1000, precise: true)} → ${formatTime(widget.clip.timelineUsFor((_range.end.round() - widget.clip.sourceInMs) * 1000) ~/ 1000, precise: true)} into clip',
            style: const TextStyle(fontSize: 12),
          ),
          RangeSlider(
            values: _range,
            min: widget.clip.sourceInMs.toDouble(),
            max: widget.clip.sourceOutMs.toDouble(),
            onChanged: (v) {
              if (v.end - v.start >= min(100, widget.clip.sourceDurationMs)) {
                setState(() => _range = v);
              }
            },
          ),
          TextButton(
            onPressed: () => setState(
              () => _range = RangeValues(
                widget.clip.sourceInMs.toDouble(),
                widget.clip.sourceOutMs.toDouble(),
              ),
            ),
            child: const Text('Show for entire clip'),
          ),
        ],
      ),
      const Text(
        'Titles move with this clip. Apply to update the video. Long titles fit automatically.',
        style: TextStyle(color: pikoMuted, fontSize: 11),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: !_valid
            ? null
            : () => Navigator.pop(
                context,
                TitleEdit(
                  ClipTitle(
                    text: _text.text.trim(),
                    sourceInMs: _range.start.round(),
                    sourceOutMs: _range.end.round(),
                    size: _size,
                    x: _x,
                    y: _y,
                    color: _color,
                    bold: _bold,
                    background: _background,
                    look: _look,
                  ),
                ),
              ),
        child: const Text('Apply title'),
      ),
      if (widget.clip.title != null)
        TextButton(
          onPressed: () => Navigator.pop(context, const TitleEdit(null)),
          child: const Text('Remove title'),
        ),
    ],
  );
}

class _Adjust extends StatelessWidget {
  const _Adjust({
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.display,
  });
  final String label;
  final double value, min, max;
  final String? display;
  final ValueChanged<double>? onChanged;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      Text(
        '$label · ${display ?? '${(value * 100).round()}%'}',
        style: const TextStyle(fontSize: 12),
      ),
      Semantics(
        label: label,
        child: Slider(
          value: value,
          min: min,
          max: max,
          onChanged: onChanged,
          semanticFormatterCallback: (value) => value.toStringAsFixed(2),
        ),
      ),
    ],
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .87,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel changes',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    ),
  );
}
