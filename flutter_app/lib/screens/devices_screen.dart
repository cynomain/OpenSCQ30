import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:prism_ui/prism_ui.dart' as prism;

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../state/theme_controller.dart';
import '../theme/ui_kit.dart';

class DevicesScreen extends StatelessWidget {
  const DevicesScreen({
    super.key,
    required this.appController,
    required this.themeController,
  });

  final AppController appController;
  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final activeMac = appController.activeDevice?.macAddress;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        AppSectionHeader(
          title: 'Your Soundcore Devices',
          subtitle: appController.isNativeBackend
              ? 'Connected via native openscq30-lib Rust backend'
              : 'Preview mode (compile openscq30-flutter-ffi for live Bluetooth)',
          trailing: AppButton(
            label: 'Add Device',
            icon: Icons.add_rounded,
            onPressed: () => _openAddDeviceSheet(context),
          ),
        ),
        if (appController.pairedDevices.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(20),
            child: Text(
              'No paired devices yet. Tap "Add Device" to pair a Bluetooth device or add any of the 40+ Soundcore models in Demo Mode.',
              style: TextStyle(fontSize: 13, color: p.onSurfaceVariant),
            ),
          )
        else
          AppGroupedColumn(
            children: [
              for (final d in appController.pairedDevices)
                AppRow(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: d.macAddress == activeMac
                          ? p.primaryContainer
                          : p.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.headphones_rounded,
                      color: d.macAddress == activeMac
                          ? p.onPrimaryContainer
                          : p.onSurfaceVariant,
                    ),
                  ),
                  title: _modelDisplayName(d.model),
                  subtitle:
                      '${d.macAddress}${d.isDemo ? ' • Demo' : ''}${d.macAddress == activeMac ? ' • Active' : ''}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (d.macAddress == activeMac)
                        AppButton(
                          label: 'Disconnect',
                          primary: false,
                          onPressed: appController.disconnect,
                        )
                      else
                        AppButton(
                          label: 'Connect',
                          onPressed: () => appController.connect(d.macAddress),
                        ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => appController.unpair(d.macAddress),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                            color: p.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        const AppSectionHeader(
          title: 'Appearance & Design System',
          subtitle: 'Switch live between Material 3 Expressive and Prism UI',
        ),
        AppCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'UI Engine',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              AppSegmentedSwitch<AppDesignSystem>(
                value: themeController.designSystem,
                segments: const [
                  (
                    value: AppDesignSystem.m3e,
                    label: 'M3E Core',
                    icon: Icons.auto_awesome_rounded,
                  ),
                  (
                    value: AppDesignSystem.prism,
                    label: 'Prism UI',
                    icon: Icons.blur_on_rounded,
                  ),
                ],
                onChanged: themeController.setDesignSystem,
              ),
              const SizedBox(height: 16),
              Text(
                'Theme Mode',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              AppSegmentedSwitch<AppThemeMode>(
                value: themeController.themeMode,
                segments: const [
                  (
                    value: AppThemeMode.system,
                    label: 'System',
                    icon: Icons.brightness_auto_rounded,
                  ),
                  (
                    value: AppThemeMode.light,
                    label: 'Light',
                    icon: Icons.light_mode_rounded,
                  ),
                  (
                    value: AppThemeMode.dark,
                    label: 'Dark',
                    icon: Icons.dark_mode_rounded,
                  ),
                ],
                onChanged: themeController.setThemeMode,
              ),
              const SizedBox(height: 16),
              AppRow(
                title: 'Dynamic System Colors',
                subtitle: 'Uses Android Material You / Windows system accent',
                leading: Icon(Icons.palette_rounded, color: p.primary),
                trailing: AppSwitch(
                  value: themeController.useDynamicColor,
                  onChanged: themeController.setUseDynamicColor,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                themeController.useDynamicColor
                    ? 'Fallback Accent Color'
                    : 'Accent Seed Color',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final swatch in ThemeController.seedSwatches)
                    GestureDetector(
                      onTap: () => themeController.setSeedColor(swatch.color),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: swatch.color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: themeController.seedColor.toARGB32() ==
                                    swatch.color.toARGB32()
                                ? p.onSurface
                                : p.outlineVariant.withValues(alpha: 0.4),
                            width: themeController.seedColor.toARGB32() ==
                                    swatch.color.toARGB32()
                                ? 3
                                : 1.5,
                          ),
                        ),
                        child: themeController.seedColor.toARGB32() ==
                                swatch.color.toARGB32()
                            ? const Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: Color(0xFFFFFFFF),
                              )
                            : null,
                      ),
                    ),
                ],
              ),
              if (themeController.designSystem == AppDesignSystem.prism) ...[
                const SizedBox(height: 16),
                Text(
                  'Prism Color Style',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final style in prism.ColorStyle.values)
                      AppChip(
                        label: style.name[0].toUpperCase() +
                            style.name.substring(1),
                        selected: themeController.prismStyle == style,
                        onPressed: () => themeController.setPrismStyle(style),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const AppSectionHeader(
          title: 'Diagnostics & Logs',
          subtitle: 'Inspect or copy Rust FFI + Dart + Bluetooth logs',
        ),
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'View Logs',
                  icon: Icons.terminal_rounded,
                  primary: false,
                  onPressed: () => _openLogsSheet(context),
                ),
              ),
              const SizedBox(width: 10),
              AppButton(
                label: 'Copy Logs',
                icon: Icons.copy_rounded,
                primary: false,
                onPressed: () {
                  final text = appController.combinedLogs.join('\n');
                  Clipboard.setData(ClipboardData(text: text));
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _openLogsSheet(BuildContext context) {
    final lines = appController.combinedLogs;
    final joined = lines.join('\n');
    showAppSheet<void>(
      context: context,
      builder: (ctx) {
        final p = AppPalette.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Diagnostic Logs (${lines.length} lines)',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: p.onSurface,
                    ),
                  ),
                ),
                AppButton(
                  label: 'Copy',
                  icon: Icons.copy_rounded,
                  primary: false,
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: joined)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Flexible(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    joined.isEmpty ? '(No logs yet)' : joined,
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: p.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String _modelDisplayName(String modelCode) {
    final match =
        appController.models.where((m) => m.model == modelCode).firstOrNull;
    return match?.name ?? modelCode;
  }

  void _openAddDeviceSheet(BuildContext context) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) => _AddDeviceSheetBody(appController: appController),
    );
  }
}

class _AddDeviceSheetBody extends StatefulWidget {
  const _AddDeviceSheetBody({required this.appController});

  final AppController appController;

  @override
  State<_AddDeviceSheetBody> createState() => _AddDeviceSheetBodyState();
}

class _AddDeviceSheetBodyState extends State<_AddDeviceSheetBody> {
  bool _isDemo = false;
  late String _selectedModel;
  String _modelQuery = '';
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  List<ConnectionDescriptor> _discovered = const [];
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _selectedModel = widget.appController.models.isNotEmpty
        ? widget.appController.models.first.model
        : 'SoundcoreA3947';
    _scan();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      final results = await widget.appController.discoverDevices(
        _selectedModel,
        isDemo: _isDemo,
      );
      if (mounted) setState(() => _discovered = results);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final q = _modelQuery.trim().toLowerCase();
    final filteredModels = q.isEmpty
        ? widget.appController.models
        : widget.appController.models
            .where((m) =>
                m.name.toLowerCase().contains(q) ||
                m.model.toLowerCase().contains(q))
            .toList();

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add Soundcore Device',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: p.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          AppSegmentedSwitch<bool>(
            value: _isDemo,
            segments: const [
              (value: false, label: 'Bluetooth', icon: Icons.bluetooth_rounded),
              (value: true, label: 'Demo Mode', icon: Icons.science_rounded),
            ],
            onChanged: (v) {
              setState(() => _isDemo = v);
              _scan();
            },
          ),
          const SizedBox(height: 14),
          Text(
            'Select Your Model (${filteredModels.length})',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.outlineVariant.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 16, color: p.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (_modelQuery.isEmpty)
                        Text(
                          'Filter models (e.g. Q30, Liberty 4, Space One...)',
                          style: TextStyle(
                              fontSize: 13, color: p.onSurfaceVariant),
                        ),
                      EditableText(
                        controller: _searchController,
                        focusNode: _searchFocus,
                        style: TextStyle(fontSize: 13, color: p.onSurface),
                        cursorColor: p.primary,
                        backgroundCursorColor: p.primaryContainer,
                        onChanged: (v) => setState(() => _modelQuery = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filteredModels.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (ctx, i) {
                final m = filteredModels[i];
                return AppChip(
                  label: m.name.replaceFirst('Soundcore ', ''),
                  selected: _selectedModel == m.model,
                  onPressed: () {
                    setState(() => _selectedModel = m.model);
                    _scan();
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          if (_scanning)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'Scanning...',
                  style: TextStyle(color: p.onSurfaceVariant),
                ),
              ),
            )
          else if (_discovered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                _isDemo
                    ? 'No demo devices available.'
                    : 'No paired Bluetooth devices found. Pair your headphones in system Bluetooth settings first.',
                style: TextStyle(fontSize: 13, color: p.onSurfaceVariant),
              ),
            )
          else
            AppGroupedColumn(
              children: [
                for (final d in _discovered)
                  AppRow(
                    title: d.name,
                    subtitle: d.macAddress,
                    trailing: AppButton(
                      label: 'Pair',
                      onPressed: () async {
                        await widget.appController.pairAndConnect(
                          macAddress: d.macAddress,
                          model: _selectedModel,
                          isDemo: _isDemo,
                        );
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
