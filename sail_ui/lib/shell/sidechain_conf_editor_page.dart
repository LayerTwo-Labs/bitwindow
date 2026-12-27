import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/sidechain_conf_editor_viewmodel.dart';

@RoutePage()
class SidechainConfEditorPage extends StatelessWidget {
  const SidechainConfEditorPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<SidechainConfEditorViewModel>.reactive(
      viewModelBuilder: () => SidechainConfEditorViewModel(),
      onViewModelReady: (viewModel) => viewModel.loadConfig(),
      builder: (context, viewModel, child) => context.sailTheme.isClassic
          ? _SidechainConfEditorPageContent(viewModel: viewModel)
          : _ModernSidechainConf(viewModel: viewModel),
    );
  }
}

const _endpointLabels = {
  'rpc-addr': 'RPC Address',
  'rpc-host': 'RPC Host',
  'rpc-port': 'RPC Port',
  'net-addr': 'P2P Address',
  'zmq-addr': 'ZMQ Address',
  'mainchain-grpc-url': 'Mainchain gRPC URL',
  'mainchain-grpc-host': 'Mainchain gRPC Host',
  'mainchain-grpc-port': 'Mainchain gRPC Port',
};

const _logLevels = ['TRACE', 'DEBUG', 'INFO', 'WARN', 'ERROR'];

String _confNote(String appName) =>
    '$appName does not read from a config file. These settings are converted to CLI arguments when $appName starts. '
    'Restart $appName after saving for changes to take effect.';

/// The command that the saved config gives.
String _cliPreview(SidechainConfEditorViewModel viewModel) {
  final args = GetIt.I.get<GenericSidechainConfProvider>().getCliArgs();
  return args.isEmpty ? '(no args)' : '${viewModel.module.chain.registryKey} ${args.join(' ')}';
}

GenericAppConfig _defaultsOf(SidechainConfEditorViewModel viewModel) =>
    GenericAppConfig.parse(viewModel.module.defaultConf('signet'), appName: viewModel.module.fullName);

class _ModernSidechainConf extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _ModernSidechainConf({required this.viewModel});

  List<ModernConfOption> _options(GenericAppConfig config) {
    final defaults = _defaultsOf(viewModel);
    ModernConfOption option(
      String key,
      String label,
      ModernConfInput input, {
      String category = 'Settings',
      String? initial,
    }) => ModernConfOption(
      name: key,
      category: category,
      label: label,
      useful: category == 'Settings',
      input: input,
      hint: input == ModernConfInput.text ? initial ?? label : label,
      options: input == ModernConfInput.select ? _logLevels : const [],
      value: config.getSetting(key) ?? (input == ModernConfInput.text ? null : initial),
      yes: 'true',
      no: 'false',
      onChanged: (value) => viewModel.updateSetting(key, value),
    );
    return [
      // The mainchain owns the network.
      ModernConfOption(
        name: 'network',
        category: 'Settings',
        label: 'Network',
        useful: true,
        input: ModernConfInput.fixed,
        value: GetIt.I.get<GenericSidechainConfProvider>().network,
      ),
      option('headless', 'Headless Mode', ModernConfInput.toggle),
      option('log-level', 'Log Level', ModernConfInput.select, initial: 'DEBUG'),
      if (defaults.hasSetting('log-level-file'))
        option('log-level-file', 'Log Level (File)', ModernConfInput.select, initial: 'WARN'),
      for (final MapEntry(:key, value: label) in _endpointLabels.entries)
        if (defaults.hasSetting(key))
          option(
            key,
            label,
            ModernConfInput.text,
            category: key.startsWith('mainchain-') ? 'Mainchain Connection' : 'Network Addresses',
            initial: defaults.getSetting(key),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => ModernConfEditor(
    title: '${viewModel.module.appName} Conf Configurator',
    editorHint: '',
    options: switch (viewModel.workingConfig) {
      final config? => _options(config),
      null => null,
    },
    loading: viewModel.isLoading,
    error: viewModel.errorMessage,
    onRetry: viewModel.loadConfig,
    original: viewModel.originalConfig == null ? null : viewModel.originalConfigText,
    working: viewModel.workingConfigText,
    changed: viewModel.hasUnsavedChanges,
    onEdit: viewModel.updateFromRawText,
    onReset: viewModel.resetChanges,
    onResetToDefault: viewModel.resetToDefault,
    onSave: viewModel.saveConfig,
    note: _confNote(viewModel.module.appName),
    cliPreview: _cliPreview(viewModel),
  );
}

class _SidechainConfEditorPageContent extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _SidechainConfEditorPageContent({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final appName = viewModel.module.appName;

    if (!SailStyleValues.phoneLayout(context)) {
      return SailPage(body: ConfEditorV2Body(viewModel: viewModel));
    }

    return SailPage(
      widgetTitle: SailText.secondary12('Back to Settings'),
      body: QtPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  SailText.primary24(
                    '$appName Conf Configurator',
                    bold: true,
                  ),
                  Expanded(child: Container()),
                  Row(
                    children: [
                      SailButton(
                        label: 'Reset to Default',
                        variant: ButtonVariant.secondary,
                        onPressed: () async {
                          viewModel.resetToDefault();
                        },
                      ),
                      const SailSpacing(SailStyleValues.padding12),
                      SailButton(
                        label: 'Reset',
                        variant: ButtonVariant.secondary,
                        disabled: !viewModel.hasUnsavedChanges,
                        onPressed: () async {
                          viewModel.resetChanges();
                        },
                      ),
                      const SailSpacing(SailStyleValues.padding12),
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
                      _confNote(appName),
                      color: theme.colors.info,
                    ),
                  ),
                ],
              ),
            ),

            const SailSpacing(SailStyleValues.padding12),

            SailSeparator(
              thickness: 1,
              color: theme.colors.divider,
            ),

            Expanded(
              child: _MainContent(viewModel: viewModel),
            ),

            _CliPreview(viewModel: viewModel),
          ],
        ),
      ),
    );
  }
}

/// The v2 configurator: a head card with Save and a "…", a note, two cards, and the CLI preview.
@visibleForTesting
class ConfEditorV2Body extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const ConfEditorV2Body({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final appName = viewModel.module.appName;

    return QtPage(
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailCard(
            child: Row(
              children: [
                SailIconBoxButton(
                  icon: SailSVGAsset.arrowLeft,
                  tooltip: 'Back to settings',
                  onPressed: () async => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: SailStyleValues.padding12),
                Expanded(child: SailText.primary15('$appName Conf Configurator', bold: true)),
                SailButton(
                  label: 'Save',
                  loading: viewModel.isLoading,
                  disabled: !viewModel.hasUnsavedChanges,
                  onPressed: () async => viewModel.saveConfig(),
                ),
                const SizedBox(width: SailStyleValues.padding08),
                SailRowMenuButton(
                  items: () => [
                    SailMenuItem(
                      onSelected: viewModel.hasUnsavedChanges ? viewModel.resetChanges : null,
                      child: SailText.primary13(
                        'Reset',
                        color: viewModel.hasUnsavedChanges ? null : theme.colors.textTertiary,
                      ),
                    ),
                    SailMenuItem(
                      onSelected: viewModel.resetToDefault,
                      child: SailText.primary13('Reset to Default'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(SailStyleValues.padding12),
            decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
            child: Row(
              children: [
                SailSVG.fromAsset(SailSVGAsset.iconInfo, color: theme.colors.textSecondary, width: 14, height: 14),
                const SailSpacing(SailStyleValues.padding08),
                Expanded(
                  child: SailText.secondary12(
                    _confNote(appName),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SailCard(
                    title: 'Configuration',
                    child: _ConfigBody(viewModel: viewModel),
                  ),
                ),
                const SizedBox(width: SailStyleValues.padding12),
                SizedBox(
                  width: 500,
                  child: SailCard(padding: false, child: _ConfiguratorPanel(viewModel: viewModel)),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(SailStyleValues.padding12),
            decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
            child: _CliPreviewText(viewModel: viewModel),
          ),
        ],
      ),
    );
  }
}

class _ConfigBody extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _ConfigBody({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (viewModel.isLoading && viewModel.workingConfig == null) {
      return const Center(child: LoadingIndicator());
    }
    final error = viewModel.errorMessage;
    if (error != null) {
      return Align(
        alignment: Alignment.topLeft,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(SailStyleValues.padding12),
          decoration: BoxDecoration(
            borderRadius: theme.chrome.radius,
            border: Border.all(color: theme.colors.error),
          ),
          child: SailColumn(
            spacing: SailStyleValues.padding08,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SailText.primary13('Error loading configuration', bold: true, color: theme.colors.error),
              SailText.secondary13(error),
              SailButton(
                label: 'Retry',
                variant: ButtonVariant.outline,
                onPressed: () async => viewModel.loadConfig(),
              ),
            ],
          ),
        ),
      );
    }
    return SailTextField(
      controller: TextEditingController(text: viewModel.workingConfigText),
      hintText: '',
      expands: true,
      monospace: true,
      onChanged: viewModel.updateFromRawText,
    );
  }
}

class _MainContent extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _MainContent({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    if (viewModel.isLoading && viewModel.workingConfig == null) {
      return const Center(
        child: LoadingIndicator(),
      );
    }

    if (viewModel.errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SailText.primary15(
              'Error loading configuration',
            ),
            const SailSpacing(SailStyleValues.padding08),
            SailText.secondary13(
              viewModel.errorMessage!,
            ),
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
        Expanded(
          flex: 1,
          child: _EditableConfigPanel(viewModel: viewModel),
        ),

        Container(
          width: 1,
          color: theme.colors.divider,
        ),

        SizedBox(
          width: 400,
          child: _ConfiguratorPanel(viewModel: viewModel),
        ),
      ],
    );
  }
}

class _EditableConfigPanel extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _EditableConfigPanel({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: SailText.primary15('Configuration', bold: true),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SailTextField(
              controller: TextEditingController(text: viewModel.workingConfigText),
              hintText: '',
              expands: true,
              monospace: true,
              onChanged: viewModel.updateFromRawText,
            ),
          ),
        ),
      ],
    );
  }
}

class _ConfiguratorPanel extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _ConfiguratorPanel({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final config = viewModel.workingConfig;
    if (config == null) {
      return const SizedBox.shrink();
    }
    final defaults = _defaultsOf(viewModel);
    final endpointKeys = defaults.settings.keys.where(_endpointLabels.containsKey).toList();
    final addressKeys = endpointKeys.where((key) => !key.startsWith('mainchain-')).toList();
    final mainchainKeys = endpointKeys.where((key) => key.startsWith('mainchain-')).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.primary15('Settings', bold: true),
          const SailSpacing(SailStyleValues.padding12),

          // The mainchain owns the network, so this row only reports it.
          _DerivedSetting(
            label: 'Network',
            value: GetIt.I.get<GenericSidechainConfProvider>().network,
          ),

          _ToggleSetting(
            label: 'Headless Mode',
            currentValue: config.getSetting('headless') == 'true',
            onChanged: (value) => viewModel.updateSetting('headless', value.toString()),
          ),

          _DropdownSetting(
            label: 'Log Level',
            currentValue: config.getSetting('log-level') ?? 'DEBUG',
            options: _logLevels,
            onChanged: (value) => viewModel.updateSetting('log-level', value),
          ),

          if (defaults.hasSetting('log-level-file'))
            _DropdownSetting(
              label: 'Log Level (File)',
              currentValue: config.getSetting('log-level-file') ?? 'WARN',
              options: _logLevels,
              onChanged: (value) => viewModel.updateSetting('log-level-file', value),
            ),

          const SailSpacing(SailStyleValues.padding20),
          SailText.primary13('Network Addresses', bold: true),
          const SailSpacing(SailStyleValues.padding08),

          for (final key in addressKeys)
            _TextSetting(
              label: _endpointLabels[key]!,
              currentValue: config.getSetting(key) ?? defaults.getSetting(key)!,
              onChanged: (value) => viewModel.updateSetting(key, value),
            ),

          const SailSpacing(SailStyleValues.padding20),
          SailText.primary13('Mainchain Connection', bold: true),
          const SailSpacing(SailStyleValues.padding08),

          for (final key in mainchainKeys)
            _TextSetting(
              label: _endpointLabels[key]!,
              currentValue: config.getSetting(key) ?? defaults.getSetting(key)!,
              onChanged: (value) => viewModel.updateSetting(key, value),
            ),
        ],
      ),
    );
  }
}

class _DropdownSetting extends StatelessWidget {
  final String label;
  final String currentValue;
  final List<String> options;
  final ValueChanged<String> onChanged;

  const _DropdownSetting({
    required this.label,
    required this.currentValue,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final dropdown = SailDropdownButton<String>(
      value: currentValue,
      items: options.map((opt) => SailDropdownItem<String>(value: opt, label: opt)).toList(),
      onChanged: (value) {
        if (value != null) {
          onChanged(value);
        }
      },
    );
    return _V2SettingRow(label: label, trailing: dropdown);
  }
}

class _ToggleSetting extends StatelessWidget {
  final String label;
  final bool currentValue;
  final ValueChanged<bool> onChanged;

  const _ToggleSetting({
    required this.label,
    required this.currentValue,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return _V2SettingRow(
      label: label,
      trailing: SailSwitch(value: currentValue, onChanged: onChanged),
    );
  }
}

class _TextSetting extends StatelessWidget {
  final String label;
  final String currentValue;
  final ValueChanged<String> onChanged;

  const _TextSetting({
    required this.label,
    required this.currentValue,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.secondary12(label),
          const SailSpacing(SailStyleValues.padding04),
          _TextSettingField(
            initialValue: currentValue,
            hintText: label,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _CliPreview extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _CliPreview({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colors.backgroundSecondary,
        border: Border(
          top: BorderSide(color: theme.colors.divider),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.secondary12('CLI Preview:', bold: true),
          const SailSpacing(SailStyleValues.padding08),
          Expanded(
            child: SailSelectableText(
              _cliPreview(viewModel),
              monospace: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// The CLI preview as a label over the command line.
class _CliPreviewText extends StatelessWidget {
  final SidechainConfEditorViewModel viewModel;

  const _CliPreviewText({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding04,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.secondary12('CLI Preview:', bold: true),
        SailSelectableText(
          _cliPreview(viewModel),
          monospace: true,
        ),
      ],
    );
  }
}

class _TextSettingField extends StatefulWidget {
  final String initialValue;
  final String hintText;
  final ValueChanged<String> onChanged;

  const _TextSettingField({
    required this.initialValue,
    required this.hintText,
    required this.onChanged,
  });

  @override
  State<_TextSettingField> createState() => _TextSettingFieldState();
}

class _TextSettingFieldState extends State<_TextSettingField> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    _controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant _TextSettingField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      _controller.removeListener(_onTextChanged);
      _controller.text = widget.initialValue;
      _controller.addListener(_onTextChanged);
    }
  }

  void _onTextChanged() {
    widget.onChanged(_controller.text);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SailTextField(
      controller: _controller,
      hintText: widget.hintText,
    );
  }
}

class _DerivedSetting extends StatelessWidget {
  final String label;
  final String value;

  const _DerivedSetting({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return _V2SettingRow(label: label, trailing: SailText.secondary13(value));
  }
}

/// A v2 setting: the label at the left, its control at the right, a hairline under it.
class _V2SettingRow extends StatelessWidget {
  final String label;
  final Widget trailing;

  const _V2SettingRow({required this.label, required this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.colors.divider)),
      ),
      child: Row(
        children: [
          Expanded(child: SailText.primary13(label)),
          trailing,
        ],
      ),
    );
  }
}
