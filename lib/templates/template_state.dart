import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Favorites and recently used templates, saved next to the projects folder.
class TemplateState extends ChangeNotifier {
  TemplateState(this.file);
  final File file;
  static const maxRecent = 8;
  final Set<String> _favorites = {};
  final List<String> _recent = [];
  bool _loaded = false;

  Set<String> get favorites => Set.unmodifiable(_favorites);
  List<String> get recent => List.unmodifiable(_recent);
  bool isFavorite(String id) => _favorites.contains(id);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (!await file.exists()) return;
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      _favorites
        ..clear()
        ..addAll((json['favorites'] as List).cast<String>());
      _recent
        ..clear()
        ..addAll((json['recent'] as List).cast<String>().take(maxRecent));
      notifyListeners();
    } catch (_) {
      // A damaged preferences file must never block the studio; start fresh.
    }
  }

  Future<void> toggleFavorite(String id) {
    _favorites.contains(id) ? _favorites.remove(id) : _favorites.add(id);
    notifyListeners();
    return persist();
  }

  Future<void> markUsed(String id) {
    _recent
      ..remove(id)
      ..insert(0, id);
    if (_recent.length > maxRecent) {
      _recent.removeRange(maxRecent, _recent.length);
    }
    notifyListeners();
    return persist();
  }

  @protected
  Future<void> persist() async {
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({'favorites': _favorites.toList(), 'recent': _recent}),
        flush: true,
      );
    } catch (_) {
      // Preferences are a convenience; failing to save is not worth an error.
    }
  }
}
