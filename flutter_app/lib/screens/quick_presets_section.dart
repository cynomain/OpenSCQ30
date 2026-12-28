import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/ui_kit.dart';

class QuickPresetsSection extends StatelessWidget {
  const QuickPresetsSection({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final device = controller.activeDevice;
    if (device == null) return const SizedBox.shrink();

    return AppDisabledOverlay(
      enabled: device.isConnected,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Save your current ANC + EQ setup as a one-tap scene.',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 12),
            AppButton(
              label: 'Save',
              icon: Icons.add_rounded,
              onPressed: () => _showSavePresetSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (device.quickPresets.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Text(
              'No quick presets saved yet.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          )
        else
          AppGroupedColumn(
            children: [
              for (final preset in device.quickPresets)
                AppRow(
                  leading: const AppIconBadge(icon: Icons.bolt_rounded),
                  title: preset.name,
                  subtitle:
                      '${preset.fields.where((f) => f.isEnabled).length} settings',
                  onTap: () => controller.activateQuickPreset(preset.name),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(Icons.tune_rounded,
                            size: 20, color: cs.primary),
                        onPressed: () =>
                            _showEditPresetSheet(context, preset.name),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 20, color: cs.error),
                        onPressed: () =>
                            controller.deleteQuickPreset(preset.name),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
      ),
    );
  }

  void _showEditPresetSheet(BuildContext context, String presetName) {
    showAppSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final tt = Theme.of(context).textTheme;
          final d = controller.activeDevice;
          final preset =
              d?.quickPresets.where((q) => q.name == presetName).firstOrNull;
          if (d == null || preset == null) return const SizedBox.shrink();
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit "$presetName"',
                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final field in preset.fields)
                      AppChip(
                        label: d.titleForSetting(field.settingId),
                        selected: field.isEnabled,
                        onPressed: () => controller.toggleQuickPresetField(
                          name: presetName,
                          settingId: field.settingId,
                          isEnabled: !field.isEnabled,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: AppButton(
                    label: 'Done',
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showSavePresetSheet(BuildContext context) {
    final textController = TextEditingController();
    showAppSheet<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final tt = Theme.of(ctx).textTheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Save Quick Preset',
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Captures your current sound mode and equalizer settings.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            AppTextField(
              controller: textController,
              hintText: 'Scene name (e.g. Commute)',
              autofocus: true,
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                AppButton(
                  label: 'Cancel',
                  primary: false,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
                const SizedBox(width: 10),
                AppButton(
                  label: 'Save Preset',
                  onPressed: () {
                    final name = textController.text.trim();
                    if (name.isNotEmpty) {
                      controller.saveQuickPreset(name);
                    }
                    Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          ],
        );
      },
    ).whenComplete(textController.dispose);
  }
}
