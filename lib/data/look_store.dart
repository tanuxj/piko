import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../domain/look_preset.dart';

/// Saved looks, as JSON beside the projects folder, so every project can use them.
class LookStore extends ChangeNotifier {
  LookStore(this.file);
  final File file;

  static final _shared = <String, LookStore>{};

  /// One shared store per projects folder.
  factory LookStore.forProjects(Directory projectsRoot) => _shared.putIfAbsent(
    projectsRoot.path,
    () => LookStore(File('${projectsRoot.parent.path}/looks/looks.json')),
  );

  LookShelf _shelf = const LookShelf();
  bool _loaded = false;
  LookShelf get shelf => _shelf;
  bool get loaded => _loaded;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (await file.exists()) {
        _shelf = LookShelf.fromJson(jsonDecode(await file.readAsString()));
      }
    } catch (_) {
      // A damaged file must not block the editor; start with no looks.
      _shelf = const LookShelf();
    }
    notifyListeners();
  }

  Future<void> _write(LookShelf next) async {
    _shelf = next;
    notifyListeners();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(next.toJson()), flush: true);
    await temporary.rename(file.path);
  }

  Future<void> add(LookPreset look) => _write(_shelf.add(look));
  Future<void> rename(String id, String name) =>
      _write(_shelf.rename(id, name));
  Future<void> remove(String id) => _write(_shelf.remove(id));
}
