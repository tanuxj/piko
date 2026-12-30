import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/brand_store.dart';
import '../domain/project.dart';
import 'theme.dart';

typedef LogoPicker = Future<String?> Function();

Future<String?> pickLogoFile() async {
  final files = await FilePicker.pickFiles(type: FileType.image);
  return files.isEmpty ? null : files.first.path;
}

const brandSwatches = <int>[
  0xFF111111,
  0xFFFFFFFF,
  0xFF1B1B1F,
  0xFF0B3D91,
  0xFF1E8E3E,
  0xFFD93025,
  0xFFF9AB00,
  0xFFFF6F61,
  0xFF6C6CF0,
  0xFF8E24AA,
  0xFF00ACC1,
  0xFFFFE066,
  0xFFC6F26B,
  0xFFF3E9DC,
];

String _hex(int argb) =>
    (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

class BrandKitScreen extends StatefulWidget {
  const BrandKitScreen({
    super.key,
    required this.store,
    this.pickLogo = pickLogoFile,
  });
  final BrandStore store;
  final LogoPicker pickLogo;
  @override
  State<BrandKitScreen> createState() => _BrandKitScreenState();
}

class _BrandKitScreenState extends State<BrandKitScreen> {
  late BrandKit _kit = widget.store.kit ?? const BrandKit();
  late final _name = TextEditingController(text: _kit.name);
  late final _tagline = TextEditingController(text: _kit.tagline);
  late final _intro = TextEditingController(text: _kit.introText);
  late final _outro = TextEditingController(text: _kit.outroText);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _tagline, _intro, _outro]) {
      c.dispose();
    }
    super.dispose();
  }

  BrandKit get _draft => _kit.copyWith(
    name: _name.text.trim(),
    tagline: _tagline.text,
    introText: _intro.text,
    outroText: _outro.text,
  );

  Future<void> _logo() async {
    setState(() => _error = null);
    try {
      final path = await widget.pickLogo();
      if (path == null) return;
      setState(() => _busy = true);
      final stored = await BrandLogo.import(path, widget.store.logoDirectory);
      if (mounted) setState(() => _kit = _kit.copyWith(logoPath: stored));
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'That picture could not be used as a logo.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    try {
      final kit = _draft;
      kit.validate();
      await widget.store.save(kit);
      if (mounted) Navigator.pop(context, kit);
    } on FormatException {
      setState(
        () => _error =
            'Check the name and text lengths (up to ${BrandKit.maxText} characters, two lines).',
      );
    } catch (e) {
      setState(() => _error = 'The brand kit could not be saved.');
    }
  }

  Widget _colors(String label, int value, ValueChanged<int> onChanged) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Row(
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '#${_hex(value)}',
                  style: const TextStyle(color: pikoMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in brandSwatches)
                Semantics(
                  button: true,
                  label: '$label #${_hex(c)}',
                  selected: c == value,
                  child: GestureDetector(
                    onTap: () => onChanged(c),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: c == value ? pikoLime : Colors.white24,
                          width: c == value ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final kit = _draft;
    final on = Color(BrandKit.onColor(kit.primary));
    return Scaffold(
      appBar: AppBar(title: const Text('Brand kit')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const Text(
              'Set it once, then put it on any video in one tap.',
              style: TextStyle(color: pikoMuted),
            ),
            const SizedBox(height: 16),
            Container(
              key: const ValueKey('brand-preview'),
              height: 170,
              decoration: BoxDecoration(
                color: Color(kit.primary),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: Color(kit.secondary),
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(16),
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kit.logoPath != null &&
                            File(kit.logoPath!).existsSync())
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Image.file(File(kit.logoPath!), height: 40),
                          ),
                        Text(
                          (kit.introText.trim().isEmpty
                                  ? kit.name
                                  : kit.introText)
                              .toUpperCase(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: on,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            fontFamily: kit.headingFont.family,
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.symmetric(vertical: 8),
                          width: 60,
                          height: 3,
                          color: Color(kit.accent),
                        ),
                        if (kit.tagline.trim().isNotEmpty)
                          Text(
                            kit.tagline,
                            style: TextStyle(
                              color: on.withValues(alpha: .85),
                              fontFamily: kit.bodyFont.family,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Kit name'),
              onChanged: (_) => setState(() {}),
            ),
            Row(
              children: [
                if (kit.logoPath != null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(
                            () => _kit = _kit.copyWith(clearLogo: true),
                          ),
                    child: const Text('Remove logo'),
                  ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _logo,
                  icon: const Icon(Icons.image_outlined),
                  label: Text(
                    kit.logoPath == null ? 'Add logo' : 'Change logo',
                  ),
                ),
              ],
            ),
            if (kit.logoPath != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final corner in BrandCorner.values)
                    ChoiceChip(
                      label: Text(corner.label),
                      selected: kit.logoCorner == corner,
                      onSelected: (_) => setState(
                        () => _kit = _kit.copyWith(logoCorner: corner),
                      ),
                    ),
                ],
              ),
              Row(
                children: [
                  const Text('Logo size'),
                  Expanded(
                    child: Slider(
                      value: kit.logoScale,
                      min: ProjectLogo.minScale,
                      max: ProjectLogo.maxScale,
                      onChanged: (v) =>
                          setState(() => _kit = _kit.copyWith(logoScale: v)),
                    ),
                  ),
                ],
              ),
            ],
            _colors(
              'Primary colour',
              kit.primary,
              (c) => setState(() => _kit = _kit.copyWith(primary: c)),
            ),
            _colors(
              'Secondary colour',
              kit.secondary,
              (c) => setState(() => _kit = _kit.copyWith(secondary: c)),
            ),
            _colors(
              'Accent colour',
              kit.accent,
              (c) => setState(() => _kit = _kit.copyWith(accent: c)),
            ),
            const SizedBox(height: 18),
            const Text(
              'Heading font',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final f in TitleFont.values)
                  ChoiceChip(
                    key: ValueKey('heading-${f.name}'),
                    label: Text(
                      f.label,
                      style: TextStyle(fontFamily: f.family),
                    ),
                    selected: kit.headingFont == f,
                    onSelected: (_) =>
                        setState(() => _kit = _kit.copyWith(headingFont: f)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Body font',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final f in TitleFont.values)
                  ChoiceChip(
                    key: ValueKey('body-${f.name}'),
                    label: Text(
                      f.label,
                      style: TextStyle(fontFamily: f.family),
                    ),
                    selected: kit.bodyFont == f,
                    onSelected: (_) =>
                        setState(() => _kit = _kit.copyWith(bodyFont: f)),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _intro,
              maxLength: BrandKit.maxText,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Intro card text',
                hintText: 'Leave empty for no intro',
              ),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _tagline,
              maxLength: BrandKit.maxText,
              decoration: const InputDecoration(
                labelText: 'Tagline (on the cards)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _outro,
              maxLength: BrandKit.maxText,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Outro card text',
                hintText: 'Leave empty for no outro',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.amber),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Save brand kit'),
            ),
            if (widget.store.kit != null)
              TextButton(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  await widget.store.clear();
                  navigator.pop();
                },
                child: const Text('Delete brand kit'),
              ),
          ],
        ),
      ),
    );
  }
}

/// What the "Apply brand kit" sheet hands back.
class BrandApplyChoice {
  const BrandApplyChoice({
    required this.titles,
    required this.logo,
    required this.intro,
    required this.outro,
  });
  final bool titles, logo, intro, outro;
}

class BrandApplySheet extends StatefulWidget {
  const BrandApplySheet({super.key, required this.kit, required this.onEdit});
  final BrandKit kit;
  final VoidCallback onEdit;
  @override
  State<BrandApplySheet> createState() => _BrandApplySheetState();
}

class _BrandApplySheetState extends State<BrandApplySheet> {
  late bool _titles = true;
  late bool _logo = widget.kit.hasLogo;
  late bool _intro = widget.kit.hasIntro;
  late bool _outro = widget.kit.hasOutro;

  @override
  Widget build(BuildContext context) {
    final kit = widget.kit;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Make it yours.',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final c in [kit.primary, kit.secondary, kit.accent])
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24),
                    ),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    kit.name,
                    style: const TextStyle(color: pikoMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Brand the titles'),
              subtitle: Text('${kit.headingFont.label} font, accent colour'),
              value: _titles,
              onChanged: (v) => setState(() => _titles = v!),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Logo watermark'),
              subtitle: Text(
                kit.hasLogo
                    ? kit.logoCorner.label
                    : 'Add a logo in the brand kit',
              ),
              value: _logo && kit.hasLogo,
              onChanged: kit.hasLogo ? (v) => setState(() => _logo = v!) : null,
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Intro card'),
              subtitle: Text(
                kit.hasIntro
                    ? kit.introText
                    : 'Add intro text in the brand kit',
              ),
              value: _intro && kit.hasIntro,
              onChanged: kit.hasIntro
                  ? (v) => setState(() => _intro = v!)
                  : null,
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Outro card'),
              subtitle: Text(
                kit.hasOutro
                    ? kit.outroText
                    : 'Add outro text in the brand kit',
              ),
              value: _outro && kit.hasOutro,
              onChanged: kit.hasOutro
                  ? (v) => setState(() => _outro = v!)
                  : null,
            ),
            const Text(
              'One undo step. Applying again replaces earlier brand cards instead of adding more.',
              style: TextStyle(color: pikoMuted, fontSize: 11),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  BrandApplyChoice(
                    titles: _titles,
                    logo: _logo && kit.hasLogo,
                    intro: _intro && kit.hasIntro,
                    outro: _outro && kit.hasOutro,
                  ),
                ),
                child: const Text('Apply brand kit'),
              ),
            ),
            TextButton(
              onPressed: widget.onEdit,
              child: const Text('Edit brand kit'),
            ),
          ],
        ),
      ),
    );
  }
}
