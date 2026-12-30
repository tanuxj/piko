import 'package:material_ui/material_ui.dart';

import '../domain/instagram.dart';
import '../domain/project.dart';
import 'theme.dart';

/// What the Instagram sheet asks the editor to do.
class InstagramChoice {
  const InstagramChoice({this.preset, this.safeZones, this.saveCover = false});
  final InstagramPreset? preset;
  final bool? safeZones;
  final bool saveCover;
}

class InstagramSheet extends StatefulWidget {
  const InstagramSheet({
    super.key,
    required this.frame,
    required this.durationMs,
    required this.safeZones,
    required this.canSaveCover,
  });
  final ProjectFrame frame;
  final int durationMs;
  final bool safeZones;
  final bool canSaveCover;
  @override
  State<InstagramSheet> createState() => _InstagramSheetState();
}

class _InstagramSheetState extends State<InstagramSheet> {
  late bool _zones = widget.safeZones;
  InstagramPreset? _preset;

  @override
  Widget build(BuildContext context) {
    final current = _preset ?? InstagramPreset.forFrame(widget.frame);
    final frame = _preset?.frame ?? widget.frame;
    final warning = current.warning(frame, widget.durationMs);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Instagram',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Pick where this will be posted. Piko reshapes the canvas and shows what Instagram will cover.',
              style: TextStyle(color: pikoMuted, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in InstagramPreset.values)
                  ChoiceChip(
                    label: Text('${p.label} ${p.frame.ratio}'),
                    selected: current == p,
                    onSelected: (_) => setState(() => _preset = p),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              current.hint,
              style: const TextStyle(color: pikoMuted, fontSize: 12),
            ),
            if (warning != null && _preset == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  warning,
                  style: const TextStyle(color: Colors.amber, fontSize: 12),
                ),
              ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show safe zones'),
              subtitle: const Text(
                'Keep text and faces inside the box so Instagram’s buttons and caption do not cover them. Never exported.',
                style: TextStyle(fontSize: 11),
              ),
              value: _zones,
              onChanged: (v) => setState(() => _zones = v),
            ),
            const Divider(height: 24),
            OutlinedButton.icon(
              onPressed: widget.canSaveCover
                  ? () => Navigator.pop(
                      context,
                      InstagramChoice(
                        preset: _preset,
                        safeZones: _zones,
                        saveCover: true,
                      ),
                    )
                  : null,
              icon: const Icon(Icons.image_outlined),
              label: const Text('Save the frame at the playhead as a cover'),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Saves the video frame (without titles) to Pictures/Piko. Choose it as your cover when you post.',
                style: TextStyle(color: pikoMuted, fontSize: 11),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                InstagramChoice(preset: _preset, safeZones: _zones),
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Draws the safe area and the zones Instagram covers on top of the preview.
class SafeZonePainter extends CustomPainter {
  SafeZonePainter(this.insets);
  final SafeInsets insets;

  @override
  void paint(Canvas canvas, Size size) {
    final safe = insets.rect(size);
    final shade = Paint()..color = const Color(0x55000000);
    canvas.drawPath(
      Path()
        ..addRect(Offset.zero & size)
        ..addRect(safe)
        ..fillType = PathFillType.evenOdd,
      shade,
    );
    canvas.drawRect(
      safe,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xCCFFD54F),
    );
  }

  @override
  bool shouldRepaint(SafeZonePainter old) =>
      old.insets.left != insets.left ||
      old.insets.top != insets.top ||
      old.insets.right != insets.right ||
      old.insets.bottom != insets.bottom;
}
