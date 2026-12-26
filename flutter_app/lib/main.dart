import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'screens/app_shell.dart';
import 'state/app_controller.dart';
import 'state/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['OpenSCQ30 (openscq30-lib)'],
      'Upstream Soundcore protocol library and reverse-engineering by Oppzippy.\n'
      'https://github.com/Oppzippy/OpenSCQ30\n'
      'Licensed under the GNU General Public License v3.0 (GPL-3.0).',
    );
  });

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
