import 'package:flutter/widgets.dart';

import 'screens/app_shell.dart';
import 'state/app_controller.dart';
import 'state/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final themeController = ThemeController();
  final appController = AppController();

  await themeController.load();
  // Fire initialization without blocking first paint.
  appController.initialize();

  runApp(
    OpenSCQ30App(
      appController: appController,
      themeController: themeController,
    ),
  );
}
