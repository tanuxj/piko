import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/application/editor_controller.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;

const _audio = MediaAsset(
  id: 'extracted',
  name: 'walk (audio).m4a',
  path: '/media/extracted.m4a',
  durationMs: 10000,
  width: 0,
  height: 0,
  kind: MediaKind.audio,
);

/// Extract audio: a video clip's sound becomes its own music clip and the clip goes silent.
void main() {
  late Directory dir;
  late EditorController editor;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('piko_extract');
    editor = EditorController(fixtureProject(), ProjectRepository(dir));
  });
  tearDown(() {
    editor.dispose();
    dir.deleteSync(recursive: true);
  });

  test('the sound lands on a music track in step with the clip', () {
    final clip = editor.project.clips.single;
    final sound = editor.extractAudio(clip.id, _audio);
    final project = editor.project;
    expect(project.audioClips, [sound]);
    expect(sound.assetId, 'extracted');
    expect(sound.sourceInMs, clip.sourceInMs);
    expect(sound.sourceOutMs, clip.sourceOutMs);
    expect(sound.startMs, 0);
    expect(sound.track, 0);
    expect(project.clips.single.muted, isTrue);
    expect(project.assets.map((a) => a.id), contains('extracted'));
    project.validate();
  });

  test('a clip later on the timeline puts its sound under that clip', () {
    final base = editor.project;
    editor.dispose();
    editor = EditorController(
      base.copyWith(
        clips: [
          ...base.clips,
          const TimelineClip(
            id: 'second',
            assetId: 'asset',
            sourceInMs: 2000,
            sourceOutMs: 5000,
          ),
        ],
      ),
      ProjectRepository(dir),
    );
    final sound = editor.extractAudio('second', _audio);
    expect(sound.startMs, editor.project.startOf('second'));
    expect(sound.startMs, 8000);
    expect(sound.sourceInMs, 2000);
    expect(sound.sourceOutMs, 5000);
  });

  test('extraction is one undo step and redo brings it back', () {
    editor.extractAudio('clip', _audio);
    editor.undo();
    expect(editor.project.audioClips, isEmpty);
    expect(editor.project.clips.single.muted, isFalse);
    expect(
      editor.project.assets.map((a) => a.id),
      isNot(contains('extracted')),
    );
    editor.redo();
    expect(editor.project.audioClips.length, 1);
    expect(editor.project.clips.single.muted, isTrue);
  });

  test('a retimed, silent or non-video clip is refused with a reason', () {
    final clip = editor.project.clips.single;
    expect(editor.extractAudioProblem(clip), isNull);
    expect(
      editor.extractAudioProblem(clip.copyWith(muted: true)),
      contains('already silent'),
    );
    expect(
      editor.extractAudioProblem(clip.copyWith(speed: ClipSpeed.half)),
      contains('speed'),
    );
    expect(
      () => editor.extractAudio('clip', _audio.copyWithKindForTest()),
      throwsArgumentError,
    );
  });

  test('a source shorter than the clip is trimmed to the real sound', () {
    const short = MediaAsset(
      id: 'short',
      name: 'x.m4a',
      path: '/media/x.m4a',
      durationMs: 5000,
      width: 0,
      height: 0,
      kind: MediaKind.audio,
    );
    final sound = editor.extractAudio('clip', short);
    expect(sound.sourceOutMs, 5000);
    expect(sound.durationMs, 4000);
  });

  test('restoring the sound only flips the flag', () {
    editor.extractAudio('clip', _audio);
    editor.setClipMuted('clip', false);
    expect(editor.project.clips.single.muted, isFalse);
    expect(editor.project.audioClips.length, 1);
  });

  test('muted survives a save and load; off is not written', () {
    expect(editor.project.clips.single.toJson().containsKey('muted'), isFalse);
    editor.extractAudio('clip', _audio);
    final restored = PikoProject.fromJson(editor.project.toJson());
    expect(restored.clips.single.muted, isTrue);
    expect(restored.audioClips.single.assetId, 'extracted');
  });
}

extension on MediaAsset {
  /// A video-kind asset, which cannot be an extracted sound.
  MediaAsset copyWithKindForTest() => MediaAsset(
    id: 'bad',
    name: name,
    path: path,
    durationMs: durationMs,
    width: 10,
    height: 10,
  );
}
