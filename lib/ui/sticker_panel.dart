import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;

import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../domain/stickers.dart';
import 'keyframe_panel.dart';
import 'kit.dart';
import 'theme.dart';

const _tints = <(String, int)>[
  ('White', 0xFFFFFFFF),
  ('Black', 0xFF101010),
  ('Yellow', 0xFFFFDA69),
  ('Red', 0xFFFF4D4D),
  ('Pink', 0xFFFF7AC6),
  ('Orange', 0xFFFF9F43),
  ('Green', 0xFF7CFF6B),
  ('Blue', 0xFF4DA3FF),
];

/// Whether a sticker's glyph takes a colour (symbols and words do, colour emoji do not).
bool stickerTints(Sticker s) =>
    s.label ||
    stickerShelves.any((shelf) => shelf.tint && shelf.glyphs.contains(s.glyph));

String _seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)}s';

/// Pick a sticker to add, then place, size, turn and time it. Dragging happens on the preview itself.
class StickerPanel extends StatefulWidget {
  const StickerPanel({
    super.key,
    required this.editor,
    required this.selection,
    required this.position,
    required this.onSeek,
    this.onPickPicture,
    this.autoKey,
    this.onTrack,
  });
  final EditorController editor;

  /// Makes the sticker with this id follow something in the video (null hides the button).
  final ValueChanged<String>? onTrack;

  /// Shared auto-key switch; when given, a Keyframes view animates the selected sticker.
  final ValueNotifier<bool>? autoKey;

  /// Opens the gallery to use a photo or PNG as a sticker layer (null hides the button).
  final VoidCallback? onPickPicture;

  /// The sticker being edited; the preview shows its outline.
  final ValueNotifier<String?> selection;

  /// The playhead in ms.
  final ValueListenable<int> position;
  final ValueChanged<int> onSeek;

  @override
  State<StickerPanel> createState() => _StickerPanelState();
}

class _StickerPanelState extends State<StickerPanel> {
  var _shelf = stickerShelves.first;
  var _editing = false;
  var _keys = false;

  EditorController get editor => widget.editor;

  @override
  void initState() {
    super.initState();
    _editing = widget.selection.value != null;
    widget.selection.addListener(_selectionChanged);
  }

  @override
  void dispose() {
    widget.selection.removeListener(_selectionChanged);
    super.dispose();
  }

  // A sticker picked on the timeline opens its controls.
  void _selectionChanged() {
    if (widget.selection.value != null && !_editing && mounted) {
      setState(() => _editing = true);
    }
  }

  void _add(String glyph) {
    final s = editor.addSticker(
      glyph,
      widget.position.value,
      label: _shelf.words,
    );
    if (s == null) {
      showMessage(
        context,
        editor.project.stickers.length >= Sticker.maxStickers
            ? 'That is the most stickers a project can hold (${Sticker.maxStickers}).'
            : 'Add a clip first, and keep the playhead inside the video.',
      );
      return;
    }
    widget.selection.value = s.id;
    setState(() => _editing = true);
    // Step into the sticker so it is on screen, past the start of its entrance animation.
    widget.onSeek(math.min(s.startMs + 600, s.endMs - 1));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([editor, widget.selection]),
    builder: (context, _) {
      final project = editor.project;
      final all = project.stickers;
      final selected = all
          .where((s) => s.id == widget.selection.value)
          .firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ChipStrip(
            key: const ValueKey('sticker-modes'),
            children: [
              PickChip(
                key: const ValueKey('sticker-mode-add'),
                label: 'Add',
                icon: Icons.add_reaction_outlined,
                selected: !_editing,
                onTap: () => setState(() {
                  _editing = false;
                  _keys = false;
                }),
              ),
              PickChip(
                key: const ValueKey('sticker-mode-edit'),
                label: 'Edit (${all.length})',
                icon: Icons.tune_rounded,
                selected: _editing && !_keys,
                onTap: () => setState(() {
                  _editing = true;
                  _keys = false;
                }),
              ),
              if (widget.autoKey != null && selected != null)
                PickChip(
                  key: const ValueKey('sticker-mode-keys'),
                  label: 'Keyframes',
                  icon: Icons.diamond_outlined,
                  selected: _editing && _keys,
                  onTap: () => setState(() {
                    _editing = true;
                    _keys = true;
                  }),
                ),
            ],
          ),
          const SizedBox(height: sp8),
          if (!_editing) ...[
            if (widget.onPickPicture != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('sticker-from-gallery'),
                  onPressed: widget.onPickPicture,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Your picture or PNG'),
                ),
              ),
              const SizedBox(height: sp8),
            ],
            ChipStrip(
              key: const ValueKey('sticker-shelves'),
              children: [
                for (final shelf in stickerShelves)
                  PickChip(
                    label: shelf.label,
                    selected: shelf == _shelf,
                    onTap: () => setState(() => _shelf = shelf),
                  ),
              ],
            ),
            const SizedBox(height: sp8),
            Wrap(
              key: const ValueKey('sticker-grid'),
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final g in _shelf.glyphs)
                  Semantics(
                    button: true,
                    label: 'Add $g',
                    child: InkWell(
                      key: ValueKey('sticker-add-$g'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _add(g),
                      child: Container(
                        constraints: BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                          maxWidth: _shelf.words ? 96 : 48,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pikoSurface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ExcludeSemantics(
                          child: Text(
                            g,
                            style: TextStyle(
                              fontSize: _shelf.words ? 15 : 26,
                              fontWeight: _shelf.words
                                  ? FontWeight.w800
                                  : FontWeight.w400,
                              color: _shelf.tint ? pikoText : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ] else ...[
            if (all.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: sp16),
                child: Text(
                  'No stickers yet. Choose Add and tap one.',
                  style: TextStyle(color: pikoMuted),
                ),
              ),
            if (all.isNotEmpty) ...[
              Text(
                'On this video (${all.length}/${Sticker.maxStickers})',
                style: const TextStyle(fontSize: 13, color: pikoMuted),
              ),
              const SizedBox(height: sp8),
              ChipStrip(
                key: const ValueKey('sticker-list'),
                children: [
                  for (final s in all)
                    PickChip(
                      key: ValueKey('sticker-pick-${s.id}'),
                      label: '${s.glyph}  ${_seconds(s.startMs)}',
                      selected: s.id == selected?.id,
                      onTap: () {
                        widget.selection.value = s.id;
                        widget.onSeek(s.startMs);
                      },
                    ),
                ],
              ),
            ],
            if (selected != null && _keys && widget.autoKey != null) ...[
              const SizedBox(height: sp8),
              ValueListenableBuilder<int>(
                valueListenable: widget.position,
                builder: (_, ms, _) => KeyframeEditor(
                  key: ValueKey('sticker-keys-${selected.id}'),
                  target: stickerKeyTarget(editor, selected, ms),
                  autoKey: widget.autoKey!,
                  onSeek: (local) => widget.onSeek(selected.startMs + local),
                ),
              ),
            ] else if (selected != null)
              ..._controls(selected, project.durationMs),
          ],
        ],
      );
    },
  );

  List<Widget> _controls(Sticker s, int durationMs) {
    void set(Sticker next) => editor.updateSticker(next);
    final maxLen = math.max(Sticker.minDurationMs, durationMs - s.startMs);
    return [
      const SizedBox(height: sp12),
      const Text(
        'Drag it on the picture · pinch to resize and twist',
        style: TextStyle(fontSize: 12, color: pikoFaint),
      ),
      LabeledSlider(
        label: 'Size',
        value: s.size,
        min: Sticker.minSize,
        max: Sticker.maxSize,
        display: s.size.round().toString(),
        onChanged: (v) => set(s.copyWith(size: v)),
      ),
      LabeledSlider(
        label: 'Turn',
        value: s.rotation.toDouble(),
        min: -180,
        max: 180,
        display: '${s.rotation}°',
        onChanged: (v) => set(s.copyWith(rotation: v.round())),
      ),
      LabeledSlider(
        label: 'Starts',
        value: s.startMs.toDouble(),
        min: 0,
        max: math.max(0, durationMs - Sticker.minDurationMs).toDouble(),
        display: _seconds(s.startMs),
        onChanged: (v) {
          final start = v.round();
          set(
            s.copyWith(
              startMs: start,
              endMs: math.min(durationMs, start + s.durationMs),
            ),
          );
        },
        onChangeEnd: (_) => widget.onSeek(s.startMs),
      ),
      LabeledSlider(
        label: 'Length',
        value: s.durationMs.toDouble().clamp(
          Sticker.minDurationMs.toDouble(),
          maxLen.toDouble(),
        ),
        min: Sticker.minDurationMs.toDouble(),
        max: math.max(Sticker.minDurationMs + 1, maxLen).toDouble(),
        display: _seconds(s.durationMs),
        onChanged: (v) => set(s.copyWith(endMs: s.startMs + v.round())),
      ),
      const SizedBox(height: sp8),
      ChipStrip(
        key: const ValueKey('sticker-anims'),
        children: [
          for (final a in StickerAnim.values)
            PickChip(
              key: ValueKey('sticker-anim-${a.name}'),
              label: a.label,
              selected: s.anim == a,
              onTap: () => set(s.copyWith(anim: a)),
            ),
        ],
      ),
      if (stickerTints(s)) ...[
        const SizedBox(height: sp8),
        Wrap(
          key: const ValueKey('sticker-tints'),
          spacing: sp8,
          runSpacing: sp8,
          children: [
            for (final (name, argb) in _tints)
              Semantics(
                button: true,
                selected: s.colorArgb == argb,
                label: '$name colour',
                child: GestureDetector(
                  key: ValueKey('sticker-tint-$name'),
                  onTap: () => set(s.copyWith(colorArgb: argb)),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Color(argb),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: s.colorArgb == argb ? pikoLime : pikoBorder,
                        width: s.colorArgb == argb ? 3 : 1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
      const SizedBox(height: sp8),
      Wrap(
        children: [
          TextButton.icon(
            key: const ValueKey('sticker-duplicate'),
            onPressed: () {
              final copy = editor.duplicateSticker(s.id);
              if (copy != null) widget.selection.value = copy.id;
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Duplicate'),
          ),
          TextButton.icon(
            key: const ValueKey('sticker-delete'),
            onPressed: () {
              editor.removeSticker(s.id);
              widget.selection.value = null;
            },
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Delete'),
          ),
          if (widget.onTrack != null)
            TextButton.icon(
              key: const ValueKey('sticker-track'),
              onPressed: () => widget.onTrack!(s.id),
              icon: const Icon(Icons.my_location_rounded, size: 18),
              label: const Text('Track motion'),
            ),
        ],
      ),
    ];
  }
}
