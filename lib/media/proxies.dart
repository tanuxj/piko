import 'dart:io';

import '../domain/project.dart';

/// Preview copies ("proxies"): lighter 720p versions of big videos that the
/// preview plays while editing. Export always reads the originals.
///
/// A copy is a file named after its asset id in the project's `proxies`
/// folder. Imported media never changes once it has an id, so a copy that
/// exists is always the right one; nothing about it is saved in the project.
class Proxies {
  const Proxies._();

  /// Videos whose short side is above this get a copy.
  static const shortSide = 720;

  static Directory folder(Directory projectDirectory) =>
      Directory('${projectDirectory.path}/proxies');

  static File fileFor(Directory projectDirectory, String assetId) =>
      File('${folder(projectDirectory).path}/$assetId.mp4');

  /// True for a video big enough that a copy makes editing smoother.
  static bool worthIt(MediaAsset asset) =>
      asset.kind == MediaKind.video &&
      asset.width > 0 &&
      asset.height > 0 &&
      (asset.width < asset.height ? asset.width : asset.height) > shortSide;

  /// Videos used in the project (timeline or layers) that could have a copy.
  static List<MediaAsset> candidates(PikoProject project) {
    final used = {
      for (final c in project.clips) c.assetId,
      for (final o in project.overlays) o.assetId,
    };
    return [
      for (final a in project.assets)
        if (used.contains(a.id) && worthIt(a)) a,
    ];
  }

  /// Asset id to copy path, for each copy already made.
  static Map<String, String> existing(
    PikoProject project,
    Directory projectDirectory,
  ) => {
    for (final a in candidates(project))
      if (fileFor(projectDirectory, a.id).existsSync())
        a.id: fileFor(projectDirectory, a.id).path,
  };

  /// Deletes every copy; returns how many bytes were freed.
  static Future<int> removeAll(Directory projectDirectory) async {
    final dir = folder(projectDirectory);
    if (!await dir.exists()) return 0;
    var bytes = 0;
    await for (final f in dir.list()) {
      if (f is File) bytes += await f.length();
    }
    await dir.delete(recursive: true);
    return bytes;
  }

  /// Total size of the copies on disk.
  static int sizeOnDisk(Directory projectDirectory) {
    final dir = folder(projectDirectory);
    if (!dir.existsSync()) return 0;
    return dir.listSync().whereType<File>().fold(
      0,
      (sum, f) => sum + f.lengthSync(),
    );
  }
}
