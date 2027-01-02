import 'project.dart';
import 'item_keys.dart';

/// Text on its own: a title placed anywhere on the timeline, over any clips, several at a time.
///
/// Its words, style, animations and keyframes live in [title], timed from the item's start: the title
/// runs from 0 to [durationMs], and its keys are in ms since [startMs]. So moving the item moves
/// everything with it.
class TextItem {
  const TextItem({
    required this.id,
    required this.startMs,
    required this.title,
  });

  static const maxItems = 50;
  static const minDurationMs = 300;
  static const defaultDurationMs = 3000;

  final String id;
  final int startMs;
  final ClipTitle title;

  int get durationMs => title.sourceOutMs;
  int get endMs => startMs + durationMs;

  void validate() {
    if (id.isEmpty ||
        startMs < 0 ||
        title.sourceInMs != 0 ||
        durationMs < minDurationMs) {
      throw const FormatException('Invalid text item.');
    }
    title.validate(durationMs);
  }

  TextItem copyWith({int? startMs, ClipTitle? title, String? id}) => TextItem(
    id: id ?? this.id,
    startMs: startMs ?? this.startMs,
    title: title ?? this.title,
  );

  /// The same item running from [start] to [end] on the timeline, with its keyframes kept on the same
  /// moments of the timeline (a key cut off by a new start leaves its value there).
  TextItem spanning(int start, int end) {
    final shift = startMs - start;
    return TextItem(
      id: id,
      startMs: start,
      title: title.copyWith(
        sourceInMs: 0,
        sourceOutMs: end - start,
        keys: title.keys.shifted(shift),
      ),
    );
  }

  /// The title as drawn [localMs] after the start (keyframed position and size applied).
  ClipTitle at(int localMs) => title.at(localMs);

  Map<String, Object?> toJson() => {
    'id': id,
    'start': startMs,
    'title': title.toJson(),
  };

  factory TextItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final start = json['start'];
    final title = json['title'];
    if (id is! String || start is! int || title is! Map) {
      throw const FormatException('Invalid text item.');
    }
    final item = TextItem(
      id: id,
      startMs: start,
      title: ClipTitle.fromJson(Map<String, dynamic>.from(title)),
    );
    item.validate();
    return item;
  }

  @override
  bool operator ==(Object other) =>
      other is TextItem &&
      other.id == id &&
      other.startMs == startMs &&
      mapEqualsDeep(other.title.toJson(), title.toJson());

  @override
  int get hashCode => Object.hash(id, startMs, title.text);
}

/// Text items dealt into timeline lanes: items that overlap in time go on separate lanes, each lane in
/// time order. The same rule the engine uses to draw them, so lane N on screen is lane N in the render.
List<List<TextItem>> textLanes(Iterable<TextItem> items) {
  final lanes = <List<TextItem>>[];
  final sorted = [...items]
    ..sort((a, b) {
      final t = a.startMs.compareTo(b.startMs);
      return t != 0 ? t : a.id.compareTo(b.id);
    });
  for (final item in sorted) {
    final lane = lanes.where((l) => l.last.endMs <= item.startMs).firstOrNull;
    if (lane != null) {
      lane.add(item);
    } else {
      lanes.add([item]);
    }
  }
  return lanes;
}

/// Deep equality for JSON-like values (maps, lists and scalars).
bool mapEqualsDeep(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !mapEqualsDeep(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!mapEqualsDeep(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
