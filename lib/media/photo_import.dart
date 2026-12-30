import 'dart:io';
import 'dart:ui' as ui;

import '../domain/project.dart';

/// Photos become still-frame assets, the same kind the freeze-frame tool
/// makes, so the editing and export engines treat them like any still.
class PhotoImport {
  static const maxLongEdge = 2160;

  static Future<MediaAsset> importPhoto({
    required String sourcePath,
    required String name,
    required Directory projectDirectory,
  }) async {
    final bytes = await File(sourcePath).readAsBytes();
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width, h = descriptor.height;
      if (w <= 0 || h <= 0) {
        throw const FormatException('This picture is empty.');
      }
      final scale = maxLongEdge / (w > h ? w : h);
      codec = await descriptor.instantiateCodec(
        targetWidth: scale < 1 ? (w * scale).round() : null,
      );
      image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const FormatException('The picture could not be converted.');
      }
      final id = newId();
      final directory = await Directory('${projectDirectory.path}/media')
          .create(recursive: true);
      final target = File('${directory.path}/$id.png');
      await target.writeAsBytes(data.buffer.asUint8List(), flush: true);
      return MediaAsset(
        id: id,
        name: name,
        path: target.path,
        durationMs: MediaAsset.maxImageDurationMs,
        width: image.width,
        height: image.height,
        kind: MediaKind.image,
        thumbnailPath: target.path,
      );
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }
}
