import 'dart:io';

import 'package:bitwindow/main.dart' show reconcileNodeMode;
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

class SettingsReset extends StatefulWidget {
  const SettingsReset({super.key});

  @override
  State<SettingsReset> createState() => _SettingsResetState();
}

class _SettingsResetState extends State<SettingsReset> {
  Logger get log => GetIt.I.get<Logger>();
  Directory get appDir => GetIt.I.get<BinaryProvider>().appDir;

  bool _deleteNodeSoftware = false;
  bool _deleteBlockchainData = false;
  bool _deleteLogs = false;
  bool _deleteWalletFiles = false;
  bool _deleteSettings = false;
  bool _alsoResetSidechains = false;
  bool _obliterateEverything = false;

  bool get _hasSelection =>
      _deleteNodeSoftware ||
      _deleteBlockchainData ||
      _deleteLogs ||
      _deleteWalletFiles ||
      _deleteSettings ||
      _obliterateEverything;

  void _updateObliterate() {
    _obliterateEverything =
        _deleteNodeSoftware &&
        _deleteBlockchainData &&
        _deleteLogs &&
        _deleteWalletFiles &&
        _deleteSettings &&
        _alsoResetSidechains;
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final body = SailSettingsBody(
      children: [
        SailSettingsGroup(
          title: 'What to Delete',
          description: 'Pick the data to remove, then reset.',
          children: [
            SailSettingsCheck(
              value: _deleteNodeSoftware,
              onChanged: (v) => setState(() {
                _deleteNodeSoftware = v;
                _updateObliterate();
              }),
              label: 'Node Software',
              description: 'Deletes all binaries, so they download again',
            ),
            SailSettingsCheck(
              value: _deleteBlockchainData,
              onChanged: (v) => setState(() {
                _deleteBlockchainData = v;
                _updateObliterate();
              }),
              label: 'Blockchain Data',
              description: 'Syncs the blockchain again from scratch',
            ),
            SailSettingsCheck(
              value: _deleteLogs,
              onChanged: (v) => setState(() {
                _deleteLogs = v;
                _updateObliterate();
              }),
              label: 'Log Files',
              description: 'Removes all debug and server logs',
            ),
            SailSettingsCheck(
              value: _deleteSettings,
              onChanged: (v) => setState(() {
                _deleteSettings = v;
                _updateObliterate();
              }),
              label: 'BitWindow Settings',
              description: 'Sets all configuration back to the defaults',
            ),
            SailSettingsCheck(
              value: _deleteWalletFiles,
              onChanged: (v) => setState(() {
                _deleteWalletFiles = v;
                _updateObliterate();
              }),
              label: 'Wallet Files',
              description: 'Back up your seed phrase first',
              destructive: true,
            ),
            SailSettingsCheck(
              value: _alsoResetSidechains,
              onChanged: (v) => setState(() {
                _alsoResetSidechains = v;
                _updateObliterate();
              }),
              label: 'Apply to Sidechains Too',
              description: 'Deletes the same data for every sidechain',
            ),
          ],
        ),
        SailSettingsGroup(
          children: [
            SailSettingsCheck(
              value: _obliterateEverything,
              onChanged: (v) => setState(() {
                _obliterateEverything = v;
                _deleteNodeSoftware = v;
                _deleteBlockchainData = v;
                _deleteLogs = v;
                _deleteWalletFiles = v;
                _deleteSettings = v;
                _alsoResetSidechains = v;
              }),
              label: 'Obliterate Everything',
              description: 'Selects every option above, sidechains included',
              destructive: true,
            ),
          ],
        ),
      ],
    );
    if (!theme.isClassic) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SailStyleValues.padding16,
        children: [
          body,
          ModernButton(
            'Reset Selected',
            destructive: true,
            onPressed: _hasSelection ? () => _executeReset(context) : null,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: body),
        SailSeparator(thickness: 1, color: theme.colors.divider),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding08),
          child: SailButton(
            label: 'Reset Selected',
            variant: ButtonVariant.destructive,
            skipLoading: true,
            disabled: !_hasSelection,
            onPressed: () async {
              await _executeReset(context);
            },
          ),
        ),
      ],
    );
  }

  Future<void> _executeReset(BuildContext context) async {
    final binaryProvider = GetIt.I.get<BinaryProvider>();

    final binariesToReset = [
      ...coreBinaries,
      if (_alsoResetSidechains) ...sidechainBinaries,
    ];

    // One deletion spec per binary. Bitcoin Core's wallet is never wiped; every
    // other binary's wallet is moved to wallet_backups/ server-side. The
    // orchestrator gathers the paths and performs the delete.
    final request = [
      for (final binary in binariesToReset)
        SingleDeletion(
          binary: binary.type,
          deletions: <DeletionType>[
            if (_deleteNodeSoftware) DeletionType.DELETION_TYPE_SOFTWARE,
            if (_deleteBlockchainData) DeletionType.DELETION_TYPE_DATA,
            if (_deleteSettings) DeletionType.DELETION_TYPE_SETTINGS,
            if (_deleteLogs) DeletionType.DELETION_TYPE_LOGS,
            if (_deleteWalletFiles && binary.type != BinaryType.BINARY_TYPE_BITCOIND) DeletionType.DELETION_TYPE_WALLET,
          ],
        ),
    ];

    // Confirmation page gathers the concrete file list and performs deletion.
    final confirmed = await Navigator.of(context).push<bool>(
      sailRoute(
        builder: (_) => ResetConfirmationPage(
          request: request,
          appDir: appDir,
          binaryProvider: binaryProvider,
          log: log,
        ),
      ),
    );

    if (!context.mounted) {
      return;
    }

    if (confirmed == true) {
      // The orchestrator already cleared its own state server-side and moved
      // the wallet files to wallet_backups/.
      if (_deleteWalletFiles || _obliterateEverything) {
        GetIt.I.get<WalletReaderProvider>().clearState();
      }
      // A settings reset deletes the recorded node mode, so the app and the
      // backend must agree on it again.
      if (_deleteSettings || _obliterateEverything) {
        await reconcileNodeMode(orchestrator: GetIt.I.get<OrchestratorRPC>(), log: log);
        if (!mounted) {
          return;
        }
      }

      // Reset the checkbox selection so the form returns to its default state.
      setState(() {
        _deleteNodeSoftware = false;
        _deleteBlockchainData = false;
        _deleteLogs = false;
        _deleteWalletFiles = false;
        _deleteSettings = false;
        _alsoResetSidechains = false;
        _obliterateEverything = false;
      });
    }
  }
}
