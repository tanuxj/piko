import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// A display font that ships inside the app (free licences, see
/// assets/fonts/LICENSES.txt). Picking one copies it into app storage and the
/// title uses it exactly like an imported font file, so preview and export agree.
class BundledFont {
  const BundledFont(this.id, this.label, this.asset);
  final String id, label, asset;
  String get previewFamily => 'piko-bundled-$id';
}

const bundledFonts = <BundledFont>[
  BundledFont('anton', 'Anton', 'assets/fonts/Anton-Regular.ttf'),
  BundledFont('bebas', 'Bebas', 'assets/fonts/BebasNeue-Regular.ttf'),
  BundledFont('lilita', 'Lilita', 'assets/fonts/LilitaOne-Regular.ttf'),
  BundledFont('bangers', 'Bangers', 'assets/fonts/Bangers-Regular.ttf'),
  BundledFont('marker', 'Marker', 'assets/fonts/PermanentMarker-Regular.ttf'),
  BundledFont('pacifico', 'Pacifico', 'assets/fonts/Pacifico-Regular.ttf'),
  BundledFont('lobster', 'Lobster', 'assets/fonts/Lobster-Regular.ttf'),
  BundledFont('shrikhand', 'Shrikhand', 'assets/fonts/Shrikhand-Regular.ttf'),
  BundledFont(
    'sacramento',
    'Sacramento',
    'assets/fonts/Sacramento-Regular.ttf',
  ),
  BundledFont('abril', 'Abril', 'assets/fonts/AbrilFatface-Regular.ttf'),
  BundledFont('righteous', 'Righteous', 'assets/fonts/Righteous-Regular.ttf'),
  BundledFont('bungee', 'Bungee', 'assets/fonts/Bungee-Regular.ttf'),
  BundledFont('monoton', 'Monoton', 'assets/fonts/Monoton-Regular.ttf'),
  BundledFont(
    'rubikmono',
    'Rubik Mono',
    'assets/fonts/RubikMonoOne-Regular.ttf',
  ),
  BundledFont('bowlby', 'Bowlby', 'assets/fonts/BowlbyOne-Regular.ttf'),
  BundledFont('luckiest', 'Luckiest', 'assets/fonts/LuckiestGuy-Regular.ttf'),
  BundledFont('pixel', 'Pixel', 'assets/fonts/PressStart2P-Regular.ttf'),
  BundledFont(
    'typewriter',
    'Typewriter',
    'assets/fonts/SpecialElite-Regular.ttf',
  ),
  BundledFont('satisfy', 'Satisfy', 'assets/fonts/Satisfy-Regular.ttf'),
  BundledFont('vibes', 'Great Vibes', 'assets/fonts/GreatVibes-Regular.ttf'),
  BundledFont('blackops', 'Black Ops', 'assets/fonts/BlackOpsOne-Regular.ttf'),
  BundledFont('creepster', 'Creepster', 'assets/fonts/Creepster-Regular.ttf'),
  BundledFont('russo', 'Russo', 'assets/fonts/RussoOne-Regular.ttf'),
  BundledFont(
    'archivo',
    'Archivo Black',
    'assets/fonts/ArchivoBlack-Regular.ttf',
  ),
  BundledFont('chewy', 'Chewy', 'assets/fonts/Chewy-Regular.ttf'),
  BundledFont('kaushan', 'Kaushan', 'assets/fonts/KaushanScript-Regular.ttf'),
  BundledFont('rocksalt', 'Rock Salt', 'assets/fonts/RockSalt-Regular.ttf'),
  BundledFont('fugaz', 'Fugaz', 'assets/fonts/FugazOne-Regular.ttf'),
  BundledFont(
    'staatliches',
    'Staatliches',
    'assets/fonts/Staatliches-Regular.ttf',
  ),
  BundledFont('alfa', 'Alfa Slab', 'assets/fonts/AlfaSlabOne-Regular.ttf'),
  BundledFont('titan', 'Titan', 'assets/fonts/TitanOne-Regular.ttf'),
  BundledFont(
    'yellowtail',
    'Yellowtail',
    'assets/fonts/Yellowtail-Regular.ttf',
  ),
  BundledFont(
    'bungeeshade',
    'Bungee Shade',
    'assets/fonts/BungeeShade-Regular.ttf',
  ),
];

/// Where a bundled font lives once installed.
Future<String> bundledFontPath(BundledFont font) async {
  final docs = await getApplicationDocumentsDirectory();
  return '${docs.path}/fonts/bundled-${font.id}.ttf';
}

/// Copies the font out of the app bundle (once) and returns its path.
Future<String> installBundledFont(BundledFont font) async {
  final path = await bundledFontPath(font);
  final file = File(path);
  if (!file.existsSync() || file.lengthSync() < 1024) {
    final data = await rootBundle.load(font.asset);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
  }
  return path;
}

/// The bundled font a title file path refers to, if any.
BundledFont? bundledFontFor(String? path) {
  if (path == null) return null;
  for (final f in bundledFonts) {
    if (path.endsWith('/bundled-${f.id}.ttf') ||
        path.endsWith('\\bundled-${f.id}.ttf')) {
      return f;
    }
  }
  return null;
}
