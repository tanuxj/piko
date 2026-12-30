import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';
import 'overlay_animation_sheet.dart';

class OverlaySheet extends StatefulWidget {
  const OverlaySheet({super.key, required this.project});
  final PikoProject project;
  @override
  State<OverlaySheet> createState() => _OverlaySheetState();
}

class _OverlaySheetState extends State<OverlaySheet> {
  late VideoOverlay _draft = widget.project.overlay!;
  MediaAsset get asset => widget.project.overlayAsset!;
  double get aspect => widget.project.frame.width / widget.project.frame.height;
  double get sourceAspect => asset.width / asset.height;
  Widget control(
    String label,
    double value,
    double maximum,
    ValueChanged<double> change, {
    double minimum = 0,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      Semantics(
        label: label.split(' · ').first,
        child: Slider(
          value: value.clamp(minimum, maximum),
          min: minimum,
          max: maximum,
          onChanged: maximum > minimum ? change : null,
        ),
      ),
    ],
  );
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
                    'Video overlay',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel overlay changes',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(asset.name, style: const TextStyle(color: pikoMuted)),
            const SizedBox(height: 16),
            Text(
              'Source · ${formatTime(_draft.sourceInMs, precise: true)} – ${formatTime(_draft.sourceOutMs, precise: true)}',
            ),
            Semantics(
              label: 'Overlay source trim',
              child: RangeSlider(
                values: RangeValues(
                  _draft.sourceInMs.toDouble(),
                  _draft.sourceOutMs.toDouble(),
                ),
                max: asset.durationMs.toDouble(),
                onChanged: (v) {
                  if (v.end.round() <= v.start.round()) return;
                  setState(
                    () => _draft = _draft.copyWith(
                      sourceInMs: v.start.round(),
                      sourceOutMs: v.end.round(),
                    ),
                  );
                },
              ),
            ),
            control(
              'Start time · ${formatTime(_draft.startMs, precise: true)}',
              _draft.startMs.toDouble(),
              math.max(widget.project.durationMs, _draft.startMs).toDouble(),
              (v) =>
                  setState(() => _draft = _draft.copyWith(startMs: v.round())),
            ),
            Text(
              '${formatTime(_draft.visibleMs(widget.project.durationMs), precise: true)} visible in this project. The main video sets the end.',
              style: const TextStyle(color: pikoMuted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            control(
              'Opacity · ${(_draft.opacity * 100).round()}%',
              _draft.opacity,
              1,
              (v) => setState(() => _draft = _draft.copyWith(opacity: v)),
            ),
            control(
              'Overlay volume · ${(_draft.volume * 100).round()}%',
              _draft.volume,
              1,
              (v) => setState(() => _draft = _draft.copyWith(volume: v)),
            ),
            const Text(
              'Overlay sound has its own level. Music voice balance does not change it.',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Fade and motion'),
              subtitle: Text(
                _draft.animation.label,
                style: const TextStyle(fontSize: 12, color: pikoMuted),
              ),
              children: [
                OverlayAnimationControls(
                  value: _draft.animation,
                  visibleUs: _draft.visibleUs(
                    widget.project.timeline.durationUs,
                  ),
                  onChanged: (value) => setState(
                    () => _draft = _draft.copyWith(animation: value),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            control(
              'Size · ${(_draft.width * 100).round()}% of canvas width',
              _draft.width,
              VideoOverlay.maxWidth(aspect, sourceAspect),
              (v) => setState(
                () => _draft = _draft
                    .copyWith(width: v)
                    .fit(aspect, sourceAspect),
              ),
              minimum: math.min(
                .01,
                VideoOverlay.maxWidth(aspect, sourceAspect),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final corner in [
                  'Top left',
                  'Top right',
                  'Bottom left',
                  'Bottom right',
                  'Center',
                ])
                  ActionChip(
                    label: Text(corner),
                    onPressed: () => setState(() {
                      final w = _draft.width,
                          h = _draft.height(aspect, sourceAspect);
                      _draft = _draft.copyWith(
                        x: corner == 'Center'
                            ? (1 - w) / 2
                            : corner.endsWith('left')
                            ? 0
                            : 1 - w,
                        y: corner == 'Center'
                            ? (1 - h) / 2
                            : corner.startsWith('Top')
                            ? 0
                            : 1 - h,
                      );
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, _draft),
              child: const Text('Apply overlay'),
            ),
          ],
        ),
      ),
    ),
  );
}
