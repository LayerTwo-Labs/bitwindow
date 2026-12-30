import 'dart:async';

import 'package:bitwindow/pages/settings/network_swap_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';

class SettingsNetwork extends StatefulWidget {
  const SettingsNetwork({super.key});

  @override
  State<SettingsNetwork> createState() => _SettingsNetworkState();
}

class _SettingsNetworkState extends State<SettingsNetwork> {
  final _settingsProvider = GetIt.I.get<SettingsProvider>();
  BitcoinConfProvider get _confProvider => GetIt.I.get<BitcoinConfProvider>();
  CoreVariantProvider get _variantProvider => GetIt.I.get<CoreVariantProvider>();
  ElectrumServerProvider get _electrumProvider => GetIt.I.get<ElectrumServerProvider>();
  TorConfigProvider get _torProvider => GetIt.I.get<TorConfigProvider>();
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();
  BinaryProvider get _binaryProvider => GetIt.I.get<BinaryProvider>();
  Logger get _log => GetIt.I.get<Logger>();
  bool _isSelectingDataDir = false;
  bool _isPickingSnapshot = false;
  final _electrumServerController = TextEditingController();

  /// The server that the field got from the backend. A different text is an edit of the user.
  String _shownServer = '';
  final _torProxyController = TextEditingController();
  final _snapshotController = TextEditingController();
  GetSnapshotStatusResponse? _snapshotStatus;
  String? _dataDirError;
  String? _snapshotError;
  String? _variantError;
  String? _electrumError;
  String? _torError;

  bool get _isElectrumWallet => _walletReader.activeWallet?.isElectrum ?? false;

  @override
  void initState() {
    super.initState();
    _settingsProvider.addListener(setstate);
    _confProvider.addListener(setstate);
    _variantProvider.addListener(setstate);
    _electrumProvider.addListener(_onElectrumChanged);
    _torProvider.addListener(_onTorChanged);
    _walletReader.addListener(setstate);
    // Pick up live edits to chains_config.json since the last refresh.
    _variantProvider.refresh();
    if (_isElectrumWallet) {
      _electrumProvider.refresh();
      _torProvider.refresh();
    }
    _loadSnapshotStatus();
  }

  /// Reads the server and the snapshot of a new network into the fields.
  Future<void> _readNetwork() async {
    _electrumError = null;
    _snapshotError = null;
    if (_isElectrumWallet) {
      final edited = _electrumServerController.text != _shownServer;
      await _electrumProvider.refresh();
      if (!mounted) {
        return;
      }
      if (_electrumProvider.lastError case final error?) {
        setState(() => _electrumError = 'Could not read the server of this network: $error');
      } else if (!edited) {
        _showServer();
      }
    }
    if (_snapshotController.text == _snapshotStatus?.availableUrl) {
      _snapshotController.clear();
    }
    await _loadSnapshotStatus();
  }

  Future<void> _loadSnapshotStatus() async {
    try {
      final status = await _binaryProvider.getSnapshotStatus();
      if (!mounted) {
        return;
      }
      setState(() {
        _snapshotStatus = status;
        // Pre-fill with the snapshot published for this network, unless the
        // user has already typed one.
        if (_snapshotController.text.isEmpty && status.availableUrl.isNotEmpty) {
          _snapshotController.text = status.availableUrl;
        }
      });
    } catch (e) {
      _log.w('could not load snapshot status: $e');
    }
  }

  String? _snapshotStatusText() {
    final status = _snapshotStatus;
    if (status == null) {
      return null;
    }
    if (status.hasActiveSnapshot) {
      if (status.activeValidated) {
        return 'Snapshot loaded and fully validated (block ${formatWithThousandSpacers(status.activeHeight)}).';
      }
      final pct = (status.activeVerificationProgress * 100).toStringAsFixed(1);
      return 'Snapshot active at block ${formatWithThousandSpacers(status.activeHeight)}, validating history in the background ($pct%).';
    }
    if (status.availableUrl.isNotEmpty) {
      return 'Published snapshot for this network: block ${formatWithThousandSpacers(status.availableHeight)}.';
    }
    return 'No snapshot is published for this network.';
  }

  @override
  void dispose() {
    _settingsProvider.removeListener(setstate);
    _confProvider.removeListener(setstate);
    _variantProvider.removeListener(setstate);
    _electrumProvider.removeListener(_onElectrumChanged);
    _torProvider.removeListener(_onTorChanged);
    _walletReader.removeListener(setstate);
    _electrumServerController.dispose();
    _torProxyController.dispose();
    _snapshotController.dispose();
    super.dispose();
  }

  void _onElectrumChanged() {
    // Keep the field in sync with the backend's current endpoint unless the
    // user is mid-edit (controller already holds the live value).
    final current = _electrumProvider.url;
    if (current.isNotEmpty && _electrumServerController.text.isEmpty) {
      _showServer();
    }
    setstate();
  }

  void _showServer() => _electrumServerController.text = _shownServer = _electrumProvider.url;

  Future<void> _applyElectrumServer() async {
    setState(() => _electrumError = null);
    final tip = await _electrumProvider.setServer(_electrumServerController.text.trim());
    if (!mounted) {
      return;
    }
    final err = _electrumProvider.lastError;
    if (err != null) {
      setState(() => _electrumError = 'Could not switch server (kept previous): $err');
      return;
    }
    _shownServer = _electrumServerController.text;
    showSailToast(
      context,
      'Connected to ${_electrumProvider.url} (tip height $tip)',
      variant: SailToastVariant.success,
    );
  }

  Future<void> _resetElectrumServer() async {
    setState(() => _electrumError = null);
    final tip = await _electrumProvider.setServer('');
    if (!mounted) {
      return;
    }
    final err = _electrumProvider.lastError;
    if (err != null) {
      setState(() => _electrumError = 'Could not reset server (kept previous): $err');
      return;
    }
    _showServer();
    showSailToast(
      context,
      'Reset to default server (tip height $tip)',
      variant: SailToastVariant.success,
    );
  }

  void _onTorChanged() {
    if (_torProxyController.text.isEmpty) {
      _torProxyController.text = _torProvider.proxy.isNotEmpty ? _torProvider.proxy : _torProvider.defaultProxy;
    }
    setstate();
  }

  Future<void> _applyTorConfig(bool enabled) async {
    final proxy = _torProxyController.text.trim();
    setState(() => _torError = null);
    final tip = await _torProvider.apply(enabled, proxy);
    if (!mounted) {
      return;
    }
    final err = _torProvider.lastError;
    if (err != null) {
      setState(() => _torError = 'Could not apply Tor config (kept previous): $err');
      return;
    }
    showSailToast(
      context,
      enabled ? 'Routing through ${_torProvider.proxy} (tip height $tip)' : 'Tor routing disabled (tip height $tip)',
      variant: SailToastVariant.success,
    );
  }

  void setstate() {
    setState(() {});
  }

  Widget _withError(Widget child, String? error) {
    if (error == null) {
      return child;
    }
    return SailColumn(
      spacing: SailStyleValues.padding08,
      mainAxisSize: MainAxisSize.min,
      children: [child, SailInlineError(error)],
    );
  }

  Future<void> _handleNetworkChange(NetworkOption? option) async {
    if (option == null) {
      return;
    }

    if (_confProvider.hasPrivateBitcoinConf) {
      if (mounted) {
        showSailToast(
          context,
          'Network is controlled by your bitcoin.conf file. To change network in bitwindow, delete your own bitcoin.conf file and restart.',
          variant: SailToastVariant.info,
        );
      }
      return;
    }

    final before = _confProvider.network;
    await swapNetworkWithDatadirPrompt(
      context,
      _confProvider,
      _confProvider.networkFromOption(option),
      networkId: option.id,
    );
    if (mounted && _confProvider.network != before) {
      await _readNetwork();
    }
  }

  Future<void> _selectDataDirectory() async {
    setState(() {
      _isSelectingDataDir = true;
      _dataDirError = null;
    });

    try {
      final result = await pickDirectoryPath(initialDirectory: _confProvider.detectedDataDir);
      if (result != null) {
        // Backend validates writability via the RPC.
        await _confProvider.updateDataDir(result, forNetwork: _confProvider.network);
        if (!mounted) {
          return;
        }
        await Navigator.of(context).push<bool>(
          sailRoute(
            builder: (_) => const L1RestartPage(
              reason: 'Bitcoin Core needs to restart for the new data directory to take effect. The new chain data will be written to the path you just chose.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _dataDirError = 'Error selecting directory: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSelectingDataDir = false;
        });
      }
    }
  }

  Future<void> _clearDataDir() async {
    await _confProvider.updateDataDir(null, forNetwork: _confProvider.network);
  }

  Future<void> _pickSnapshotFile() async {
    setState(() {
      _isPickingSnapshot = true;
      _snapshotError = null;
    });
    try {
      final result = await FilePicker.pickFile(dialogTitle: 'Choose a UTXO Snapshot');
      final path = result?.path;
      if (path != null) {
        _snapshotController.text = path;
      }
    } catch (e) {
      if (mounted) {
        setState(() => _snapshotError = 'Could not open the file picker: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingSnapshot = false);
      }
    }
  }

  Future<void> _applySnapshot() async {
    final source = _snapshotController.text.trim();
    if (source.isEmpty) {
      setState(() => _snapshotError = 'Enter a snapshot URL or choose a file first');
      return;
    }
    setState(() => _snapshotError = null);
    // A bare URL is downloaded; anything else is treated as a local file.
    final isURL = source.startsWith('http://') || source.startsWith('https://');

    final applied = await Navigator.of(context).push<bool>(
      sailRoute(
        builder: (_) => UTXOSnapshotPage(url: isURL ? source : '', filePath: isURL ? '' : source),
      ),
    );
    if (applied == true) {
      _snapshotController.clear();
    }
  }

  Future<void> _handleVariantChange(String? id) async {
    if (id == null || id == _variantProvider.activeId) {
      return;
    }

    const title = 'Switch Bitcoin Core Variant?';
    const text = 'Bitcoin Core will be stopped, the new build downloaded if needed, and then restarted.';
    const action = 'Switch';
    final confirmed = context.sailTheme.isClassic
        ? await showThemedDialog<bool>(
            context: context,
            builder: (ctx) => SailDialog(
              title: title,
              withCloseButton: true,
              action: SailDialogAction(label: action, onPressed: () async => Navigator.of(ctx).pop(true)),
              child: SailText.secondary13(text),
            ),
          )
        : await confirmInPanel(context, title: title, text: text, action: action);
    if (confirmed != true) {
      return;
    }

    setState(() => _variantError = null);
    await _variantProvider.setVariant(id);
    if (!mounted) {
      return;
    }
    final err = _variantProvider.lastError;
    if (err != null) {
      setState(() => _variantError = 'Failed to switch Core variant: $err');
    }
  }

  @override
  Widget build(BuildContext context) {
    final showDataDir =
        _confProvider.network == BitcoinNetwork.BITCOIN_NETWORK_MAINNET ||
        _confProvider.network == BitcoinNetwork.BITCOIN_NETWORK_ECASH ||
        _confProvider.detectedDataDir != null;
    final canEditDataDir = !_confProvider.hasPrivateBitcoinConf;
    final classic = context.sailTheme.isClassic;
    const dataDirLabel = 'Data Directory';
    final dataDirPath = _confProvider.detectedDataDir ?? 'Default Directory';
    final dataDirText = canEditDataDir
        ? 'Where Bitcoin Core writes chain data ($mainnetDiskSpace on mainnet)'
        : 'Your own bitcoin.conf file controls the data directory';

    return SailSettingsBody(
      children: [
        SailSettingsGroup(
          title: 'Bitcoin Network',
          children: [
            SailSettingsSelect<String>(
              label: 'Network',
              description: _confProvider.hasPrivateBitcoinConf
                  ? 'Your own bitcoin.conf file controls the network'
                  : 'The network this node connects to',
              value: _confProvider.currentNetworkOptionId,
              enabled: !_confProvider.hasPrivateBitcoinConf,
              options: {for (final option in _confProvider.networkOptions) option.id: option.displayName},
              dot: (id) => _confProvider.networkFromOption(_confProvider.optionById(id)!).toColor(),
              onChanged: (id) => _handleNetworkChange(_confProvider.optionById(id)),
            ),
            if (showDataDir && !classic)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: ModernPathField(
                  label: dataDirLabel,
                  path: dataDirPath,
                  detail: dataDirText,
                  error: _dataDirError,
                  onBrowse: canEditDataDir ? _selectDataDirectory : null,
                  onClear: _confProvider.detectedDataDir == null ? null : _clearDataDir,
                ),
              )
            else if (showDataDir)
              SailSettingsRow(
                label: dataDirLabel,
                description: dataDirText,
                child: _withError(
                  Row(
                    children: [
                      Expanded(child: DataDirField(path: dataDirPath)),
                      if (canEditDataDir) ...[
                        const SizedBox(width: 8),
                        SailButton(
                          label: 'Browse',
                          variant: ButtonVariant.secondary,
                          loading: _isSelectingDataDir,
                          onPressed: () async => await _selectDataDirectory(),
                        ),
                        if (_confProvider.detectedDataDir != null) ...[
                          const SizedBox(width: 8),
                          SailRowMenuButton(
                            size: 36,
                            items: () => [
                              SailMenuItem(
                                onSelected: () => unawaited(_clearDataDir()),
                                child: SailText.primary13('Clear'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                  _dataDirError,
                ),
              ),
            SailSettingsLink(
              label: 'bitcoin.conf',
              description: 'Edit the Bitcoin Core configuration file',
              action: 'Edit',
              onTap: () async => GetIt.I.get<AppRouter>().push(BitcoinConfEditorRoute()),
            ),
          ],
        ),
        SailSettingsGroup(
          title: 'Bitcoin Core',
          children: [
            if (_variantProvider.isVisible)
              SailSettingsSelect<String>(
                label: 'Build',
                description: 'Which Bitcoin Core build the orchestrator runs',
                value: _variantProvider.activeId,
                enabled: !_variantProvider.busy,
                options: {
                  for (final variant in _variantProvider.variants)
                    variant.id: variant.installed ? variant.displayName : '${variant.displayName} (will download)',
                },
                error: _variantError,
                onChanged: _handleVariantChange,
              ),
            SailSettingsField(
              label: 'UTXO Snapshot',
              description: _snapshotStatusText() ?? 'Load an assumeutxo snapshot to skip the historical download',
              controller: _snapshotController,
              hint: 'https://example.com/utxo-957600.dat',
              error: _snapshotError,
              onChanged: (_) => setState(() => _snapshotError = null),
              actions: [
                SailSettingsAction(
                  'Choose File',
                  variant: ButtonVariant.secondary,
                  loading: _isPickingSnapshot,
                  onPressed: _pickSnapshotFile,
                ),
                SailSettingsAction('Load', onPressed: _applySnapshot),
              ],
            ),
          ],
        ),
        if (_isElectrumWallet)
          SailSettingsGroup(
            title: 'Connection',
            children: [
              SailSettingsField(
                label: 'Esplora Server',
                description: _electrumProvider.isOverride
                    ? 'Custom server. Reset to return to the network default.'
                    : 'The endpoint this wallet reads from and broadcasts to',
                controller: _electrumServerController,
                hint: _electrumProvider.defaultUrl.isEmpty ? 'https://...' : _electrumProvider.defaultUrl,
                enabled: !_electrumProvider.busy,
                error: _electrumError,
                onChanged: (_) => setState(() => _electrumError = null),
                onSubmitted: (_) async => _applyElectrumServer(),
                actions: [
                  SailSettingsAction('Apply', loading: _electrumProvider.busy, onPressed: _applyElectrumServer),
                  if (_electrumProvider.isOverride)
                    SailSettingsAction('Reset', variant: ButtonVariant.ghost, onPressed: _resetElectrumServer),
                ],
              ),
              SailSettingsField(
                label: 'Tor Routing',
                description: 'Hides your IP from the Esplora server and reaches .onion endpoints',
                toggle: (value: _torProvider.enabled, onChanged: _applyTorConfig),
                controller: _torProxyController,
                hint: _torProvider.defaultProxy.isEmpty ? '127.0.0.1:9050' : _torProvider.defaultProxy,
                enabled: !_torProvider.busy,
                error: _torError,
                onChanged: (_) => setState(() => _torError = null),
                onSubmitted: (_) async => _applyTorConfig(true),
                actions: [
                  SailSettingsAction('Apply', loading: _torProvider.busy, onPressed: () => _applyTorConfig(true)),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

/// Pushes the full-page network swap flow. The backend reports what the user
/// must resolve first; only a resolved change reaches [NetworkSwapPage].
Future<void> swapNetworkWithDatadirPrompt(
  BuildContext context,
  BitcoinConfProvider provider,
  BitcoinNetwork network, {
  String networkId = '',
}) async {
  if (provider.network == network) {
    return;
  }

  final plan = await provider.prepareNetworkChange(targetNetwork: network, networkId: networkId);
  if (plan.noOp) {
    return;
  }

  if (!context.mounted) {
    return;
  }
  final dataDir = await provider.resolveNetworkChangePlan(context, plan, network);
  if (dataDir == null) {
    return;
  }

  if (!context.mounted) {
    return;
  }
  await Navigator.of(context).push<bool>(
    sailRoute(
      builder: (_) => NetworkSwapPage(
        fromNetwork: provider.network,
        toNetwork: network,
        dataDir: dataDir,
        networkId: networkId,
      ),
    ),
  );
}
