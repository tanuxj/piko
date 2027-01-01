import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'kit.dart';
import 'theme.dart';

String _pct(double v) => '${(v * 100).round()}%';

/// Shape mask: where the clip shows. Used for video clips and for the overlay layer.
class MaskEditor extends StatelessWidget {
  const MaskEditor({
    super.key,
    required this.mask,
    required this.onChanged,
    this.hint,
    this.onTrack,
  });
  final ClipMask? mask;
  final ValueChanged<ClipMask?> onChanged;
  final String? hint;

  /// Makes the mask follow something in the clip (null hides the button).
  final VoidCallback? onTrack;

  @override
  Widget build(BuildContext context) {
    final m = mask;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            PickChip(
              label: 'Off',
              selected: m == null,
              onTap: () => onChanged(null),
            ),
            for (final s in MaskShape.values)
              PickChip(
                key: ValueKey('mask-shape-${s.name}'),
                label: s.label,
                selected: m?.shape == s,
                onTap: () => onChanged(
                  s == MaskShape.pen
                      ? (m ?? const ClipMask()).asPen()
                      : (m ?? const ClipMask()).copyWith(shape: s),
                ),
              ),
          ],
        ),
        if (m != null && m.shape == MaskShape.pen) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'Drag the dots on the preview. Tap a + to add a dot, long-press a dot to remove it.',
              style: TextStyle(fontSize: 12, color: pikoMuted),
            ),
          ),
          Row(
            children: [
              const Expanded(
                child: Text('Smooth curve', style: TextStyle(fontSize: 13)),
              ),
              Switch(
                key: const ValueKey('mask-smooth'),
                value: m.smooth,
                onChanged: (v) => onChanged(m.copyWith(smooth: v)),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('mask-pen-reset'),
              onPressed: () => onChanged(m.copyWith(points: defaultPenPoints)),
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Reset shape'),
            ),
          ),
        ],
        if (m != null) ...[
          LabeledSlider(
            label: 'Left-right',
            labelWidth: 96,
            value: m.x,
            min: 0,
            max: 1,
            display: _pct(m.x),
            onChanged: (v) => onChanged(m.copyWith(x: v)),
          ),
          LabeledSlider(
            label: 'Up-down',
            labelWidth: 96,
            value: m.y,
            min: 0,
            max: 1,
            display: _pct(m.y),
            onChanged: (v) => onChanged(m.copyWith(y: v)),
          ),
          if (m.shape == MaskShape.rect ||
              m.shape == MaskShape.ellipse ||
              m.shape == MaskShape.pen)
            LabeledSlider(
              label: 'Width',
              labelWidth: 96,
              value: m.w.clamp(.02, 2.0).toDouble(),
              min: .02,
              max: 2,
              display: _pct(m.w),
              onChanged: (v) => onChanged(m.copyWith(w: v)),
            ),
          if (m.shape != MaskShape.linear)
            LabeledSlider(
              label: 'Height',
              labelWidth: 96,
              value: m.h.clamp(.02, 2.0).toDouble(),
              min: .02,
              max: 2,
              display: _pct(m.h),
              onChanged: (v) => onChanged(m.copyWith(h: v)),
            ),
          LabeledSlider(
            label: 'Angle',
            labelWidth: 96,
            value: m.rotation,
            min: -180,
            max: 180,
            display: '${m.rotation.round()}°',
            onChanged: (v) =>
                onChanged(m.copyWith(rotation: v.roundToDouble())),
          ),
          LabeledSlider(
            label: 'Soft edge',
            labelWidth: 96,
            value: m.feather,
            min: 0,
            max: 1,
            display: _pct(m.feather),
            onChanged: (v) => onChanged(m.copyWith(feather: v)),
          ),
          LabeledSlider(
            label: 'Strength',
            labelWidth: 96,
            value: m.strength,
            min: 0,
            max: 1,
            display: _pct(m.strength),
            onChanged: (v) => onChanged(m.copyWith(strength: v)),
          ),
          if (onTrack != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('mask-track'),
                onPressed: onTrack,
                icon: const Icon(Icons.my_location_rounded, size: 18),
                label: const Text('Track motion'),
              ),
            ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Invert (show outside)',
                  style: TextStyle(fontSize: 13),
                ),
              ),
              Switch(
                key: const ValueKey('mask-invert'),
                value: m.invert,
                onChanged: (v) => onChanged(m.copyWith(invert: v)),
              ),
            ],
          ),
        ],
        if (hint != null)
          Text(hint!, style: const TextStyle(fontSize: 11, color: pikoMuted)),
      ],
    );
  }
}

/// Green or blue screen removal.
class KeyEditor extends StatelessWidget {
  const KeyEditor({super.key, required this.keyValue, required this.onChanged});
  final ChromaKey? keyValue;
  final ValueChanged<ChromaKey?> onChanged;

  static Color _swatch(int argb) => Color(argb);

  /// Hue (0..360) of a colour, for the custom slider.
  static double hueOf(int argb) => HSVColor.fromColor(Color(argb)).hue;
  static int colorOfHue(double hue) =>
      HSVColor.fromAHSV(1, hue, .9, .75).toColor().toARGB32();

  @override
  Widget build(BuildContext context) {
    final k = keyValue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            PickChip(
              label: 'Off',
              selected: k == null,
              onTap: () => onChanged(null),
            ),
            PickChip(
              label: 'Green screen',
              selected: k?.color == ChromaKey.green,
              onTap: () => onChanged(
                (k ?? const ChromaKey()).copyWith(color: ChromaKey.green),
              ),
            ),
            PickChip(
              label: 'Blue screen',
              selected: k?.color == ChromaKey.blue,
              onTap: () => onChanged(
                (k ?? const ChromaKey()).copyWith(color: ChromaKey.blue),
              ),
            ),
          ],
        ),
        if (k != null) ...[
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(right: 12, left: 4),
                decoration: BoxDecoration(
                  color: _swatch(k.color),
                  shape: BoxShape.circle,
                  border: Border.all(color: pikoBorder),
                ),
              ),
              Expanded(
                child: LabeledSlider(
                  key: const ValueKey('key-hue'),
                  label: 'Colour',
                  labelWidth: 64,
                  value: hueOf(k.color),
                  min: 0,
                  max: 360,
                  display: '${hueOf(k.color).round()}°',
                  onChanged: (v) => onChanged(k.copyWith(color: colorOfHue(v))),
                ),
              ),
            ],
          ),
          LabeledSlider(
            label: 'Range',
            labelWidth: 96,
            value: k.similarity,
            min: 0,
            max: 1,
            display: _pct(k.similarity),
            onChanged: (v) => onChanged(k.copyWith(similarity: v)),
          ),
          LabeledSlider(
            label: 'Soft edge',
            labelWidth: 96,
            value: k.smoothness,
            min: 0,
            max: 1,
            display: _pct(k.smoothness),
            onChanged: (v) => onChanged(k.copyWith(smoothness: v)),
          ),
          LabeledSlider(
            label: 'Remove tint',
            labelWidth: 96,
            value: k.spill,
            min: 0,
            max: 1,
            display: _pct(k.spill),
            onChanged: (v) => onChanged(k.copyWith(spill: v)),
          ),
          const Text(
            'Works best on an evenly lit, single-colour screen. Put the keyed clip on the Overlay layer to see another clip through it; on the main track the removed area is black.',
            style: TextStyle(fontSize: 11, color: pikoMuted),
          ),
        ],
      ],
    );
  }
}

/// Pick a range of colours and change only those: hue shift, saturation, brightness.
class QualifierEditor extends StatelessWidget {
  const QualifierEditor({
    super.key,
    required this.qual,
    required this.onChanged,
  });
  final ClipQualifier? qual;
  final ValueChanged<ClipQualifier?> onChanged;

  static const _picks = <(String, double)>[
    ('Red', 0),
    ('Orange', 30),
    ('Yellow', 55),
    ('Green', 120),
    ('Cyan', 180),
    ('Blue', 220),
    ('Purple', 275),
    ('Pink', 320),
  ];

  @override
  Widget build(BuildContext context) {
    final q = qual;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipStrip(
          children: [
            PickChip(
              label: 'Off',
              selected: q == null,
              onTap: () => onChanged(null),
            ),
            for (final (label, hue) in _picks)
              PickChip(
                label: label,
                selected: q != null && (q.hue - hue).abs() < 1,
                onTap: () =>
                    onChanged((q ?? const ClipQualifier()).copyWith(hue: hue)),
              ),
          ],
        ),
        if (q != null) ...[
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(right: 12, left: 4),
                decoration: BoxDecoration(
                  color: HSVColor.fromAHSV(1, q.hue, .85, .85).toColor(),
                  shape: BoxShape.circle,
                  border: Border.all(color: pikoBorder),
                ),
              ),
              Expanded(
                child: LabeledSlider(
                  key: const ValueKey('qual-hue'),
                  label: 'Colour',
                  labelWidth: 64,
                  value: q.hue,
                  min: 0,
                  max: 360,
                  display: '${q.hue.round()}°',
                  onChanged: (v) =>
                      onChanged(q.copyWith(hue: v.roundToDouble())),
                ),
              ),
            ],
          ),
          LabeledSlider(
            label: 'Range',
            labelWidth: 96,
            value: q.width,
            min: 5,
            max: 180,
            display: '±${q.width.round()}°',
            onChanged: (v) => onChanged(q.copyWith(width: v.roundToDouble())),
          ),
          LabeledSlider(
            label: 'Soft edge',
            labelWidth: 96,
            value: q.softness,
            min: 0,
            max: 1,
            display: _pct(q.softness),
            onChanged: (v) => onChanged(q.copyWith(softness: v)),
          ),
          LabeledSlider(
            label: 'Ignore greys',
            labelWidth: 96,
            value: q.satFloor,
            min: 0,
            max: 1,
            display: _pct(q.satFloor),
            onChanged: (v) => onChanged(q.copyWith(satFloor: v)),
          ),
          const Divider(height: 16),
          LabeledSlider(
            label: 'Shift hue',
            labelWidth: 96,
            value: q.hueShift,
            min: -180,
            max: 180,
            display: '${q.hueShift.round()}°',
            onChanged: (v) =>
                onChanged(q.copyWith(hueShift: v.roundToDouble())),
          ),
          LabeledSlider(
            label: 'Saturation',
            labelWidth: 96,
            value: q.satGain,
            min: 0,
            max: 2,
            display: _pct(q.satGain),
            onChanged: (v) => onChanged(q.copyWith(satGain: v)),
          ),
          LabeledSlider(
            label: 'Brightness',
            labelWidth: 96,
            value: q.lumGain,
            min: -1,
            max: 1,
            display:
                '${q.lumGain >= 0 ? '+' : ''}${(q.lumGain * 100).round()}%',
            onChanged: (v) => onChanged(q.copyWith(lumGain: v)),
          ),
          const Text(
            'Only the colours you picked change; the rest of the picture is untouched. Nothing happens until you shift hue, saturation or brightness.',
            style: TextStyle(fontSize: 11, color: pikoMuted),
          ),
        ],
      ],
    );
  }
}
