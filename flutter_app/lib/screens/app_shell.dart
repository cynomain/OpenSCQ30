import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as sdk_material
    show DefaultMaterialLocalizations;
import 'package:flutter/services.dart';
import 'package:m3e_core/m3e_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../state/theme_controller.dart';
import '../theme/ui_kit.dart';
import 'devices_screen.dart';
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
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    widget.appController.addListener(_checkPendingTransfer);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPendingTransfer());
  }

  @override
  void didUpdateWidget(covariant OpenSCQ30App oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appController != widget.appController) {
      oldWidget.appController.removeListener(_checkPendingTransfer);
      widget.appController.addListener(_checkPendingTransfer);
    }
  }

  @override
  void dispose() {
    widget.appController.removeListener(_checkPendingTransfer);
    super.dispose();
  }

  void _checkPendingTransfer() {
    final uri = widget.appController.pendingTransferUri;
    final ctx = _navigatorKey.currentContext;
    if (uri == null || ctx == null || !mounted) return;
    final consumed = widget.appController.consumePendingTransferUri();
    if (consumed == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navCtx = _navigatorKey.currentContext;
      if (navCtx == null || !mounted) return;
      showIncomingTransferSheet(
        navCtx,
        rawPayload: consumed,
        appController: widget.appController,
        themeController: widget.themeController,
      );
    });
  }

  void _handleBackNavigation() {
    _navigatorKey.currentState?.maybePop();
  }

  ThemeData _buildTheme(Color seed, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: widget.themeController.schemeVariant,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
    );
    return base.copyWith(textTheme: M3ETypography.emphasized(base.textTheme));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.themeController,
      builder: (context, _) {
        return DynamicColorBuilder(
          builder: (lightDynamic, darkDynamic) {
            final lightSeed =
                widget.themeController.useDynamicColor && lightDynamic != null
                    ? lightDynamic.primary
                    : widget.themeController.seedColor;
            final darkSeed =
                widget.themeController.useDynamicColor && darkDynamic != null
                    ? darkDynamic.primary
                    : lightSeed;

            return MaterialApp(
              navigatorKey: _navigatorKey,
              title: 'OpenSC',
              debugShowCheckedModeBanner: false,
              localizationsDelegates: const [
                DefaultMaterialLocalizations.delegate,
                DefaultWidgetsLocalizations.delegate,
                sdk_material.DefaultMaterialLocalizations.delegate,
              ],
              themeMode: widget.themeController.materialThemeMode,
              theme: _buildTheme(lightSeed, Brightness.light),
              darkTheme: _buildTheme(darkSeed, Brightness.dark),
              builder: (context, child) {
                if (child == null) return const SizedBox.shrink();
                final content = (!kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.windows)
                    ? Column(
                        children: [
                          _WindowsTitleBar(appController: widget.appController),
                          Expanded(child: child),
                        ],
                      )
                    : child;

                return Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (e) {
                    if (e.buttons == kBackMouseButton) {
                      _handleBackNavigation();
                    }
                  },
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape):
                          _handleBackNavigation,
                      const SingleActivator(
                        LogicalKeyboardKey.arrowLeft,
                        alt: true,
                      ): _handleBackNavigation,
                      const SingleActivator(LogicalKeyboardKey.digit1): () {
                        if (!isTextInputFocused()) {
                          widget.appController.setAmbientModeByKind('anc');
                        }
                      },
                      const SingleActivator(LogicalKeyboardKey.digit2): () {
                        if (!isTextInputFocused()) {
                          widget.appController.setAmbientModeByKind('normal');
                        }
                      },
                      const SingleActivator(LogicalKeyboardKey.digit3): () {
                        if (!isTextInputFocused()) {
                          widget.appController
                              .setAmbientModeByKind('transparency');
                        }
                      },
                    },
                    child: content,
                  ),
                );
              },
              home: ListenableBuilder(
                listenable: widget.appController,
                builder: (context, _) => _DeviceShell(
                  appController: widget.appController,
                  themeController: widget.themeController,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _DeviceShell extends StatelessWidget {
  const _DeviceShell({
    required this.appController,
    required this.themeController,
  });

  final AppController appController;
  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final device = appController.activeDevice;
    final shortDevice = device == null
        ? 'Devices'
        : appController
            .displayNameFor(device.macAddress, device.modelName)
            .replaceFirst('Soundcore ', '');
    final isConnected = device?.isConnected ?? false;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
                      child: Row(
                        children: [
                          M3EButton(
                            onPressed: () =>
                                showDevicesSheet(context, appController),
                            style: M3EButtonStyle.tonal,
                            size: M3EButtonSize.sm,
                            decoration: M3EButtonDecoration.styleFrom(
                              backgroundColor: cs.surfaceContainerHigh,
                              foregroundColor: cs.onSurface,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: appController.isReconnecting
                                        ? Colors.amber
                                        : isConnected
                                            ? Colors.green
                                            : cs.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 180),
                                  child: Text(
                                    shortDevice,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.unfold_more_rounded, size: 16),
                              ],
                            ),
                          ),
                          const Spacer(),
                          IconButton.filledTonal(
                            tooltip: 'Toggle Theme',
                            style: IconButton.styleFrom(
                              backgroundColor: cs.surfaceContainerHigh,
                              foregroundColor: cs.onSurface,
                            ),
                            icon: Icon(
                              isDark
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                            ),
                            onPressed: () => themeController.setThemeMode(
                              isDark ? AppThemeMode.light : AppThemeMode.dark,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            tooltip: 'Settings',
                            style: IconButton.styleFrom(
                              backgroundColor: cs.surfaceContainerHigh,
                              foregroundColor: cs.onSurface,
                            ),
                            icon: const Icon(Icons.settings_rounded),
                            onPressed: () => openAppSettingsPage(
                              context,
                              appController: appController,
                              themeController: themeController,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (appController.errorMessage != null)
                      _ErrorBanner(
                        message: appController.errorMessage!,
                        onOpenLogs: () => showLogsSheet(context, appController),
                        onDismiss: appController.clearError,
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: appController.isLoading
                  ? const Center(child: M3EContainedLoadingIndicator())
                  : OverviewScreen(controller: appController),
            ),
          ],
        ),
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: tt.bodySmall?.copyWith(color: cs.onSurface),
            ),
          ),
          TextButton(
            onPressed: onOpenLogs,
            child: const Text('Logs'),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded,
                size: 18, color: cs.onSurfaceVariant),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _WindowsTitleBar extends StatefulWidget {
  const _WindowsTitleBar({required this.appController});

  final AppController appController;

  static const _channel = MethodChannel('openscq30/window');

  @override
  State<_WindowsTitleBar> createState() => _WindowsTitleBarState();
}

class _WindowsTitleBarState extends State<_WindowsTitleBar> {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    _WindowsTitleBar._channel.setMethodCallHandler(_onNativeCall);
    _syncMaximized();
  }

  @override
  void dispose() {
    _WindowsTitleBar._channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _onNativeCall(MethodCall call) async {
    if (call.method == 'maximizedChanged' && call.arguments is bool && mounted) {
      setState(() => _maximized = call.arguments as bool);
    } else if (call.method == 'setAmbientMode' && call.arguments is String) {
      await widget.appController.setAmbientModeByKind(call.arguments as String);
    }
  }

  Future<void> _syncMaximized() async {
    try {
      final result =
          await _WindowsTitleBar._channel.invokeMethod<bool>('isMaximized');
      if (result != null && mounted) {
        setState(() => _maximized = result);
      }
    } catch (_) {}
  }

  Future<void> _invoke(String method) async {
    try {
      await _WindowsTitleBar._channel.invokeMethod<void>(method);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Material(
      color: cs.surface,
      child: SizedBox(
        height: 38,
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => _invoke('startDrag'),
                onDoubleTap: () => _invoke('toggleMaximize'),
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      M3EContainer(
                        Shapes.square,
                        width: 22,
                        height: 22,
                        color: cs.primaryContainer,
                        child: Icon(
                          Icons.headphones_rounded,
                          size: 13,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'OpenSC',
                        style: tt.labelLarge?.copyWith(color: cs.onSurface),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _TitleBarButton(
              tooltip: 'Minimize',
              icon: Icons.remove_rounded,
              onPressed: () => _invoke('minimize'),
            ),
            _TitleBarButton(
              tooltip: _maximized ? 'Restore' : 'Maximize',
              icon: _maximized
                  ? Icons.filter_none_rounded
                  : Icons.crop_square_rounded,
              iconSize: _maximized ? 13 : 15,
              onPressed: () => _invoke('toggleMaximize'),
            ),
            _TitleBarButton(
              tooltip: 'Close',
              icon: Icons.close_rounded,
              isClose: true,
              onPressed: () => _invoke('close'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TitleBarButton extends StatefulWidget {
  const _TitleBarButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.iconSize = 16,
    this.isClose = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final double iconSize;
  final bool isClose;

  @override
  State<_TitleBarButton> createState() => _TitleBarButtonState();
}

class _TitleBarButtonState extends State<_TitleBarButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = _hovered
        ? (widget.isClose ? cs.error : cs.surfaceContainerHighest)
        : Colors.transparent;
    final fg = _hovered && widget.isClose ? cs.onError : cs.onSurfaceVariant;

    return Semantics(
      label: widget.tooltip,
      button: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 46,
            height: double.infinity,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                3,
                4,
                widget.isClose ? 4 : 3,
                4,
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(widget.icon, size: widget.iconSize, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
