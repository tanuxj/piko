import '../theme.dart';

import 'package:material_ui/material_ui.dart';

import '../../data/project_repository.dart';
import '../../templates/template_models.dart';
import '../../templates/template_state.dart';
import 'template_customize_screen.dart';
import 'template_reel.dart';
import 'template_studio_screen.dart';

/// The dedicated preview: the full animation, the facts, and the two actions.
class TemplateDetailScreen extends StatefulWidget {
  const TemplateDetailScreen({
    super.key,
    required this.def,
    required this.repository,
    required this.state,
  });
  final TemplateDef def;
  final ProjectRepository repository;
  final TemplateState state;
  @override
  State<TemplateDetailScreen> createState() => _TemplateDetailScreenState();
}

class _TemplateDetailScreenState extends State<TemplateDetailScreen> {
  bool _playing = true;

  Future<void> _fullScreen() async {
    setState(() => _playing = false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _FullScreenPreview(def: widget.def),
      ),
    );
    if (mounted) setState(() => _playing = true);
  }

  Future<void> _customize() async {
    setState(() => _playing = false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: studioTheme(),
          child: TemplateCustomizeScreen(
            def: widget.def,
            repository: widget.repository,
            state: widget.state,
          ),
        ),
      ),
    );
    if (mounted) setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    final fav = widget.state.isFavorite(def.id);
    return Scaffold(
      appBar: AppBar(
        actions: [
          ListenableBuilder(
            listenable: widget.state,
            builder: (_, _) => IconButton(
              tooltip: widget.state.isFavorite(def.id)
                  ? 'Remove from favorites'
                  : 'Add to favorites',
              onPressed: () => widget.state.toggleFavorite(def.id),
              icon: Icon(
                widget.state.isFavorite(def.id)
                    ? Icons.favorite
                    : Icons.favorite_border,
                color: widget.state.isFavorite(def.id) || fav
                    ? studioAccent
                    : studioInk,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 300,
                  maxHeight: MediaQuery.sizeOf(context).height * .56,
                ),
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: GestureDetector(
                    onTap: () => setState(() => _playing = !_playing),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PlayingReel(
                          def: def,
                          playing: _playing,
                          radius: 24,
                          showLabels: true,
                        ),
                        if (!_playing)
                          const Center(
                            child: Icon(
                              Icons.play_circle_fill_rounded,
                              size: 64,
                              color: Colors.white70,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              def.name,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w600,
                letterSpacing: -.8,
                color: studioInk,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              def.description,
              style: const TextStyle(
                color: studioMuted,
                fontSize: 15,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Fact(
                  Icons.timer_outlined,
                  '${(def.durationMs / 1000).toStringAsFixed(1)} s',
                ),
                _Fact(
                  Icons.video_library_outlined,
                  '${def.slotCount} clips or photos',
                ),
                const _Fact(Icons.smartphone_rounded, '9:16 · 1080 × 1920'),
                _Fact(Icons.palette_outlined, def.grade.label),
                _Fact(
                  Icons.compare_arrows_rounded,
                  def.transition == TemplateTransition.cut
                      ? 'Hard cuts'
                      : '${def.transitionKind.label} ${def.transitionMs} ms',
                ),
                if (def.bpm != null)
                  _Fact(Icons.music_note_rounded, '${def.bpm} BPM'),
                if (def.captionsHint)
                  const _Fact(Icons.subtitles_outlined, 'Captions-ready'),
                _Fact(
                  def.premium
                      ? Icons.workspace_premium_rounded
                      : Icons.lock_open_rounded,
                  def.premium ? 'Premium' : 'Free',
                ),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'Music',
              style: TextStyle(fontWeight: FontWeight.w600, color: studioInk),
            ),
            const SizedBox(height: 4),
            Text(
              def.musicNote,
              style: const TextStyle(color: studioMuted, height: 1.4),
            ),
            const SizedBox(height: 18),
            const Text(
              'What you can change',
              style: TextStyle(fontWeight: FontWeight.w600, color: studioInk),
            ),
            const SizedBox(height: 6),
            const Text(
              'Everything. The template builds a normal Piko project: swap or trim any clip, edit the text, change speed, color, motion and transitions, add music, voice and captions. Your edits never change the template.',
              style: TextStyle(color: studioMuted, height: 1.4),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _customize,
              style: FilledButton.styleFrom(
                backgroundColor: pikoLime,
                foregroundColor: pikoBackground,
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Customize template',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _fullScreen,
              icon: const Icon(Icons.fullscreen_rounded),
              label: const Text('Preview full screen'),
              style: OutlinedButton.styleFrom(
                foregroundColor: studioInk,
                minimumSize: const Size.fromHeight(52),
                side: const BorderSide(color: Color(0x33000000)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: studioMuted),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: studioInk,
          ),
        ),
      ],
    ),
  );
}

class _FullScreenPreview extends StatefulWidget {
  const _FullScreenPreview({required this.def});
  final TemplateDef def;
  @override
  State<_FullScreenPreview> createState() => _FullScreenPreviewState();
}

class _FullScreenPreviewState extends State<_FullScreenPreview> {
  double _progress = 0;
  int _run = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: SafeArea(
      child: Stack(
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: GestureDetector(
                onTap: () => setState(() => _run++),
                child: PlayingReel(
                  key: ValueKey(_run),
                  def: widget.def,
                  loop: false,
                  radius: 0,
                  onProgress: (p) {
                    if (mounted) setState(() => _progress = p);
                  },
                ),
              ),
            ),
          ),
          Positioned(
            left: 8,
            top: 8,
            child: IconButton(
              tooltip: 'Close preview',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 18,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: _progress,
                  minHeight: 3,
                  color: Colors.white,
                  backgroundColor: Colors.white24,
                ),
                const SizedBox(height: 8),
                Text(
                  _progress >= .999 ? 'Tap to replay' : widget.def.name,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
