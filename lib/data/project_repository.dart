import 'dart:convert';
import 'dart:io';

import '../domain/project.dart';

class ProjectLibrary {
  const ProjectLibrary(this.projects, this.warnings);
  final List<PikoProject> projects;
  final List<String> warnings;
}

class ProjectRepository {
  ProjectRepository(this.root);
  final Directory root;
  Future<void> _writes = Future.value();

  Directory directoryFor(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(id)) {
      throw ArgumentError('Invalid project ID.');
    }
    return Directory('${root.path}/$id');
  }

  Future<void> _serialize(Future<void> Function() operation) {
    final pending = _writes.then((_) => operation());
    _writes = pending.catchError((Object _) {});
    return pending;
  }

  Future<void> save(PikoProject project) => _serialize(() async {
    project.validate();
    final directory = await directoryFor(project.id).create(recursive: true);
    final target = File('${directory.path}/project.json');
    final temporary = File('${target.path}.tmp');
    final backup = File('${target.path}.bak');
    await temporary.writeAsString(jsonEncode(project.toJson()), flush: true);
    if (await target.exists()) {
      // Copy rather than rename: a failed backup must leave the main file intact.
      // Only replace a backup with a validated primary document.
      try {
        PikoProject.fromJson(
          jsonDecode(await target.readAsString()) as Map<String, dynamic>,
        );
        await target.copy(backup.path);
      } on FormatException {
        // Retain the last good backup when recovering a damaged primary file.
      } on TypeError {
        // Retain the last good backup when recovering a malformed document.
      } on ArgumentError {
        // Unknown enum values can also make a primary document unreadable.
      }
    }
    if (Platform.isWindows && await target.exists()) await target.delete();
    await temporary.rename(target.path);
  });

  /// Drops assets no clip, sound or overlay uses, saves, then deletes their
  /// files. Call only when undo history is gone (leaving the editor). Only
  /// files inside this project's own folder are ever deleted.
  Future<PikoProject> pruneUnusedMedia(PikoProject project) async {
    final unused = project.unusedAssets;
    if (unused.isEmpty) return project;
    final pruned = project.copyWith(
      assets: [
        for (final a in project.assets)
          if (!unused.contains(a)) a,
      ],
    );
    await save(pruned);
    final folder = directoryFor(project.id).absolute.path.replaceAll('\\', '/');
    for (final asset in unused) {
      // Its preview copy (see Proxies) goes with it.
      final proxy = '$folder/proxies/${asset.id}.mp4';
      for (final path in [asset.path, ?asset.thumbnailPath, proxy]) {
        final normal = File(path).absolute.path.replaceAll('\\', '/');
        if (!normal.startsWith('$folder/')) continue;
        try {
          await File(path).delete();
        } on FileSystemException {
          // Already gone, or in use; the project no longer references it.
        }
      }
    }
    return pruned;
  }

  Future<ProjectLibrary> load() async {
    await _writes;
    await root.create(recursive: true);
    final projects = <PikoProject>[];
    final warnings = <String>[];
    await for (final entity in root.list()) {
      if (entity is! Directory) continue;
      final primary = File('${entity.path}/project.json');
      final backup = File('${primary.path}.bak');
      final temporary = File('${primary.path}.tmp');
      if (!await primary.exists() &&
          !await backup.exists() &&
          !await temporary.exists()) {
        continue;
      }
      PikoProject? recovered;
      for (final candidate in [primary, backup, temporary]) {
        if (!await candidate.exists()) continue;
        try {
          final project = PikoProject.fromJson(
            jsonDecode(await candidate.readAsString()) as Map<String, dynamic>,
          );
          if (!await FileSystemEntity.identical(
            directoryFor(project.id).path,
            entity.path,
          )) {
            throw const FormatException(
              'Project folder does not match its ID.',
            );
          }
          recovered = project;
          if (candidate.path != primary.path) {
            warnings.add('Recovered ${project.name} from a local backup.');
          }
          break;
        } catch (_) {
          // Try the last complete document. Keep damaged files for recovery.
        }
      }
      if (recovered == null) {
        warnings.add('A project could not be opened. Its files were kept.');
      } else {
        projects.add(recovered);
      }
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return ProjectLibrary(projects, warnings);
  }

  /// An independent copy owns its media, so deleting either project is safe.
  Future<PikoProject> duplicate(PikoProject project) async {
    await _writes;
    final baseName = project.name.length > 75
        ? project.name.substring(0, 75)
        : project.name;
    final fresh = PikoProject.create('$baseName copy', project.frame);
    final source = directoryFor(project.id).absolute;
    final target = directoryFor(fresh.id).absolute;
    if (await target.exists()) throw StateError('Project already exists.');
    await target.create(recursive: true);
    try {
      if (await source.exists()) {
        await for (final entity in source.list(
          recursive: true,
          followLinks: false,
        )) {
          final relative = entity.path.substring(source.path.length + 1);
          if (relative == 'project.json' ||
              relative.startsWith('project.json.')) {
            continue;
          }
          final destination = '${target.path}/$relative';
          if (entity is Directory) {
            await Directory(destination).create(recursive: true);
          } else if (entity is File) {
            await File(destination).parent.create(recursive: true);
            await entity.copy(destination);
          }
        }
      }
      final oldPrefix = source.path.replaceAll('\\', '/');
      final newPrefix = target.path.replaceAll('\\', '/');
      Object? relocate(Object? value, {String? key}) {
        if (value is String &&
            const {'path', 'thumbnailPath', 'lut', 'fontFile', 'matte'}.contains(key)) {
          final normal = value.replaceAll('\\', '/');
          if (normal.startsWith('$oldPrefix/')) {
            return '$newPrefix${normal.substring(oldPrefix.length)}';
          }
        }
        if (value is List) {
          return value.map((v) => relocate(v, key: key)).toList();
        }
        if (value is Map) {
          return value.map(
            (k, v) => MapEntry(k, relocate(v, key: k as String)),
          );
        }
        return value;
      }

      final document = Map<String, dynamic>.from(
        relocate(project.toJson()) as Map,
      );
      document.addAll({
        'id': fresh.id,
        'name': fresh.name,
        'createdAt': fresh.createdAt.toIso8601String(),
        'updatedAt': fresh.updatedAt.toIso8601String(),
      });
      final copy = PikoProject.fromJson(document);
      await save(copy);
      return copy;
    } catch (_) {
      // This exclusively created directory is always inside this repository.
      await target.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> delete(String id) => _serialize(() async {
    final directory = directoryFor(id);
    if (await directory.exists()) await directory.delete(recursive: true);
  });
}
