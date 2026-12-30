import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';

import 'project_test.dart' show fixtureProject;

void main() {
  late Directory directory;
  late ProjectRepository repository;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('piko-storage-');
    repository = ProjectRepository(directory);
  });
  tearDown(() async => directory.delete(recursive: true));

  test('serialized writes persist the newest revision', () async {
    final project = fixtureProject();
    await Future.wait(
      List.generate(
        8,
        (index) => repository.save(project.copyWith(name: 'Revision $index')),
      ),
    );
    expect((await repository.load()).projects.single.name, 'Revision 7');
  });

  test(
    'duplicate owns its media and survives deleting the source project',
    () async {
      var original = fixtureProject();
      final media = Directory(
        '${repository.directoryFor(original.id).path}/media',
      );
      await media.create(recursive: true);
      final file = File('${media.path}/walk.mp4');
      await file.writeAsBytes([1, 2, 3, 4]);
      final thumb = File('${media.path}/walk.jpg');
      await thumb.writeAsBytes([5, 6]);
      original = original.copyWith(
        clips: [
          original.clips.single.copyWith(
            title: ClipTitle(
              text: media.path,
              sourceInMs: 1000,
              sourceOutMs: 2000,
            ),
          ),
        ],
        assets: [
          MediaAsset(
            id: 'asset',
            name: 'walk.mp4',
            path: file.path,
            thumbnailPath: thumb.path,
            durationMs: 10000,
            width: 1920,
            height: 1080,
          ),
        ],
      );
      await repository.save(original);
      final before = await File(
        '${repository.directoryFor(original.id).path}/project.json',
      ).readAsString();
      final copy = await repository.duplicate(original);
      expect(copy.id, isNot(original.id));
      expect(copy.clips.single.toJson(), original.clips.single.toJson());
      expect(
        copy.assets.single.path.replaceAll('\\', '/'),
        contains('/${copy.id}/media/'),
      );
      expect(await File(copy.assets.single.path).readAsBytes(), [1, 2, 3, 4]);
      expect(await File(copy.assets.single.thumbnailPath!).readAsBytes(), [
        5,
        6,
      ]);
      expect(
        await File('${repository.directoryFor(original.id).path}/project.json')
            .readAsString(),
        before,
      );
      await repository.delete(original.id);
      expect(await File(copy.assets.single.path).readAsBytes(), [1, 2, 3, 4]);
      expect((await repository.load()).projects.single.id, copy.id);
    },
  );

  test(
    'a corrupt primary recovers its backup and retains that backup on repair',
    () async {
      final project = fixtureProject();
      await repository.save(project);
      await repository.save(project.copyWith(name: 'Latest'));
      final primary = File(
        '${repository.directoryFor(project.id).path}/project.json',
      );
      await primary.writeAsString('{broken');
      final recovered = await repository.load();
      expect(recovered.projects.single.name, 'Field notes');
      expect(recovered.warnings, hasLength(1));
      await repository.save(
        recovered.projects.single.copyWith(name: 'Repaired'),
      );
      expect((await repository.load()).projects.single.name, 'Repaired');
      final backup =
          jsonDecode(await File('${primary.path}.bak').readAsString()) as Map;
      expect(backup['name'], 'Field notes');
    },
  );

  test(
    'interrupted first write can recover a complete temporary file',
    () async {
      final project = fixtureProject();
      final folder = await repository
          .directoryFor(project.id)
          .create(recursive: true);
      await File('${folder.path}/project.json.tmp')
          .writeAsString(jsonEncode(project.toJson()));
      final recovered = await repository.load();
      expect(recovered.projects.single.id, project.id);
      expect(recovered.warnings.single, contains('Recovered'));
    },
  );

  test(
    'a primary with an unknown frame can be repaired from its backup',
    () async {
      final project = fixtureProject();
      await repository.save(project);
      await repository.save(project.copyWith(name: 'Latest'));
      final primary = File(
        '${repository.directoryFor(project.id).path}/project.json',
      );
      await primary.writeAsString(
        jsonEncode(project.toJson()..['frame'] = 'future-frame'),
      );
      final recovered = (await repository.load()).projects.single;
      await repository.save(recovered.copyWith(name: 'Recovered'));
      expect((await repository.load()).projects.single.name, 'Recovered');
    },
  );

  test(
    'unreadable projects remain on disk and cannot traverse folders',
    () async {
      final broken = await Directory('${directory.path}/broken').create();
      final document = await File('${broken.path}/project.json')
          .writeAsString('not json');
      final loaded = await repository.load();
      expect(loaded.projects, isEmpty);
      expect(loaded.warnings, hasLength(1));
      expect(await document.exists(), isTrue);
      expect(() => repository.directoryFor('../outside'), throwsArgumentError);
    },
  );
}
