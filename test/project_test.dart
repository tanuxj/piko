import 'package:flutter_test/flutter_test.dart';
import 'package:piko/domain/project.dart';

PikoProject fixtureProject() =>
    PikoProject.create('Field notes', ProjectFrame.landscape).copyWith(
      assets: const [
        MediaAsset(
          id: 'asset',
          name: 'walk.mp4',
          path: '/media/walk.mp4',
          durationMs: 10000,
          width: 1920,
          height: 1080,
        ),
      ],
      clips: const [
        TimelineClip(
          id: 'clip',
          assetId: 'asset',
          sourceInMs: 1000,
          sourceOutMs: 9000,
        ),
      ],
    );

void main() {
  test('project JSON round-trips source ranges, format and metadata', () {
    final project = fixtureProject();
    final restored = PikoProject.fromJson(project.toJson());
    expect(restored.toJson(), project.toJson());
    expect(restored.durationMs, 8000);
    expect(restored.startOf('clip'), 0);
    expect(() => restored.clips.clear(), throwsUnsupportedError);
  });

  test('invalid source ranges and missing assets cannot enter a project', () {
    final project = fixtureProject();
    for (final clip in const [
      TimelineClip(
        id: 'bad',
        assetId: 'asset',
        sourceInMs: -1,
        sourceOutMs: 1000,
      ),
      TimelineClip(
        id: 'bad',
        assetId: 'asset',
        sourceInMs: 0,
        sourceOutMs: 10001,
      ),
      TimelineClip(
        id: 'bad',
        assetId: 'asset',
        sourceInMs: 1000,
        sourceOutMs: 1000,
      ),
      TimelineClip(
        id: 'bad',
        assetId: 'missing',
        sourceInMs: 0,
        sourceOutMs: 1000,
      ),
    ]) {
      expect(() => project.copyWith(clips: [clip]), throwsFormatException);
    }
    expect(
      () => project.copyWith(clips: [project.clips.first, project.clips.first]),
      throwsFormatException,
    );
    expect(
      () => PikoProject.create(' ', ProjectFrame.landscape),
      throwsFormatException,
    );
  });

  test('unknown project versions fail without silently dropping edits', () {
    final json = fixtureProject().toJson()..['schemaVersion'] = 99;
    expect(() => PikoProject.fromJson(json), throwsFormatException);
  });

  test('timeline positions are sums of trimmed durations', () {
    final project = fixtureProject().copyWith(
      clips: const [
        TimelineClip(
          id: 'one',
          assetId: 'asset',
          sourceInMs: 1000,
          sourceOutMs: 2500,
        ),
        TimelineClip(
          id: 'two',
          assetId: 'asset',
          sourceInMs: 4000,
          sourceOutMs: 9000,
        ),
      ],
    );
    expect(project.startOf('two'), 1500);
    expect(project.durationMs, 6500);
    expect(formatTime(61234, precise: true), '01:01.2');
  });
}
