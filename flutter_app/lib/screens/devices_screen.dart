import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:m3e_core/m3e_core.dart';

import '../models/openscq30_models.dart';
import '../state/app_controller.dart';
import '../state/theme_controller.dart';
import '../theme/ui_kit.dart';

void showDevicesSheet(BuildContext context, AppController appController) {
  showAppSheet<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: appController,
      builder: (sheetCtx, _) {
        final cs = Theme.of(sheetCtx).colorScheme;
        final tt = Theme.of(sheetCtx).textTheme;
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Devices',
                          style: tt.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          appController.isNativeBackend
                              ? 'Native openscq30-lib Rust backend'
                              : 'Preview mode',
                          style:
                              tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  AppButton(
                    label: 'Add',
                    icon: Icons.add_rounded,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      showAddDeviceSheet(context, appController);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              PairedDevicesList(
                appController: appController,
                onAfterAction: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        );
      },
    ),
  );
}

void showAddDeviceSheet(BuildContext context, AppController appController) {
  showAppSheet<void>(
    context: context,
    builder: (ctx) => _AddDeviceSheetBody(appController: appController),
  );
}

String _schemeVariantLabel(DynamicSchemeVariant v) => switch (v) {
      DynamicSchemeVariant.tonalSpot => 'Tonal Spot',
      DynamicSchemeVariant.expressive => 'Expressive',
      DynamicSchemeVariant.vibrant => 'Vibrant',
      DynamicSchemeVariant.fidelity => 'Fidelity',
      DynamicSchemeVariant.neutral => 'Neutral',
      DynamicSchemeVariant.monochrome => 'Monochrome',
      _ => v.name,
    };

void openAppSettingsPage(
  BuildContext context, {
  required AppController appController,
  required ThemeController themeController,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _AppSettingsPage(
        appController: appController,
        themeController: themeController,
      ),
    ),
  );
}

class _AppSettingsPage extends StatelessWidget {
  const _AppSettingsPage({
    required this.appController,
    required this.themeController,
  });

  final AppController appController;
  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    const themeModes = [
      (
        value: AppThemeMode.system,
        label: 'Auto',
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
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([themeController, appController]),
        builder: (context, _) {
          final cs = Theme.of(context).colorScheme;
          final tt = Theme.of(context).textTheme;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                children: [
                  const AppSectionHeader(title: 'APPEARANCE'),
                  AppGroupedColumn(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Theme',
                              style: tt.titleSmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 10),
                            M3ESegmentedRow(
                              outerRadius: 16,
                              innerRadius: 6,
                              gap: 3,
                              selectedRadius: 16,
                              color: cs.surfaceContainerHigh,
                              selectedColor: cs.primary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                              isSelected: (i) =>
                                  themeModes[i].value ==
                                  themeController.themeMode,
                              onTap: (i) => themeController
                                  .setThemeMode(themeModes[i].value),
                              children: [
                                for (final m in themeModes)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        m.icon,
                                        size: 16,
                                        color:
                                            m.value == themeController.themeMode
                                                ? cs.onPrimary
                                                : cs.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        m.label,
                                        style: tt.labelMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: m.value ==
                                                  themeController.themeMode
                                              ? cs.onPrimary
                                              : cs.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppRow(
                            leading: const AppIconBadge(
                              icon: Icons.auto_awesome_rounded,
                            ),
                            title: 'Dynamic',
                            subtitle: 'System accent',
                            onTap: () => themeController.setUseDynamicColor(
                                !themeController.useDynamicColor),
                            trailing: AppSwitch(
                              value: themeController.useDynamicColor,
                              onChanged: themeController.setUseDynamicColor,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                            child: Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              children: [
                                for (final swatch
                                    in ThemeController.seedSwatches)
                                  Builder(
                                    builder: (context) {
                                      final isPicked =
                                          !themeController.useDynamicColor &&
                                              themeController.seedColor
                                                      .toARGB32() ==
                                                  swatch.color.toARGB32();
                                      return AppSpringBounce(
                                        triggerKey: isPicked,
                                        child: GestureDetector(
                                          onTap: () => themeController
                                              .setSeedColor(swatch.color),
                                          child: AnimatedSwitcher(
                                            duration:
                                                const Duration(milliseconds: 220),
                                            transitionBuilder: (child, anim) =>
                                                ScaleTransition(
                                              scale: Tween<double>(
                                                begin: 0.82,
                                                end: 1.0,
                                              ).animate(anim),
                                              child: child,
                                            ),
                                            child: M3EContainer(
                                              isPicked
                                                  ? Shapes.l4LeafClover
                                                  : Shapes.circle,
                                              key: ValueKey(isPicked),
                                              width: isPicked ? 38 : 34,
                                              height: isPicked ? 38 : 34,
                                              color: swatch.color,
                                              border: BorderSide(
                                                color: isPicked
                                                    ? cs.onSurface
                                                    : cs.outlineVariant,
                                                width: isPicked ? 2 : 1,
                                              ),
                                              child: isPicked
                                                  ? const Icon(
                                                      Icons.check_rounded,
                                                      size: 18,
                                                      color: Colors.white,
                                                    )
                                                  : const SizedBox.shrink(),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Palette Style',
                              style: tt.titleSmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final variant
                                    in ThemeController.schemeVariants)
                                  ChoiceChip(
                                    showCheckmark: false,
                                    label: Text(_schemeVariantLabel(variant)),
                                    selected: themeController.schemeVariant ==
                                        variant,
                                    onSelected: (_) => themeController
                                        .setSchemeVariant(variant),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const AppSectionHeader(title: 'NOTIFICATIONS'),
                  AppGroupedColumn(
                    children: [
                      AppRow(
                        leading: const AppIconBadge(
                          icon: Icons.sensors_rounded,
                        ),
                        title: 'Live Notification',
                        subtitle:
                            'Optional Android 16 live status chip & ambient controls',
                        onTap: () => appController.setLiveNotificationEnabled(
                            !appController.liveNotificationEnabled),
                        trailing: AppSwitch(
                          value: appController.liveNotificationEnabled,
                          onChanged: appController.setLiveNotificationEnabled,
                        ),
                      ),
                    ],
                  ),
                  const AppSectionHeader(title: 'DIAGNOSTICS'),
                  AppGroupedColumn(
                    children: [
                      AppRow(
                        leading: const AppIconBadge(
                          icon: Icons.description_outlined,
                        ),
                        title: 'View Logs',
                        subtitle: 'Inspect Dart & native FFI logs',
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: cs.onSurfaceVariant),
                        onTap: () => showLogsSheet(context, appController),
                      ),
                      AppRow(
                        leading: const AppIconBadge(
                          icon: Icons.copy_rounded,
                        ),
                        title: 'Copy Logs',
                        subtitle: 'Copy to clipboard',
                        onTap: () {
                          final text = appController.combinedLogs.join('\n');
                          Clipboard.setData(ClipboardData(text: text));
                        },
                      ),
                    ],
                  ),
                  const AppSectionHeader(title: 'ABOUT'),
                  AppGroupedColumn(
                    children: [
                      AppRow(
                        leading: const AppIconBadge(
                          icon: Icons.favorite_rounded,
                        ),
                        title: 'Upstream Project',
                        subtitle: 'Based on OpenSCQ30 by Oppzippy (GPL-3.0)',
                        trailing: Icon(Icons.copy_rounded,
                            size: 18, color: cs.onSurfaceVariant),
                        onTap: () => Clipboard.setData(
                          const ClipboardData(
                            text: 'https://github.com/Oppzippy/OpenSCQ30',
                          ),
                        ),
                      ),
                      AppRow(
                        leading: const AppIconBadge(
                          icon: Icons.code_rounded,
                        ),
                        title: 'Open Source Licenses',
                        subtitle: 'openscq30-lib, Flutter, m3e_core & more',
                        trailing: Icon(Icons.chevron_right_rounded,
                            color: cs.onSurfaceVariant),
                        onTap: () => showLicensePage(
                          context: context,
                          applicationName: 'OpenSC',
                          applicationLegalese:
                              'Based on OpenSCQ30 by Oppzippy (GPL-3.0).\n'
                              'github.com/Oppzippy/OpenSCQ30',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

void showLogsSheet(BuildContext context, AppController appController) {
  final lines = appController.combinedLogs;
  final joined = lines.join('\n');
  showAppSheet<void>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final tt = Theme.of(ctx).textTheme;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Diagnostic Logs (${lines.length})',
                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              AppButton(
                label: 'Copy',
                icon: Icons.copy_rounded,
                primary: false,
                onPressed: () => Clipboard.setData(ClipboardData(text: joined)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SingleChildScrollView(
                child: Text(
                  joined.isEmpty ? '(No logs yet)' : joined,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: cs.onSurface,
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

class PairedDevicesList extends StatelessWidget {
  const PairedDevicesList({
    super.key,
    required this.appController,
    this.onAfterAction,
  });

  final AppController appController;
  final VoidCallback? onAfterAction;

  String _modelDisplayName(String modelCode) {
    final match =
        appController.models.where((m) => m.model == modelCode).firstOrNull;
    return match?.name ?? modelCode;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final activeMac = appController.activeDevice?.macAddress;

    if (appController.pairedDevices.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.all(18),
        child: Text(
          'No paired devices yet. Tap "Add" to pair a Bluetooth device or add any Soundcore model in Demo Mode.',
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }

    return AppGroupedColumn(
      children: [
        for (final d in appController.pairedDevices)
          AppRow(
            leading: DeviceImage(modelCode: d.model, size: 40),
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
                    onPressed: () {
                      appController.disconnect();
                      onAfterAction?.call();
                    },
                  )
                else
                  AppButton(
                    label: 'Connect',
                    onPressed: () {
                      appController.connect(d.macAddress);
                      onAfterAction?.call();
                    },
                  ),
                IconButton(
                  icon: Icon(Icons.delete_outline_rounded,
                      size: 20, color: cs.error),
                  onPressed: () => appController.unpair(d.macAddress),
                ),
              ],
            ),
          ),
      ],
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
  DeviceModelInfo? _selectedModel;
  bool _isDemo = false;
  String _modelQuery = '';
  final _searchController = TextEditingController();
  List<ConnectionDescriptor> _discovered = const [];
  bool _scanning = false;
  String? _scanError;
  String? _pairingMac;
  String? _pairError;
  int _scanGen = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _pickModel(DeviceModelInfo model) {
    setState(() {
      _selectedModel = model;
      _discovered = const [];
      _scanError = null;
      _pairError = null;
    });
    _scan();
  }

  void _backToModels() {
    if (_pairingMac != null) return;
    _scanGen++;
    setState(() {
      _selectedModel = null;
      _scanning = false;
      _scanError = null;
      _pairError = null;
    });
  }

  int _matchRank(ConnectionDescriptor d, DeviceModelInfo model) {
    final name = d.name.toLowerCase();
    final modelName = model.name.toLowerCase();
    final modelCode = model.model.replaceFirst('Soundcore', '').toLowerCase();
    if (name.contains(modelName) ||
        (modelCode.length >= 4 && name.contains(modelCode))) {
      return 0;
    }
    if (name.contains('soundcore') || name.contains('anker')) {
      return 1;
    }
    return 2;
  }

  Future<void> _scan() async {
    final model = _selectedModel;
    if (model == null) return;
    final gen = ++_scanGen;
    setState(() {
      _scanning = true;
      _scanError = null;
    });
    try {
      final results = await widget.appController.discoverDevices(
        model.model,
        isDemo: _isDemo,
      );
      if (!mounted || gen != _scanGen) return;
      final sorted = List<ConnectionDescriptor>.of(results)
        ..sort((a, b) {
          final cmp = _matchRank(a, model).compareTo(_matchRank(b, model));
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      setState(() {
        _discovered = sorted;
        if (sorted.isEmpty &&
            !_isDemo &&
            widget.appController.errorMessage != null) {
          _scanError = widget.appController.errorMessage;
        }
      });
    } catch (e) {
      if (mounted && gen == _scanGen) {
        setState(() {
          _discovered = const [];
          _scanError = e.toString();
        });
      }
    } finally {
      if (mounted && gen == _scanGen) setState(() => _scanning = false);
    }
  }

  Future<void> _pairDevice(
    ConnectionDescriptor d,
    DeviceModelInfo selected,
  ) async {
    if (_pairingMac != null) return;
    setState(() {
      _pairingMac = d.macAddress;
      _pairError = null;
    });
    final ok = await widget.appController.pairAndConnect(
      macAddress: d.macAddress,
      model: selected.model,
      isDemo: _isDemo,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _pairingMac = null;
        _pairError = widget.appController.errorMessage ??
            'Failed to connect to ${d.name}. Make sure it is powered on and nearby.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final selected = _selectedModel;

    if (selected == null) {
      final q = _modelQuery.trim().toLowerCase();
      final filteredModels = q.isEmpty
          ? widget.appController.models
          : widget.appController.models
              .where((m) =>
                  m.name.toLowerCase().contains(q) ||
                  m.model.toLowerCase().contains(q))
              .toList();

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Select Your Model',
            style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _modelQuery = v),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _modelQuery.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _modelQuery = '');
                      },
                    ),
              hintText:
                  'Search ${widget.appController.models.length} models (Q30, Liberty 4...)',
              filled: true,
              fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: filteredModels.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No matching Soundcore models.',
                        style: tt.bodyMedium
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    child: AppGroupedColumn(
                      children: [
                        for (final m in filteredModels)
                          AppRow(
                            leading: DeviceImage(modelCode: m.model, size: 36),
                            title: m.name,
                            subtitle: m.model.replaceFirst('Soundcore', ''),
                            trailing: Icon(Icons.chevron_right_rounded,
                                color: cs.onSurfaceVariant),
                            onTap: () => _pickModel(m),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      );
    }

    final isPairing = _pairingMac != null;
    final inlineError = _pairError ?? _scanError;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToModels();
      },
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: isPairing ? null : _backToModels,
                ),
                Expanded(
                  child: Text(
                    selected.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                AppButton(
                  label: 'Refresh',
                  icon: Icons.refresh_rounded,
                  primary: false,
                  onPressed: (_scanning || isPairing) ? null : _scan,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: AppSegmentedSwitch<bool>(
                value: _isDemo,
                segments: const [
                  (
                    value: false,
                    label: 'Bluetooth',
                    icon: Icons.bluetooth_rounded,
                  ),
                  (
                    value: true,
                    label: 'Demo Mode',
                    icon: Icons.science_rounded,
                  ),
                ],
                onChanged: (v) {
                  if (isPairing) return;
                  setState(() {
                    _isDemo = v;
                    _pairError = null;
                  });
                  _scan();
                },
              ),
            ),
            if (inlineError != null) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  inlineError,
                  style: tt.bodySmall?.copyWith(color: cs.onErrorContainer),
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (_scanning)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: M3EContainedLoadingIndicator()),
              )
            else if (_discovered.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  _isDemo
                      ? 'No demo devices available.'
                      : 'No connected Bluetooth devices found. Connect your headphones in system Bluetooth settings first.',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              )
            else
              AppGroupedColumn(
                children: [
                  for (final d in _discovered)
                    AppRow(
                      title: d.name,
                      subtitle: _matchRank(d, selected) < 2 && !_isDemo
                          ? '${d.macAddress} • Suggested'
                          : d.macAddress,
                      trailing: _pairingMac == d.macAddress
                          ? const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2.2),
                              ),
                            )
                          : AppButton(
                              label: 'Pair',
                              onPressed: isPairing
                                  ? null
                                  : () => _pairDevice(d, selected),
                            ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
