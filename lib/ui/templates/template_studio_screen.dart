import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/project_repository.dart';
import '../../templates/template_catalog.dart';
import '../../templates/template_models.dart';
import '../../templates/template_state.dart';
import 'template_detail_screen.dart';
import 'template_reel.dart';
import '../theme.dart';

const studioPaper = pikoBackground;
const studioInk = pikoText;
const studioMuted = pikoMuted;
const studioAccent = pikoLime;

/// Template navigation shares the editor theme; artwork keeps its own palette.
ThemeData studioTheme() => pikoTheme();

String formatSeconds(int ms) => '${(ms / 1000).round()}s';

class TemplateStudioScreen extends StatefulWidget {
  const TemplateStudioScreen({super.key, required this.repository, this.state});
  final ProjectRepository repository;
  final TemplateState? state;
  @override
  State<TemplateStudioScreen> createState() => _TemplateStudioScreenState();
}

class _TemplateStudioScreenState extends State<TemplateStudioScreen> {
  late final TemplateState _state =
      widget.state ??
      TemplateState(
        File('${widget.repository.root.parent.path}/template_state.json'),
      );
  TemplateCategory _category = TemplateCategory.forYou;
  String _query = '';
  bool _favoritesOnly = false;

  @override
  void initState() {
    super.initState();
    _state.load();
  }

  List<TemplateDef> get _results {
    final q = _query.trim().toLowerCase();
    return [
      for (final t in templateCatalog)
        if (t.inCategory(_category) &&
            (!_favoritesOnly || _state.isFavorite(t.id)) &&
            (q.isEmpty ||
                t.name.toLowerCase().contains(q) ||
                t.description.toLowerCase().contains(q) ||
                t.category.label.toLowerCase().contains(q) ||
                t.tags.any((c) => c.label.toLowerCase().contains(q))))
          t,
    ];
  }

  Future<void> _open(TemplateDef def) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: studioTheme(),
          child: TemplateDetailScreen(
            def: def,
            repository: widget.repository,
            state: _state,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: studioTheme(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
        ),
        child: Scaffold(
          body: SafeArea(
            child: ListenableBuilder(
              listenable: _state,
              builder: (context, _) {
                final results = _results;
                final recents = [
                  for (final id in _state.recent) ?templateById(id),
                ];
                final browsing =
                    _query.trim().isEmpty &&
                    _category == TemplateCategory.forYou &&
                    !_favoritesOnly;
                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'Back to projects',
                                  onPressed: () => Navigator.of(context).pop(),
                                  icon: const Icon(Icons.arrow_back_rounded),
                                ),
                                const Spacer(),
                                FilterChip(
                                  avatar: Icon(
                                    _favoritesOnly
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    size: 16,
                                    color: studioAccent,
                                  ),
                                  label: Text(
                                    'Favorites${_state.favorites.isEmpty ? '' : ' ${_state.favorites.length}'}',
                                  ),
                                  selected: _favoritesOnly,
                                  onSelected: (v) =>
                                      setState(() => _favoritesOnly = v),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Explore templates',
                              style: TextStyle(
                                fontSize: 34,
                                height: 1.05,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -1.2,
                                color: studioInk,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Start with a template. Make it yours.',
                              style: TextStyle(
                                color: studioMuted,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              onChanged: (v) => setState(() => _query = v),
                              decoration: InputDecoration(
                                hintText: 'Search templates, moods, topics',
                                prefixIcon: const Icon(Icons.search_rounded),
                                filled: true,
                                fillColor: pikoPanel,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 0,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 58,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                          scrollDirection: Axis.horizontal,
                          itemCount: TemplateCategory.values.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final c = TemplateCategory.values[i];
                            final on = c == _category;
                            return ChoiceChip(
                              key: ValueKey('cat-${c.name}'),
                              label: Text(c.label),
                              selected: on,
                              showCheckmark: false,
                              selectedColor: const Color(0xFF293329),
                              labelStyle: TextStyle(
                                color: on ? pikoLime : pikoMuted,
                                fontWeight: FontWeight.w600,
                              ),
                              backgroundColor: pikoPanel,
                              side: BorderSide.none,
                              onSelected: (_) => setState(() => _category = c),
                            );
                          },
                        ),
                      ),
                    ),
                    if (browsing && recents.isNotEmpty) ...[
                      const _SectionTitle('Recently used'),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 210,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            scrollDirection: Axis.horizontal,
                            itemCount: recents.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 12),
                            itemBuilder: (_, i) => SizedBox(
                              width: 118,
                              child: TemplateCard(
                                def: recents[i],
                                state: _state,
                                compact: true,
                                onOpen: () => _open(recents[i]),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    _SectionTitle(
                      _favoritesOnly
                          ? 'Your favorites'
                          : _category == TemplateCategory.forYou
                          ? 'Picked for you'
                          : _category.label,
                      count: results.length,
                    ),
                    if (results.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Center(
                            child: Text(
                              _favoritesOnly
                                  ? 'Tap the heart on a template to keep it here.'
                                  : 'No templates match. Try another word or category.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: studioMuted),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 240,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 14,
                                childAspectRatio: .56,
                              ),
                          itemCount: results.length,
                          itemBuilder: (_, i) => TemplateCard(
                            key: ValueKey(results[i].id),
                            def: results[i],
                            state: _state,
                            onOpen: () => _open(results[i]),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.count});
  final String title;
  final int? count;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w600,
              color: studioInk,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Text(
              '$count',
              style: const TextStyle(color: studioMuted, fontSize: 13),
            ),
          ],
        ],
      ),
    ),
  );
}

/// A full-bleed vertical preview. It shows a still poster frame and only plays
/// while hovered or held, so a long list never runs many animations at once.
class TemplateCard extends StatefulWidget {
  const TemplateCard({
    super.key,
    required this.def,
    required this.state,
    required this.onOpen,
    this.compact = false,
  });
  final TemplateDef def;
  final TemplateState state;
  final VoidCallback onOpen;
  final bool compact;
  @override
  State<TemplateCard> createState() => _TemplateCardState();
}

class _TemplateCardState extends State<TemplateCard> {
  bool _playing = false;

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    final fav = widget.state.isFavorite(def.id);
    return MouseRegion(
      onEnter: (_) => setState(() => _playing = true),
      onExit: (_) => setState(() => _playing = false),
      child: GestureDetector(
        onTap: widget.onOpen,
        onLongPressStart: (_) => setState(() => _playing = true),
        onLongPressEnd: (_) => setState(() => _playing = false),
        child: Semantics(
          button: true,
          label:
              '${def.name}, ${def.category.label}, ${formatSeconds(def.durationMs)}, ${def.slotCount} clips',
          child: Stack(
            fit: StackFit.expand,
            children: [
              _playing
                  ? PlayingReel(def: def, radius: 20)
                  : TemplateReel(def: def, progress: .08, radius: 20),
              // Legibility scrim for the details.
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC000000)],
                  ),
                ),
              ),
              Positioned(
                left: 10,
                top: 10,
                child: _Badge(def.premium ? 'PREMIUM' : 'FREE', def.premium),
              ),
              Positioned(
                right: 2,
                top: 2,
                child: IconButton(
                  tooltip: fav ? 'Remove from favorites' : 'Add to favorites',
                  onPressed: () => widget.state.toggleFavorite(def.id),
                  icon: Icon(
                    fav ? Icons.favorite : Icons.favorite_border,
                    color: fav ? const Color(0xFFFF6B81) : Colors.white,
                    size: 22,
                    shadows: const [
                      Shadow(blurRadius: 6, color: Color(0x88000000)),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      def.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: widget.compact ? 13 : 16,
                        fontWeight: FontWeight.w600,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${def.category.label} · ${formatSeconds(def.durationMs)} · ${def.slotCount} clips · 9:16',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xCCFFFFFF),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.premium);
  final String label;
  final bool premium;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: premium ? const Color(0xFFFFD23F) : const Color(0xCCFFFFFF),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: pikoBackground,
        fontSize: 9,
        fontWeight: FontWeight.w600,
        letterSpacing: .8,
      ),
    ),
  );
}
