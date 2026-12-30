import 'visual_edits.dart';

/// One spoken word of a caption, on the project timeline.
class CaptionWord {
  const CaptionWord(this.text, this.startMs, this.endMs);
  final String text;
  final int startMs, endMs;

  Object toJson() => [text, startMs, endMs];
  factory CaptionWord.fromJson(Object? j) {
    if (j is! List || j.length != 3) {
      throw const FormatException('Invalid caption word.');
    }
    return CaptionWord(j[0] as String, j[1] as int, j[2] as int);
  }
  @override
  bool operator ==(Object other) =>
      other is CaptionWord &&
      other.text == text &&
      other.startMs == startMs &&
      other.endMs == endMs;
  @override
  int get hashCode => Object.hash(text, startMs, endMs);
}

/// One timed line of text on the project timeline (not tied to a clip).
class Caption {
  const Caption({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.words,
    this.translation,
  });
  static const maxTextLength = 120;
  static const maxWords = 60;

  /// When each word is spoken (from speech recognition). Null for typed captions: word effects then
  /// spread the words evenly. It always has exactly one entry per word of [text].
  final List<CaptionWord>? words;

  /// A second line shown under the caption (a translation for bilingual captions). Null when there is none.
  final String? translation;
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
    final tr = translation;
    if (tr != null &&
        (tr.trim().isEmpty ||
            tr.length > maxTextLength ||
            tr.split('\n').length > 3)) {
      throw const FormatException('Invalid caption translation.');
    }
    final w = words;
    if (w != null) {
      var previous = startMs;
      if (w.isEmpty ||
          w.length > maxWords ||
          w.length != wordsOf(text).length) {
        throw const FormatException('Caption words do not match its text.');
      }
      for (final word in w) {
        if (word.text.trim().isEmpty ||
            word.startMs < previous ||
            word.endMs < word.startMs ||
            word.endMs > endMs) {
          throw const FormatException('Invalid caption word timing.');
        }
        previous = word.startMs;
      }
    }
  }

  /// The words of a caption text, split on any whitespace.
  static List<String> wordsOf(String text) =>
      text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// New text drops the recognised word times (they no longer fit); new timing moves them with the caption.
  Caption copyWith({
    String? text,
    int? startMs,
    int? endMs,
    List<CaptionWord>? words,
    bool clearWords = false,
    String? translation,
    bool clearTranslation = false,
  }) {
    final nextStart = startMs ?? this.startMs, nextEnd = endMs ?? this.endMs;
    var nextWords = clearWords ? null : words ?? this.words;
    if (words == null && nextWords != null) {
      if (text != null && text != this.text) {
        nextWords = null;
      } else if (nextStart != this.startMs || nextEnd != this.endMs) {
        final scale = (nextEnd - nextStart) / durationMs;
        int at(int t) => (nextStart + (t - this.startMs) * scale).round().clamp(
          nextStart,
          nextEnd,
        );
        nextWords = [
          for (final w in nextWords)
            CaptionWord(w.text, at(w.startMs), at(w.endMs)),
        ];
      }
    }
    return Caption(
      id: id,
      text: text ?? this.text,
      startMs: nextStart,
      endMs: nextEnd,
      words: nextWords,
      translation: clearTranslation ? null : translation ?? this.translation,
    );
  }

  /// The word timings used by word effects: the recognised ones, or the text spread over the caption
  /// in proportion to word length.
  List<CaptionWord> get timedWords {
    final w = words;
    if (w != null) return w;
    final list = wordsOf(text);
    final total = list.fold<int>(0, (n, e) => n + e.length + 1);
    var at = 0;
    return [
      for (final e in list)
        () {
          final start = startMs + (durationMs * at / total).round();
          at += e.length + 1;
          final end = startMs + (durationMs * (at - 1) / total).round();
          return CaptionWord(e, start, end.clamp(start, endMs));
        }(),
    ];
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'startMs': startMs,
    'endMs': endMs,
    'text': text,
    if (words != null) 'words': words!.map((w) => w.toJson()).toList(),
    if (translation != null) 'translation': translation,
  };
  factory Caption.fromJson(Map<String, dynamic> json) => Caption(
    id: json['id'] as String,
    startMs: json['startMs'] as int,
    endMs: json['endMs'] as int,
    text: json['text'] as String,
    words: (json['words'] as List?)?.map(CaptionWord.fromJson).toList(),
    translation: json['translation'] as String?,
  );
}

/// How a caption is shown over its time on screen.
enum CaptionMode {
  line('Whole line'),
  karaoke('Karaoke'),
  spotlight('Spotlight'),
  build('Build up'),
  pop('Word pop');

  const CaptionMode(this.label);
  final String label;
}

/// One look shared by every caption so the track reads as a single style.
class CaptionStyle {
  const CaptionStyle({
    this.size = 44,
    this.color = TitleColor.white,
    this.bold = true,
    this.background = true,
    this.y = .78,
    this.mode = CaptionMode.line,
    this.highlightArgb = defaultHighlight,
    this.look = const TitleLook(),
    this.preset,
    this.translationArgb = defaultTranslation,
  });
  static const defaultHighlight = 0xFFFFDA69;
  static const defaultTranslation = 0xFFFFDA69;
  final double size, y;
  final TitleColor color;
  final bool bold, background;

  /// Word effect: karaoke fills the words as they are said, spotlight lights the current word,
  /// build up reveals the line word by word, word pop shows one word at a time.
  final CaptionMode mode;
  final int highlightArgb;

  /// Font, outline, glow, shadow, box and so on, shared with the title editor.
  final TitleLook look;

  /// The preset this started from, for the picker only.
  final String? preset;

  /// Colour of the second (translation) line.
  final int translationArgb;

  void validate() {
    if (!size.isFinite ||
        size < 24 ||
        size > 108 ||
        !y.isFinite ||
        y < -1 ||
        y > 1 ||
        highlightArgb < 0 ||
        highlightArgb > 0xFFFFFFFF ||
        translationArgb < 0 ||
        translationArgb > 0xFFFFFFFF) {
      throw const FormatException('Invalid caption style.');
    }
    look.validate();
  }

  CaptionStyle copyWith({
    double? size,
    TitleColor? color,
    bool? bold,
    bool? background,
    double? y,
    CaptionMode? mode,
    int? highlightArgb,
    TitleLook? look,
    String? preset,
    bool clearPreset = false,
    int? translationArgb,
  }) => CaptionStyle(
    size: size ?? this.size,
    color: color ?? this.color,
    bold: bold ?? this.bold,
    background: background ?? this.background,
    y: y ?? this.y,
    mode: mode ?? this.mode,
    highlightArgb: highlightArgb ?? this.highlightArgb,
    look: look ?? this.look,
    preset: clearPreset ? null : preset ?? this.preset,
    translationArgb: translationArgb ?? this.translationArgb,
  );
  Map<String, Object?> toJson() => {
    'size': size,
    'color': color.name,
    'bold': bold,
    'background': background,
    'y': y,
    // Newer fields are written only when used, so older projects stay byte-identical.
    if (mode != CaptionMode.line) 'mode': mode.name,
    if (highlightArgb != defaultHighlight) 'highlight': highlightArgb,
    if (!look.isDefault) 'look': look.toJson(),
    if (preset != null) 'preset': preset,
    if (translationArgb != defaultTranslation)
      'translationColor': translationArgb,
  };
  factory CaptionStyle.fromJson(Map<String, dynamic> json) => CaptionStyle(
    size: (json['size'] as num).toDouble(),
    color: TitleColor.values.byName(json['color'] as String),
    bold: json['bold'] as bool,
    background: json['background'] as bool,
    y: (json['y'] as num).toDouble(),
    mode: CaptionMode.values.asNameMap()[json['mode']] ?? CaptionMode.line,
    highlightArgb: (json['highlight'] as num?)?.toInt() ?? defaultHighlight,
    look: TitleLook.fromJson(
      json['look'] == null
          ? null
          : Map<String, dynamic>.from(json['look'] as Map),
    ),
    preset: json['preset'] as String?,
    translationArgb:
        (json['translationColor'] as num?)?.toInt() ?? defaultTranslation,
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
  bool get hasTranslations => captions.any((c) => c.translation != null);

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

/// Puts each cue of a second-language file under the caption it overlaps most.
/// A cue must cover at least a third of the shorter of the two. Returns the new captions and how many were matched.
({List<Caption> captions, int matched}) attachTranslations(
  List<Caption> captions,
  List<Caption> cues,
) {
  var matched = 0;
  final used = <String>{};
  final out = <Caption>[];
  for (final c in captions) {
    Caption? best;
    var bestOverlap = 0;
    for (final cue in cues) {
      if (used.contains(cue.id)) continue;
      final overlap =
          (c.endMs < cue.endMs ? c.endMs : cue.endMs) -
          (c.startMs > cue.startMs ? c.startMs : cue.startMs);
      if (overlap > bestOverlap) {
        best = cue;
        bestOverlap = overlap;
      }
    }
    final shorter = c.durationMs < (best?.durationMs ?? 0)
        ? c.durationMs
        : (best?.durationMs ?? 0);
    if (best != null && bestOverlap * 3 >= shorter) {
      used.add(best.id);
      matched++;
      out.add(c.copyWith(translation: best.text));
    } else {
      out.add(c);
    }
  }
  return (captions: out, matched: matched);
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
