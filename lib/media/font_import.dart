import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Checks the first bytes of a font file. Returns an error message, or null when it looks like TrueType/OpenType.
String? validateFontBytes(Uint8List b) {
  if (b.length < 1024) return 'That file is too small to be a font.';
  if (b.length > 20 * 1024 * 1024) return 'Fonts over 20 MB are not supported.';
  final tag = String.fromCharCodes(b.sublist(0, 4));
  final isTrueType = b[0] == 0 && b[1] == 1 && b[2] == 0 && b[3] == 0;
  if (isTrueType || tag == 'OTTO' || tag == 'true') return null;
  if (tag == 'ttcf') {
    return 'Font collections (.ttc) are not supported. Pick a single .ttf or .otf.';
  }
  if (tag == 'wOFF' || tag == 'wOF2') {
    return 'Web fonts (.woff) are not supported. Pick a .ttf or .otf.';
  }
  return 'That does not look like a TrueType or OpenType font.';
}

/// A readable name from a file name: "Playfair-Display_Bold.ttf" becomes "Playfair Display Bold".
String fontDisplayName(String path) {
  final file = path
      .split(RegExp(r'[\\/]'))
      .last
      .replaceFirst(RegExp(r'\.(ttf|otf)$', caseSensitive: false), '');
  final name = file.replaceAll(RegExp(r'[-_]+'), ' ').trim();
  return name.isEmpty
      ? 'Custom font'
      : (name.length > 40 ? name.substring(0, 40) : name);
}

class ImportedFont {
  const ImportedFont(this.path, this.name);
  final String path, name;
}

/// Asks for a font file, validates it and copies it into the app's own storage. Throws [FormatException] with a message to show.
Future<ImportedFont?> importFont() async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['ttf', 'otf'],
  );
  final source = picked.isEmpty ? null : picked.first.path;
  if (source == null) return null;
  final lower = source.toLowerCase();
  if (!lower.endsWith('.ttf') && !lower.endsWith('.otf')) {
    throw const FormatException('Choose a .ttf or .otf font file.');
  }
  final bytes = await File(source).readAsBytes();
  final problem = validateFontBytes(bytes);
  if (problem != null) throw FormatException(problem);
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}/fonts')..createSync(recursive: true);
  final target = File(
    '${dir.path}/${DateTime.now().microsecondsSinceEpoch}${lower.endsWith('.otf') ? '.otf' : '.ttf'}',
  );
  await target.writeAsBytes(bytes, flush: true);
  return ImportedFont(target.path, fontDisplayName(source));
}
