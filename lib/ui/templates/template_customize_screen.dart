import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/project_repository.dart';
import '../../domain/project.dart';
import '../../media/native_media.dart';
import '../../media/photo_import.dart';
import '../../templates/template_engine.dart';
import '../../templates/template_models.dart';
import '../../templates/template_state.dart';
import '../editor_screen.dart';
import '../theme.dart';
import 'template_reel.dart';
import 'template_studio_screen.dart';

/// A file the user chose, before it becomes project media.
class PickedMedia {
  const PickedMedia(this.path, this.name);
  final String path, name;
  static const _photo = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'heic',
    'heif',
    'bmp',
    'gif',
  };
  MediaKind get kind => _photo.contains(name.split('.').last.toLowerCase())
      ? MediaKind.image
      : MediaKind.video;
}

typedef MediaPicker = Future<List<PickedMedia>> Function();
typedef MediaImporter = Future<MediaAsset> Function(
  PickedMedia file,
  Directory projectDirectory,
);

Future<List<PickedMedia>> _defaultPick() async {
  final files = await FilePicker.pickFiles(type: FileType.media);
  return [
    for (final f in files)
      if (f.path != null) PickedMedia(f.path!, f.name),
  ];
}

Future<MediaAsset> _defaultImport(PickedMedia file, Directory dir) =>
    file.kind == MediaKind.image
    ? PhotoImport.importPhoto(
        sourcePath: file.path,
        name: file.name,
        projectDirectory: dir,
      )
    : NativeMedia().importMedia(
        sourcePath: file.path,
        name: file.name,
        projectDirectory: dir,
        kind: MediaKind.video,
      );

/// Fill each slot, tune how the picture is framed, then build the reel.
class TemplateCustomizeScreen extends StatefulWidget {
  const TemplateCustomizeScreen({
    super.key,
    required this.def,
    required this.repository,
    required this.state,
    this.pick = _defaultPick,
    this.importer = _defaultImport,
    this.openEditor,
  });
  final TemplateDef def;
  final ProjectRepository repository;
  final TemplateState state;
  final MediaPicker pick;
  final MediaImporter importer;

  /// Overridable so tests can finish without starting the native editor.
  final Future<void> Function(BuildContext context, PikoProject project)?
  openEditor;
  @override
  State<TemplateCustomizeScreen> createState() =>
      _TemplateCustomizeScreenState();
}

class _TemplateCustomizeScreenState extends State<TemplateCustomizeScreen> {
  late final String _projectId = newId();
  late final Directory _dir = widget.repository.directoryFor(_projectId);
  late final List<SlotMedia?> _slots = List.filled(widget.def.slotCount, null);
  final Set<int> _loading = {};
  bool _generating = false, _generated = false;

  int get _filled => _slots.where((s) => s != null).length;
  bool get _ready =>
      _filled == _slots.length && _loading.isEmpty && !_generating;

  @override
  void dispose() {
    // Media imported for a reel that was never built is not kept.
    if (!_generated) {
      _dir.delete(recursive: true).catchError((Object _) => _dir);
    }
    super.dispose();
  }

  void _say(String message) {
    if (mounted) showMessage(context, message);
  }

  Future<MediaAsset?> _import(PickedMedia file, int slot) async {
    setState(() => _loading.add(slot));
    try {
      return await widget.importer(file, _dir);
    } catch (error) {
      _say('Slot ${slot + 1}: “${file.name}” could not be used. $error');
      return null;
    } finally {
      if (mounted) setState(() => _loading.remove(slot));
    }
  }

  Future<void> _deleteIfUnused(MediaAsset? asset) async {
    if (asset == null || _slots.any((s) => s?.asset.id == asset.id)) return;
    for (final path in {asset.path, ?asset.thumbnailPath}) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  /// Auto-distribute: chosen files fill empty slots in order; if every slot is
  /// already filled they start again from slot 1.
  Future<void> _addMedia() async {
    final files = await widget.pick();
    if (files.isEmpty || !mounted) return;
    var targets = [
      for (var i = 0; i < _slots.length; i++)
        if (_slots[i] == null) i,
    ];
    if (targets.isEmpty) targets = [for (var i = 0; i < _slots.length; i++) i];
    final used = files.take(targets.length).toList();
    for (var i = 0; i < used.length; i++) {
      final slot = targets[i];
      final asset = await _import(used[i], slot);
      if (asset == null || !mounted) continue;
      final old = _slots[slot]?.asset;
      setState(() => _slots[slot] = SlotMedia(asset));
      await _deleteIfUnused(old);
    }
    if (files.length > used.length) {
      _say(
        'Used the first ${used.length} of ${files.length} files. Tap Replace on a slot to swap one.',
      );
    }
  }

  Future<void> _replace(int slot) async {
    final files = await widget.pick();
    if (files.isEmpty || !mounted) return;
    final asset = await _import(files.first, slot);
    if (asset == null || !mounted) return;
    final old = _slots[slot]?.asset;
    setState(() => _slots[slot] = SlotMedia(asset));
    await _deleteIfUnused(old);
  }

  void _repeatToFill() {
    final have = [for (final s in _slots) ?s];
    if (have.isEmpty) return;
    setState(() {
      var n = 0;
      for (var i = 0; i < _slots.length; i++) {
        _slots[i] ??= SlotMedia(have[n++ % have.length].asset);
      }
    });
  }

  void _clear(int slot) {
    final old = _slots[slot]?.asset;
    setState(() => _slots[slot] = null);
    _deleteIfUnused(old);
  }

  Future<void> _adjust(int slot) async {
    final media = _slots[slot];
    if (media == null) return;
    final next = await showModalBottomSheet<SlotMedia>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: pikoBackground,
      builder: (_) => _AdjustSheet(def: widget.def, slot: slot, media: media),
    );
    if (next != null && mounted) setState(() => _slots[slot] = next);
  }

  Future<void> _previewSlot(int slot) async {
    final media = _slots[slot];
    if (media == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: PlayingReel(
              def: widget.def,
              onlySlot: slot,
              thumbnails: {slot: media.asset.thumbnailPath ?? media.asset.path},
              radius: 12,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _generate() async {
    if (!_ready) return;
    setState(() => _generating = true);
    try {
      var project = TemplateEngine.instantiate(widget.def, [
        for (final s in _slots) s!,
      ]);
      // The project id is the folder the media was imported into.
      project = PikoProject.fromJson({...project.toJson(), 'id': _projectId});
      await widget.repository.save(project);
      _generated = true;
      await widget.state.markUsed(widget.def.id);
      if (!mounted) return;
      if (widget.openEditor != null) {
        await widget.openEditor!(context, project);
      } else {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => Theme(
              data: pikoTheme(),
              child: EditorScreen(
                project: project,
                repository: widget.repository,
              ),
            ),
          ),
        );
      }
    } on TemplateException catch (error) {
      _say(error.message);
    } catch (error) {
      _say('The reel could not be created: $error');
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          def.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$_filled of ${_slots.length} filled',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: studioInk,
                          ),
                        ),
                        const Text(
                          'Add videos or photos. Hold and drag to reorder.',
                          style: TextStyle(color: studioMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _generating ? null : _addMedia,
                    icon: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 18,
                    ),
                    label: const Text('Add media'),
                    style: FilledButton.styleFrom(
                      backgroundColor: pikoLime,
                      foregroundColor: pikoBackground,
                    ),
                  ),
                ],
              ),
            ),
            if (_filled > 0 && _filled < _slots.length)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: TextButton.icon(
                    onPressed: _repeatToFill,
                    icon: const Icon(Icons.repeat_rounded, size: 16),
                    label: const Text('Repeat my media to fill the rest'),
                    style: TextButton.styleFrom(foregroundColor: studioAccent),
                  ),
                ),
              ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                itemCount: _slots.length,
                onReorderItem: (from, to) {
                  setState(() {
                    final item = _slots.removeAt(from);
                    _slots.insert(to, item);
                  });
                },
                itemBuilder: (_, i) => _SlotTile(
                  key: ValueKey('slot-$i-${_slots[i]?.asset.id}'),
                  index: i,
                  slot: def.slots[i],
                  media: _slots[i],
                  loading: _loading.contains(i),
                  onReplace: () => _replace(i),
                  onPreview: () => _previewSlot(i),
                  onAdjust: () => _adjust(i),
                  onClear: () => _clear(i),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: FilledButton(
                onPressed: _ready ? _generate : null,
                style: FilledButton.styleFrom(
                  backgroundColor: pikoLime,
                  foregroundColor: pikoBackground,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _generating
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        _ready
                            ? 'Generate Reel'
                            : 'Fill all ${_slots.length} slots to continue',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotTile extends StatelessWidget {
  const _SlotTile({
    super.key,
    required this.index,
    required this.slot,
    required this.media,
    required this.loading,
    required this.onReplace,
    required this.onPreview,
    required this.onAdjust,
    required this.onClear,
  });
  final int index;
  final TemplateSlot slot;
  final SlotMedia? media;
  final bool loading;
  final VoidCallback onReplace, onPreview, onAdjust, onClear;

  @override
  Widget build(BuildContext context) {
    final thumb = media?.asset.thumbnailPath;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: pikoPanel,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 64,
              height: 112,
              child: loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : thumb != null && File(thumb).existsSync()
                  ? Image.file(File(thumb), fit: BoxFit.cover)
                  : const ColoredBox(
                      color: pikoSurface,
                      child: Icon(Icons.add_rounded, color: studioMuted),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Clip ${index + 1}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: studioInk,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Suggested: ${slot.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: studioMuted, fontSize: 12),
                ),
                Text(
                  '${(slot.durationMs / 1000).toStringAsFixed(1)} s${media?.asset.kind == MediaKind.image
                      ? ' · photo'
                      : media != null
                      ? ' · video'
                      : ''}',
                  style: const TextStyle(color: studioMuted, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 0,
                  children: [
                    TextButton(
                      onPressed: loading ? null : onReplace,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text(
                        media == null ? 'Add media' : 'Replace media',
                      ),
                    ),
                    if (media != null) ...[
                      TextButton(
                        onPressed: onPreview,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Preview'),
                      ),
                      IconButton(
                        tooltip: 'Trim and frame clip ${index + 1}',
                        onPressed: onAdjust,
                        icon: const Icon(Icons.tune_rounded, size: 20),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        tooltip: 'Remove clip ${index + 1}',
                        onPressed: onClear,
                        icon: const Icon(Icons.close_rounded, size: 20),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.drag_handle_rounded, color: studioMuted),
        ],
      ),
    );
  }
}

/// Start point (video) and crop position for one slot.
class _AdjustSheet extends StatefulWidget {
  const _AdjustSheet({
    required this.def,
    required this.slot,
    required this.media,
  });
  final TemplateDef def;
  final int slot;
  final SlotMedia media;
  @override
  State<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends State<_AdjustSheet> {
  late int _start = widget.media.startMs;
  late double _focus = widget.media.focus;

  @override
  Widget build(BuildContext context) {
    final asset = widget.media.asset;
    final slotMs = widget.def.slots[widget.slot].durationMs;
    final maxStart = (asset.durationMs - slotMs)
        .clamp(0, asset.durationMs)
        .toInt();
    final video = asset.kind == MediaKind.video;
    final aspect = asset.width / asset.height;
    final target = widget.def.frame.width / widget.def.frame.height;
    final cropsSides = aspect > target;
    final crops = (aspect - target).abs() > .01;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Clip ${widget.slot + 1}',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: studioInk,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              video
                  ? 'This slot shows ${(slotMs / 1000).toStringAsFixed(1)} s. Choose where in your video it starts.'
                  : 'Choose which part of your photo stays in the frame.',
              style: const TextStyle(color: studioMuted),
            ),
            const SizedBox(height: 12),
            if (video) ...[
              Text(
                'Starts at ${(_start / 1000).toStringAsFixed(1)} s of ${(asset.durationMs / 1000).toStringAsFixed(1)} s',
              ),
              Slider(
                min: 0,
                max: maxStart.toDouble().clamp(1, double.infinity),
                value: _start.clamp(0, maxStart).toDouble(),
                onChanged: maxStart == 0
                    ? null
                    : (v) => setState(() => _start = v.round()),
              ),
              if (maxStart == 0)
                const Text(
                  'This clip is as short as the slot, so it plays from the start.',
                  style: TextStyle(color: studioMuted, fontSize: 12),
                ),
            ],
            if (crops) ...[
              Text(
                cropsSides
                    ? 'Frame position: left ⟷ right'
                    : 'Frame position: top ⟷ bottom',
              ),
              Slider(
                min: -1,
                max: 1,
                value: _focus,
                onChanged: (v) => setState(() => _focus = v),
              ),
              const Text(
                'Your picture is cropped to fill the 9:16 frame without stretching. Move this to keep your subject in view.',
                style: TextStyle(color: studioMuted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                widget.media.copyWith(startMs: _start, focus: _focus),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: pikoLime,
                foregroundColor: pikoBackground,
                minimumSize: const Size.fromHeight(50),
              ),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}
