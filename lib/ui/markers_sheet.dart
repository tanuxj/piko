import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/project.dart';
import 'kit.dart';
import 'theme.dart';

/// All timeline markers: jump to one, rename it, recolour it or delete it.
class MarkersSheet extends StatelessWidget {
  const MarkersSheet({
    super.key,
    required this.editor,
    required this.playheadMs,
    required this.onSeek,
  });
  final EditorController editor;
  final int playheadMs;
  final ValueChanged<int> onSeek;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        final markers = editor.project.markers;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Markers', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text(
                'Flags on the timeline ruler. They help you find a spot again and never change the video.',
                style: TextStyle(fontSize: 12, color: pikoMuted),
              ),
              const SizedBox(height: sp8),
              Wrap(
                spacing: sp8,
                children: [
                  PickChip(
                    label: 'Add at playhead',
                    selected: false,
                    icon: Icons.flag_rounded,
                    onTap: () => editor.toggleMarker(playheadMs),
                  ),
                ],
              ),
              const SizedBox(height: sp8),
              if (markers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No markers yet.',
                      style: TextStyle(color: pikoMuted),
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: markers.length,
                    itemBuilder: (_, i) => _MarkerTile(
                      key: ValueKey(markers[i].id),
                      marker: markers[i],
                      editor: editor,
                      onSeek: onSeek,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MarkerTile extends StatefulWidget {
  const _MarkerTile({
    super.key,
    required this.marker,
    required this.editor,
    required this.onSeek,
  });
  final TimelineMarker marker;
  final EditorController editor;
  final ValueChanged<int> onSeek;
  @override
  State<_MarkerTile> createState() => _MarkerTileState();
}

class _MarkerTileState extends State<_MarkerTile> {
  late final _label = TextEditingController(text: widget.marker.label);

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _nextColor() {
    final i = TimelineMarker.palette.indexOf(widget.marker.colorArgb);
    widget.editor.updateMarker(
      widget.marker.id,
      colorArgb:
          TimelineMarker.palette[(i + 1) % TimelineMarker.palette.length],
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.marker;
    return Row(
      children: [
        IconButton(
          tooltip: 'Change colour',
          onPressed: _nextColor,
          icon: Icon(Icons.flag_rounded, color: Color(m.colorArgb)),
        ),
        TextButton(
          onPressed: () => widget.onSeek(m.timeMs),
          child: Text(formatTime(m.timeMs, precise: true)),
        ),
        Expanded(
          child: TextField(
            controller: _label,
            maxLength: TimelineMarker.maxLabel,
            decoration: const InputDecoration(
              hintText: 'Label',
              counterText: '',
              isDense: true,
            ),
            onChanged: (v) => widget.editor.updateMarker(m.id, label: v),
          ),
        ),
        IconButton(
          tooltip: 'Delete marker',
          onPressed: () => widget.editor.removeMarker(m.id),
          icon: const Icon(Icons.delete_outline_rounded, size: 20),
        ),
      ],
    );
  }
}
