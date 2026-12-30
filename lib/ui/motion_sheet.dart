import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

class MotionEdit {
  const MotionEdit(this.motion);
  final ClipMotion? motion;
}

class MotionSheet extends StatefulWidget {
  const MotionSheet({super.key, required this.clip});
  final TimelineClip clip;
  @override
  State<MotionSheet> createState() => _MotionSheetState();
}

class _MotionSheetState extends State<MotionSheet> {
  bool _end = false;
  late ClipMotion _draft = widget.clip.transform.motion ?? _zoomIn();
  MotionPose get _pose => _end ? _draft.end : _draft.start;
  ClipMotion _zoomIn() {
    final pose = widget.clip.transform.poseAt(widget.clip.sourceInMs);
    return ClipMotion(
      sourceInMs: widget.clip.sourceInMs,
      sourceOutMs: widget.clip.sourceOutMs,
      start: pose,
      end: pose.copyWith(zoom: min(3, pose.zoom * 1.2)),
    );
  }

  void _update(MotionPose pose) => setState(() {
    _draft = _end ? _draft.copyWith(end: pose) : _draft.copyWith(start: pose);
  });
  String _time(int sourceMs) =>
      '${(widget.clip.timelineUsFor((sourceMs - widget.clip.sourceInMs) * 1000) / 1000000).toStringAsFixed(1)} s';
  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> change, {
    String? display,
  }) => Column(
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
          key: ValueKey('motion-$label'),
          value: value,
          min: min,
          max: max,
          divisions: ((max - min) * 100).round(),
          semanticFormatterCallback: (v) => '${(v * 100).round()} percent',
          onChanged: change,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final clip = widget.clip;
    final timing = RangeValues(
      _draft.sourceInMs.clamp(clip.sourceInMs, clip.sourceOutMs).toDouble(),
      _draft.sourceOutMs.clamp(clip.sourceInMs, clip.sourceOutMs).toDouble(),
    );
    return SafeArea(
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
                      'Put your shot in motion.',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel motion changes',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Choose two views. Piko moves steadily from Start to End, then holds the final view.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Start view'),
                    selected: !_end,
                    onSelected: (_) => setState(() => _end = false),
                  ),
                  ChoiceChip(
                    label: const Text('End view'),
                    selected: _end,
                    onSelected: (_) => setState(() => _end = true),
                  ),
                ],
              ),
              _slider(
                'Zoom',
                _pose.zoom,
                .5,
                3,
                (v) => _update(_pose.copyWith(zoom: v)),
                display: '${(_pose.zoom * 100).round()}%',
              ),
              _slider(
                'Horizontal position',
                _pose.x,
                -1,
                1,
                (v) => _update(_pose.copyWith(x: v)),
              ),
              _slider(
                'Vertical position',
                _pose.y,
                -1,
                1,
                (v) => _update(_pose.copyWith(y: v)),
              ),
              const Text(
                'Moving footage can reveal the canvas edges.',
                style: TextStyle(color: pikoMuted, fontSize: 11),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _draft = _zoomIn();
                      _end = true;
                    }),
                    child: const Text('Zoom in'),
                  ),
                  OutlinedButton(
                    onPressed: () => setState(() {
                      final pose = MotionPose(
                        zoom: max(1.2, clip.transform.zoom),
                      );
                      _draft = ClipMotion(
                        sourceInMs: clip.sourceInMs,
                        sourceOutMs: clip.sourceOutMs,
                        start: pose.copyWith(x: -.2),
                        end: pose.copyWith(x: .2),
                      );
                      _end = true;
                    }),
                    child: const Text('Pan right'),
                  ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Animation timing'),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_time(_draft.sourceInMs)} → ${_time(_draft.sourceOutMs)} into clip',
                      style: const TextStyle(color: pikoLime, fontSize: 12),
                    ),
                  ),
                  RangeSlider(
                    key: const ValueKey('motion-timing'),
                    values: timing,
                    min: clip.sourceInMs.toDouble(),
                    max: clip.sourceOutMs.toDouble(),
                    onChanged: (v) {
                      if (v.end - v.start >= min(100, clip.sourceDurationMs)) {
                        setState(
                          () => _draft = _draft.copyWith(
                            sourceInMs: v.start.round(),
                            sourceOutMs: v.end.round(),
                          ),
                        );
                      }
                    },
                  ),
                  if (_draft.sourceInMs < clip.sourceInMs ||
                      _draft.sourceOutMs > clip.sourceOutMs)
                    const Text(
                      'Some keyframes are outside this trim. Their timing stays saved so split clips keep moving smoothly.',
                      style: TextStyle(color: pikoMuted, fontSize: 11),
                    ),
                  TextButton(
                    onPressed: () => setState(
                      () => _draft = _draft.copyWith(
                        sourceInMs: clip.sourceInMs,
                        sourceOutMs: clip.sourceOutMs,
                      ),
                    ),
                    child: const Text('Use entire clip'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Apply, then press Play to see the animation. Titles stay in place.',
                style: TextStyle(color: pikoMuted, fontSize: 11),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _draft = _zoomIn();
                  _end = false;
                }),
                child: const Text('Reset motion'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, MotionEdit(_draft)),
                child: const Text('Apply animation'),
              ),
              if (clip.transform.motion != null) ...[
                const Text(
                  'Removing animation keeps the Start view.',
                  style: TextStyle(color: pikoMuted, fontSize: 11),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, const MotionEdit(null)),
                  child: const Text('Remove animation'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
