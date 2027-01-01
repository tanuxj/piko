/// Stickers: emoji, symbols and short word labels placed on the picture for a stretch of the timeline.
/// They are drawn natively by the same text layer as titles and captions, so preview and export match.
library;

import 'keyframes.dart';

enum StickerAnim {
  none('None'),
  pop('Pop'),
  bounce('Bounce'),
  fade('Fade'),
  slideUp('Rise');

  const StickerAnim(this.label);
  final String label;
}

class Sticker {
  const Sticker({
    required this.id,
    required this.glyph,
    required this.startMs,
    required this.endMs,
    this.x = 0,
    this.y = 0,
    this.size = 260,
    this.rotation = 0,
    this.colorArgb = 0xFFFFFFFF,
    this.anim = StickerAnim.pop,
    this.label = false,
    this.keys = const ClipAnim(),
  });

  static const maxStickers = 30;
  static const minDurationMs = 200;
  static const minSize = 40.0, maxSize = 600.0;
  static const maxGlyphLength = 16;

  final String id;

  /// One emoji, a symbol or a short label such as "WOW!".
  final String glyph;
  final int startMs, endMs;

  /// Centre of the sticker: -1 (left / top) to 1 (right / bottom), 0 is the middle of the frame.
  final double x, y;

  /// Text size in pixels of the frame (1080 on its short side): 260 is about a quarter of a landscape frame's height.
  final double size;

  /// Clockwise degrees, -180 to 180.
  final int rotation;

  /// Tint for symbols and labels. Colour emoji keep their own colours.
  final int colorArgb;
  final StickerAnim anim;

  /// Bold lettering with an outline, for word labels.
  final bool label;

  /// Keyframes for x, y, scale, rotation and opacity. Times are ms from [startMs], so moving the
  /// sticker keeps its animation; trimming its start shifts them (see [trimmedStart]).
  final ClipAnim keys;

  int get durationMs => endMs - startMs;

  void validate() {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(id) ||
        glyph.trim().isEmpty ||
        glyph.length > maxGlyphLength ||
        glyph.contains('\n') ||
        startMs < 0 ||
        endMs - startMs < minDurationMs ||
        ![x, y].every((v) => v.isFinite && v >= -1 && v <= 1) ||
        !size.isFinite ||
        size < minSize ||
        size > maxSize ||
        rotation < -180 ||
        rotation > 180 ||
        colorArgb < 0 ||
        colorArgb > 0xFFFFFFFF) {
      throw const FormatException('Invalid sticker.');
    }
    keys.validateItem();
  }

  /// The sticker starting at [newStartMs] with the same end: keys keep their place on the timeline.
  Sticker trimmedStart(int newStartMs) => copyWith(
    startMs: newStartMs,
    keys: keys.shifted(startMs - newStartMs),
  );

  Sticker copyWith({
    String? glyph,
    int? startMs,
    int? endMs,
    double? x,
    double? y,
    double? size,
    int? rotation,
    int? colorArgb,
    StickerAnim? anim,
    bool? label,
    ClipAnim? keys,
  }) => Sticker(
    id: id,
    glyph: glyph ?? this.glyph,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    x: x ?? this.x,
    y: y ?? this.y,
    size: size ?? this.size,
    rotation: rotation ?? this.rotation,
    colorArgb: colorArgb ?? this.colorArgb,
    anim: anim ?? this.anim,
    label: label ?? this.label,
    keys: keys ?? this.keys,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'glyph': glyph,
    'startMs': startMs,
    'endMs': endMs,
    'x': x,
    'y': y,
    'size': size,
    if (rotation != 0) 'rotation': rotation,
    if (colorArgb != 0xFFFFFFFF) 'color': colorArgb,
    'anim': anim.name,
    if (label) 'label': true,
    if (!keys.isEmpty) 'keys': keys.toJson(),
  };

  factory Sticker.fromJson(Map<String, dynamic> j) => Sticker(
    id: j['id'] as String,
    glyph: j['glyph'] as String,
    startMs: j['startMs'] as int,
    endMs: j['endMs'] as int,
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    size: (j['size'] as num).toDouble(),
    rotation: (j['rotation'] as int?) ?? 0,
    colorArgb: (j['color'] as int?) ?? 0xFFFFFFFF,
    anim: StickerAnim.values.byName(j['anim'] as String),
    label: (j['label'] as bool?) ?? false,
    keys: ClipAnim.fromJson(j['keys']),
  );

  @override
  bool operator ==(Object other) =>
      other is Sticker &&
      other.keys == keys &&
      _same(other.toJson()..remove('keys'), toJson()..remove('keys'));
  @override
  int get hashCode => Object.hashAll((toJson()..remove('keys')).values);

  static bool _same(Map<String, Object?> a, Map<String, Object?> b) =>
      a.length == b.length && a.keys.every((k) => a[k] == b[k]);
}

/// Checks a whole sticker list: size, unique ids and each sticker.
void validateStickers(List<Sticker> stickers) {
  if (stickers.length > Sticker.maxStickers ||
      stickers.map((s) => s.id).toSet().length != stickers.length) {
    throw const FormatException('Invalid stickers.');
  }
  for (final s in stickers) {
    s.validate();
  }
}

/// A shelf of stickers in the picker.
class StickerShelf {
  const StickerShelf(
    this.id,
    this.label,
    this.glyphs, {
    this.tint = false,
    this.words = false,
  });
  final String id, label;
  final List<String> glyphs;

  /// Symbols and labels can be recoloured; colour emoji cannot.
  final bool tint;

  /// Entries are words, drawn bold with an outline.
  final bool words;
}

const stickerShelves = <StickerShelf>[
  StickerShelf('faces', 'Faces', [
    '😀',
    '😂',
    '🤣',
    '😍',
    '😎',
    '🥳',
    '😭',
    '😱',
    '🤯',
    '🥺',
    '😡',
    '🤔',
    '😴',
    '🤩',
    '😇',
    '🙄',
    '😏',
    '🤗',
    '🤫',
    '🤡',
    '👻',
    '💀',
    '🤖',
    '👽',
  ]),
  StickerShelf('love', 'Hearts', [
    '❤️',
    '🧡',
    '💛',
    '💚',
    '💙',
    '💜',
    '🖤',
    '🤍',
    '💖',
    '💘',
    '💝',
    '💔',
    '💕',
    '💞',
    '😘',
    '🥰',
    '💋',
    '🌹',
    '💌',
    '💍',
  ]),
  StickerShelf('hands', 'Hands', [
    '👍',
    '👎',
    '👏',
    '🙌',
    '🙏',
    '🤝',
    '✌️',
    '🤞',
    '👌',
    '🤙',
    '💪',
    '👀',
    '👆',
    '👇',
    '👈',
    '👉',
    '✋',
    '🫶',
    '👋',
    '🫡',
  ]),
  StickerShelf('party', 'Party', [
    '🎉',
    '🎊',
    '🎈',
    '🎁',
    '🎂',
    '🥂',
    '🍾',
    '🪩',
    '🎶',
    '🎤',
    '🎬',
    '🏆',
    '🥇',
    '👑',
    '💎',
    '🔥',
    '✨',
    '🌟',
    '⚡',
    '💥',
  ]),
  StickerShelf('nature', 'Nature', [
    '🌞',
    '🌙',
    '⭐',
    '🌈',
    '☁️',
    '❄️',
    '🌊',
    '🌸',
    '🌻',
    '🍀',
    '🌴',
    '🌵',
    '🐶',
    '🐱',
    '🦋',
    '🐝',
    '🦄',
    '🐼',
    '🦁',
    '🐸',
  ]),
  StickerShelf('animals', 'Animals', [
    '🐻',
    '🐨',
    '🐯',
    '🐮',
    '🐷',
    '🐵',
    '🐔',
    '🐧',
    '🐦',
    '🦊',
    '🐰',
    '🐹',
    '🐢',
    '🐍',
    '🐙',
    '🦈',
    '🐬',
    '🐳',
    '🦖',
    '🦉',
  ]),
  StickerShelf('food', 'Food', [
    '🍕',
    '🍔',
    '🍟',
    '🌮',
    '🍣',
    '🍜',
    '🍩',
    '🍪',
    '🍰',
    '🍦',
    '🍎',
    '🍓',
    '🥑',
    '🍉',
    '☕',
    '🧋',
    '🍺',
    '🍷',
    '🥤',
    '🍫',
  ]),
  StickerShelf('travel', 'Travel', [
    '✈️',
    '🚗',
    '🏝️',
    '🗺️',
    '📍',
    '📸',
    '🎒',
    '⛰️',
    '🏖️',
    '🌅',
    '🚀',
    '🛰️',
    '🏠',
    '🗼',
    '🎡',
    '⛺',
  ]),
  StickerShelf('sports', 'Sports', [
    '⚽',
    '🏀',
    '🏈',
    '⚾',
    '🎾',
    '🏐',
    '🏏',
    '🏓',
    '🏸',
    '🥊',
    '⛳',
    '🏋️',
    '🚴',
    '🏄',
    '🏊',
    '🎯',
    '🛹',
    '⛷️',
    '🏁',
    '🥅',
  ]),
  StickerShelf('creator', 'Creator', [
    '📱',
    '💻',
    '🎮',
    '🎧',
    '🎥',
    '📷',
    '🎙️',
    '💰',
    '💸',
    '📈',
    '📉',
    '🛒',
    '📦',
    '🔗',
    '🗓️',
    '✏️',
    '📝',
    '📚',
    '🧠',
    '⌛',
  ]),
  StickerShelf('seasons', 'Seasons', [
    '🎃',
    '🎄',
    '🎅',
    '⛄',
    '🥚',
    '🎆',
    '🎇',
    '🧧',
    '🪔',
    '🍂',
    '🍁',
    '🌷',
    '☀️',
    '🌨️',
    '🎓',
    '💐',
    '🏮',
    '🪁',
  ]),
  StickerShelf('signs', 'Signs', [
    '✅',
    '❌',
    '❓',
    '❗',
    '⚠️',
    '🚫',
    '💯',
    '🆕',
    '🔝',
    '🔔',
    '📢',
    '💬',
    '💭',
    '🔴',
    '🟢',
    '🔵',
    '⏰',
    '💡',
    '📌',
    '🔒',
  ]),
  StickerShelf('shapes', 'Shapes', [
    '★',
    '☆',
    '♥',
    '♦',
    '●',
    '■',
    '▲',
    '◆',
    '✦',
    '✚',
    '✓',
    '✗',
    '♪',
    '♫',
    '❝',
    '❞',
    '♡',
    '◯',
    '△',
    '◇',
    '✿',
    '❀',
    '☾',
    '∞',
    '☑',
    '⚑',
  ], tint: true),
  StickerShelf('arrows', 'Arrows', [
    '➜',
    '➤',
    '⬆',
    '⬇',
    '⬅',
    '➡',
    '↗',
    '↘',
    '↙',
    '↖',
    '⟲',
    '⟳',
  ], tint: true),
  StickerShelf(
    'words',
    'Words',
    [
      'WOW!',
      'NEW',
      'LOL',
      'OMG',
      'SALE',
      'LIVE',
      'FREE',
      'HOT',
      'YES',
      'NO',
      'WAIT',
      'LOVE',
      '1',
      '2',
      '3',
    ],
    tint: true,
    words: true,
  ),
  StickerShelf(
    'social',
    'Social',
    [
      'SUBSCRIBE',
      'FOLLOW',
      'LIKE',
      'SHARE',
      'LINK IN BIO',
      'TAP',
      'SWIPE UP',
      'DAY 1',
      'BEFORE',
      'AFTER',
      'VS',
      'TIP',
      'PART 2',
      'SOON',
      'DONE',
      'THE END',
    ],
    tint: true,
    words: true,
  ),
];

/// Shelf lookup; null for an unknown id.
StickerShelf? stickerShelfFor(String id) {
  for (final s in stickerShelves) {
    if (s.id == id) return s;
  }
  return null;
}
