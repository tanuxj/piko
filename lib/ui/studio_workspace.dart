import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Opening a tool never replaces the preview or timeline's widget branch.
/// Phones use a lower inspector; tablets gain an independent side inspector.
class StudioWorkspace extends StatelessWidget {
  const StudioWorkspace({
    super.key,
    required this.preview,
    required this.playback,
    required this.timeline,
    this.timelineControls,
    this.dock,
    this.inspector,
    this.hideTimeline = false,
  });
  final bool hideTimeline;
  final Widget preview, playback, timeline;
  final Widget? timelineControls, dock, inspector;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Keep the inspector in the same branch when a tablet keyboard opens.
      final wide = box.maxWidth >= 720;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: preview),
                playback,
                timelineControls ?? const SizedBox.shrink(),
                Offstage(offstage: hideTimeline, child: timeline),
                AnimatedSize(
                  duration: pikoMs(context, 200),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: wide && inspector != null
                      ? const SizedBox.shrink()
                      : inspector ?? dock ?? const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          if (wide && inspector != null) ...[
            const VerticalDivider(width: 1, color: pikoBorder),
            SizedBox(
              width: 340,
              child: ColoredBox(
                color: pikoPanel,
                child: SingleChildScrollView(child: inspector!),
              ),
            ),
          ],
        ],
      );
    },
  );
}
