import '../domain/project.dart';
import '../domain/transcript.dart';

/// Which sound to listen to when making captions.
enum CaptionSource {
  video('Video sound'),
  voice('Voiceover'),
  audio('Music & audio tracks');

  const CaptionSource(this.label);
  final String label;
}

/// What the recogniser gave back for one stretch of one file.
class SpeechResult {
  const SpeechResult(this.offsetMs, this.results);
  final int offsetMs;
  final List<String> results;
}

typedef TranscribeFn = Future<SpeechResult> Function(
  String path,
  int startMs,
  int endMs,
  void Function(double progress) onProgress,
);

/// One stretch of sound to listen to, and how its source time maps onto the project timeline.
class CaptionJob {
  const CaptionJob({
    required this.label,
    required this.path,
    required this.startMs,
    required this.endMs,
    required this.toTimelineMs,
  });
  final String label, path;

  /// The part of the file that is used, in source milliseconds.
  final int startMs, endMs;

  /// Source time -> project time.
  final int Function(int sourceMs) toTimelineMs;
  int get lengthMs => endMs - startMs;
}

/// The sound in [project] that [sources] select. Muted and silent clips are left out (a clip whose
/// sound was extracted has its speech in a music/voice clip instead).
List<CaptionJob> captionJobs(PikoProject project, Set<CaptionSource> sources) {
  final jobs = <CaptionJob>[];
  if (sources.contains(CaptionSource.video)) {
    for (final clip in project.clips) {
      final asset = project.assetFor(clip);
      if (asset.kind != MediaKind.video ||
          clip.muted ||
          project.originalAudioVolume <= 0) {
        continue;
      }
      final start = project.startOf(clip.id);
      jobs.add(
        CaptionJob(
          label: asset.name,
          path: asset.path,
          startMs: clip.sourceInMs,
          endMs: clip.sourceOutMs,
          toTimelineMs: (ms) {
            final offset = (ms - clip.sourceInMs).clamp(
              0,
              clip.sourceDurationMs,
            );
            return start + (clip.timelineUsFor(offset * 1000) / 1000).round();
          },
        ),
      );
    }
  }
  for (final voice in [true, false]) {
    final wanted = voice
        ? sources.contains(CaptionSource.voice)
        : sources.contains(CaptionSource.audio);
    if (!wanted) continue;
    for (final clip in project.sounds(voice)) {
      if (clip.volume <= 0) continue;
      jobs.add(
        CaptionJob(
          label: project.soundAsset(clip).name,
          path: project.soundAsset(clip).path,
          startMs: clip.sourceInMs,
          endMs: clip.sourceOutMs,
          toTimelineMs: (ms) =>
              clip.startMs + (ms - clip.sourceInMs).clamp(0, clip.durationMs),
        ),
      );
    }
  }
  return jobs;
}

class CaptionRunCancelled implements Exception {
  const CaptionRunCancelled();
}

/// Listens to every job and returns caption lines on the project timeline.
/// [onProgress] gets 0..1 over all the sound; [cancelled] is polled between jobs.
Future<List<CaptionLine>> generateCaptionLines(
  List<CaptionJob> jobs, {
  required TranscribeFn transcribe,
  required String language,
  bool removeFillers = true,
  void Function(double progress)? onProgress,
  bool Function()? cancelled,
}) async {
  final total = jobs.fold<int>(0, (n, j) => n + j.lengthMs);
  var done = 0;
  final lines = <CaptionLine>[];
  for (final job in jobs) {
    if (cancelled?.call() ?? false) throw const CaptionRunCancelled();
    final result = await transcribe(job.path, job.startMs, job.endMs, (p) {
      onProgress?.call(
        total == 0 ? 0 : ((done + p * job.lengthMs) / total).clamp(0.0, 1.0),
      );
    });
    done += job.lengthMs;
    var words = parseSpeechResults(
      result.results,
      offsetMs: result.offsetMs,
    ).where((w) => w.endMs > job.startMs && w.startMs < job.endMs).toList();
    if (removeFillers && language.startsWith('en')) {
      words = withoutFillers(words);
    }
    final mapped = [
      for (final w in words)
        w.at(job.toTimelineMs(w.startMs), job.toTimelineMs(w.endMs)),
    ];
    lines.addAll(groupWords(mapped, language: language));
  }
  onProgress?.call(1);
  return mergeLines(lines);
}

/// Turns [lines] into a caption track for a project that is [durationMs] long. With [replace] the
/// existing captions go; otherwise the new lines only fill the gaps between them.
CaptionTrack captionTrackFromLines(
  CaptionTrack existing,
  List<CaptionLine> lines,
  int durationMs,
  String Function() newId, {
  required bool replace,
}) {
  final kept = replace ? <Caption>[] : [...existing.captions];
  final next = [...kept];
  var newEnd = 0;
  for (final line in [
    ...lines,
  ]..sort((a, b) => a.startMs.compareTo(b.startMs))) {
    final text = line.text.length > Caption.maxTextLength
        ? line.text.substring(0, Caption.maxTextLength)
        : line.text;
    final start = line.startMs.clamp(
      newEnd,
      durationMs < newEnd ? newEnd : durationMs,
    );
    var end = line.endMs.clamp(0, durationMs);
    for (final c in kept) {
      if (c.startMs >= start && c.startMs < end) end = c.startMs;
    }
    final covered = kept.any((c) => start >= c.startMs && start < c.endMs);
    if (covered || end - start < Caption.minDurationMs || text.trim().isEmpty) {
      continue;
    }
    // Word times only survive when the line is kept whole.
    final words = line.words;
    final whole =
        words != null &&
        text == line.text &&
        start == line.startMs &&
        end == line.endMs;
    next.add(
      Caption(
        id: newId(),
        startMs: start,
        endMs: end,
        text: text,
        words: whole ? words : null,
      ),
    );
    newEnd = end;
  }
  return CaptionTrack(captions: next, style: existing.style);
}
