import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openscq30_flutter/data/openscq30_repository.dart';
import 'package:openscq30_flutter/screens/app_shell.dart';
import 'package:openscq30_flutter/state/app_controller.dart';
import 'package:openscq30_flutter/state/theme_controller.dart';

void main() {
  testWidgets('renders M3E and switches live to Prism UI, dark mode, EQ, and Controls',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final themeController = ThemeController();
    final appController = AppController(repository: DemoFallbackRepository());
    await appController.initialize(enablePolling: false);

    await tester.pumpWidget(
      OpenSCQ30App(
        appController: appController,
        themeController: themeController,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Overview renders hero device card, battery rings, Ambient Sound, and Quick Presets
    expect(find.text('Soundcore Liberty 4 NC'), findsWidgets);
    expect(find.text('Ambient Sound'), findsOneWidget);
    expect(find.text('85%'), findsOneWidget);
    expect(find.text('M3E'), findsOneWidget);
    expect(find.text('Commute Max ANC'), findsOneWidget);

    // Live switch to Prism UI
    await tester.tap(find.text('M3E'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(themeController.designSystem, AppDesignSystem.prism);
    expect(find.text('Prism'), findsOneWidget);

    // Navigate to Equalizer tab & check Custom Profiles + Import/Export
    await tester.tap(find.text('Equalizer').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Frequency Response'), findsOneWidget);
    expect(find.text('Soundcore Presets'), findsOneWidget);
    expect(find.text('Custom Profiles'), findsOneWidget);
    expect(find.text('Import/Export'), findsOneWidget);

    // Navigate to Controls tab (visual L/R gesture mapper)
    await tester.tap(find.text('Controls').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Touch & Button Gestures'), findsOneWidget);
    expect(find.text('Left Earbud'), findsOneWidget);
    expect(find.text('Right Earbud'), findsOneWidget);

    // Navigate to Devices & Appearance Studio
    await tester.tap(find.text('Devices').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Appearance & Design System'), findsOneWidget);
    expect(find.text('Prism Color Style'), findsOneWidget);

    // Switch dark mode via ThemeController
    themeController.setThemeMode(AppThemeMode.dark);
    await tester.pump(const Duration(milliseconds: 300));
    expect(themeController.themeMode, AppThemeMode.dark);

    appController.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  });
}
