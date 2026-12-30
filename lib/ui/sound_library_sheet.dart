import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../domain/sound_library.dart';
import '../media/native_media.dart';
import '../media/sound_files.dart';
import 'kit.dart';
import 'theme.dart';

/// Browse, preview and add the bundled sound effects. The sheet stays open so several sounds can be added in a row;
/// [onAdd] puts one on the timeline at the playhead and returns an error message, or null when it worked.
class SoundLibrarySheet extends StatefulWidget {
  const SoundLibrarySheet({
    super.key,
    required this.media,
    required this.onAdd,
  });
  final NativeMedia media;
  final Future<String?> Function(SoundEffect effect) onAdd;
  @override
  State<SoundLibrarySheet> createState() => _SoundLibrarySheetState();
}

class _SoundLibrarySheetState extends State<SoundLibrarySheet> {
  String _category = soundCategories.first;
  String? _playing;
  String? _adding;
  final _added = <String>{};
  Timer? _done;

  @override
  void dispose() {
    _done?.cancel();
    unawaited(widget.media.stopSoundPreview().catchError((_) {}));
    super.dispose();
  }

  Future<void> _toggle(SoundEffect effect) async {
    _done?.cancel();
    if (_playing == effect.id) {
      setState(() => _playing = null);
      await widget.media.stopSoundPreview();
      return;
    }
    setState(() => _playing = effect.id);
    try {
      final file = await SoundFiles.cached(effect);
      if (!mounted || _playing != effect.id) return;
      await widget.media.previewSound(file.path);
      // The native player stops by itself at the end; mirror that on the button.
      _done = Timer(Duration(milliseconds: effect.durationMs + 150), () {
        if (mounted && _playing == effect.id) setState(() => _playing = null);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _playing = null);
      showMessage(context, 'This sound could not be played.');
    }
  }

  Future<void> _add(SoundEffect effect) async {
    if (_adding != null) return;
    setState(() => _adding = effect.id);
    final error = await widget.onAdd(effect);
    if (!mounted) return;
    setState(() {
      _adding = null;
      if (error == null) _added.add(effect.id);
    });
    if (error != null) showMessage(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final sounds = soundsIn(_category).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .62,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(sp16, 0, sp16, sp8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Sound effects',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                Text('Added at the playhead', style: pikoCaption),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: sp16),
            child: ChipStrip(
              height: 44,
              children: [
                for (final c in soundCategories)
                  PickChip(
                    key: ValueKey('sfx-cat-$c'),
                    label: c,
                    selected: _category == c,
                    onTap: () => setState(() => _category = c),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(sp16, 0, sp16, sp16),
              itemCount: sounds.length,
              itemBuilder: (_, i) {
                final s = sounds[i];
                final playing = _playing == s.id;
                final added = _added.contains(s.id);
                return Padding(
                  key: ValueKey('sfx-${s.id}'),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      IconButton.filled(
                        key: ValueKey('sfx-play-${s.id}'),
                        tooltip: playing ? 'Stop' : 'Preview ${s.label}',
                        style: IconButton.styleFrom(
                          backgroundColor: playing ? pikoAccent : pikoSurface,
                          foregroundColor: playing ? Colors.black : pikoText,
                        ),
                        onPressed: () => _toggle(s),
                        icon: Icon(
                          playing
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                      const SizedBox(width: sp12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.label,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${(s.durationMs / 1000).toStringAsFixed(1)} s',
                              style: const TextStyle(
                                fontSize: 11,
                                color: pikoMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        key: ValueKey('sfx-add-${s.id}'),
                        onPressed: _adding == null ? () => _add(s) : null,
                        child: _adding == s.id
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(added ? 'Add again' : 'Add'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
