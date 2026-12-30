import 'visual_edits.dart';

/// One timed line of text on the project timeline (not tied to a clip).
class Caption {
  const Caption({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.text,
  });
  static const maxTextLength = 120;
  static const minDurationMs = 100;
  final String id, text;
  final int startMs, endMs;
  int get durationMs => endMs - startMs;

  void validate() {
    if (id.isEmpty ||
        text.trim().isEmpty ||
        text.length > maxTextLength ||
        text.split('\n').length > 3 ||
        startMs < 0 ||
        durationMs < minDurationMs) {
      throw const FormatException('Invalid caption text or timing.');
    }
  }

  Caption copyWith({String? text, int? startMs, int? endMs}) => Caption(
    id: id,
    text: text ?? this.text,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
  );
  Map<String, Object?> toJson() => {
    'id': id,
    'startMs': startMs,
    'endMs': endMs,
    'text': text,
  };
  factory Caption.fromJson(Map<String, dynamic> json) => Caption(
    id: json['id'] as String,
    startMs: json['startMs'] as int,
    endMs: json['endMs'] as int,
    text: json['text'] as String,
  );
}

/// One look shared by every caption so the track reads as a single style.
class CaptionStyle {
  const CaptionStyle({
    this.size = 44,
    this.color = TitleColor.white,
    this.bold = true,
    this.background = true,
    this.y = .78,
  });
  final double size, y;
  final TitleColor color;
  final bool bold, background;

  void validate() {
    if (!size.isFinite ||
        size < 24 ||
        size > 108 ||
        !y.isFinite ||
        y < -1 ||
        y > 1) {
      throw const FormatException('Invalid caption style.');
    }
  }

  CaptionStyle copyWith({
    double? size,
    TitleColor? color,
    bool? bold,
    bool? background,
    double? y,
  }) => CaptionStyle(
    size: size ?? this.size,
    color: color ?? this.color,
    bold: bold ?? this.bold,
    background: background ?? this.background,
    y: y ?? this.y,
  );
  Map<String, Object?> toJson() => {
    'size': size,
    'color': color.name,
    'bold': bold,
    'background': background,
    'y': y,
  };
  factory CaptionStyle.fromJson(Map<String, dynamic> json) => CaptionStyle(
    size: (json['size'] as num).toDouble(),
    color: TitleColor.values.byName(json['color'] as String),
    bold: json['bold'] as bool,
    background: json['background'] as bool,
    y: (json['y'] as num).toDouble(),
  );
}

/// Captions are kept sorted and never overlap, so one is visible at a time.
class CaptionTrack {
  CaptionTrack({
    List<Caption> captions = const [],
    this.style = const CaptionStyle(),
  }) : captions = List.unmodifiable(
         [...captions]..sort((a, b) => a.startMs.compareTo(b.startMs)),
       ) {
    validate();
  }
  static const maxCount = 2000;
  final List<Caption> captions;
  final CaptionStyle style;
  bool get isEmpty => captions.isEmpty;

  void validate() {
    if (captions.length > maxCount) {
      throw const FormatException('Too many captions.');
    }
    style.validate();
    final ids = <String>{};
    var previousEnd = 0;
    for (final caption in captions) {
      caption.validate();
      if (!ids.add(caption.id) || caption.startMs < previousEnd) {
        throw const FormatException('Captions must not overlap.');
      }
      previousEnd = caption.endMs;
    }
  }

  Caption? activeAt(int ms) {
    for (final caption in captions) {
      if (ms >= caption.startMs && ms < caption.endMs) return caption;
    }
    return null;
  }

  /// Largest free window starting at [startMs]; null when it is covered.
  int? freeUntil(int startMs, int limitMs, {String? ignoring}) {
    var end = limitMs;
    for (final caption in captions) {
      if (caption.id == ignoring) continue;
      if (startMs >= caption.startMs && startMs < caption.endMs) return null;
      if (caption.startMs >= startMs && caption.startMs < end) {
        end = caption.startMs;
      }
    }
    return end - startMs >= Caption.minDurationMs ? end : null;
  }

  CaptionTrack replace(List<Caption> next) =>
      CaptionTrack(captions: next, style: style);
  CaptionTrack withStyle(CaptionStyle next) =>
      CaptionTrack(captions: captions, style: next);

  /// Drop or trim captions that fall after a shortened video.
  CaptionTrack fitTo(int durationMs) {
    final kept = <Caption>[];
    for (final c in captions) {
      if (c.startMs + Caption.minDurationMs > durationMs) continue;
      kept.add(c.endMs > durationMs ? c.copyWith(endMs: durationMs) : c);
    }
    return kept.length == captions.length &&
            kept.every((c) => captions.contains(c))
        ? this
        : replace(kept);
  }

  Map<String, Object?> toJson() => {
    'style': style.toJson(),
    'captions': captions.map((c) => c.toJson()).toList(),
  };
  factory CaptionTrack.fromJson(Map<String, dynamic> json) => CaptionTrack(
    style: CaptionStyle.fromJson(
      Map<String, dynamic>.from(json['style'] as Map),
    ),
    captions: (json['captions'] as List)
        .map((c) => Caption.fromJson(Map<String, dynamic>.from(c as Map)))
        .toList(),
  );
}

/// Result of reading an SRT: usable captions plus a count of skipped cues.
class SrtImport {
  const SrtImport(this.captions, this.skipped);
  final List<Caption> captions;
  final int skipped;
}

class Srt {
  static final _time = RegExp(
    r'^(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})',
  );

  static int _ms(String h, String m, String s, String f) =>
      ((int.parse(h) * 60 + int.parse(m)) * 60 + int.parse(s)) * 1000 +
      int.parse(f.padRight(3, '0'));

  /// Parse cues, shifting by [offsetMs], clipping to [durationMs], and removing
  /// overlaps by trimming the earlier cue. Unusable cues are counted, not fatal.
  static SrtImport parse(
    String source, {
    required int durationMs,
    required String Function() newId,
    int offsetMs = 0,
  }) {
    final blocks = source
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceFirst('\uFEFF', '')
        .split(RegExp(r'\n\s*\n'));
    final raw = <Caption>[];
    var skipped = 0;
    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trimRight())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;
      final timeIndex = lines.indexWhere(_time.hasMatch);
      if (timeIndex < 0 || timeIndex > 1) {
        skipped++;
        continue;
      }
      final m = _time.firstMatch(lines[timeIndex])!;
      final start = _ms(m[1]!, m[2]!, m[3]!, m[4]!) + offsetMs;
      var end = _ms(m[5]!, m[6]!, m[7]!, m[8]!) + offsetMs;
      final text = lines
          .skip(timeIndex + 1)
          .map((l) => l.replaceAll(RegExp(r'<[^>]+>|\{\\[^}]*\}'), '').trim())
          .where((l) => l.isNotEmpty)
          .take(3)
          .join('\n');
      if (end > durationMs) end = durationMs;
      if (text.isEmpty ||
          text.length > Caption.maxTextLength ||
          start < 0 ||
          end - start < Caption.minDurationMs) {
        skipped++;
        continue;
      }
      raw.add(Caption(id: newId(), startMs: start, endMs: end, text: text));
    }
    raw.sort((a, b) => a.startMs.compareTo(b.startMs));
    final fitted = <Caption>[];
    for (final c in raw) {
      if (fitted.isNotEmpty && fitted.last.endMs > c.startMs) {
        final last = fitted.removeLast();
        if (c.startMs - last.startMs < Caption.minDurationMs) {
          skipped++;
          fitted.add(last);
          continue;
        }
        fitted.add(last.copyWith(endMs: c.startMs));
      }
      fitted.add(c);
    }
    if (fitted.length > CaptionTrack.maxCount) {
      skipped += fitted.length - CaptionTrack.maxCount;
      fitted.removeRange(CaptionTrack.maxCount, fitted.length);
    }
    return SrtImport(fitted, skipped);
  }

  static String _stamp(int ms) {
    String p(int v, int n) => v.toString().padLeft(n, '0');
    return '${p(ms ~/ 3600000, 2)}:${p(ms ~/ 60000 % 60, 2)}:${p(ms ~/ 1000 % 60, 2)},${p(ms % 1000, 3)}';
  }

  static String write(List<Caption> captions) {
    final out = StringBuffer();
    for (var i = 0; i < captions.length; i++) {
      final c = captions[i];
      out.write(
        '${i + 1}\n${_stamp(c.startMs)} --> ${_stamp(c.endMs)}\n${c.text}\n\n',
      );
    }
    return out.toString();
  }
}
