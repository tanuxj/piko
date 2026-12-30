import 'package:material_ui/material_ui.dart';

import '../data/project_repository.dart';
import '../domain/project.dart';
import 'editor_screen.dart';
import 'theme.dart';
import 'studio_library.dart';
import 'brand_kit_screen.dart';
import '../data/brand_store.dart';
import 'templates/template_studio_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.repository});
  final ProjectRepository repository;
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  ProjectLibrary? _library;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final library = await widget.repository.load();
      if (mounted) {
        setState(() {
          _library = library;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _open(PikoProject project) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            EditorScreen(project: project, repository: widget.repository),
      ),
    );
    await _reload();
  }

  Future<void> _openBrandKit() async {
    final store = BrandStore.forProjects(widget.repository.root);
    await store.load();
    if (!mounted) return;
    await Navigator.of(context).push<BrandKit>(
      MaterialPageRoute(builder: (_) => BrandKitScreen(store: store)),
    );
  }

  Future<void> _openTemplates() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplateStudioScreen(repository: widget.repository),
      ),
    );
    await _reload();
  }

  Future<void> _create() async {
    final project = await showModalBottomSheet<PikoProject>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _CreateProjectSheet(),
    );
    if (project == null) return;
    try {
      await widget.repository.save(project);
      if (mounted) await _open(project);
    } catch (error) {
      if (mounted) showMessage(context, 'Could not create the project: $error');
    }
  }

  Future<void> _delete(PikoProject project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${project.name}?'),
        content: const Text(
          'This removes the project and its imported copies from Piko. Your original videos and saved exports are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep project'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.repository.delete(project.id);
      await _reload();
    } catch (error) {
      if (mounted) showMessage(context, 'Could not delete the project: $error');
    }
  }

  Future<void> _projectAction(String action, PikoProject project) async {
    if (action == 'delete') return _delete(project);
    if (action == 'duplicate') {
      try {
        await widget.repository.duplicate(project);
        await _reload();
        if (mounted) showMessage(context, 'Project duplicated.');
      } catch (_) {
        if (mounted) {
          showMessage(
            context,
            'Could not duplicate this project. Check available storage.',
          );
        }
      }
      return;
    }
    final name = TextEditingController(text: project.name);
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Rename project'),
        content: TextField(
          controller: name,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Project name'),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) Navigator.pop(dialog, v.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (name.text.trim().isNotEmpty) {
                Navigator.pop(dialog, name.text.trim());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // The dialog route can still be animating its TextField out.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    name.dispose();
    if (result == null || result == project.name) return;
    try {
      await widget.repository.save(project.copyWith(name: result));
      await _reload();
    } catch (_) {
      if (mounted) showMessage(context, 'Could not rename this project.');
    }
  }

  @override
  Widget build(BuildContext context) => StudioLibrary(
    library: _library,
    error: _error,
    onRefresh: _reload,
    onCreate: _create,
    onTemplates: _openTemplates,
    onBrand: _openBrandKit,
    onOpen: _open,
    onAction: _projectAction,
  );
}

class _CreateProjectSheet extends StatefulWidget {
  const _CreateProjectSheet();
  @override
  State<_CreateProjectSheet> createState() => _CreateProjectSheetState();
}

class _CreateProjectSheetState extends State<_CreateProjectSheet> {
  final _name = TextEditingController();
  ProjectFrame _frame = ProjectFrame.landscape;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      24,
      4,
      24,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'New project',
              style: TextStyle(
                fontSize: 22,
                letterSpacing: -1,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Choose a name and canvas.',
              style: TextStyle(color: pikoMuted),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _name,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Project name',
                hintText: 'My next story',
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Canvas',
              style: TextStyle(
                fontSize: 10,
                color: pikoMuted,
                letterSpacing: 0,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: ProjectFrame.values
                  .map(
                    (frame) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Semantics(
                          selected: _frame == frame,
                          button: true,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() => _frame = frame),
                            child: Container(
                              height: 100,
                              decoration: BoxDecoration(
                                color: _frame == frame
                                    ? pikoLime.withValues(alpha: .09)
                                    : pikoBackground,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _frame == frame
                                      ? pikoLime
                                      : pikoBorder,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: frame == ProjectFrame.portrait
                                        ? 21
                                        : frame == ProjectFrame.feed
                                        ? 29
                                        : 36,
                                    height: frame == ProjectFrame.landscape
                                        ? 21
                                        : 36,
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: _frame == frame
                                            ? pikoLime
                                            : pikoMuted,
                                        width: 1.5,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    frame.label,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: _frame == frame
                                          ? pikoLime
                                          : Colors.white,
                                    ),
                                  ),
                                  Text(
                                    frame.ratio,
                                    style: const TextStyle(
                                      color: pikoMuted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _name.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(
                        context,
                        PikoProject.create(_name.text, _frame),
                      ),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Create project'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
