import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import '../domain/silence.dart';
import '../media/waveforms.dart';
import 'theme.dart';

/// Previews what automatic silence removal would keep; Apply returns the ranges.
class SilenceSheet extends StatefulWidget {
  const SilenceSheet({super.key, required this.clip, required this.wave});
  final TimelineClip clip;
  final WaveformData wave;
  @override
  State<SilenceSheet> createState() => _SilenceSheetState();
}

class _SilenceSheetState extends State<SilenceSheet> {
  double _db = -35;
  double _minSilence = 500;
  double _padding = 120;

  List<SourceRange> get _keeps => SilenceFinder.keepRanges(
    widget.wave,
    sourceInMs: widget.clip.sourceInMs,
    sourceOutMs: widget.clip.sourceOutMs,
    thresholdDb: _db,
    minSilenceMs: _minSilence.round(),
    paddingMs: _padding.round(),
  );

  String _s(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

  @override
  Widget build(BuildContext context) {
    final keeps = _keeps;
    final total = widget.clip.sourceDurationMs;
    final kept = keeps.fold<int>(0, (a, r) => a + r.durationMs);
    final changes = keeps.isNotEmpty && !(keeps.length == 1 && kept == total);
    return SafeArea(
      top: false,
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
                    'Remove silence',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Text(
              'Cuts the quiet gaps out of the selected clip and keeps the rest as separate clips you can still edit.',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            _row(
              'Quiet below',
              '${_db.round()} dB',
              -55,
              -15,
              _db,
              (v) => setState(() => _db = v),
            ),
            _row(
              'Shortest gap',
              _s(_minSilence.round()),
              200,
              3000,
              _minSilence,
              (v) => setState(() => _minSilence = v),
            ),
            _row(
              'Keep around speech',
              '${_padding.round()} ms',
              0,
              400,
              _padding,
              (v) => setState(() => _padding = v),
            ),
            const SizedBox(height: 8),
            Text(
              keeps.isEmpty
                  ? 'Everything is below the threshold. Lower the setting.'
                  : changes
                  ? '${_s(total)} → ${_s(kept)} in ${keeps.length} clip${keeps.length == 1 ? '' : 's'} (${_s(total - kept)} removed)'
                  : 'No silence this long was found.',
              style: const TextStyle(color: pikoLime, fontSize: 14),
            ),
            const SizedBox(height: 8),
            const Text(
              'Titles, color and framing stay with each piece. Music and voice keep their start positions. Undo restores the original clip.',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: changes ? () => Navigator.pop(context, keeps) : null,
              child: const Text('Remove silence'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    String label,
    String value,
    double min,
    double max,
    double v,
    ValueChanged<double> onChanged,
  ) => Row(
    children: [
      SizedBox(width: 130, child: Text(label)),
      Expanded(
        child: Slider(min: min, max: max, value: v, onChanged: onChanged),
      ),
      SizedBox(width: 56, child: Text(value, textAlign: TextAlign.end)),
    ],
  );
}
