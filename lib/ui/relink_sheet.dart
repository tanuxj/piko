import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'kit.dart';
import 'theme.dart';

/// Lists media whose file has gone missing and lets the user point each one at a replacement.
/// [onRelink] picks and applies a file; it returns an error message, a warning prefixed with "!" when it worked
/// but deserves a look, or null on a clean success. It returns the string "cancelled" when the user backed out.
class RelinkSheet extends StatefulWidget {
  const RelinkSheet({super.key, required this.missing, required this.onRelink});
  final List<MediaAsset> missing;
  final Future<String?> Function(MediaAsset asset) onRelink;
  @override
  State<RelinkSheet> createState() => _RelinkSheetState();
}

class _RelinkSheetState extends State<RelinkSheet> {
  final _done = <String, String?>{};
  final _failed = <String, String>{};
  String? _busy;

  Future<void> _go(MediaAsset a) async {
    setState(() => _busy = a.id);
    String? result;
    try {
      result = await widget.onRelink(a);
    } catch (e) {
      result = 'Could not read that file: $e';
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      if (result == 'cancelled') return;
      if (result == null || result.startsWith('!')) {
        _done[a.id] = result?.substring(1);
        _failed.remove(a.id);
      } else {
        _failed[a.id] = result;
      }
    });
  }

  IconData _icon(MediaKind k) => switch (k) {
    MediaKind.video => Icons.movie_outlined,
    MediaKind.audio => Icons.music_note_rounded,
    MediaKind.image => Icons.image_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final left = widget.missing.where((a) => !_done.containsKey(a.id)).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Missing media', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            left == 0 ? 'Everything is linked again.' : 'These files are no longer on this phone. Choose a file to use in their place.',
            style: const TextStyle(fontSize: 12, color: pikoMuted),
          ),
          const SizedBox(height: sp8),
          for (final a in widget.missing)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10, right: 10),
                    child: Icon(_icon(a.kind), size: 20, color: pikoMuted),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (_failed[a.id] != null)
                          Text(
                            _failed[a.id]!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFFF8A80),
                            ),
                          ),
                        if (_done.containsKey(a.id))
                          Text(
                            _done[a.id] ?? 'Linked.',
                            style: TextStyle(
                              fontSize: 12,
                              color: _done[a.id] == null
                                  ? pikoLime
                                  : const Color(0xFFFFDA69),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!_done.containsKey(a.id))
                    PickChip(
                      label: _busy == a.id ? 'Working…' : 'Choose file',
                      selected: false,
                      icon: Icons.folder_open_rounded,
                      onTap: _busy == null ? () => _go(a) : () {},
                    ),
                ],
              ),
            ),
          const SizedBox(height: sp8),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(left == 0 ? 'Done' : 'Close'),
          ),
        ],
      ),
    );
  }
}
