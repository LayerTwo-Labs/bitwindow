import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class EnforcerConfEditorPage extends StatelessWidget {
  const EnforcerConfEditorPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<EnforcerConfigEditorViewModel>.reactive(
      viewModelBuilder: () => EnforcerConfigEditorViewModel(),
      onViewModelReady: (viewModel) => viewModel.loadConfig(),
      builder: (context, viewModel, child) => context.sailTheme.isClassic
          ? _EnforcerConfEditorPageContent(viewModel: viewModel)
          : _ModernEnforcerConf(viewModel: viewModel),
    );
  }
}

const _cliHint =
    'The Enforcer does not read from a config file. These settings are converted to CLI arguments when the Enforcer starts. '
    'Restart the Enforcer after saving for changes to take effect.';
const _syncWarning = 'Node RPC settings are out of sync with Bitcoin Core config.';

Future<void> _syncNodeRpc(EnforcerConfigEditorViewModel viewModel) async {
  await GetIt.I.get<EnforcerConfProvider>().syncNodeRpcFromBitcoinConf();
  await viewModel.loadConfig();
}

/// The command that the saved config gives, with the password masked.
String _cliPreview() {
  final network = GetIt.I.get<BitcoinConfProvider>().network;
  final args = [
    for (final arg in GetIt.I.get<EnforcerConfProvider>().getCliArgs(network))
      arg.startsWith('--node-rpc-pass=') ? '--node-rpc-pass=****' : arg,
  ];
  return args.isEmpty ? '(no args)' : 'bip300301-enforcer ${args.join(' ')}';
}

class _ModernEnforcerConf extends StatelessWidget {
  final EnforcerConfigEditorViewModel viewModel;

  const _ModernEnforcerConf({required this.viewModel});

  ModernConfOption _option(EnforcerConfigOption option) {
    final value = viewModel.workingConfig!.getSetting(option.key);
    final defaultValue = option.inputType == EnforcerConfigInputType.url
        ? GetIt.I.get<EnforcerConfProvider>().defaultEsploraUrl
        : option.defaultValue;
    return ModernConfOption(
      name: option.key,
      category: option.category,
      label: option.description,
      help: option.tooltip,
      useful: option.isUseful,
      input: switch (option.inputType) {
        EnforcerConfigInputType.boolean => ModernConfInput.toggle,
        EnforcerConfigInputType.select => ModernConfInput.select,
        EnforcerConfigInputType.number => ModernConfInput.number,
        _ => ModernConfInput.text,
      },
      hint: defaultValue != null ? 'Default: $defaultValue' : 'Enter ${option.description.toLowerCase()}',
      options: option.selectOptions ?? const [],
      value: option.inputType == EnforcerConfigInputType.select ? value ?? option.defaultValue?.toString() : value,
      yes: 'true',
      no: 'false',
      onChanged: (value) => viewModel.updateSetting(option.key, value),
    );
  }

  @override
  Widget build(BuildContext context) => ModernConfEditor(
    title: 'Enforcer Conf Configurator',
    editorHint: 'Edit your Enforcer configuration here...',
    options: viewModel.workingConfig == null
        ? null
        : [for (final option in EnforcerConfigOptions.editableOptions) _option(option)],
    loading: viewModel.isLoading,
    error: viewModel.errorMessage,
    onRetry: viewModel.loadConfig,
    original: viewModel.originalConfig == null ? null : viewModel.originalConfigText,
    working: viewModel.workingConfigText,
    changed: viewModel.hasUnsavedChanges,
    onEdit: viewModel.updateFromRawText,
    presets: {
      for (final preset in EnforcerConfigPreset.values)
        if (preset != EnforcerConfigPreset.custom)
          EnforcerConfigPresets.getPresetName(preset): () => viewModel.applyPreset(preset),
    },
    preset: viewModel.currentPreset == EnforcerConfigPreset.custom
        ? null
        : EnforcerConfigPresets.getPresetName(viewModel.currentPreset),
    onReset: viewModel.resetChanges,
    onSave: viewModel.saveConfig,
    note: _cliHint,
    warning: GetIt.I.get<EnforcerConfProvider>().nodeRpcDiffers
        ? (text: _syncWarning, action: 'Sync from Bitcoin Core', onTap: () => _syncNodeRpc(viewModel))
        : null,
    cliPreview: _cliPreview(),
  );
}

class _EnforcerConfEditorPageContent extends StatelessWidget {
  final EnforcerConfigEditorViewModel viewModel;

  const _EnforcerConfEditorPageContent({required this.viewModel});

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
                  SailText.primary24('Enforcer Conf Configurator', bold: true),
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
                      // Save button
                      SailButton(
                        label: 'Save',
                        loading: viewModel.isLoading,
                        disabled: !viewModel.hasUnsavedChanges,
                        onPressed: () async {
                          await viewModel.saveConfig();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Info message about CLI args
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: theme.colors.info.withValues(alpha: 0.1),
                borderRadius: context.sailTheme.chrome.radius,
              ),
              child: Row(
                children: [
                  SailSVG.fromAsset(
                    SailSVGAsset.iconInfo,
                    color: theme.colors.info,
                    width: 16,
                    height: 16,
                  ),
                  const SailSpacing(SailStyleValues.padding08),
                  Expanded(
                    child: SailText.secondary12(
                      _cliHint,
                      color: theme.colors.info,
                    ),
                  ),
                ],
              ),
            ),

            const SailSpacing(SailStyleValues.padding12),

            // Warning when node-rpc settings are out of sync with Bitcoin conf
            _NodeRpcSyncWarning(viewModel: viewModel),

            Divider(height: 1, thickness: 1, color: theme.colors.divider),

            // Three-panel layout
            Expanded(child: _MainContent(viewModel: viewModel)),

            // CLI preview
            const _CliPreview(),
          ],
        ),
      ),
    );
  }
}

class _PresetDropdown extends StatelessWidget {
  final EnforcerConfigEditorViewModel viewModel;

  const _PresetDropdown({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return SailDropdownButton<EnforcerConfigPreset>(
      value: viewModel.currentPreset == EnforcerConfigPreset.custom ? null : viewModel.currentPreset,
      hint: 'Load a preset...',
      items: EnforcerConfigPreset.values.where((preset) => preset != EnforcerConfigPreset.custom).map((preset) {
        return SailDropdownItem<EnforcerConfigPreset>(
          value: preset,
          label: EnforcerConfigPresets.getPresetName(preset),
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
  final EnforcerConfigEditorViewModel viewModel;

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
        Expanded(flex: 1, child: EnforcerWorkingConfigPanel()),

        Container(width: 1, color: theme.colors.divider),

        // Middle panel - Saved File + Any Diff
        Expanded(flex: 1, child: EnforcerActualConfigPanel()),

        Container(width: 1, color: theme.colors.divider),

        // Right panel - Configurator
        SizedBox(width: 350, child: EnforcerConfiguratorPanel()),
      ],
    );
  }
}

class _NodeRpcSyncWarning extends StatelessWidget {
  final EnforcerConfigEditorViewModel viewModel;

  const _NodeRpcSyncWarning({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final enforcerConfProvider = GetIt.I.get<EnforcerConfProvider>();

    if (!enforcerConfProvider.nodeRpcDiffers) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: theme.colors.orange.withValues(alpha: 0.1),
        borderRadius: context.sailTheme.chrome.radius,
      ),
      child: Row(
        children: [
          SailSVG.fromAsset(
            SailSVGAsset.iconWarning,
            color: theme.colors.orange,
            width: 16,
            height: 16,
          ),
          const SailSpacing(SailStyleValues.padding08),
          Expanded(
            child: SailText.secondary12(
              _syncWarning,
              color: theme.colors.orange,
            ),
          ),
          const SailSpacing(SailStyleValues.padding12),
          SailButton(
            label: 'Sync from Bitcoin Core',
            variant: ButtonVariant.secondary,
            onPressed: () => _syncNodeRpc(viewModel),
          ),
        ],
      ),
    );
  }
}

class _CliPreview extends StatelessWidget {
  const _CliPreview();

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colors.backgroundSecondary,
        border: Border(top: BorderSide(color: theme.colors.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.secondary12('CLI Preview:', bold: true),
          const SailSpacing(SailStyleValues.padding08),
          Expanded(
            child: SelectableText(
              _cliPreview(),
              style: TextStyle(
                fontFamily: SailFonts.mono,
                fontSize: 12,
                color: theme.colors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
