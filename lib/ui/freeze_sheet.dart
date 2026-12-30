import 'package:material_ui/material_ui.dart';

import '../domain/freeze_frame.dart';
import 'theme.dart';

class FreezeSheet extends StatefulWidget {
  const FreezeSheet({
    super.key,
    this.initialMs = FreezeFrame.defaultDurationMs,
    this.maximumMs = FreezeFrame.maxDurationMs,
    this.editing = false,
  });
  final int initialMs, maximumMs;
  final bool editing;
  @override
  State<FreezeSheet> createState() => _FreezeSheetState();
}

class _FreezeSheetState extends State<FreezeSheet> {
  late int _duration = widget.initialMs.clamp(
    FreezeFrame.minDurationMs,
    widget.maximumMs,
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
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.editing ? 'Hold duration' : 'Freeze this moment',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel freeze changes',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              widget.editing ? 'Choose how long this held frame lasts.' : 'Insert the nearest source frame at the playhead, then resume the footage.',
              style: const TextStyle(color: pikoMuted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final ms in [1000, 2000, 3000, 5000])
                  if (ms <= widget.maximumMs)
                    ChoiceChip(
                      label: Text('${ms ~/ 1000} s'),
                      selected: _duration == ms,
                      onSelected: (_) => setState(() => _duration = ms),
                    ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${(_duration / 1000).toStringAsFixed(1)} seconds',
              style: const TextStyle(color: pikoLime, fontSize: 18),
            ),
            Slider(
              label: '${(_duration / 1000).toStringAsFixed(1)} s',
              value: _duration.toDouble(),
              min: 100,
              max: widget.maximumMs.toDouble(),
              divisions: (widget.maximumMs - 100) ~/ 100 > 0
                  ? (widget.maximumMs - 100) ~/ 100
                  : null,
              onChanged: (value) => setState(() => _duration = value.round()),
            ),
            const SizedBox(height: 12),
            Text(
              widget.editing
                  ? 'The held frame is silent. Music and voice keep their existing timing.'
                  : 'The held frame is silent. Music and voice keep their existing timing. Later video moves forward to make room.',
              style: const TextStyle(color: pikoMuted, fontSize: 12),
            ),
            if (!widget.editing) ...[
              const SizedBox(height: 12),
              const Text(
                'Keeps this moment’s color, framing, motion position and visible title. Existing dissolves keep their current visible length.',
                style: TextStyle(color: pikoMuted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(context, _duration),
              child: Text(
                widget.editing ? 'Apply hold duration' : 'Insert freeze frame',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
