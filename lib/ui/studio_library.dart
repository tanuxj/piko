import 'package:material_ui/material_ui.dart';

import '../data/project_repository.dart';
import '../domain/project.dart';
import 'studio_components.dart';
import 'theme.dart';

enum _Sort { recent, oldest, name }

class StudioLibrary extends StatefulWidget {
  const StudioLibrary({
    super.key,
    required this.library,
    required this.onRefresh,
    required this.onCreate,
    required this.onTemplates,
    required this.onBrand,
    required this.onOpen,
    required this.onAction,
    this.error,
  });
  final ProjectLibrary? library;
  final Object? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onCreate, onTemplates, onBrand;
  final ValueChanged<PikoProject> onOpen;
  final void Function(String, PikoProject) onAction;
  @override
  State<StudioLibrary> createState() => _StudioLibraryState();
}

class _StudioLibraryState extends State<StudioLibrary> {
  String _query = '';
  _Sort _sort = _Sort.recent;
  bool _list = false;
  @override
  Widget build(BuildContext context) {
    final projects =
        widget.library?.projects
            .where(
              (p) => p.name.toLowerCase().contains(_query.trim().toLowerCase()),
            )
            .toList() ??
        <PikoProject>[];
    projects.sort(
      (a, b) => switch (_sort) {
        _Sort.recent => b.updatedAt.compareTo(a.updatedAt),
        _Sort.oldest => a.updatedAt.compareTo(b.updatedAt),
        _Sort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      },
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          const PikoMark(size: 30),
                          const SizedBox(width: 10),
                          const Text(
                            'piko',
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontSize: 27,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -1.3,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'STUDIO',
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              color: pikoMuted,
                              fontSize: 9,
                              letterSpacing: 2,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const Spacer(),
                          PikoIconButton(
                            label: 'Brand kit',
                            icon: Icons.palette_outlined,
                            onPressed: widget.onBrand,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Made for your next idea.',
                            style: Theme.of(context).textTheme.headlineLarge,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Your footage. Your point of view.',
                            style: TextStyle(color: pikoMuted),
                          ),
                          const SizedBox(height: 24),
                          Material(
                            color: pikoLime,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              onTap: widget.onCreate,
                              borderRadius: BorderRadius.circular(12),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 20,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.add_rounded,
                                      size: 28,
                                      color: pikoBackground,
                                    ),
                                    SizedBox(width: 14),
                                    Expanded(
                                      child: Text(
                                        'New project',
                                        style: TextStyle(
                                          color: pikoBackground,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 20,
                                      color: pikoBackground,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: widget.onTemplates,
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 0,
                              ),
                            ),
                            icon: const Icon(
                              Icons.auto_awesome_motion_outlined,
                              size: 20,
                              color: pikoMuted,
                            ),
                            label: const Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Explore templates',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: pikoFaint,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Your projects',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -.4,
                                  ),
                                ),
                              ),
                              PopupMenuButton<_Sort>(
                                tooltip: 'Sort projects',
                                initialValue: _sort,
                                onSelected: (v) => setState(() => _sort = v),
                                icon: const Icon(Icons.sort_rounded, size: 22),
                                itemBuilder: (_) => [
                                  for (final s in _Sort.values)
                                    CheckedPopupMenuItem(
                                      value: s,
                                      checked: s == _sort,
                                      child: Text(switch (s) {
                                        _Sort.recent => 'Last edited',
                                        _Sort.oldest => 'Oldest first',
                                        _Sort.name => 'Name A–Z',
                                      }),
                                    ),
                                ],
                              ),
                              PikoIconButton(
                                label: _list
                                    ? 'Show project grid'
                                    : 'Show project list',
                                icon: _list
                                    ? Icons.grid_view_outlined
                                    : Icons.view_agenda_outlined,
                                onPressed: () => setState(() => _list = !_list),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            onChanged: (v) => setState(() => _query = v),
                            decoration: const InputDecoration(
                              hintText: 'Search your projects',
                              prefixIcon: Icon(Icons.search_rounded, size: 20),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (widget.error != null)
                            PikoEmptyState(
                              title: 'Couldn’t open your projects',
                              message: 'Your files are still on this device.',
                              icon: Icons.error_outline_rounded,
                              action: TextButton(
                                onPressed: widget.onRefresh,
                                child: const Text('Try again'),
                              ),
                            ),
                          if (widget.library == null && widget.error == null)
                            const Padding(
                              padding: EdgeInsets.all(32),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                          for (final warning
                              in widget.library?.warnings ?? <String>[])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                warning,
                                style: const TextStyle(
                                  color: Colors.amber,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          if (widget.library != null && projects.isEmpty)
                            PikoEmptyState(
                              title: _query.isEmpty
                                  ? 'Your next story starts here.'
                                  : 'No matching projects.',
                              message: _query.isEmpty
                                  ? 'Add your clips to create your first edit.'
                                  : 'Try a different project name.',
                            ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    sliver: SliverLayoutBuilder(
                      builder: (context, box) {
                        final columns = (box.crossAxisExtent / 190)
                            .floor()
                            .clamp(2, 5);
                        return _list
                            ? SliverList.separated(
                                itemCount: projects.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (_, i) =>
                                    _card(projects[i], list: true),
                              )
                            : SliverGrid(
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: columns,
                                      crossAxisSpacing: 14,
                                      mainAxisSpacing: 20,
                                      mainAxisExtent:
                                          (box.crossAxisExtent -
                                                  (columns - 1) * 14) /
                                              columns *
                                              .66 +
                                          (MediaQuery.textScalerOf(context)
                                                      .scale(13) >
                                                  16
                                              ? 92
                                              : 70),
                                    ),
                                delegate: SliverChildBuilderDelegate(
                                  (_, i) => _card(projects[i]),
                                  childCount: projects.length,
                                ),
                              );
                      },
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            color: pikoFaint,
                            size: 12,
                          ),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Stored on your device',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: pikoFaint, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(PikoProject project, {bool list = false}) => PikoProjectCard(
    project: project,
    list: list,
    onOpen: () => widget.onOpen(project),
    onAction: (a) => widget.onAction(a, project),
  );
}

class PikoProjectCard extends StatelessWidget {
  const PikoProjectCard({
    super.key,
    required this.project,
    required this.onOpen,
    required this.onAction,
    this.list = false,
  });
  final PikoProject project;
  final VoidCallback onOpen;
  final ValueChanged<String> onAction;
  final bool list;
  @override
  Widget build(BuildContext context) {
    final thumb = project.clips.isEmpty
        ? null
        : project.assetFor(project.clips.first).thumbnailPath;
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PikoThumbnail(path: thumb),
          Positioned(
            bottom: 6,
            right: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .7),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Text(
                  formatTime(project.durationMs),
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final details = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${project.frame.ratio} · ${_date(project.updatedAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: pikoFaint),
                ),
              ],
            ),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Project actions for ${project.name}',
          icon: const Icon(
            Icons.more_horiz_rounded,
            color: pikoMuted,
            size: 20,
          ),
          onSelected: onAction,
          itemBuilder: (_) => [
            for (final (value, text, icon) in [
              ('rename', 'Rename', Icons.edit_outlined),
              ('duplicate', 'Duplicate', Icons.copy_outlined),
              ('delete', 'Delete project', Icons.delete_outline_rounded),
            ])
              PopupMenuItem(
                value: value,
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 18,
                      color: value == 'delete' ? pikoDanger : pikoMuted,
                    ),
                    const SizedBox(width: 12),
                    Text(text),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(12),
        child: list
            ? Row(
                children: [
                  SizedBox(width: 112, height: 76, child: image),
                  const SizedBox(width: 14),
                  Expanded(child: details),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: image),
                  details,
                ],
              ),
      ),
    );
  }

  String _date(DateTime value) {
    final days = DateTime.now().difference(value.toLocal()).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (days < 7) return '$days days ago';
    return '${value.day}/${value.month}/${value.year}';
  }
}
