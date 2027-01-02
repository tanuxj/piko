import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/project.dart';
import 'kit.dart';
import 'theme.dart';

/// Add, reorder, toggle, edit, duplicate and remove the GPU effects on a clip.
class EffectStackSection extends StatefulWidget {
  const EffectStackSection({
    super.key,
    required this.editor,
    required this.clip,
  });
  final EditorController editor;
  final TimelineClip clip;
  @override
  State<EffectStackSection> createState() => _EffectStackSectionState();
}

class _EffectStackSectionState extends State<EffectStackSection> {
  FxCategory _category = FxCategory.blur;
  int? _open;

  List<EffectInstance> get _stack => widget.clip.stack;
  void _set(List<EffectInstance> s, {List<int?>? origin}) =>
      widget.editor.updateStack(widget.clip.id, s, origin: origin);

  void _move(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _stack.length) return;
    final next = [..._stack];
    final e = next.removeAt(i);
    next.insert(j, e);
    setState(() => _open = j);
    final origin = <int?>[for (var n = 0; n < _stack.length; n++) n];
    origin[i] = j;
    origin[j] = i;
    _set(next, origin: origin);
  }

  @override
  Widget build(BuildContext context) {
    final stack = _stack;
    final full = stack.length >= EffectInstance.maxPerClip;
    if (_open != null && _open! >= stack.length) _open = null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: sp8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Effect stack  ${stack.length}/${EffectInstance.maxPerClip}',
                style: const TextStyle(color: pikoMuted, fontSize: 13),
              ),
            ),
          ],
        ),
        ChipStrip(
          height: 44,
          children: [
            for (final c in FxCategory.values)
              PickChip(
                label: c.label,
                selected: c == _category,
                onTap: () => setState(() => _category = c),
              ),
          ],
        ),
        SizedBox(
          height: 96,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final d in effectDefs.where((d) => d.category == _category))
                Padding(
                  padding: const EdgeInsets.only(right: sp8),
                  child: _EffectTile(
                    def: d,
                    enabled: !full,
                    onTap: () {
                      setState(() => _open = stack.length);
                      _set([...stack, EffectInstance(d.id)]);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: sp8),
        for (final (i, e) in stack.indexed) _row(i, e),
        if (stack.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: sp8),
            child: Text(
              'No effects yet. Effects run top to bottom.',
              style: TextStyle(color: pikoFaint, fontSize: 13),
            ),
          ),
      ],
    );
  }

  Widget _row(int i, EffectInstance e) {
    final def = effectDef(e.id)!;
    final open = _open == i;
    void edit(EffectInstance n) {
      final next = [..._stack];
      next[i] = n;
      _set(next);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: sp4),
      decoration: BoxDecoration(
        color: pikoElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: open ? pikoLime : pikoBorder),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _open = open ? null : i),
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  IconButton(
                    tooltip: e.enabled
                        ? 'Disable ${def.label}'
                        : 'Enable ${def.label}',
                    onPressed: () => edit(e.copyWith(enabled: !e.enabled)),
                    icon: Icon(
                      e.enabled
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_outlined,
                      size: 20,
                      color: e.enabled ? pikoLime : pikoFaint,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      def.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: e.enabled ? pikoText : pikoFaint),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Move up',
                    onPressed: i == 0 ? null : () => _move(i, -1),
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    onPressed: i == _stack.length - 1
                        ? null
                        : () => _move(i, 1),
                    icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                  ),
                ],
              ),
            ),
          ),
          if (open) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: sp8),
              child: Column(
                children: [
                  LabeledSlider(
                    label: def.amountLabel,
                    labelWidth: 96,
                    value: e.amount,
                    min: 0,
                    max: 1,
                    display: '${(e.amount * 100).round()}',
                    onChanged: (v) => edit(e.copyWith(amount: v)),
                  ),
                  if (def.p2Label != null)
                    LabeledSlider(
                      label: def.p2Label!,
                      labelWidth: 96,
                      value: e.p2,
                      min: 0,
                      max: 1,
                      display: '${(e.p2 * 100).round()}',
                      onChanged: (v) => edit(e.copyWith(p2: v)),
                    ),
                  Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: _stack.length >= EffectInstance.maxPerClip
                            ? null
                            : () {
                                final next = [..._stack]..insert(i + 1, e);
                                setState(() => _open = i + 1);
                                _set(
                                  next,
                                  origin: [
                                    for (var n = 0; n <= _stack.length; n++)
                                      n <= i ? n : (n == i + 1 ? i : n - 1),
                                  ],
                                );
                              },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Duplicate'),
                      ),
                      TextButton.icon(
                        onPressed: () => edit(EffectInstance(e.id)),
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Reset'),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: pikoDanger,
                        ),
                        onPressed: () {
                          setState(() => _open = null);
                          _set(
                            [..._stack]..removeAt(i),
                            origin: [
                              for (var n = 0; n < _stack.length; n++)
                                if (n != i) n,
                            ],
                          );
                        },
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('Remove'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

IconData effectIcon(EffectDef d) => switch (d.id) {
  'invert' => Icons.invert_colors_rounded,
  'halftone' => Icons.grain_rounded,
  'crt' => Icons.tv_rounded,
  'nightVision' => Icons.nightlight_round,
  'thermal' => Icons.thermostat_rounded,
  'lensFlare' => Icons.flare_rounded,
  'lightLeak' => Icons.wb_twilight_rounded,
  'rainbow' => Icons.looks_rounded,
  'tile' => Icons.grid_view_rounded,
  'prism' => Icons.change_history_rounded,
  'dreamy' => Icons.cloud_outlined,
  'jelly' => Icons.waves_rounded,
  'spinZoom' => Icons.screen_rotation_alt_rounded,
  'trail' => Icons.auto_awesome_motion_rounded,
  'vhs' => Icons.videocam_outlined,
  'bloom' || 'glow' || 'halation' => Icons.wb_sunny_outlined,
  'pixelate' => Icons.apps_rounded,
  'mirror' || 'kaleidoscope' => Icons.flip_rounded,
  'cameraShake' || 'zoomPulse' => Icons.vibration_rounded,
  'strobe' || 'cameraFlash' => Icons.flash_on_rounded,
  _ => switch (d.category) {
    FxCategory.blur => Icons.blur_on_rounded,
    FxCategory.cinematic => Icons.movie_filter_outlined,
    FxCategory.stylized => Icons.palette_outlined,
    FxCategory.distortion => Icons.bubble_chart_outlined,
    FxCategory.camera => Icons.camera_alt_outlined,
    FxCategory.lighting => Icons.light_mode_outlined,
    FxCategory.utility => Icons.tune_rounded,
  },
};

/// One effect in the picker: icon over a name; tap to add it to the stack.
class _EffectTile extends StatelessWidget {
  const _EffectTile({
    required this.def,
    required this.enabled,
    required this.onTap,
  });
  final EffectDef def;
  final bool enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label: 'Add ${def.label}',
    child: InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 84,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: pikoSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: pikoBorder),
        ),
        child: ExcludeSemantics(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                effectIcon(def),
                size: 26,
                color: enabled ? pikoLime : pikoDisabled,
              ),
              const SizedBox(height: 6),
              Text(
                def.label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: pikoCaption.copyWith(
                  fontSize: 10,
                  letterSpacing: .2,
                  color: enabled ? pikoText : pikoDisabled,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
