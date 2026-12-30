import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/project.dart';
import 'theme.dart';

/// A lightweight gesture draft; rendering updates once on release.
class OverlayGuide extends StatefulWidget {
  const OverlayGuide({
    super.key,
    required this.project,
    required this.onBegin,
    required this.onApply,
    this.layer,
  });
  final PikoProject project;
  final VoidCallback onBegin;
  final ValueChanged<VideoOverlay> onApply;

  /// The layer being placed; the first one when null.
  final VideoOverlay? layer;
  @override
  State<OverlayGuide> createState() => _OverlayGuideState();
}

class _OverlayGuideState extends State<OverlayGuide> {
  VideoOverlay? _draft;
  double _lastScale = 1;
  @override
  void didUpdateWidget(OverlayGuide old) {
    super.didUpdateWidget(old);
    if (!identical(old.project, widget.project)) _draft = null;
  }

  VideoOverlay get _layer => widget.layer ?? widget.project.overlay!;

  void begin() {
    widget.onBegin();
    setState(() => _draft = _layer);
  }

  void finish() {
    final result = _draft;
    setState(() => _draft = null);
    if (result != null) widget.onApply(result);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final layer = _draft ?? _layer;
      final asset = widget.project.assetOfOverlay(layer);
      final aspect = widget.project.frame.width / widget.project.frame.height;
      final sourceAspect = asset.width / asset.height;
      final height = layer.height(aspect, sourceAspect);
      return Listener(
        onPointerCancel: (_) => setState(() => _draft = null),
        child: Stack(
          children: [
            Positioned(
              left: layer.x * box.maxWidth,
              top: layer.y * box.maxHeight,
              width: layer.width * box.maxWidth,
              height: height * box.maxHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: (d) {
                  _lastScale = 1;
                  begin();
                },
                onScaleEnd: (_) => finish(),
                onScaleUpdate: (d) {
                  if (_draft == null) return;
                  final factor = d.scale / _lastScale;
                  _lastScale = d.scale;
                  final maximum = VideoOverlay.maxWidth(aspect, sourceAspect);
                  final width = (_draft!.width * factor)
                      .clamp(math.min(.05, maximum), maximum)
                      .toDouble();
                  final h = width * aspect / sourceAspect;
                  setState(
                    () => _draft = _draft!.copyWith(
                      width: width,
                      x: (_draft!.x + d.focalPointDelta.dx / box.maxWidth)
                          .clamp(0.0, 1.0 - width)
                          .toDouble(),
                      y: (_draft!.y + d.focalPointDelta.dy / box.maxHeight)
                          .clamp(0.0, 1.0 - h)
                          .toDouble(),
                    ),
                  );
                },
                child: Semantics(
                  label: 'Move video overlay',
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: pikoLime, width: 2),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: ((layer.x + layer.width) * box.maxWidth - 16).clamp(
                0,
                math.max(0, box.maxWidth - 32),
              ),
              top: ((layer.y + height) * box.maxHeight - 16).clamp(
                0,
                math.max(0, box.maxHeight - 32),
              ),
              width: 32,
              height: 32,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => begin(),
                onPanCancel: () => setState(() => _draft = null),
                onPanEnd: (_) => finish(),
                onPanUpdate: (d) {
                  if (_draft == null) return;
                  final maximum = math.min(
                    1 - layer.x,
                    (1 - layer.y) * sourceAspect / aspect,
                  );
                  final minimum = math.min(.05, maximum);
                  final vertical = box.maxHeight * aspect / sourceAspect;
                  final deltaWidth =
                      (d.delta.dx * box.maxWidth + d.delta.dy * vertical) /
                      (box.maxWidth * box.maxWidth + vertical * vertical);
                  setState(
                    () => _draft = _draft!.copyWith(
                      width: (_draft!.width + deltaWidth).clamp(
                        minimum,
                        maximum,
                      ),
                    ),
                  );
                },
                child: Semantics(
                  label: 'Resize video overlay',
                  child: ColoredBox(
                    color: pikoLime,
                    child: Icon(
                      Icons.open_in_full,
                      color: Colors.black,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
