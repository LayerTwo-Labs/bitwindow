import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

/// Reset section shared by the sidechain apps; [binary] is the app's chain binary.
class SettingsReset extends StatefulWidget {
  final Binary binary;
  final String appName;

  const SettingsReset({super.key, required this.binary, required this.appName});

  @override
  State<SettingsReset> createState() => _SettingsResetState();
}

class _SettingsResetState extends State<SettingsReset> {
  Logger get log => GetIt.I.get<Logger>();
  Directory get appDir => GetIt.I.get<BinaryProvider>().appDir;

  bool _deleteBlockchainData = false;
  bool _deleteLogs = false;
  bool _deleteSettings = false;
  bool _deleteWalletFiles = false;
  bool _obliterateEverything = false;

  bool get _hasSelection =>
      _deleteBlockchainData || _deleteLogs || _deleteSettings || _deleteWalletFiles || _obliterateEverything;

  void _updateObliterate() {
    _obliterateEverything = _deleteBlockchainData && _deleteLogs && _deleteSettings && _deleteWalletFiles;
  }

  @override
  Widget build(BuildContext context) {
    final body = SailSettingsBody(
      bottomPadding: 80,
      children: [
        SailSettingsGroup(
          title: 'What to Delete',
          description: 'Pick the data to remove, then reset.',
          children: [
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
              label: '${widget.appName} Settings',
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
          ],
        ),
        SailSettingsGroup(
          children: [
            SailSettingsCheck(
              value: _obliterateEverything,
              onChanged: (v) => setState(() {
                _obliterateEverything = v;
                _deleteBlockchainData = v;
                _deleteLogs = v;
                _deleteSettings = v;
                _deleteWalletFiles = v;
              }),
              label: 'Obliterate Everything',
              description: 'Deletes all ${widget.appName} data',
              destructive: true,
            ),
          ],
        ),
      ],
    );
    const action = 'Reset Selected';
    if (!context.sailTheme.isClassic) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SailStyleValues.padding16,
        children: [
          body,
          ModernButton(action, destructive: true, onPressed: _hasSelection ? () => _executeReset(context) : null),
        ],
      );
    }
    return Stack(
      children: [
        body,
        BottomActionBar(
          maxWidth: double.infinity,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            SailButton(
              label: action,
              variant: ButtonVariant.destructive,
              skipLoading: true,
              disabled: !_hasSelection,
              onPressed: () async {
                await _executeReset(context);
              },
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _executeReset(BuildContext context) async {
    final binaryProvider = GetIt.I.get<BinaryProvider>();

    // The orchestrator gathers the concrete paths and performs the delete;
    // wallet files are moved to wallet_backups/ server-side, never removed.
    final deletions = <DeletionType>[
      if (_deleteBlockchainData) DeletionType.DELETION_TYPE_DATA,
      if (_deleteSettings) DeletionType.DELETION_TYPE_SETTINGS,
      if (_deleteWalletFiles) DeletionType.DELETION_TYPE_WALLET,
      if (_deleteLogs) DeletionType.DELETION_TYPE_LOGS,
    ];

    await Navigator.of(context).push<bool>(
      sailRoute(
        builder: (_) => ResetConfirmationPage(
          request: [SingleDeletion(binary: widget.binary.type, deletions: deletions)],
          appDir: appDir,
          binaryProvider: binaryProvider,
          log: log,
        ),
      ),
    );
  }
}
