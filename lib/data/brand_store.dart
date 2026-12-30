import 'dart:convert';
import 'dart:io';

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../domain/project.dart';

/// The one brand kit, saved as JSON beside the projects folder.
class BrandStore extends ChangeNotifier {
  BrandStore(this.file);
  final File file;

  static final _shared = <String, BrandStore>{};

  /// One shared store per projects folder, kept beside it like the template state.
  factory BrandStore.forProjects(Directory projectsRoot) => _shared.putIfAbsent(
    projectsRoot.path,
    () => BrandStore(File('${projectsRoot.parent.path}/brand/brand_kit.json')),
  );

  Directory get logoDirectory => Directory('${file.parent.path}/logos');
  BrandKit? _kit;
  bool _loaded = false;
  BrandKit? get kit => _kit;
  bool get loaded => _loaded;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!await file.exists()) return;
      _kit = BrandKit.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      // A damaged kit file must not block the app; start without a kit.
      _kit = null;
    }
    notifyListeners();
  }

  Future<void> save(BrandKit kit) async {
    kit.validate();
    _kit = kit;
    notifyListeners();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(kit.toJson()), flush: true);
  }

  Future<void> clear() async {
    _kit = null;
    notifyListeners();
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Copies a picked image into the kit folder as a size-limited PNG.
  static Future<String> importLogo(
    String sourcePath,
    Directory brandDirectory,
  ) => BrandLogo.import(sourcePath, brandDirectory);
}

class BrandLogo {
  static const maxEdge = 512;
  static Future<String> import(String sourcePath, Directory directory) async {
    final bytes = await File(sourcePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final probe = (await codec.getNextFrame()).image;
    final w = probe.width, h = probe.height;
    probe.dispose();
    codec.dispose();
    if (w <= 0 || h <= 0) throw const FormatException('This picture is empty.');
    final scale = maxEdge / (w > h ? w : h);
    final sized = await ui.instantiateImageCodec(
      bytes,
      targetWidth: scale < 1 ? (w * scale).round() : null,
    );
    final image = (await sized.getNextFrame()).image;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const FormatException('The logo could not be converted.');
      }
      await directory.create(recursive: true);
      final target = File('${directory.path}/logo-${newId()}.png');
      await target.writeAsBytes(data.buffer.asUint8List(), flush: true);
      return target.path;
    } finally {
      image.dispose();
      sized.dispose();
    }
  }
}
