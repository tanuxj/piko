import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/title_style.dart';
import '../media/bundled_fonts.dart';
import 'theme.dart';

Future<String> pikoPreviewFont(TitleFont font) => _PikoFontTileState._faces
    .putIfAbsent(font, () => _PikoFontTileState._load(font));

/// Load the same Android system face that the native title renderer uses.
/// No network fonts, new dependencies, or replacement faces are involved.
class PikoFontTile extends StatefulWidget {
  const PikoFontTile({
    super.key,
    required this.font,
    required this.sample,
    required this.selected,
    required this.onTap,
  });
  final TitleFont font;
  final String sample;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<PikoFontTile> createState() => _PikoFontTileState();
}

class _PikoFontTileState extends State<PikoFontTile> {
  static final _faces = <TitleFont, Future<String>>{};
  static Future<String> _load(TitleFont f) async {
    if (!Platform.isAndroid) return f.family;
    final file = switch (f) {
      TitleFont.serif => 'NotoSerif-Regular.ttf',
      TitleFont.mono => 'DroidSansMono.ttf',
      TitleFont.script => 'DancingScript-Regular.ttf',
      _ => 'Roboto-Regular.ttf',
    };
    try {
      final bytes = await File('/system/fonts/$file').readAsBytes();
      final family = 'piko-preview-${f.name}';
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      return family;
    } catch (_) {
      return f.family;
    }
  }

  late Future<String> _family = _faces.putIfAbsent(
    widget.font,
    () => _load(widget.font),
  );
  @override
  void didUpdateWidget(PikoFontTile old) {
    super.didUpdateWidget(old);
    if (old.font != widget.font) {
      _family = _faces.putIfAbsent(widget.font, () => _load(widget.font));
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: widget.selected,
    label: '${widget.font.label} font',
    child: InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: pikoMs(context, 140),
        width: 112,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: pikoSurface,
          border: Border.all(
            color: widget.selected ? pikoLime : Colors.transparent,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: ExcludeSemantics(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: Center(
                  child: FutureBuilder<String>(
                    future: _family,
                    builder: (_, face) => Text(
                      widget.sample.isEmpty ? 'Aa' : widget.sample,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: face.data ?? widget.font.family,
                        fontSize: 20,
                        fontVariations: widget.font == TitleFont.condensed
                            ? const [FontVariation('wdth', 75)]
                            : null,
                        fontWeight: widget.font == TitleFont.medium
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: pikoText,
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.selected)
                    const Padding(
                      padding: EdgeInsets.only(right: 3),
                      child: Icon(
                        Icons.check_rounded,
                        color: pikoLime,
                        size: 12,
                      ),
                    ),
                  Text(
                    widget.font.label,
                    style: const TextStyle(color: pikoMuted, fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A bundled display font drawn in its own face, so the carousel is a preview.
class PikoBundledFontTile extends StatefulWidget {
  const PikoBundledFontTile({
    super.key,
    required this.font,
    required this.sample,
    required this.selected,
    required this.onTap,
  });
  final BundledFont font;
  final String sample;
  final bool selected;
  final VoidCallback onTap;
  @override
  State<PikoBundledFontTile> createState() => _PikoBundledFontTileState();
}

class _PikoBundledFontTileState extends State<PikoBundledFontTile> {
  static final _loaded = <String, Future<void>>{};
  late final Future<void> _ready = _loaded.putIfAbsent(
    widget.font.id,
    () async {
      await (FontLoader(
        widget.font.previewFamily,
      )..addFont(rootBundle.load(widget.font.asset))).load();
    },
  );

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: widget.selected,
    label: '${widget.font.label} font',
    child: InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: pikoMs(context, 140),
        width: 112,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: widget.selected ? pikoAccentTint : pikoSurface,
          border: Border.all(color: widget.selected ? pikoLime : pikoBorder),
          borderRadius: BorderRadius.circular(16),
        ),
        child: ExcludeSemantics(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: FutureBuilder<void>(
                    future: _ready,
                    builder: (_, snap) => Text(
                      widget.sample.isEmpty ? 'Aa' : widget.sample,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: snap.connectionState == ConnectionState.done
                            ? widget.font.previewFamily
                            : null,
                        fontSize: 22,
                        color: pikoText,
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                widget.font.label,
                style: pikoCaption.copyWith(
                  fontSize: 9.5,
                  color: widget.selected ? pikoLime : pikoMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
