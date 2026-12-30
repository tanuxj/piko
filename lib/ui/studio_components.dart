import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Flat, scrollable categories keep advanced tools discoverable on small phones.
class PikoCategoryTabs extends StatelessWidget {
  const PikoCategoryTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      scrollDirection: Axis.horizontal,
      itemCount: labels.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => Semantics(
        button: true,
        selected: selected == i,
        child: Center(
          child: GestureDetector(
            onTap: () => onSelected(i),
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: pikoMs(context, 140),
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i == selected ? pikoText : Colors.transparent,
                borderRadius: BorderRadius.circular(17),
                border: Border.all(
                  color: i == selected ? pikoText : pikoBorder,
                ),
              ),
              child: Text(
                labels[i],
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: i == selected ? pikoBackground : pikoMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class PikoIconButton extends StatelessWidget {
  const PikoIconButton({
    super.key,
    required this.label,
    required this.icon,
    this.onPressed,
    this.selected = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool selected;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: IconButton(
      tooltip: label,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: selected ? pikoLime : pikoText,
        backgroundColor: selected ? pikoAccentTint : Colors.transparent,
        shape: const CircleBorder(),
      ),
      icon: Icon(icon, size: 22),
    ),
  );
}

/// Shared, bounded image decoding for the library and export summary.
class PikoThumbnail extends StatelessWidget {
  const PikoThumbnail({super.key, this.path, this.icon = Icons.movie_outlined});
  final String? path;
  final IconData icon;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: pikoSurface,
    child: path == null
        ? _empty()
        : Image.file(
            File(path!),
            fit: BoxFit.cover,
            cacheWidth: 640,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => _empty(),
          ),
  );
  Widget _empty() => Center(child: Icon(icon, size: 28, color: pikoFaint));
}

class PikoEmptyState extends StatelessWidget {
  const PikoEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.video_library_outlined,
    this.action,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: pikoFaint, size: 32),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: pikoMuted, fontSize: 13),
        ),
        if (action != null)
          Padding(padding: const EdgeInsets.only(top: 16), child: action!),
      ],
    ),
  );
}

class PikoNumericValue extends StatelessWidget {
  const PikoNumericValue({
    super.key,
    required this.value,
    this.onTap,
    this.label,
  });
  final String value;
  final String? label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: onTap != null,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        alignment: Alignment.centerRight,
        child: Text(
          value,
          maxLines: 1,
          style: const TextStyle(
            fontSize: 12,
            color: pikoText,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ),
  );
}

/// Tool search is local; the callbacks are the same live editing operations.
class PikoToolBrowser extends StatefulWidget {
  const PikoToolBrowser({super.key, required this.tools});
  final List<
    ({String label, IconData icon, String group, VoidCallback? action})
  >
  tools;
  @override
  State<PikoToolBrowser> createState() => _PikoToolBrowserState();
}

class _PikoToolBrowserState extends State<PikoToolBrowser> {
  int _category = 0;
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final categories = ['All', ...widget.tools.map((t) => t.group).toSet()];
    final tools = widget.tools
        .where(
          (t) =>
              (_category == 0 || t.group == categories[_category]) &&
              t.label.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          onChanged: (v) => setState(() => _query = v),
          decoration: const InputDecoration(
            hintText: 'Find a tool',
            prefixIcon: Icon(Icons.search_rounded),
            isDense: true,
            contentPadding: EdgeInsets.all(12),
          ),
        ),
        PikoCategoryTabs(
          labels: categories,
          selected: _category,
          onSelected: (i) => setState(() => _category = i),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in tools)
                SizedBox(
                  width: (box.maxWidth - 8) / 2,
                  child: Material(
                    color: pikoSurface,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      onTap: t.action,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              t.icon,
                              size: 20,
                              color: t.action == null
                                  ? pikoDisabled
                                  : pikoMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                t.label,
                                maxLines: 2,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: t.action == null
                                      ? pikoDisabled
                                      : pikoText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (tools.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'No matching tools.',
              style: TextStyle(color: pikoMuted),
            ),
          ),
      ],
    );
  }
}
