import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'data/project_repository.dart';
import 'ui/library_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: pikoBackground,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  try {
    final documents = await getApplicationDocumentsDirectory();
    runApp(
      PikoApp(
        repository: ProjectRepository(
          Directory('${documents.path}/piko/projects'),
        ),
      ),
    );
  } catch (error) {
    runApp(
      MaterialApp(
        theme: pikoTheme(),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Piko could not open local storage. Free some space and restart the app.\n\n$error',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PikoApp extends StatelessWidget {
  const PikoApp({super.key, required this.repository});
  final ProjectRepository repository;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Piko',
    debugShowCheckedModeBanner: false,
    theme: pikoTheme(),
    home: LibraryScreen(repository: repository),
  );
}
