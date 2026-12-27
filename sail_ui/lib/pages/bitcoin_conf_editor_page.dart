import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class BitcoinConfEditorPage extends StatelessWidget {
  const BitcoinConfEditorPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<BitcoinConfigEditorViewModel>.reactive(
      viewModelBuilder: () => BitcoinConfigEditorViewModel(),
      onViewModelReady: (viewModel) => viewModel.loadConfig(),
      builder: (context, viewModel, child) => context.sailTheme.isClassic
          ? _BitcoinConfEditorPageContent(viewModel: viewModel)
          : _ModernBitcoinConf(viewModel: viewModel),
    );
  }
}

class _ModernBitcoinConf extends StatelessWidget {
  final BitcoinConfigEditorViewModel viewModel;

  const _ModernBitcoinConf({required this.viewModel});

  ModernConfOption _option(BitcoinConfigOption option) {
    void set(String? value) => viewModel.updateSetting(option.key, value, section: confSection(viewModel, option));
    ModernConfOption make(ModernConfInput input, {String hint = ''}) => ModernConfOption(
      name: option.key,
      category: option.category,
      label: option.description,
      help: option.tooltip,
      useful: option.isUseful,
      input: input,
      hint: hint,
      unit: option.unit,
      options: option.dropdownValues ?? const [],
      value: confValue(viewModel, option),
      onChanged: set,
      onBrowse: input == ModernConfInput.path ? (current, onError) => pickConfPath(option, current, onError) : null,
    );
    final name = option.description.toLowerCase();
    final hint = option.defaultValue != null ? 'Default: ${option.defaultValue}' : 'Enter $name';
    return switch (option.inputType) {
      ConfigInputType.dropdown => make(ModernConfInput.select, hint: 'Select ${option.description}'),
      ConfigInputType.boolean => make(ModernConfInput.toggle),
      ConfigInputType.number ||
      ConfigInputType.bitcoinAmount => make(ModernConfInput.number, hint: confNumberHint(option, showUnit: false)),
      ConfigInputType.text ||
      ConfigInputType.command ||
      ConfigInputType.ipAddress ||
      ConfigInputType.network => make(ModernConfInput.text, hint: hint),
      ConfigInputType.file || ConfigInputType.directory => make(
        ModernConfInput.path,
        hint: option.defaultValue != null ? hint : 'Enter $name path',
      ),
    };
  }

  @override
  Widget build(BuildContext context) => ModernConfEditor(
    title: 'Conf File Configurator',
    editorHint: 'Edit your Bitcoin configuration here...',
    options: viewModel.workingConfig == null
        ? null
        : [for (final option in BitcoinConfigOptions.allOptions) _option(option)],
    loading: viewModel.isLoading,
    error: viewModel.errorMessage,
    onRetry: viewModel.loadConfig,
    original: viewModel.originalConfig == null ? null : viewModel.originalConfigText,
    working: viewModel.workingConfigText,
    changed: viewModel.hasUnsavedChanges,
    onEdit: viewModel.updateFromRawText,
    presets: {
      for (final preset in ConfigPreset.values)
        if (preset != ConfigPreset.custom) ConfigPresets.getPresetName(preset): () => viewModel.applyPreset(preset),
    },
    preset: viewModel.currentPreset == ConfigPreset.custom
        ? null
        : ConfigPresets.getPresetName(viewModel.currentPreset),
    onReset: viewModel.resetChanges,
    onSave: viewModel.saveConfig,
    onApply: () => viewModel.applyAndRestart(context),
    canApply: viewModel.hasUnsavedChanges || viewModel.canRestart,
  );
}

class _BitcoinConfEditorPageContent extends StatelessWidget {
  final BitcoinConfigEditorViewModel viewModel;

  const _BitcoinConfEditorPageContent({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return SailPage(
      widgetTitle: SailText.secondary12('Back to Settings'),
      body: QtPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  SailText.primary24('Conf File Configurator', bold: true),
                  Expanded(child: Container()),
                  Row(
                    children: [
                      // Preset dropdown
                      _PresetDropdown(viewModel: viewModel),
                      const SailSpacing(SailStyleValues.padding12),
                      // Reset button
                      SailButton(
                        label: 'Reset',
                        variant: ButtonVariant.secondary,
                        disabled: !viewModel.hasUnsavedChanges,
                        onPressed: () async {
                          viewModel.resetChanges();
                        },
                      ),
                      const SailSpacing(SailStyleValues.padding12),
                      // Save button — writes to disk only.
                      SailButton(
                        label: 'Save',
                        loading: viewModel.isLoading,
                        disabled: !viewModel.hasUnsavedChanges,
                        onPressed: () async {
                          await viewModel.saveConfig();
                        },
                      ),
                      const SailSpacing(SailStyleValues.padding12),
                      // Apply button — saves AND restarts Core/Enforcer so
                      // changes actually take effect.
                      SailButton(
                        label: 'Apply',
                        variant: ButtonVariant.primary,
                        loading: viewModel.isLoading,
                        disabled: !viewModel.hasUnsavedChanges && !viewModel.canRestart,
                        onPressed: () async {
                          await viewModel.applyAndRestart(context);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Divider(height: 1, thickness: 1, color: theme.colors.divider),

            // Three-panel layout
            Expanded(child: _MainContent(viewModel: viewModel)),
          ],
        ),
      ),
    );
  }
}

class _PresetDropdown extends StatelessWidget {
  final BitcoinConfigEditorViewModel viewModel;

  const _PresetDropdown({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return SailDropdownButton<ConfigPreset>(
      value: viewModel.currentPreset == ConfigPreset.custom ? null : viewModel.currentPreset,
      hint: 'Load a preset...',
      items: ConfigPreset.values.where((preset) => preset != ConfigPreset.custom).map((preset) {
        return SailDropdownItem<ConfigPreset>(
          value: preset,
          label: ConfigPresets.getPresetName(preset),
        );
      }).toList(),
      onChanged: (preset) {
        if (preset != null) {
          viewModel.applyPreset(preset);
        }
      },
    );
  }
}

class _MainContent extends StatelessWidget {
  final BitcoinConfigEditorViewModel viewModel;

  const _MainContent({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    if (viewModel.isLoading && viewModel.workingConfig == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (viewModel.errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SailText.primary15('Error loading configuration'),
            const SailSpacing(SailStyleValues.padding08),
            SailText.secondary13(viewModel.errorMessage!),
            const SailSpacing(SailStyleValues.padding20),
            SailButton(
              label: 'Retry',
              onPressed: () async {
                await viewModel.loadConfig();
              },
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        // Left panel - Changes
        Expanded(flex: 1, child: WorkingConfigPanel()),

        Container(width: 1, color: theme.colors.divider),

        // Middle panel - Saved File + Any Diff
        Expanded(flex: 1, child: ActualConfigPanel()),

        Container(width: 1, color: theme.colors.divider),

        // Right panel - Configurator
        SizedBox(width: 350, child: ConfiguratorPanel()),
      ],
    );
  }
}
