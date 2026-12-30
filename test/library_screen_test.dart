import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:piko/data/project_repository.dart';
import 'package:piko/domain/project.dart';
import 'package:piko/main.dart';

class _LibraryRepository extends ProjectRepository {
  _LibraryRepository() : super(Directory.systemTemp);
  final projects = <String, PikoProject>{};

  @override
  Future<ProjectLibrary> load() async =>
      ProjectLibrary(projects.values.toList(), []);

  @override
  Future<void> save(PikoProject project) async {
    projects[project.id] = project;
  }
}

void main() {
  testWidgets('create a project and return to the library', (tester) async {
    tester.view.physicalSize = const Size(1500, 3000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final repository = _LibraryRepository();
    await tester.pumpWidget(PikoApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Your next story starts here.'), findsOneWidget);
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Project name',
      ),
      'Evening light',
    );
    await tester.pump();
    await tester.tap(find.text('Portrait'));
    await tester.pump();
    await tester.tap(find.text('Create project'));
    await tester.pumpAndSettle();
    expect(find.text('Evening light'), findsOneWidget);
    expect(find.text('Native editing is Android-first.'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to projects'));
    await tester.pumpAndSettle();
    expect(find.text('Evening light'), findsOneWidget);
    final saved = await repository.load();
    expect(saved.projects.single.frame.name, 'portrait');
    expect(tester.takeException(), isNull);
  });
}
