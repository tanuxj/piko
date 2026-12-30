import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/sound_library.dart';

/// Bundled library sounds as real files, because the native preview player and the importer read paths.
class SoundFiles {
  /// The sound written once to app storage (re-written if the bundled copy changed size).
  static Future<File> cached(SoundEffect effect) async {
    final root = await getApplicationSupportDirectory();
    final dir = await Directory('${root.path}/sound-library')
        .create(recursive: true);
    final file = File('${dir.path}/${effect.id}.m4a');
    final data = await rootBundle.load(effect.assetPath);
    if (!await file.exists() || await file.length() != data.lengthInBytes) {
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
    }
    return file;
  }
}
