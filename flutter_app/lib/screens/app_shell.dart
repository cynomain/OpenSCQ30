import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as m3;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../state/app_controller.dart';
import '../state/theme_controller.dart';
import '../theme/prism_l10n.dart';
import '../theme/ui_kit.dart';
import 'controls_screen.dart';
import 'devices_screen.dart';
import 'equalizer_screen.dart';
import 'overview_screen.dart';

class OpenSCQ30App extends StatefulWidget {
  const OpenSCQ30App({
    super.key,
    required this.appController,
    required this.themeController,
  });

  final AppController appController;
  final ThemeController themeController;

  @override
  State<OpenSCQ30App> createState() => _OpenSCQ30AppState();
}

class _OpenSCQ30AppState extends State<OpenSCQ30App> {
  int _tabIndex = 0;

  m3.ThemeMode _m3ThemeMode(AppThemeMode mode) => switch (mode) {
        AppThemeMode.system => m3.ThemeMode.system,
        AppThemeMode.light => m3.ThemeMode.light,
        AppThemeMode.dark => m3.ThemeMode.dark,
      };

  prism.ThemeMode _prismThemeMode(AppThemeMode mode) => switch (mode) {
        AppThemeMode.system => prism.ThemeMode.system,
        AppThemeMode.light => prism.ThemeMode.light,
        AppThemeMode.dark => prism.ThemeMode.dark,
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.themeController, widget.appController]),
      builder: (context, _) {
        return DynamicColorBuilder(
          builder: (lightDynamic, darkDynamic) {
            final tc = widget.themeController;
            final lightSeed = tc.useDynamicColor && lightDynamic != null
                ? lightDynamic.primary
                : tc.seedColor;
            final darkSeed = tc.useDynamicColor && darkDynamic != null
                ? darkDynamic.primary
                : lightSeed;

            final home = _AdaptiveHomeShell(
              tabIndex: _tabIndex,
              onSelectTab: (i) => setState(() => _tabIndex = i),
              appController: widget.appController,
              themeController: tc,
            );

            if (tc.designSystem == AppDesignSystem.prism) {
              return AppDesignScope(
                designSystem: AppDesignSystem.prism,
                child: prism.PrismApp(
                  title: 'OpenSCQ30',
                  debugShowCheckedModeBanner: false,
                  liquidGlass: prism.LiquidGlassQuality.standard,
                  themeMode: _prismThemeMode(tc.themeMode),
                  theme: prism.ThemeData(
                    colorScheme: prism.ColorScheme.fromSeed(
                      seedColor: lightSeed,
                      brightness: Brightness.light,
                      style: tc.prismStyle,
                    ),
                  ),
                  darkTheme: prism.ThemeData(
                    colorScheme: prism.ColorScheme.fromSeed(
                      seedColor: darkSeed,
                      brightness: Brightness.dark,
                      style: tc.prismStyle,
                    ),
                  ),
                  localizationsDelegates: const [
                    AppPrismLocalizations.delegate,
                  ],
                  builder: (ctx, child) {
                    final size = MediaQuery.sizeOf(ctx);
                    return prism.ViewScope(
                      size: size,
                      isMobile: size.width < 720,
                      child: child ?? const SizedBox.shrink(),
                    );
                  },
                  home: home,
                ),
              );
            }

            final lightScheme = m3.ColorScheme.fromSeed(
              seedColor: lightSeed,
              brightness: Brightness.light,
            );
            final darkScheme = m3.ColorScheme.fromSeed(
              seedColor: darkSeed,
              brightness: Brightness.dark,
            );

            return AppDesignScope(
              designSystem: AppDesignSystem.m3e,
              child: m3.MaterialApp(
                title: 'OpenSCQ30',
                debugShowCheckedModeBanner: false,
                themeMode: _m3ThemeMode(tc.themeMode),
                theme: m3.ThemeData(
                  useMaterial3: true,
                  colorScheme: lightScheme,
                ),
                darkTheme: m3.ThemeData(
                  useMaterial3: true,
                  colorScheme: darkScheme,
                ),
                home: home,
              ),
            );
          },
        );
      },
    );
  }
}

class _AdaptiveHomeShell extends StatelessWidget {
  const _AdaptiveHomeShell({
    required this.tabIndex,
    required this.onSelectTab,
    required this.appController,
    required this.themeController,
  });

  final int tabIndex;
  final ValueChanged<int> onSelectTab;
  final AppController appController;
  final ThemeController themeController;

  static const _tabs = [
    (label: 'Overview', icon: m3.Icons.headphones_rounded),
    (label: 'Equalizer', icon: m3.Icons.graphic_eq_rounded),
    (label: 'Controls', icon: m3.Icons.tune_rounded),
    (label: 'Devices', icon: m3.Icons.devices_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final isPrism = AppDesignScope.isPrism(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 720;

    final body = Column(
      children: [
        _TopHeaderBar(
          title: _tabs[tabIndex].label,
          deviceName: appController.activeDevice?.modelName,
          themeController: themeController,
        ),
        if (appController.errorMessage != null)
          _ErrorBanner(
            message: appController.errorMessage!,
            onOpenLogs: () => onSelectTab(3),
            onDismiss: appController.clearError,
          ),
        Expanded(
          child: appController.isLoading
              ? Center(
                  child: Text(
                    'Loading OpenSCQ30...',
                    style: TextStyle(color: p.onSurfaceVariant),
                  ),
                )
              : switch (tabIndex) {
                  0 => OverviewScreen(
                      controller: appController,
                      onOpenDevices: () => onSelectTab(3),
                      onOpenEqualizer: () => onSelectTab(1),
                    ),
                  1 => EqualizerScreen(controller: appController),
                  2 => ControlsScreen(controller: appController),
                  _ => DevicesScreen(
                      appController: appController,
                      themeController: themeController,
                    ),
                },
        ),
      ],
    );

    if (isPrism) {
      return prism.Surface(
        color: p.surface,
        child: SafeArea(
          bottom: false,
          child: isWide
              ? Row(
                  children: [
                    _PrismSideNav(
                      selectedIndex: tabIndex,
                      onSelected: onSelectTab,
                    ),
                    Expanded(child: body),
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: body),
                    prism.NavigationBar(
                      selectedIndex: tabIndex,
                      onDestinationSelected: onSelectTab,
                      destinations: [
                        for (final t in _tabs)
                          prism.NavigationDestination(
                            icon: Icon(t.icon, size: 22),
                            label: t.label,
                          ),
                      ],
                    ),
                  ],
                ),
        ),
      );
    }

    return m3.Scaffold(
      backgroundColor: p.surface,
      body: SafeArea(
        bottom: false,
        child: isWide
            ? Row(
                children: [
                  m3.NavigationRail(
                    selectedIndex: tabIndex,
                    onDestinationSelected: onSelectTab,
                    labelType: m3.NavigationRailLabelType.all,
                    backgroundColor: p.surfaceLow,
                    destinations: [
                      for (final t in _tabs)
                        m3.NavigationRailDestination(
                          icon: Icon(t.icon),
                          label: Text(t.label),
                        ),
                    ],
                  ),
                  Expanded(child: body),
                ],
              )
            : body,
      ),
      bottomNavigationBar: isWide
          ? null
          : m3.NavigationBar(
              selectedIndex: tabIndex,
              onDestinationSelected: onSelectTab,
              destinations: [
                for (final t in _tabs)
                  m3.NavigationDestination(
                    icon: Icon(t.icon),
                    label: t.label,
                  ),
              ],
            ),
    );
  }
}

class _TopHeaderBar extends StatelessWidget {
  const _TopHeaderBar({
    required this.title,
    required this.deviceName,
    required this.themeController,
  });

  final String title;
  final String? deviceName;
  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final isPrism = themeController.designSystem == AppDesignSystem.prism;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: p.onSurface,
                  ),
                ),
                if (deviceName != null)
                  Text(
                    deviceName!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: p.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          // Quick UI engine toggle pill (M3E <-> Prism UI)
          GestureDetector(
            onTap: () => themeController.setDesignSystem(
              isPrism ? AppDesignSystem.m3e : AppDesignSystem.prism,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: p.primaryContainer,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPrism
                        ? m3.Icons.blur_on_rounded
                        : m3.Icons.auto_awesome_rounded,
                    size: 14,
                    color: p.onPrimaryContainer,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isPrism ? 'Prism' : 'M3E',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Quick Dark / Light mode toggle
          GestureDetector(
            onTap: () => themeController.setThemeMode(
              p.isDark ? AppThemeMode.light : AppThemeMode.dark,
            ),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: p.surfaceContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                p.isDark
                    ? m3.Icons.light_mode_rounded
                    : m3.Icons.dark_mode_rounded,
                size: 18,
                color: p.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrismSideNav extends StatelessWidget {
  const _PrismSideNav({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      width: 210,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
      decoration: BoxDecoration(
        color: p.surfaceLow,
        border: Border(
          right: BorderSide(color: p.outlineVariant.withValues(alpha: 0.35)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 18),
            child: Text(
              'OpenSCQ30',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: p.primary,
              ),
            ),
          ),
          for (var i = 0; i < _AdaptiveHomeShell._tabs.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: prism.Card(
                radius: 14,
                isSelected: i == selectedIndex,
                fillsSelection: true,
                fill: i == selectedIndex ? null : const Color(0x00000000),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                onPressed: () => onSelected(i),
                child: Row(
                  children: [
                    Icon(
                      _AdaptiveHomeShell._tabs[i].icon,
                      size: 19,
                      color:
                          i == selectedIndex ? p.onPrimary : p.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _AdaptiveHomeShell._tabs[i].label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: i == selectedIndex ? p.onPrimary : p.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.onOpenLogs,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onOpenLogs;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(m3.Icons.error_outline_rounded,
              size: 18, color: p.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: p.onErrorContainer),
            ),
          ),
          GestureDetector(
            onTap: onOpenLogs,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                'Logs',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: p.onErrorContainer,
                ),
              ),
            ),
          ),
          GestureDetector(
            onTap: onDismiss,
            child: Icon(m3.Icons.close_rounded,
                size: 18, color: p.onErrorContainer),
          ),
        ],
      ),
    );
  }
}
