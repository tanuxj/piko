import 'package:material_ui/material_ui.dart';

import '../domain/transitions.dart';
import 'kit.dart';
import 'theme.dart';

/// What the slideshow sheet hands back.
class SlideshowRequest {
  const SlideshowRequest({
    required this.kind,
    required this.transitionMs,
    required this.moves,
  });
  final TransitionKind kind;
  final int transitionMs;
  final bool moves;
}

/// A short list of transitions that look right between photos.
const slideshowStyles = <(TransitionKind, String)>[
  (TransitionKind.dissolve, 'Dissolve'),
  (TransitionKind.smoothDissolve, 'Soft'),
  (TransitionKind.dipBlack, 'Through black'),
  (TransitionKind.push, 'Push'),
  (TransitionKind.zoom, 'Zoom'),
  (TransitionKind.blur, 'Blur'),
];

const slideshowLengths = <(int, String)>[
  (400, 'Quick'),
  (800, 'Smooth'),
  (1200, 'Slow'),
];

/// Joins neighbouring photos with a transition and, if wanted, a slow camera move on each.
class SlideshowSheet extends StatefulWidget {
  const SlideshowSheet({super.key, required this.photos});

  /// How many photos the slideshow will change.
  final int photos;

  @override
  State<SlideshowSheet> createState() => _SlideshowSheetState();
}

class _SlideshowSheetState extends State<SlideshowSheet> {
  var _kind = TransitionKind.dissolve;
  var _ms = 800;
  var _moves = true;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(sp16, 0, sp16, sp16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Slideshow', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Joins ${widget.photos} photos that sit next to each other.',
            style: const TextStyle(color: pikoMuted),
          ),
          const SizedBox(height: sp12),
          const Text('Between photos', style: TextStyle(color: pikoMuted)),
          ChipStrip(
            key: const ValueKey('slideshow-styles'),
            children: [
              for (final (kind, label) in slideshowStyles)
                PickChip(
                  key: ValueKey('slideshow-style-${kind.name}'),
                  label: label,
                  selected: kind == _kind,
                  onTap: () => setState(() => _kind = kind),
                ),
            ],
          ),
          const Text('Speed', style: TextStyle(color: pikoMuted)),
          ChipStrip(
            key: const ValueKey('slideshow-lengths'),
            children: [
              for (final (ms, label) in slideshowLengths)
                PickChip(
                  key: ValueKey('slideshow-length-$ms'),
                  label: label,
                  selected: ms == _ms,
                  onTap: () => setState(() => _ms = ms),
                ),
            ],
          ),
          SwitchListTile(
            key: const ValueKey('slideshow-moves'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Slow zoom and pan on each photo'),
            value: _moves,
            onChanged: (v) => setState(() => _moves = v),
          ),
          const SizedBox(height: sp8),
          FilledButton(
            key: const ValueKey('slideshow-apply'),
            onPressed: () => Navigator.pop(
              context,
              SlideshowRequest(kind: _kind, transitionMs: _ms, moves: _moves),
            ),
            child: const Text('Make slideshow'),
          ),
        ],
      ),
    ),
  );
}
