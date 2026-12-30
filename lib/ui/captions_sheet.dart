import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/project.dart';
import 'caption_style_picker.dart';
import 'theme.dart';

/// Live caption editor: every action is one undoable edit on the controller.
class CaptionsSheet extends StatelessWidget {
  const CaptionsSheet({
    super.key,
    required this.editor,
    required this.playheadMs,
    required this.onImportSrt,
    required this.onSeek,
    this.onAutoCaptions,
  });
  final EditorController editor;
  final int playheadMs;
  final Future<void> Function() onImportSrt;
  final ValueChanged<int> onSeek;

  /// Opens the auto-caption sheet; null hides the button (no speech engine on this platform).
  final VoidCallback? onAutoCaptions;

  String _t(int ms) => '${(ms / 1000).toStringAsFixed(1)}s';

  Future<void> _edit(BuildContext context, Caption? existing) async {
    final text = TextEditingController(text: existing?.text ?? '');
    final start = TextEditingController(
      text: ((existing?.startMs ?? playheadMs) / 1000).toStringAsFixed(1),
    );
    final end = TextEditingController(
      text: ((existing?.endMs ?? playheadMs + 2000) / 1000).toStringAsFixed(1),
    );
    String? error;
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setState) => AlertDialog(
          title: Text(existing == null ? 'Add caption' : 'Edit caption'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: text,
                  autofocus: true,
                  maxLines: 3,
                  maxLength: Caption.maxTextLength,
                  decoration: const InputDecoration(labelText: 'Caption text'),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: start,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Start (s)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: end,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(labelText: 'End (s)'),
                      ),
                    ),
                  ],
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(dialog).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final s = double.tryParse(start.text.trim());
                final e = double.tryParse(end.text.trim());
                if (s == null || e == null || text.text.trim().isEmpty) {
                  setState(() => error = 'Enter text and both times.');
                  return;
                }
                final startMs = (s * 1000).round(), endMs = (e * 1000).round();
                final ok = existing == null
                    ? editor.addCaption(
                            text.text.trim(),
                            startMs,
                            endMs: endMs,
                          ) !=
                          null
                    : editor.updateCaption(
                        existing.id,
                        text: text.text.trim(),
                        startMs: startMs,
                        endMs: endMs,
                      );
                if (!ok) {
                  setState(
                    () => error = 'That time overlaps another caption, runs past the video, or is shorter than 0.1 s.',
                  );
                  return;
                }
                Navigator.pop(dialog);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    text.dispose();
    start.dispose();
    end.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .87,
        ),
        child: ListenableBuilder(
          listenable: editor,
          builder: (context, _) {
            final track = editor.project.captions;
            final style = track.style;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Captions',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Done',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Text(
                    'Timed text over your whole video. Captions never overlap, follow your edits only by time, and are burned into previews and exports.',
                    style: TextStyle(color: pikoMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (onAutoCaptions != null)
                        FilledButton.icon(
                          key: const Key('auto-captions'),
                          onPressed: onAutoCaptions,
                          icon: const Icon(
                            Icons.auto_awesome_rounded,
                            size: 18,
                          ),
                          label: const Text('Auto captions'),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: () => _edit(context, null),
                        icon: const Icon(Icons.add, size: 18),
                        label: Text('Add at ${_t(playheadMs)}'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onImportSrt,
                        icon: const Icon(Icons.subtitles_outlined, size: 18),
                        label: const Text('Import SRT'),
                      ),
                      if (!track.isEmpty)
                        OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: editor.exportSrt()),
                            );
                            if (context.mounted) {
                              showMessage(context, 'SRT copied to clipboard.');
                            }
                          },
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('Copy SRT'),
                        ),
                      if (!track.isEmpty)
                        TextButton(
                          onPressed: editor.clearCaptions,
                          child: const Text('Clear all'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (track.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No captions yet.',
                        style: TextStyle(color: pikoMuted),
                      ),
                    )
                  else
                    for (final c in track.captions)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        selected: track.activeAt(playheadMs)?.id == c.id,
                        title: Text(
                          c.text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('${_t(c.startMs)} – ${_t(c.endMs)}'),
                        onTap: () => _edit(context, c),
                        leading: IconButton(
                          tooltip: 'Jump to caption',
                          icon: const Icon(Icons.my_location, size: 18),
                          onPressed: () => onSeek(c.startMs),
                        ),
                        trailing: IconButton(
                          tooltip: 'Remove caption',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => editor.removeCaption(c.id),
                        ),
                      ),
                  const Divider(height: 32),
                  CaptionStylePicker(editor: editor),
                  const Divider(height: 32),
                  const Text(
                    'Style',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final color in TitleColor.values)
                        ChoiceChip(
                          label: Text(color.label),
                          selected: style.color == color,
                          onSelected: (_) => editor.updateCaptionStyle(
                            style.copyWith(color: color),
                          ),
                        ),
                      FilterChip(
                        label: const Text('Bold'),
                        selected: style.bold,
                        onSelected: (v) =>
                            editor.updateCaptionStyle(style.copyWith(bold: v)),
                      ),
                      FilterChip(
                        label: const Text('Background'),
                        selected: style.background,
                        onSelected: (v) => editor.updateCaptionStyle(
                          style.copyWith(background: v),
                        ),
                      ),
                    ],
                  ),
                  _StyleSlider(
                    label: 'Size',
                    min: 24,
                    max: 108,
                    value: style.size,
                    onCommit: (v) => editor.updateCaptionStyle(
                      style.copyWith(size: v.roundToDouble()),
                    ),
                  ),
                  _StyleSlider(
                    label: 'Height',
                    min: -.9,
                    max: .9,
                    value: style.y.clamp(-.9, .9).toDouble(),
                    onCommit: (v) => editor.updateCaptionStyle(
                      style.copyWith(y: double.parse(v.toStringAsFixed(2))),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Drags are local; only the release becomes an undoable edit.
class _StyleSlider extends StatefulWidget {
  const _StyleSlider({
    required this.label,
    required this.min,
    required this.max,
    required this.value,
    required this.onCommit,
  });
  final String label;
  final double min, max, value;
  final ValueChanged<double> onCommit;
  @override
  State<_StyleSlider> createState() => _StyleSliderState();
}

class _StyleSliderState extends State<_StyleSlider> {
  double? _drag;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 64, child: Text(widget.label)),
      Expanded(
        child: Slider(
          min: widget.min,
          max: widget.max,
          value: (_drag ?? widget.value).clamp(widget.min, widget.max),
          onChanged: (v) => setState(() => _drag = v),
          onChangeEnd: (v) {
            setState(() => _drag = null);
            widget.onCommit(v);
          },
        ),
      ),
    ],
  );
}
