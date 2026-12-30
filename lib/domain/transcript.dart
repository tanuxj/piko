import 'dart:convert';

import 'captions.dart';

/// One recognised word, in source-file milliseconds.
class SpokenWord {
  const SpokenWord(this.text, this.startMs, this.endMs);
  final String text;
  final int startMs, endMs;

  SpokenWord at(int start, int end) => SpokenWord(text, start, end);
  @override
  bool operator ==(Object other) =>
      other is SpokenWord &&
      other.text == text &&
      other.startMs == startMs &&
      other.endMs == endMs;
  @override
  int get hashCode => Object.hash(text, startMs, endMs);
  @override
  String toString() => '$text[$startMs-$endMs]';
}

/// A caption line before it gets an id: text and timing on the project timeline.
class CaptionLine {
  const CaptionLine(this.text, this.startMs, this.endMs, [this.words]);
  final String text;
  final int startMs, endMs;

  /// When each word of [text] is said (same count as its words), or null when unknown.
  final List<CaptionWord>? words;
  @override
  String toString() => '"$text" $startMs-$endMs';
}

/// Words come back from the recogniser as JSON, one object per utterance:
/// `{"result":[{"word":"hello","start":0.5,"end":0.9,"conf":1.0}],"text":"hello"}`.
/// Times are seconds from the first sample; [offsetMs] is where that sample sits in the source file.
List<SpokenWord> parseSpeechResults(
  Iterable<String> results, {
  int offsetMs = 0,
}) {
  final words = <SpokenWord>[];
  for (final raw in results) {
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      continue;
    }
    if (json is! Map) continue;
    final list = json['result'];
    if (list is! List) continue;
    for (final w in list) {
      if (w is! Map) continue;
      final text = (w['word'] as String?)?.trim() ?? '';
      final start = w['start'], end = w['end'];
      if (text.isEmpty || start is! num || end is! num) continue;
      final s = offsetMs + (start * 1000).round();
      final e = offsetMs + (end * 1000).round();
      if (e < s) continue;
      words.add(SpokenWord(text, s, e));
    }
  }
  words.sort((a, b) => a.startMs.compareTo(b.startMs));
  return words;
}

/// Sounds people make that captions are better without (English only).
const fillerWords = {
  'um',
  'umm',
  'uh',
  'uhh',
  'uhm',
  'er',
  'erm',
  'hmm',
  'hm',
  'mm',
  'mhm',
  'ah',
  'eh',
};

List<SpokenWord> withoutFillers(List<SpokenWord> words) => [
  for (final w in words)
    if (!fillerWords.contains(w.text.toLowerCase())) w,
];

/// Short English words a line should not end on ("build a / mobile video"): they move to the next line.
const _dangling = {
  'a',
  'an',
  'the',
  'to',
  'of',
  'in',
  'on',
  'at',
  'and',
  'or',
  'but',
  'for',
  'with',
  'my',
  'your',
  'our',
  'their',
  'his',
  'her',
  'its',
  'by',
  'from',
};

/// Languages written without spaces between words.
const unspacedLanguages = {'cn', 'ja'};

/// Groups words into readable caption lines: a new line starts after a pause, when the line would get
/// too long to read, or when it would stay on screen too long.
List<CaptionLine> groupWords(
  List<SpokenWord> words, {
  String language = 'en-us',
  int maxChars = 34,
  int maxLineMs = 3500,
  int pauseMs = 650,
  int tailMs = 200,
  int minLineMs = 500,
}) {
  final joiner = unspacedLanguages.contains(language) ? '' : ' ';
  final lines = <List<SpokenWord>>[];
  var current = <SpokenWord>[];
  int length(List<SpokenWord> l) =>
      l.fold<int>(0, (n, w) => n + w.text.length) +
      (l.isEmpty ? 0 : (l.length - 1) * joiner.length);
  for (final w in words) {
    if (current.isNotEmpty) {
      final gap = w.startMs - current.last.endMs;
      final tooLong =
          length(current) + joiner.length + w.text.length > maxChars ||
          w.endMs - current.first.startMs > maxLineMs;
      if (gap > pauseMs || tooLong) {
        final carry = <SpokenWord>[];
        if (gap <= pauseMs &&
            language.startsWith('en') &&
            current.length > 1 &&
            _dangling.contains(current.last.text.toLowerCase())) {
          carry.add(current.removeLast());
        }
        lines.add(current);
        current = carry;
      }
    }
    current.add(w);
  }
  if (current.isNotEmpty) lines.add(current);

  final out = <CaptionLine>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final start = l.first.startMs;
    final nextStart = i + 1 < lines.length ? lines[i + 1].first.startMs : null;
    var end = l.last.endMs + tailMs;
    if (end - start < minLineMs) end = start + minLineMs;
    if (nextStart != null && end > nextStart) end = nextStart;
    if (end - start < Caption.minDurationMs) continue;
    final text = _sentenceCase(l.map((w) => w.text).join(joiner), language);
    final parts = Caption.wordsOf(text);
    out.add(
      CaptionLine(
        text,
        start,
        end,
        joiner.isNotEmpty && parts.length == l.length
            ? [
                for (final (i, w) in l.indexed)
                  CaptionWord(
                    parts[i],
                    w.startMs,
                    w.endMs.clamp(w.startMs, end),
                  ),
              ]
            : null,
      ),
    );
  }
  return out;
}

String _sentenceCase(String text, String language) {
  if (text.isEmpty) return text;
  var t = text;
  if (language.startsWith('en')) {
    t = t.replaceAllMapped(RegExp(r"\bi\b(?!')"), (_) => 'I');
    t = t.replaceAllMapped(RegExp(r"\bi'(m|ll|ve|d)\b"), (m) => "I'${m[1]}");
  }
  return t[0].toUpperCase() + t.substring(1);
}

/// Several sources can talk at once (a voiceover over a video). Lines are kept in time order and a line
/// that would overlap the one before it starts after it; one that is left with no room is dropped.
List<CaptionLine> mergeLines(Iterable<CaptionLine> lines) {
  final sorted = [...lines]..sort((a, b) => a.startMs.compareTo(b.startMs));
  final out = <CaptionLine>[];
  var end = 0;
  for (final l in sorted) {
    final start = l.startMs < end ? end : l.startMs;
    if (l.endMs - start < Caption.minDurationMs) continue;
    out.add(
      CaptionLine(l.text, start, l.endMs, start == l.startMs ? l.words : null),
    );
    end = l.endMs;
  }
  return out;
}
