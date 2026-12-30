import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../domain/project.dart';

/// Draws intro/outro card backgrounds. The headline itself is left to the
/// native animated title so it can move; this is the colour, logo and tagline.
class BrandCards {
  static Future<MediaAsset> render({
    required BrandKit kit,
    required ProjectFrame frame,
    required Directory projectDirectory,
    required bool intro,
  }) async {
    final width = frame.width.toDouble(), height = frame.height.toDouble();
    // Keep cards light: a solid card needs no more than 1080 px on its long edge.
    final scale = 1080 / (width > height ? width : height);
    final w = (width * scale).round(), h = (height * scale).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = Color(kit.primary),
    );
    canvas.drawRect(
      Rect.fromLTWH(w * .34, h * .55, w * .32, h * .006),
      Paint()..color = Color(kit.accent),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * .985, w.toDouble(), h * .015),
      Paint()..color = Color(kit.secondary),
    );
    final on = Color(BrandKit.onColor(kit.primary));
    final tagline = kit.tagline.trim();
    if (tagline.isNotEmpty) {
      final painter = TextPainter(
        text: TextSpan(
          text: tagline,
          style: TextStyle(
            color: on.withValues(alpha: .85),
            fontSize: h * .022,
            fontFamily: kit.bodyFont.family,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 2,
      )..layout(maxWidth: w * .8);
      painter.paint(canvas, Offset((w - painter.width) / 2, h * .575));
    }
    final logoPath = kit.logoPath;
    if (logoPath != null && File(logoPath).existsSync()) {
      try {
        final codec = await ui.instantiateImageCodec(
          await File(logoPath).readAsBytes(),
          targetWidth: (w * .3).round(),
        );
        final image = (await codec.getNextFrame()).image;
        canvas.drawImage(
          image,
          Offset((w - image.width) / 2, h * .3 - image.height / 2),
          Paint()..filterQuality = FilterQuality.high,
        );
        image.dispose();
        codec.dispose();
      } catch (_) {
        // A broken logo file should not stop the card from being made.
      }
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const FormatException('The card could not be drawn.');
      }
      final id =
          '${intro ? BrandKit.introPrefix : BrandKit.outroPrefix}${newId()}';
      final directory = await Directory('${projectDirectory.path}/media')
          .create(recursive: true);
      final file = File('${directory.path}/$id.png');
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      return MediaAsset(
        id: id,
        name: intro ? 'Brand intro' : 'Brand outro',
        path: file.path,
        durationMs: MediaAsset.maxImageDurationMs,
        width: w,
        height: h,
        kind: MediaKind.image,
        thumbnailPath: file.path,
      );
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}
