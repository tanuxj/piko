import 'package:piko/domain/project.dart';

/// Write the single-placement shape used before schema 9 for migration tests.
Map<String, Object?> legacyJson(PikoProject project, int version) {
  Map<String, Object?>? clip(AudioClip? value) => value?.toJson()
    ?..remove('id')
    ..remove('envelope');
  return project.toJson()
    ..['clips'] = [
      for (final value in project.clips) value.toJson()..remove('speed'),
    ]
    ..['schemaVersion'] = version
    ..remove('ducking')
    ..remove('overlay')
    ..remove('captions')
    ..remove('audioClips')
    ..remove('voiceClips')
    ..['audio'] = clip(project.audio)
    ..['voice'] = clip(project.voice);
}
