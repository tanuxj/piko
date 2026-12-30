import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

class OverlayAnimationControls extends StatelessWidget {
  const OverlayAnimationControls({
    super.key,
    required this.value,
    required this.visibleUs,
    required this.onChanged,
  });
  final OverlayAnimation value;
  final int visibleUs;
  final ValueChanged<OverlayAnimation> onChanged;
  String seconds(int us) => '${(us / 1000000).toStringAsFixed(2)} s';

  Widget phase(bool entrance) {
    final effect = entrance ? value.enter : value.exit;
    final duration = entrance ? value.enterMs : value.exitMs;
    final edge = entrance ? value.enterEdge : value.exitEdge;
    final name = entrance ? 'Entrance' : 'Exit';
    void changeEffect(OverlayEffect v) => onChanged(
      entrance ? value.copyWith(enter: v) : value.copyWith(exit: v),
    );
    void changeTime(int v) => onChanged(
      entrance ? value.copyWith(enterMs: v) : value.copyWith(exitMs: v),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          name,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final option in OverlayEffect.values)
              ChoiceChip(
                key: ValueKey('$name-${option.name}'),
                label: Text(option.label),
                selected: effect == option,
                onSelected: (_) => changeEffect(option),
              ),
          ],
        ),
        if (effect != OverlayEffect.none) ...[
          const SizedBox(height: 8),
          Text(
            '${effect == OverlayEffect.fade ? (entrance ? 'Fade in' : 'Fade out') : name} duration - ${seconds(duration * 1000)}',
          ),
          Semantics(
            label: '$name animation duration',
            child: Slider(
              value: duration.toDouble(),
              max: OverlayAnimation.maxDurationMs.toDouble(),
              divisions: 200,
              label: seconds(duration * 1000),
              onChanged: (v) => changeTime(v.round()),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final ms in [250, 500, 1000, 2000])
                ActionChip(
                  key: ValueKey('$name-$ms'),
                  label: Text(seconds(ms * 1000)),
                  onPressed: () => changeTime(ms),
                ),
            ],
          ),
          if (duration == 0)
            const Text(
              'Zero seconds makes this change instant.',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            ),
          if (effect == OverlayEffect.slide) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final direction in OverlayEdge.values)
                  ChoiceChip(
                    key: ValueKey('$name-${direction.name}'),
                    label: Text(
                      '${entrance ? 'From' : 'To'} ${direction.name}',
                    ),
                    selected: edge == direction,
                    onSelected: (_) => onChanged(
                      entrance
                          ? value.copyWith(enterEdge: direction)
                          : value.copyWith(exitEdge: direction),
                    ),
                  ),
              ],
            ),
          ],
          if (effect == OverlayEffect.zoom)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Zoom uses a small, centered picture and a fade.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
            ),
        ],
        const SizedBox(height: 20),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fit = value.effective(visibleUs);
    final wantedIn = value.enter == OverlayEffect.none
        ? 0
        : value.enterMs * 1000;
    final wantedOut = value.exit == OverlayEffect.none
        ? 0
        : value.exitMs * 1000;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Choose how the picture appears and leaves. Apply, then press Play to preview.',
          style: TextStyle(color: pikoMuted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final effect in [
              OverlayEffect.fade,
              OverlayEffect.slide,
              OverlayEffect.zoom,
            ])
              ActionChip(
                label: Text('${effect.label} both'),
                onPressed: () => onChanged(
                  value.copyWith(
                    enter: effect,
                    exit: effect,
                    enterMs: value.enterMs == 0 ? 500 : value.enterMs,
                    exitMs: value.exitMs == 0 ? 500 : value.exitMs,
                  ),
                ),
              ),
            TextButton(
              onPressed: () => onChanged(const OverlayAnimation()),
              child: const Text('Reset animation'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        phase(true),
        phase(false),
        if (visibleUs == 0)
          const Text(
            'The overlay is outside the video. Move its start inside the project to see the animation.',
            style: TextStyle(color: pikoMuted, fontSize: 12),
          )
        else if (fit.enterUs != wantedIn || fit.exitUs != wantedOut)
          Text(
            'Using ${seconds(fit.enterUs)} in / ${seconds(fit.exitUs)} out to fit ${seconds(visibleUs)} visible. Your chosen durations stay saved.',
            style: const TextStyle(color: pikoLime, fontSize: 12),
          ),
        const SizedBox(height: 12),
        const Text(
          'These controls affect the picture. Overlay sound keeps its chosen level. Position in preview shows the resting view.',
          style: TextStyle(color: pikoMuted, fontSize: 12),
        ),
      ],
    );
  }
}

class OverlayAnimationSheet extends StatefulWidget {
  const OverlayAnimationSheet({super.key, required this.project});
  final PikoProject project;
  @override
  State<OverlayAnimationSheet> createState() => _OverlayAnimationSheetState();
}

class _OverlayAnimationSheetState extends State<OverlayAnimationSheet> {
  late OverlayAnimation _draft = widget.project.overlay!.animation;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .87,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Animate overlay',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel overlay animation',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OverlayAnimationControls(
              value: _draft,
              visibleUs: widget.project.overlay!.visibleUs(
                widget.project.timeline.durationUs,
              ),
              onChanged: (v) => setState(() => _draft = v),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, _draft),
              child: const Text('Apply animation'),
            ),
          ],
        ),
      ),
    ),
  );
}
