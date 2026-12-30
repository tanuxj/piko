import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'studio_components.dart';

/// Shared building blocks for the inline editing panels and the dock.

/// One dock tool: icon over a short label, 56dp wide, 48dp+ tall.
class DockButton extends StatelessWidget {
  const DockButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.selected = false,
    this.danger = false,
    this.badge = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected, danger, badge;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final iconColor = !enabled
        ? pikoDisabled
        : danger
        ? pikoDanger
        : selected
        ? pikoBackground
        : pikoText;
    final labelColor = !enabled
        ? pikoDisabled
        : danger
        ? pikoDanger
        : selected
        ? pikoLime
        : pikoMuted;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 74, minHeight: 74),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: pikoMs(context, 140),
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? pikoLime : pikoSurface,
                      border: Border.all(
                        color: selected ? pikoLime : pikoBorder,
                      ),
                    ),
                    child: Icon(icon, size: 21, color: iconColor),
                  ),
                  if (badge)
                    const Positioned(
                      right: 1,
                      top: 1,
                      child: CircleAvatar(radius: 4, backgroundColor: pikoLime),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              ExcludeSemantics(
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: pikoCaption.copyWith(
                    fontSize: 9.5,
                    letterSpacing: .7,
                    color: labelColor,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Frame for every inline panel: a title row with Cancel / Done, an optional
/// Reset, and the controls. Lives in the workspace, never over the video.
class PanelFrame extends StatelessWidget {
  const PanelFrame({
    super.key,
    required this.title,
    required this.onDone,
    required this.onCancel,
    this.onReset,
    this.trailing,
    required this.child,
  });
  final String title;
  final VoidCallback onDone, onCancel;
  final VoidCallback? onReset;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: pikoPanel,
      border: Border(top: BorderSide(color: pikoBorder)),
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 56,
          child: Row(
            children: [
              IconButton(
                tooltip: 'Cancel $title',
                onPressed: onCancel,
                icon: const Icon(Icons.close_rounded, size: 22),
                style: IconButton.styleFrom(foregroundColor: pikoMuted),
              ),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.1,
                    color: pikoText,
                  ),
                ),
              ),
              ?trailing,
              if (onReset != null)
                TextButton(
                  onPressed: onReset,
                  style: TextButton.styleFrom(foregroundColor: pikoMuted),
                  child: const Text('Reset'),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 8, left: 4),
                child: FilledButton(
                  onPressed: onDone,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(sp16, 0, sp16, sp12),
          child: child,
        ),
      ],
    ),
  );
}

/// A labelled slider with its current value, one row high.
class LabeledSlider extends StatelessWidget {
  const LabeledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.display,
    this.divisions,
    this.onChangeEnd,
    this.labelWidth = 76,
  });
  final double labelWidth;
  final String label;
  final double value, min, max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String? display;
  final int? divisions;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: labelWidth,
        child: Text(
          label,
          style: const TextStyle(fontSize: 13, color: pikoMuted),
        ),
      ),
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            activeTrackColor: pikoLime,
            inactiveTrackColor: pikoSurface,
            thumbColor: pikoText,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
          ),
          child: Semantics(
            label: label,
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
      ),
      PikoNumericValue(value: display ?? value.toStringAsFixed(2)),
    ],
  );
}

/// A compact selectable chip used in horizontal choosers.
class PickChip extends StatelessWidget {
  const PickChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    enabled: onTap != null,
    label: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: AnimatedContainer(
        duration: pikoMs(context, 120),
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? pikoAccentTint : pikoSurface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected ? pikoLime.withValues(alpha: .7) : pikoBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: selected ? pikoLime : pikoMuted),
              const SizedBox(width: 6),
            ],
            ExcludeSemantics(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? pikoLime : pikoText,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Horizontal row of [PickChip]s that scrolls instead of wrapping.
class ChipStrip extends StatelessWidget {
  const ChipStrip({super.key, required this.children, this.height = 48});
  final List<Widget> children;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: sp8),
      itemBuilder: (_, i) => children[i],
    ),
  );
}

/// Outlined square tile with a small drawing and a caption (presets, looks).
class PreviewTile extends StatelessWidget {
  const PreviewTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    this.size = 64,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    enabled: onTap != null,
    label: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: size + 8,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: pikoMs(context, 120),
              width: size,
              height: size,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: pikoSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? pikoLime : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(child: child),
                  if (selected)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          color: pikoLime,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 12,
                          color: pikoBackground,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? pikoText : pikoMuted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Round colour swatch.
class Swatch extends StatelessWidget {
  const Swatch({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
    required this.label,
  });
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? pikoLime : pikoBorder,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: selected
              ? Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: color.computeLuminance() > .5
                      ? Colors.black
                      : Colors.white,
                )
              : null,
        ),
      ),
    ),
  );
}
