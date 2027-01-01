import 'dart:io';
import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

import '../application/editor_controller.dart';
import '../data/look_store.dart';
import '../domain/look_preset.dart';
import '../domain/project.dart';
import 'panels.dart' show lookPreview;
import 'theme.dart';

/// "My looks": save the clip's filter, effects, colour and grade by name, and put a saved look on this
/// clip or on every clip. Looks are kept for the whole app, so they work in every project.
class LookShelfSection extends StatefulWidget {
  const LookShelfSection({
    super.key,
    required this.editor,
    required this.clip,
    required this.store,
    required this.thumbnail,
  });
  final EditorController editor;
  final TimelineClip clip;
  final LookStore store;
  final String? thumbnail;

  @override
  State<LookShelfSection> createState() => _LookShelfSectionState();
}

class _LookShelfSectionState extends State<LookShelfSection> {
  @override
  void initState() {
    super.initState();
    widget.store.load();
  }

  Future<String?> _askName(String title, String start) async {
    final name = TextEditingController(text: start);
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void done() {
          final v = name.text.trim();
          if (v.isNotEmpty) Navigator.pop(dialog, v);
        }

        return AlertDialog(
          title: Text(title),
          content: TextField(
            key: const ValueKey('look-name'),
            controller: name,
            autofocus: true,
            maxLength: LookPreset.maxName,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Look name'),
            onSubmitted: (_) => done(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const ValueKey('look-name-save'),
              onPressed: done,
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    // The dialog route can still be animating its TextField out.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    name.dispose();
    return result;
  }

  Future<void> _save() async {
    final name = await _askName('Save look', widget.store.shelf.nextName());
    if (name == null || !mounted) return;
    try {
      await widget.store.add(LookPreset.of(_clip, name));
      if (mounted) showMessage(context, 'Saved “$name” to My looks.');
    } catch (_) {
      if (mounted) showMessage(context, 'Could not save this look.');
    }
  }

  /// The clip as it is now (the widget's copy can be a frame old after an edit).
  TimelineClip get _clip =>
      widget.editor.project.clips
          .where((c) => c.id == widget.clip.id)
          .firstOrNull ??
      widget.clip;

  void _apply(LookPreset look, {bool all = false}) {
    final n = widget.editor.applyLook(widget.clip.id, look, all: all);
    if (!all) return;
    showMessage(
      context,
      n == 0
          ? 'Every clip already has “${look.name}”.'
          : 'Put “${look.name}” on $n ${n == 1 ? 'clip' : 'clips'}.',
    );
  }

  Future<void> _rename(LookPreset look) async {
    final name = await _askName('Rename look', look.name);
    if (name == null || name == look.name) return;
    try {
      await widget.store.rename(look.id, name);
    } catch (_) {
      if (mounted) showMessage(context, 'Could not rename this look.');
    }
  }

  Future<void> _delete(LookPreset look) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete “${look.name}”?'),
        content: const Text('Clips that use it keep their look.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('look-delete-yes'),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.store.remove(look.id);
    } catch (_) {
      if (mounted) showMessage(context, 'Could not delete this look.');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final clip = _clip;
      final looks = widget.store.shelf.looks;
      final empty = LookPreset.of(clip, 'x', id: 'x').isEmpty;
      final muted = Theme.of(context).textTheme.bodySmall;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: sp8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    empty
                        ? 'Give this clip a filter, effect, colour or grade, then save it here.'
                        : 'Save this clip’s filter, effects, colour and grade to use anywhere.',
                    style: muted,
                  ),
                ),
                const SizedBox(width: sp8),
                FilledButton.tonalIcon(
                  key: const ValueKey('look-save'),
                  onPressed: empty ? null : _save,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                  label: const Text('Save look'),
                ),
              ],
            ),
          ),
          const SizedBox(height: sp8),
          if (looks.isEmpty)
            Padding(
              padding: const EdgeInsets.all(sp8),
              child: Text(
                widget.store.loaded
                    ? 'No saved looks yet. Saved looks work in every project.'
                    : 'Loading…',
                style: muted,
              ),
            )
          else
            SizedBox(
              // Picture, name and a two-line summary that grow with the text size.
              height: max(136, 80 + MediaQuery.textScalerOf(context).scale(46)),
              child: ListView.separated(
                key: const ValueKey('look-list'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: sp8),
                itemCount: looks.length,
                separatorBuilder: (_, _) => const SizedBox(width: sp8),
                itemBuilder: (_, i) {
                  final look = looks[i];
                  return _LookCard(
                    look: look,
                    thumbnail: widget.thumbnail,
                    on: EditorController.sameLook(clip, look.applyTo(clip)),
                    onTap: () => _apply(look),
                    onAll: () => _apply(look, all: true),
                    onRename: () => _rename(look),
                    onDelete: () => _delete(look),
                  );
                },
              ),
            ),
        ],
      );
    },
  );
}

class _LookCard extends StatelessWidget {
  const _LookCard({
    required this.look,
    required this.thumbnail,
    required this.on,
    required this.onTap,
    required this.onAll,
    required this.onRename,
    required this.onDelete,
  });
  final LookPreset look;
  final String? thumbnail;
  final bool on;
  final VoidCallback onTap, onAll, onRename, onDelete;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: on,
      label: '${look.name}, ${look.summary}',
      child: InkWell(
        key: ValueKey('look-${look.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 112,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  Container(
                    width: 112,
                    height: 72,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: pikoSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: on ? pikoLime : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: thumbnail == null
                        ? const Icon(Icons.auto_awesome_outlined)
                        : ColorFiltered(
                            colorFilter: lookPreview(look.fx.look),
                            child: Image.file(
                              File(thumbnail!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const ColoredBox(color: pikoSurface),
                            ),
                          ),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: PopupMenuButton<int>(
                      key: ValueKey('look-menu-${look.id}'),
                      tooltip: 'More for ${look.name}',
                      icon: const Icon(
                        Icons.more_vert_rounded,
                        size: 20,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                      onSelected: (v) => switch (v) {
                        0 => onAll(),
                        1 => onRename(),
                        _ => onDelete(),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          key: ValueKey('look-all'),
                          value: 0,
                          child: Text('Use on all clips'),
                        ),
                        PopupMenuItem(
                          key: ValueKey('look-rename'),
                          value: 1,
                          child: Text('Rename'),
                        ),
                        PopupMenuItem(
                          key: ValueKey('look-delete'),
                          value: 2,
                          child: Text('Delete'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                look.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelMedium,
              ),
              Text(
                look.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(fontSize: 11, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
