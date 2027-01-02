import 'dart:io';

import 'package:flutter/services.dart';

import '../domain/motion_track.dart';
import '../domain/project.dart';
import '../domain/export_options.dart';
import '../domain/freeze_frame.dart';
import '../domain/scopes.dart';
import '../domain/sound_library.dart';
import '../application/auto_captions.dart' show SpeechResult;
import 'sound_files.dart';
import 'waveforms.dart';

class NativeMedia {
  static int _nextLoadId = 0;
  int loadRequestId = 0;
  Future<void> _commands = Future.value();
  int _exportGeneration = 0;
  Future<T> _ordered<T>(Future<T> Function() action) {
    final result = _commands.then((_) => action());
    _commands = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static const _channel = MethodChannel('piko/media');
  static const _events = EventChannel('piko/media/events');
  static final _eventStream = _events.receiveBroadcastStream().map(
    (event) => Map<String, dynamic>.from(event as Map),
  );
  bool get supported => Platform.isAndroid;
  Stream<Map<String, dynamic>> get events => _eventStream;

  /// What the native side needs to build the composition. [proxies] maps an
  /// asset id to a lighter preview copy; only the preview passes it, so export
  /// always reads the originals.
  Map<String, Object?> projectPayload(
    PikoProject project, {
    Map<String, String> proxies = const {},
  }) => {
    'width': project.frame.width,
    'height': project.frame.height,
    'originalAudioVolume': project.originalAudioVolume,
    'ducking': project.ducking.toJson(),
    'masterAudio': project.masterAudio.isDefault
        ? null
        : project.masterAudio.toJson(),
    'overlays': [
      for (final layer in project.overlays)
        {
          ...layer.toJson(),
          'path': proxies[layer.assetId] ?? project.assetOfOverlay(layer).path,
          'sourceDurationMs': project.assetOfOverlay(layer).durationMs,
          'sourceWidth': project.assetOfOverlay(layer).width,
          'sourceHeight': project.assetOfOverlay(layer).height,
          'kind': project.assetOfOverlay(layer).kind.name,
        },
    ],
    for (final voice in [false, true])
      voice ? 'voiceClips' : 'audioClips': [
        for (final clip in project.sounds(voice))
          {
            ...clip.toJson(),
            'path': project.soundAsset(clip).path,
            'sourceDurationMs': project.soundAsset(clip).durationMs,
          },
      ],
    'captions': project.captions.isEmpty ? null : project.captions.toJson(),
    'stickers': project.stickers.isEmpty
        ? null
        : [for (final s in project.stickers) s.toJson()],
    'texts': project.texts.isEmpty
        ? null
        : [for (final t in project.texts) t.toJson()],
    'adjustments': project.adjustments.isEmpty
        ? null
        : [for (final a in project.adjustments) a.toJson()],
    'logo': project.logo != null && File(project.logo!.path).existsSync()
        ? project.logo!.toJson()
        : null,
    'clips': project.clips
        .map(
          (clip) => {
            'path': proxies[clip.assetId] ?? project.assetFor(clip).path,
            'gapBeforeMs': clip.gapBeforeMs,
            'transitionInMs': project.clips.indexOf(clip) == 0
                ? 0
                : project
                          .transitionAfter(
                            project.clips[project.clips.indexOf(clip) - 1].id,
                          )
                          ?.durationMs ??
                      0,
            'transitionKind': project.clips.indexOf(clip) == 0
                ? null
                : project
                      .transitionAfter(
                        project.clips[project.clips.indexOf(clip) - 1].id,
                      )
                      ?.kind
                      .name,
            'transitionDir': project.clips.indexOf(clip) == 0
                ? null
                : project
                      .transitionAfter(
                        project.clips[project.clips.indexOf(clip) - 1].id,
                      )
                      ?.direction
                      .name,
            'transitionIntensity': project.clips.indexOf(clip) == 0
                ? null
                : project
                      .transitionAfter(
                        project.clips[project.clips.indexOf(clip) - 1].id,
                      )
                      ?.intensity,
            'transitionEasing': project.clips.indexOf(clip) == 0
                ? null
                : project
                      .transitionAfter(
                        project.clips[project.clips.indexOf(clip) - 1].id,
                      )
                      ?.easing
                      .name,
            'transitionColor': project.clips.indexOf(clip) == 0
                ? null
                : (project
                          .transitionAfter(
                            project.clips[project.clips.indexOf(clip) - 1].id,
                          )
                          ?.colorArgb ??
                      VideoTransition.defaultColorArgb),
            'sourceInMs': clip.sourceInMs,
            'sourceOutMs': clip.sourceOutMs,
            'speed': clip.speed.multiplier,
            if (clip.speedCurve != null)
              'speedCurve': clip.speedCurve!.toJson(),
            'sourceDurationMs': project.assetFor(clip).durationMs,
            'kind': project.assetFor(clip).kind.name,
            'transform': clip.transform.toJson(),
            'color': clip.color.toJson(),
            'fx': clip.fx.isDefault ? null : clip.fx.toJson(),
            'grade': clip.grade.isDefault ? null : clip.grade.toJson(),
            'steady': clip.steady?.toJson(),
            'gradeKeys': clip.gradeKeys.isEmpty
                ? null
                : clip.gradeKeys.map((k) => k.toJson()).toList(),
            'anim': clip.anim.isEmpty ? null : clip.anim.toJson(),
            'afx': clip.afx.isDefault ? null : clip.afx.toJson(),
            'muted': clip.muted ? true : null,
            'mask': clip.mask?.toJson(),
            'key': clip.key?.toJson(),
            'cutout': clip.cutout?.toJson(),
            'qual': clip.qual?.toJson(),
            'stack': clip.stack.isEmpty
                ? null
                : clip.stack.map((e) => e.toJson()).toList(),
            'title': clip.title?.toJson(),
          },
        )
        .toList(),
  };

  Future<MediaAsset> importVideo({
    required String sourcePath,
    required String name,
    required Directory projectDirectory,
  }) => importMedia(
    sourcePath: sourcePath,
    name: name,
    projectDirectory: projectDirectory,
    kind: MediaKind.video,
  );

  /// Imports a photo or PNG. It is held like a still: ten seconds at most, shown for less on the timeline.
  Future<MediaAsset> importPhoto({
    required String sourcePath,
    required String name,
    required Directory projectDirectory,
  }) => importMedia(
    sourcePath: sourcePath,
    name: name,
    projectDirectory: projectDirectory,
    kind: MediaKind.image,
  );

  /// Picks the right import for a file chosen from the gallery, by its name.
  Future<MediaAsset> importVisual({
    required String sourcePath,
    required String name,
    required Directory projectDirectory,
  }) => isPhotoName(name)
      ? importPhoto(
          sourcePath: sourcePath,
          name: name,
          projectDirectory: projectDirectory,
        )
      : importVideo(
          sourcePath: sourcePath,
          name: name,
          projectDirectory: projectDirectory,
        );

  Future<MediaAsset> importMedia({
    required String sourcePath,
    required String name,
    required Directory projectDirectory,
    required MediaKind kind,
  }) async {
    final id = newId();
    final directory = await Directory('${projectDirectory.path}/media')
        .create(recursive: true);
    final extension = name.contains('.')
        ? name.split('.').last.toLowerCase()
        : 'mp4';
    final safeExtension = RegExp(r'^[a-z0-9]{1,8}$').hasMatch(extension)
        ? extension
        : 'mp4';
    final target = File('${directory.path}/$id.$safeExtension');
    final thumbnail = File('${directory.path}/$id.jpg');
    try {
      await File(sourcePath).copy(target.path);
      final metadata = await _channel.invokeMapMethod<String, dynamic>(
        'probe',
        {
          'path': target.path,
          'thumbnailPath': thumbnail.path,
          'kind': kind.name,
        },
      );
      if (metadata == null) {
        throw const FormatException('No media metadata was returned.');
      }
      return MediaAsset(
        id: id,
        name: name,
        path: target.path,
        durationMs: metadata['durationMs'] as int,
        width: metadata['width'] as int? ?? 0,
        height: metadata['height'] as int? ?? 0,
        kind: kind,
        thumbnailPath: await thumbnail.exists() ? thumbnail.path : null,
      );
    } catch (_) {
      if (await target.exists()) await target.delete();
      if (await thumbnail.exists()) await thumbnail.delete();
      rethrow;
    }
  }

  Future<void> load(
    PikoProject project,
    int positionMs, {
    PreviewQuality quality = PreviewQuality.clear,
    String? positioningOverlayId,
    Map<String, String> proxies = const {},
  }) {
    loadRequestId = ++_nextLoadId;
    final requestId = loadRequestId;
    return _ordered<void>(() async {
      if (requestId != loadRequestId) return;
      await cancelWaveforms();
      if (requestId != loadRequestId) return;
      await _channel.invokeMethod<void>('load', {
        ...projectPayload(project, proxies: proxies),
        'positionMs': positionMs,
        'previewQuality': quality.name,
        'positioningOverlayId': positioningOverlayId,
        'requestId': requestId,
      });
    });
  }

  Future<MediaAsset> freezeFrame({
    required MediaAsset source,
    required int sourceMs,
    required Directory projectDirectory,
  }) async {
    if (source.kind != MediaKind.video ||
        sourceMs < 0 ||
        sourceMs >= source.durationMs) {
      throw ArgumentError('Choose a moment inside a video.');
    }
    final id = newId();
    final directory = await Directory('${projectDirectory.path}/media')
        .create(recursive: true);
    final target = File('${directory.path}/$id.png');
    var extracted = false;
    try {
      final metadata = await _ordered<Map<String, dynamic>?>(() async {
        await cancelWaveforms();
        return _channel.invokeMapMethod<String, dynamic>('freezeFrame', {
          'path': source.path,
          'sourceMs': sourceMs,
          'targetPath': target.path,
        });
      });
      extracted = true;
      if (metadata == null) throw StateError('No frame was returned.');
      return MediaAsset(
        id: id,
        name: 'Freeze frame.png',
        path: target.path,
        durationMs: FreezeFrame.maxDurationMs,
        width: metadata['width'] as int,
        height: metadata['height'] as int,
        kind: MediaKind.image,
        thumbnailPath: target.path,
      );
    } catch (_) {
      if (extracted && await target.exists()) await target.delete();
      rethrow;
    }
  }

  /// Renders a reversed copy (picture and sound) of the part of [source] between [startMs] and [endMs]
  /// into a new project-owned video. The copy holds exactly that part, so it starts at 0.
  Future<MediaAsset> reverseClip({
    required MediaAsset source,
    required int startMs,
    required int endMs,
    required Directory projectDirectory,
  }) async {
    if (source.kind != MediaKind.video ||
        startMs < 0 ||
        endMs <= startMs ||
        endMs > source.durationMs + 50) {
      throw ArgumentError('Choose a part of a video to reverse.');
    }
    final id = newId();
    final directory = await Directory('${projectDirectory.path}/media')
        .create(recursive: true);
    final target = File('${directory.path}/$id.mp4');
    final thumbnail = File('${directory.path}/$id.jpg');
    try {
      await _ordered<void>(() async {
        await cancelWaveforms();
        await _channel.invokeMethod<void>('reverseClip', {
          'path': source.path,
          'targetPath': target.path,
          'startMs': startMs,
          'endMs': endMs,
          'video': true,
        });
      });
      final metadata = await _channel.invokeMapMethod<String, dynamic>(
        'probe',
        {
          'path': target.path,
          'thumbnailPath': thumbnail.path,
          'kind': MediaKind.video.name,
        },
      );
      if (metadata == null) throw StateError('No video was returned.');
      final base = source.name.endsWith(' (reversed)')
          ? source.name.substring(0, source.name.length - ' (reversed)'.length)
          : '${source.name} (reversed)';
      return MediaAsset(
        id: id,
        name: base,
        path: target.path,
        durationMs: metadata['durationMs'] as int,
        width: metadata['width'] as int? ?? 0,
        height: metadata['height'] as int? ?? 0,
        kind: MediaKind.video,
        thumbnailPath: await thumbnail.exists() ? thumbnail.path : null,
      );
    } catch (_) {
      if (await target.exists()) await target.delete();
      if (await thumbnail.exists()) await thumbnail.delete();
      rethrow;
    }
  }

  /// Makes the lighter preview copy of [source] at [target] (see [Proxies]).
  /// Progress arrives as `{'type': 'proxy', 'progress': 0..1}` events.
  /// Throws a [PlatformException] with code `CANCELLED` after [cancelProxy].
  Future<void> makeProxy({required MediaAsset source, required File target}) =>
      _ordered<void>(() async {
        await cancelWaveforms();
        await _channel.invokeMethod<void>('makeProxy', {
          'path': source.path,
          'targetPath': target.path,
        });
      });

  Future<void> cancelProxy() => _channel.invokeMethod<void>('cancelProxy');

  /// Finds the people in [source] between [startMs] and [endMs] (on this phone, nothing is uploaded)
  /// and writes a matte file into the project for [ClipCutout]. Returns the file.
  /// Progress arrives as `{'type': 'matte', 'progress': 0..1}` events; [cancelMatte] throws `CANCELLED`.
  Future<File> makeMatte({
    required MediaAsset source,
    required int startMs,
    required int endMs,
    required Directory projectDirectory,
  }) async {
    if (source.kind != MediaKind.video || startMs < 0 || endMs <= startMs) {
      throw ArgumentError('Choose a part of a video.');
    }
    final directory = await Directory('${projectDirectory.path}/mattes')
        .create(recursive: true);
    final target = File('${directory.path}/${newId()}.pkm');
    try {
      await _ordered<void>(() async {
        await cancelWaveforms();
        await _channel.invokeMethod<void>('makeMatte', {
          'path': source.path,
          'targetPath': target.path,
          'startMs': startMs,
          'endMs': endMs,
        });
      });
      return target;
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  Future<void> cancelMatte() => _channel.invokeMethod<void>('cancelMatte');

  /// Follows [box] (on the canvas) through [clip] from source ms [startMs] to [endMs], with the clip's
  /// crop, turn, fit and pan applied, on this phone. Progress arrives as `{'type': 'track', 'progress'}`
  /// events; [cancelTrack] throws `CANCELLED`.
  Future<TrackResult> trackMotion({
    required PikoProject project,
    required TimelineClip clip,
    required int startMs,
    required int endMs,
    required TrackBox box,
    bool shape = false,
  }) async {
    final asset = project.assetFor(clip);
    if (asset.kind != MediaKind.video || startMs < 0 || endMs <= startMs) {
      throw ArgumentError('Choose a part of a video.');
    }
    final raw = await _ordered<Object?>(() async {
      await cancelWaveforms();
      return _channel.invokeMethod<Object?>('trackMotion', {
        'path': asset.path,
        'transform': clip.transform.toJson(),
        'anim': clip.anim.isEmpty ? null : clip.anim.toJson(),
        'width': project.frame.width,
        'height': project.frame.height,
        'sourceDurationMs': asset.durationMs,
        'startMs': startMs,
        'endMs': endMs,
        'box': box.toJson(),
        if (shape) 'shape': true,
      });
    });
    return TrackResult.fromNative(raw);
  }

  Future<void> cancelTrack() => _channel.invokeMethod<void>('cancelTrack');

  /// Measures how the camera shakes in [clip]'s used part (progress comes as `stabilize` events).
  Future<ClipSteady> stabilize({
    required PikoProject project,
    required TimelineClip clip,
    SteadyLevel level = SteadyLevel.smooth,
  }) async {
    final asset = project.assetFor(clip);
    if (asset.kind != MediaKind.video) {
      throw ArgumentError('Stabilize works on videos.');
    }
    final raw = await _ordered<Object?>(() async {
      await cancelWaveforms();
      return _channel.invokeMethod<Object?>('stabilize', {
        'path': asset.path,
        'startMs': clip.sourceInMs,
        'endMs': clip.sourceOutMs,
      });
    });
    return ClipSteady.fromNative(
      raw,
      fromMs: clip.sourceInMs,
      toMs: clip.sourceOutMs,
      level: level,
    );
  }

  Future<void> cancelStabilize() =>
      _channel.invokeMethod<void>('cancelStabilize');

  /// Plays a short sound file (inside Piko's storage) on its own, for the sound library's preview button.
  Future<void> previewSound(String path) =>
      _channel.invokeMethod<void>('previewSound', {'path': path});

  Future<void> stopSoundPreview() =>
      _channel.invokeMethod<void>('stopSoundPreview');

  /// Imports a bundled library sound into the project like any other audio file.
  Future<MediaAsset> importSoundEffect(
    SoundEffect effect,
    Directory projectDirectory,
  ) async {
    final file = await SoundFiles.cached(effect);
    return importMedia(
      sourcePath: file.path,
      name: '${effect.label}.m4a',
      projectDirectory: projectDirectory,
      kind: MediaKind.audio,
    );
  }

  // --- The phone's text-to-speech voices ("AI voiceover") ---

  Future<List<TtsVoice>> ttsVoices() async {
    final list = await _channel.invokeListMethod<Map>('ttsVoices') ?? [];
    return [
      for (final v in list)
        TtsVoice(
          name: v['name'] as String,
          tag: v['tag'] as String,
          label: v['label'] as String,
          offline: v['offline'] as bool,
          quality: (v['quality'] as num).toInt(),
        ),
    ];
  }

  /// Speaks [text] aloud as a preview. Completes when it has finished or been stopped.
  Future<void> ttsSpeak(
    String text, {
    String? voice,
    double rate = 1,
    double pitch = 1,
  }) => _channel.invokeMethod<void>('ttsSpeak', {
    'text': text,
    'voice': voice,
    'rate': rate,
    'pitch': pitch,
  });

  Future<void> ttsStop() => _channel.invokeMethod<void>('ttsStop');

  /// Turns [text] into a project-owned audio asset spoken by [voice].
  Future<MediaAsset> synthesizeVoice({
    required String text,
    required String name,
    required Directory projectDirectory,
    String? voice,
    double rate = 1,
    double pitch = 1,
  }) async {
    final scratch = await Directory('${projectDirectory.path}/tmp')
        .create(recursive: true);
    final target = File('${scratch.path}/${newId()}.wav');
    try {
      await _ordered<void>(() async {
        await _channel.invokeMethod<void>('ttsSynthesize', {
          'text': text,
          'voice': voice,
          'rate': rate,
          'pitch': pitch,
          'targetPath': target.path,
        });
      });
      return await importMedia(
        sourcePath: target.path,
        name: name,
        projectDirectory: projectDirectory,
        kind: MediaKind.audio,
      );
    } finally {
      if (await target.exists()) await target.delete();
    }
  }

  // --- Offline speech recognition for auto captions ---

  Future<List<SpeechModelInfo>> speechModels() async {
    final list = await _channel.invokeListMethod<Map>('speechModels') ?? [];
    return [
      for (final m in list)
        SpeechModelInfo(
          id: m['id'] as String,
          label: m['label'] as String,
          bytes: (m['bytes'] as num).toInt(),
          installed: m['installed'] as bool,
        ),
    ];
  }

  /// Downloads a language pack once; [onProgress] gets 0..1. Throws [SpeechCancelled] when cancelled.
  Future<void> downloadSpeechModel(
    String id, {
    required void Function(double progress) onProgress,
  }) async {
    final sub = events
        .where((e) => e['type'] == 'speechModel' && e['id'] == id)
        .listen((e) => onProgress((e['progress'] as num).toDouble()));
    try {
      await _channel.invokeMethod<void>('downloadSpeechModel', {'id': id});
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') throw const SpeechCancelled();
      rethrow;
    } finally {
      await sub.cancel();
    }
  }

  Future<void> deleteSpeechModel(String id) =>
      _channel.invokeMethod<void>('deleteSpeechModel', {'id': id});

  Future<void> cancelSpeech() => _channel.invokeMethod<void>('cancelSpeech');

  /// Listens to the part of [path] between [startMs] and [endMs]. A file with no sound gives an empty result.
  Future<SpeechResult> transcribe(
    String path,
    int startMs,
    int endMs, {
    required String languageId,
    required void Function(double progress) onProgress,
  }) async {
    final sub = events
        .where((e) => e['type'] == 'speech')
        .listen((e) => onProgress((e['progress'] as num).toDouble()));
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('transcribe', {
        'id': languageId,
        'path': path,
        'startMs': startMs,
        'endMs': endMs,
      });
      if (r == null) return const SpeechResult(0, []);
      return SpeechResult(((r['offsetUs'] as num) / 1000).round(), [
        for (final s in r['results'] as List) s as String,
      ]);
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') throw const SpeechCancelled();
      if ((e.message ?? '').contains('no sound')) {
        return const SpeechResult(0, []);
      }
      rethrow;
    } finally {
      await sub.cancel();
    }
  }

  /// Copies the whole audio track of [source] into a new project-owned M4A without re-encoding it.
  Future<MediaAsset> extractAudio({
    required MediaAsset source,
    required Directory projectDirectory,
  }) async {
    if (source.kind != MediaKind.video) {
      throw ArgumentError('Only a video has sound to extract.');
    }
    final id = newId();
    final directory = await Directory('${projectDirectory.path}/media')
        .create(recursive: true);
    final target = File('${directory.path}/$id.m4a');
    final thumbnail = File('${directory.path}/$id.jpg');
    try {
      await _ordered<void>(() async {
        await cancelWaveforms();
        await _channel.invokeMethod<void>('extractAudio', {
          'path': source.path,
          'targetPath': target.path,
        });
      });
      final metadata = await _channel.invokeMapMethod<String, dynamic>(
        'probe',
        {
          'path': target.path,
          'thumbnailPath': thumbnail.path,
          'kind': MediaKind.audio.name,
        },
      );
      if (metadata == null) throw StateError('No audio was returned.');
      final base = source.name.contains('.')
          ? source.name.substring(0, source.name.lastIndexOf('.'))
          : source.name;
      return MediaAsset(
        id: id,
        name: '$base (audio).m4a',
        path: target.path,
        durationMs: metadata['durationMs'] as int,
        width: 0,
        height: 0,
        kind: MediaKind.audio,
      );
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  /// Saves a still [path] (inside Piko's storage) to Pictures/Piko and returns
  /// where it went.
  Future<String> saveCover(String path, String name) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'saveCover',
      {'path': path, 'name': name},
    );
    if (result == null) throw StateError('The cover was not saved.');
    return result['location'] as String;
  }

  Future<WaveformData> waveform(MediaAsset asset) async {
    final result = await _channel.invokeMapMethod<String, dynamic>('waveform', {
      'path': asset.path,
      'durationMs': asset.durationMs,
    });
    if (result == null) throw StateError('No waveform returned.');
    return WaveformData.fromMap(result);
  }

  Future<void> cancelWaveforms() => _channel.invokeMethod('cancelWaveforms');
  Future<void> play() => _ordered<void>(() async {
    await cancelWaveforms();
    await _channel.invokeMethod('play');
  });

  /// Peak levels (0..1) per source since the last call. Preview only; empty when nothing played.
  Future<Map<String, double>> audioLevels() async {
    final raw = await _channel.invokeMapMethod<String, num>('audioLevels');
    return {
      for (final e in (raw ?? const <String, num>{}).entries)
        e.key: e.value.toDouble(),
    };
  }

  /// The latest analysed preview frame for the colour scopes. Asking also switches the native tap on for ~1.5 s.
  Future<ScopeData?> scopes() async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>('scopes');
    return ScopeData.fromMap(raw);
  }

  /// How much this phone has to work with (used to pick a preview quality that stays smooth).
  Future<DeviceProfile> deviceProfile() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'deviceProfile',
      );
      return DeviceProfile(
        lowRam: raw?['lowRam'] == true,
        memoryClassMb: (raw?['memoryClassMb'] as num?)?.toInt() ?? 256,
        cores: (raw?['cores'] as num?)?.toInt() ?? 8,
      );
    } catch (_) {
      return const DeviceProfile();
    }
  }

  /// Which export resolutions this phone's encoders can produce, per codec.
  Future<ExportSupport> exportSupport(
    PikoProject project, {
    int fps = 30,
  }) async {
    final raw = await _channel.invokeMapMethod<String, dynamic>(
      'exportSupport',
      {
        'width': project.frame.width,
        'height': project.frame.height,
        'fps': fps,
      },
    );
    return ExportSupport.fromJson(raw ?? const {});
  }

  Future<void> pause() => _ordered<void>(() => _channel.invokeMethod('pause'));
  Future<void> seek(int positionMs) => _ordered<void>(
    () => _channel.invokeMethod('seek', {'positionMs': positionMs}),
  );
  Future<void> beginScrub() => _ordered<void>(() async {
    await cancelWaveforms();
    await _channel.invokeMethod('beginScrub');
  });

  Future<void> endScrub(int positionMs) => _ordered<void>(
    () => _channel.invokeMethod('endScrub', {'positionMs': positionMs}),
  );

  /// Renders the clips of [renderProject] (see [Compounds.renderProject]) into
  /// a new video inside the project folder and returns it as an asset.
  Future<MediaAsset> renderGroup({
    required PikoProject renderProject,
    required Directory projectDirectory,
    required ExportOptions options,
  }) async {
    final id = newId();
    final directory = await Directory('${projectDirectory.path}/media')
        .create(recursive: true);
    final target = File('${directory.path}/$id.mp4');
    final thumbnail = File('${directory.path}/$id.jpg');
    try {
      await export(renderProject, options: options, keepAt: target);
      final metadata = await _channel.invokeMapMethod<String, dynamic>(
        'probe',
        {
          'path': target.path,
          'thumbnailPath': thumbnail.path,
          'kind': MediaKind.video.name,
        },
      );
      if (metadata == null) throw StateError('No video was returned.');
      return MediaAsset(
        id: id,
        name: 'Group of ${renderProject.clips.length} clips.mp4',
        path: target.path,
        durationMs: metadata['durationMs'] as int,
        width: metadata['width'] as int? ?? 0,
        height: metadata['height'] as int? ?? 0,
        kind: MediaKind.video,
        thumbnailPath: await thumbnail.exists() ? thumbnail.path : null,
      );
    } catch (_) {
      if (await target.exists()) await target.delete();
      if (await thumbnail.exists()) await thumbnail.delete();
      rethrow;
    }
  }

  /// Renders [project]. Normally the video is saved to the gallery; with
  /// [keepAt] it is written there instead (a file inside Piko's storage).
  Future<Map<String, dynamic>> export(
    PikoProject project, {
    ExportOptions options = const ExportOptions(),
    File? keepAt,
  }) {
    options.validate(projectDurationMs: project.durationMs);
    final generation = ++_exportGeneration;
    return _ordered<Map<String, dynamic>>(() async {
      await cancelWaveforms();
      if (generation != _exportGeneration) {
        throw PlatformException(
          code: 'CANCELLED',
          message: 'Export cancelled.',
        );
      }
      final result = await _channel.invokeMapMethod<String, dynamic>('export', {
        ...projectPayload(project),
        'name': project.name,
        'exportOptions': options.toJson(),
        'keepPath': ?keepAt?.path,
      });
      if (result == null) throw StateError('Export returned no output.');
      return result;
    });
  }

  Future<void> cancelExport() {
    _exportGeneration++;
    return _channel.invokeMethod('cancelExport');
  }

  Future<void> share(String uri, {bool audio = false}) =>
      _channel.invokeMethod('share', {'uri': uri, if (audio) 'audio': true});
}

/// A language pack for offline captions.
class SpeechModelInfo {
  const SpeechModelInfo({
    required this.id,
    required this.label,
    required this.bytes,
    required this.installed,
  });
  final String id, label;
  final int bytes;
  final bool installed;
  String get sizeLabel => '${(bytes / 1048576).round()} MB';
}

class SpeechCancelled implements Exception {
  const SpeechCancelled();
}

/// A voice the phone can speak with.
class TtsVoice {
  const TtsVoice({
    required this.name,
    required this.tag,
    required this.label,
    required this.offline,
    required this.quality,
  });
  final String name, tag, label;

  /// Works without internet.
  final bool offline;
  final int quality;
}

/// Whether a gallery file is a picture (by extension): JPG, PNG, WebP, HEIC or BMP.
bool isPhotoName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0) return false;
  return const {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'heic',
    'heif',
    'bmp',
  }.contains(name.substring(dot + 1).toLowerCase());
}
