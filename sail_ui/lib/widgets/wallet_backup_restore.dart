import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as path;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/utils/share_file.dart';
import 'package:sail_ui/sail_ui.dart';

/// Create a wallet backup zip file via backend RPC.
/// The backend reads wallet.json from disk and exports multisig/transaction
/// data from the DB, then returns a ZIP archive.
Future<String> createWalletBackup({
  required String destinationPath,
  required Logger log,
  required WalletWriterProvider walletProvider,
}) async {
  final walletApi = GetIt.I.get<BitwindowRPC>().wallet;
  final response = await walletApi.createBackup();
  final outputFile = File(destinationPath);
  await outputFile.writeAsBytes(response.backupData);
  log.i('Backup created successfully via RPC: $destinationPath');
  return destinationPath;
}

/// What [restoreWalletBackupFile] did.
enum BackupFileRestore { cancelled, added, replaced }

/// Restores a backup file (.zip/.json). With a wallet in this install, the
/// backend adds the wallets of the backup and keeps each wallet that is here.
/// [askPassword] gets the password of an encrypted backup, with the error of
/// the last try; a null answer stops the restore. A wrong password asks again.
/// With no wallet, the backend writes the wallets of the backup.
/// [onValidated] runs after the checks, before the backend changes a wallet.
Future<BackupFileRestore> restoreWalletBackupFile(
  File backupFile, {
  Future<String?> Function(String filename, String? error)? askPassword,
  void Function()? onValidated,
}) async {
  final walletApi = GetIt.I.get<BitwindowRPC>().wallet;
  final bytes = await backupFile.readAsBytes();
  final filename = backupFile.uri.pathSegments.last;

  final validation = await walletApi.validateBackup(bytes, filename);
  if (!validation.valid) {
    throw Exception(validation.errorMessage.isNotEmpty ? validation.errorMessage : 'Invalid backup file');
  }

  final reader = GetIt.I.get<WalletReaderProvider>();
  if (reader.hasNoWallet) {
    onValidated?.call();
    await walletApi.restoreBackup(bytes, filename);
    return BackupFileRestore.replaced;
  }

  String? passwordError;
  var validated = false;
  while (true) {
    var password = '';
    if (validation.encrypted) {
      final answer = await askPassword?.call(filename, passwordError);
      if (answer == null) {
        return BackupFileRestore.cancelled;
      }
      password = answer;
    }
    if (!validated) {
      validated = true;
      onValidated?.call();
    }
    try {
      await walletApi.restoreBackup(bytes, filename, password: password);
      break;
    } catch (e) {
      if (!validation.encrypted || !isWrongPassword(e)) {
        rethrow;
      }
      passwordError = wrongBackupPassword;
    }
  }
  await reader.init();
  return BackupFileRestore.added;
}

/// Shows under the password field after the backend refused the password of a backup.
const wrongBackupPassword = 'Incorrect password. Please try again.';

/// Writes a backup from [fetch] as [fileName] into a cleared [dir], then hands the file to [share].
/// A phone app cannot write to a folder that the user picks, so the share sheet saves it.
Future<String> shareWalletBackup({
  required Future<List<int>> Function() fetch,
  required Future<void> Function(String path) share,
  required Directory dir,
  required String fileName,
}) async {
  if (await dir.exists()) {
    await dir.delete(recursive: true);
  }
  await dir.create(recursive: true);
  final file = File(path.join(dir.path, fileName));
  await file.writeAsBytes(await fetch());
  await share(file.path);
  return file.path;
}

@visibleForTesting
Future<void> Function(String path) backupSharer = shareFile;

/// Check if current wallet exists
Future<bool> hasCurrentWallet(WalletWriterProvider walletProvider) async {
  final walletJsonFile = File(
    path.join(walletProvider.bitwindowAppDir.path, 'wallet.json'),
  );
  return await walletJsonFile.exists();
}

/// Title widget matching CreateWalletPage style
class _PageTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _PageTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 30),
        SailText.primary40(title, bold: true, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        SailText.primary15(subtitle, textAlign: TextAlign.center),
        const SizedBox(height: 30),
      ],
    );
  }
}

/// Page for backing up wallet - matches CreateWalletPage style
@RoutePage()
class BackupWalletPage extends StatefulWidget {
  final String appName;

  const BackupWalletPage({
    super.key,
    @PathParam('appName') this.appName = 'wallet',
  });

  @override
  State<BackupWalletPage> createState() => _BackupWalletPageState();
}

class _BackupWalletPageState extends State<BackupWalletPage> {
  Logger get log => GetIt.I.get<Logger>();
  WalletWriterProvider get walletProvider => GetIt.I.get<WalletWriterProvider>();

  String? _selectedPath;
  bool _isCreatingBackup = false;
  String? _error;
  bool _success = false;

  String _backupFileName() {
    final timestamp = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
    return '${widget.appName.toLowerCase()}-backup-$timestamp.zip';
  }

  Future<void> _shareBackup() async {
    setState(() {
      _isCreatingBackup = true;
      _error = null;
    });
    try {
      await shareWalletBackup(
        fetch: () async => (await GetIt.I.get<BitwindowRPC>().wallet.createBackup()).backupData,
        share: backupSharer,
        dir: Directory(path.join(Directory.systemTemp.path, 'wallet-backup')),
        fileName: _backupFileName(),
      );
    } catch (e) {
      log.e('Backup failed: $e');
      if (mounted) {
        setState(() => _error = 'Backup failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCreatingBackup = false);
      }
    }
  }

  Future<void> _selectSaveLocation() async {
    try {
      final defaultFileName = _backupFileName();

      final result = await pickDirectoryPath(dialogTitle: 'Save Wallet Backup');

      if (result != null) {
        setState(() {
          _selectedPath = path.join(result, defaultFileName);
          _error = null;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Failed to open file picker: $e';
      });
    }
  }

  Future<void> _createBackup() async {
    if (_selectedPath == null) {
      setState(() {
        _error = 'Please select a save location first';
      });
      return;
    }

    setState(() {
      _isCreatingBackup = true;
      _error = null;
    });

    try {
      await createWalletBackup(
        destinationPath: _selectedPath!,
        log: log,
        walletProvider: walletProvider,
      );

      if (mounted) {
        setState(() {
          _success = true;
          _isCreatingBackup = false;
        });
      }
    } catch (e) {
      log.e('Backup failed: $e');
      if (mounted) {
        setState(() {
          _error = 'Backup failed: $e';
          _isCreatingBackup = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    if (_success) {
      return _BackupSuccessScreen(selectedPath: _selectedPath);
    }

    final phone = SailStyleValues.phoneLayout(context);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // What's included
        Container(
          padding: phone ? EdgeInsets.zero : const EdgeInsets.all(16),
          decoration: phone
              ? null
              : BoxDecoration(
                  color: theme.colors.backgroundSecondary,
                  borderRadius: BorderRadius.circular(8),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary13(
                'What will be backed up:',
                bold: true,
              ),
              const SizedBox(height: 12),
              const BulletPoint(
                'Master wallet and all derived keys',
              ),
              const BulletPoint('All sidechain wallet seeds'),
              const BulletPoint(
                'Multisig group configurations',
              ),
              const BulletPoint(
                'Transaction history and notes',
              ),
            ],
          ),
        ),
        if (!phone) ...[
          const SizedBox(height: 24),

          // File selection
          SailText.primary13('Save location:', bold: true),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _isCreatingBackup ? null : _selectSaveLocation,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border.all(
                  color: _selectedPath != null ? theme.colors.primary : theme.colors.border,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SailText.secondary13(
                      _selectedPath ?? 'Click to choose save location...',
                    ),
                  ),
                  SailSVG.fromAsset(
                    SailSVGAsset.folderOpen,
                    width: 20,
                    height: 20,
                    color: theme.colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ],

        if (_error != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colors.error.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: SailText.primary13(
              _error!,
              color: theme.colors.error,
            ),
          ),
        ],
      ],
    );
    final actions = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        SailButton(
          label: '\u2190 Back',
          variant: ButtonVariant.secondary,
          onPressed: () async {
            await context.router.maybePop();
          },
        ),
        SailButton(
          label: 'Create Backup',
          variant: ButtonVariant.primary,
          loading: _isCreatingBackup,
          disabled: !phone && _selectedPath == null,
          onPressed: phone ? _shareBackup : _createBackup,
        ),
      ],
    );

    if (phone) {
      return Scaffold(
        backgroundColor: theme.colors.background,
        body: SafeArea(
          child: SailPanelPage(
            title: 'Backup your wallet',
            subtitle: 'Create a secure backup of your wallet. This includes your master seed, all sidechain wallets, multisig configurations, and transaction history.',
            actions: actions,
            children: [body],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: theme.colors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: SizedBox(
            width: 600,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _PageTitle(
                  title: 'Backup your wallet',
                  subtitle: 'Create a secure backup of your wallet. This includes your master seed, all sidechain wallets, multisig configurations, and transaction history.',
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: body,
                  ),
                ),
                const SizedBox(height: 24),
                // Navigation buttons
                actions,
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BackupSuccessScreen extends StatelessWidget {
  final String? selectedPath;

  const _BackupSuccessScreen({required this.selectedPath});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: SizedBox(
            width: 600,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SailSVG.fromAsset(
                  SailSVGAsset.circleCheck,
                  width: 80,
                  height: 80,
                  color: SailColorScheme.green,
                ),
                const SizedBox(height: 24),
                SailText.primary40(
                  'Backup complete!',
                  bold: true,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                SailText.primary15(
                  'Your wallet has been backed up successfully.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  selectedPath ?? '',
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colors.textSecondary,
                    fontFamily: SailFonts.mono,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                SailButton(
                  label: 'Complete',
                  variant: ButtonVariant.primary,
                  onPressed: () async {
                    await context.router.maybePop();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Restore progress step
class RestoreProgressStep {
  final String id;
  String name;
  DateTime startTime;
  DateTime? endTime;
  bool isFailed = false;

  RestoreProgressStep({
    String? id,
    required this.name,
    required this.startTime,
  }) : id = id ?? name;

  bool get isCompleted => endTime != null && !isFailed;
  Duration? get duration => endTime?.difference(startTime);
}

/// Page for restoring wallet from backup - matches CreateWalletPage style
@RoutePage()
class RestoreWalletPage extends StatelessWidget {
  final Future<void> Function(Logger log) bootBinaries;
  final List<Binary> binariesToStop;

  const RestoreWalletPage({
    super.key,
    required this.bootBinaries,
    required this.binariesToStop,
  });

  @override
  Widget build(BuildContext context) {
    return WalletBackupRestoreOptions(
      bootBinaries: bootBinaries,
      binariesToStop: binariesToStop,
      showScaffold: true,
      showTitle: true,
      showBackButton: true,
    );
  }
}

class WalletBackupRestoreOptions extends StatefulWidget {
  final Future<void> Function(Logger log) bootBinaries;
  final List<Binary> binariesToStop;
  final bool showScaffold;
  final bool showTitle;
  final bool showBackButton;

  const WalletBackupRestoreOptions({
    super.key,
    required this.bootBinaries,
    required this.binariesToStop,
    this.showScaffold = false,
    this.showTitle = false,
    this.showBackButton = false,
  });

  @override
  State<WalletBackupRestoreOptions> createState() => _WalletBackupRestoreOptionsState();
}

class _WalletBackupRestoreOptionsState extends State<WalletBackupRestoreOptions> {
  Logger get log => GetIt.I.get<Logger>();
  WalletWriterProvider get walletProvider => GetIt.I.get<WalletWriterProvider>();

  File? _selectedFile;
  wmpb.WalletBackup? _selectedBackup;
  List<wmpb.WalletBackup> _localBackups = [];
  String? _error;
  String? _backupListError;
  bool _loadingBackups = true;
  bool _isRestoring = false;
  final List<RestoreProgressStep> _steps = [];
  int _currentStepIndex = -1;
  bool _success = false;
  String? _autoBackupPath;
  bool _addedWallets = false;

  @override
  void initState() {
    super.initState();
    _loadLocalBackups();
  }

  Future<void> _loadLocalBackups() async {
    setState(() {
      _loadingBackups = true;
      _backupListError = null;
    });

    try {
      final response = await GetIt.I.get<OrchestratorRPC>().wallet.listWalletBackups();
      if (!mounted) {
        return;
      }
      setState(() {
        _localBackups = response.backups;
        _loadingBackups = false;
      });
    } catch (e) {
      log.e('Failed to load wallet backups: $e');
      if (!mounted) {
        return;
      }
      setState(() {
        _backupListError = 'Failed to load local wallet backups: $e';
        _loadingBackups = false;
      });
    }
  }

  Future<void> _selectBackupFile() async {
    try {
      final result = await FilePicker.pickFile(
        dialogTitle: 'Select Wallet Backup',
        type: FileType.custom,
        allowedExtensions: ['zip', 'json'],
      );

      if (result?.path != null) {
        setState(() {
          _selectedFile = File(result!.path!);
          _selectedBackup = null;
          _error = null;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Failed to open file picker: $e';
      });
    }
  }

  void _selectLocalBackup(wmpb.WalletBackup backup) {
    if (!backup.valid) {
      return;
    }
    setState(() {
      _selectedBackup = backup;
      _selectedFile = null;
      _error = null;
    });
  }

  void _initializeSteps(List<String> stepNames) {
    setState(() {
      _steps.clear();
      _steps.addAll(
        stepNames.map(
          (name) => RestoreProgressStep(name: name, startTime: DateTime.now()),
        ),
      );
      _currentStepIndex = -1;
      _success = false;
    });
  }

  void _updateStatus(String status) {
    setState(() {
      if (_currentStepIndex >= 0 && _currentStepIndex < _steps.length) {
        _steps[_currentStepIndex].endTime = DateTime.now();
      }
      _currentStepIndex++;
      if (_currentStepIndex < _steps.length) {
        _steps[_currentStepIndex].startTime = DateTime.now();
      }
    });
  }

  void _failCurrentStep(Object e) {
    setState(() {
      if (_currentStepIndex >= 0 && _currentStepIndex < _steps.length) {
        _steps[_currentStepIndex].endTime ??= DateTime.now();
        _steps[_currentStepIndex].isFailed = true;
      }
      _error = e is WalletException ? e.message : e.toString();
    });
  }

  Future<void> _startRestore() async {
    if (_selectedBackup != null) {
      await _startLocalRestore(_selectedBackup!);
      return;
    }

    if (_selectedFile == null) {
      setState(() {
        _error = 'Please select a backup first';
      });
      return;
    }

    if (GetIt.I.get<WalletReaderProvider>().hasNoWallet) {
      await _replaceFromFile(_selectedFile!);
    } else {
      await _addFromFile(_selectedFile!);
    }
  }

  Future<void> _addFromFile(File file) async {
    _autoBackupPath = null;
    _initializeSteps(['Validating backup file', 'Adding the wallets of the backup', 'Restore complete']);
    setState(() {
      _isRestoring = true;
      _error = null;
    });

    try {
      _updateStatus('Validating backup file');
      final result = await restoreWalletBackupFile(
        file,
        askPassword: (filename, error) => showBackupPasswordDialog(context, backupName: filename, error: error),
        onValidated: () => _updateStatus('Adding the wallets of the backup'),
      );
      if (!mounted) {
        return;
      }
      if (result == BackupFileRestore.cancelled) {
        setState(() {
          _steps.clear();
          _isRestoring = false;
        });
        return;
      }
      _updateStatus('Restore complete');
      setState(() {
        _steps[_currentStepIndex].endTime = DateTime.now();
        _success = true;
        _addedWallets = true;
      });
    } catch (e) {
      log.e('Restore failed: $e');
      if (mounted) {
        _failCurrentStep(e);
      }
    }
  }

  Future<void> _replaceFromFile(File file) async {
    final hasCurrent = await hasCurrentWallet(walletProvider);

    _autoBackupPath = null;
    if (hasCurrent) {
      final timestamp = DateFormat(
        'yyyy-MM-dd_HH-mm-ss',
      ).format(DateTime.now());
      _autoBackupPath = path.join(
        walletProvider.bitwindowAppDir.path,
        'wallet-backup-before-restore-$timestamp.zip',
      );
    }

    _initializeSteps([
      if (hasCurrent) 'Backing up current wallet',
      'Validating backup file',
      'Restoring wallet files',
      'Stopping binaries',
      'Waiting for processes to stop',
      'Restarting binaries',
      'Restore complete',
    ]);

    setState(() {
      _isRestoring = true;
      _error = null;
    });

    try {
      if (_autoBackupPath != null) {
        _updateStatus('Backing up current wallet');
        await createWalletBackup(
          destinationPath: _autoBackupPath!,
          log: log,
          walletProvider: walletProvider,
        );
      }

      _updateStatus('Validating backup file');
      await restoreWalletBackupFile(file, onValidated: () => _updateStatus('Restoring wallet files'));
      log.i('Wallet restore completed via RPC');

      // Stop binaries so they pick up the new wallet on restart
      _updateStatus('Stopping binaries');
      final binaryProvider = GetIt.I.get<BinaryProvider>();
      for (final binary in widget.binariesToStop) {
        await binaryProvider.stop(binary);
      }

      _updateStatus('Waiting for processes to stop');
      await Future.delayed(const Duration(seconds: 5));

      _updateStatus('Restarting binaries');
      await widget.bootBinaries(log);

      _updateStatus('Restore complete');

      setState(() {
        if (_currentStepIndex >= 0 && _currentStepIndex < _steps.length) {
          _steps[_currentStepIndex].endTime = DateTime.now();
        }
        _success = true;
      });
    } catch (e) {
      log.e('Restore failed: $e');
      if (mounted) {
        _failCurrentStep(e);
      }
    }
  }

  Future<void> _startLocalRestore(wmpb.WalletBackup backup, {String? passwordError}) async {
    var password = '';
    if (backup.encrypted) {
      final entered = await _promptBackupPassword(backup, passwordError);
      if (entered == null) {
        return;
      }
      password = entered;
    }

    _autoBackupPath = null;
    setState(() {
      _steps.clear();
      _currentStepIndex = -1;
      _isRestoring = true;
      _error = null;
      _success = false;
    });

    try {
      await for (final progress in GetIt.I.get<OrchestratorRPC>().wallet.restoreWalletBackupStream(
        backupId: backup.backupId,
        password: password,
      )) {
        if (!mounted) {
          return;
        }
        if (progress.steps.isNotEmpty) {
          _applyBackendRestorePlan(progress.steps);
        }
        if (progress.hasStatus()) {
          _applyBackendRestoreStatus(progress.status);
        }
      }
      log.i('Wallet restore completed via orchestrator backup RPC');
    } catch (e) {
      if (!mounted) {
        return;
      }
      if (backup.encrypted && isWrongPassword(e)) {
        setState(() {
          _steps.clear();
          _currentStepIndex = -1;
          _isRestoring = false;
          _error = null;
        });
        await _startLocalRestore(backup, passwordError: wrongBackupPassword);
        return;
      }
      log.e('Restore failed: $e');
      setState(() {
        _error = e.toString();
        _isRestoring = true;
      });
    }
  }

  void _applyBackendRestorePlan(List<wmpb.RestoreWalletBackupStep> steps) {
    setState(() {
      _steps.clear();
      _steps.addAll(
        steps.map(
          (step) => RestoreProgressStep(
            id: step.stepId,
            name: step.name,
            startTime: DateTime.now(),
          ),
        ),
      );
      _currentStepIndex = -1;
    });
  }

  void _applyBackendRestoreStatus(wmpb.RestoreWalletBackupProgressStatus status) {
    setState(() {
      if (status.stepId.isNotEmpty) {
        final index = _steps.indexWhere((step) => step.id == status.stepId);
        if (index >= 0) {
          final step = _steps[index];
          switch (status.state) {
            case wmpb.RestoreWalletBackupStepState.RESTORE_WALLET_BACKUP_STEP_STATE_STARTED:
              step.startTime = DateTime.now();
              step.endTime = null;
              step.isFailed = false;
              _currentStepIndex = index;
              break;
            case wmpb.RestoreWalletBackupStepState.RESTORE_WALLET_BACKUP_STEP_STATE_COMPLETED:
              step.endTime ??= DateTime.now();
              _currentStepIndex = index;
              break;
            case wmpb.RestoreWalletBackupStepState.RESTORE_WALLET_BACKUP_STEP_STATE_FAILED:
              step.endTime ??= DateTime.now();
              step.isFailed = true;
              _currentStepIndex = index;
              _error = status.error.isNotEmpty ? status.error : 'Restore failed';
              break;
            default:
              break;
          }
        }
      }
      if (status.error.isNotEmpty) {
        _error = status.error;
      }
      if (status.complete) {
        if (_currentStepIndex >= 0 && _currentStepIndex < _steps.length) {
          _steps[_currentStepIndex].endTime ??= DateTime.now();
        }
        _success = true;
        _isRestoring = false;
      }
    });
  }

  Future<String?> _promptBackupPassword(wmpb.WalletBackup backup, String? error) {
    return showBackupPasswordDialog(context, backupName: _formatBackupDate(backup), error: error);
  }

  String _formatBackupDate(wmpb.WalletBackup backup) {
    if (backup.hasCreatedAt()) {
      return DateFormat('yyyy-MM-dd HH:mm').format(backup.createdAt.toDateTime().toLocal());
    }
    if (backup.sourceName.isNotEmpty) {
      return backup.sourceName;
    }
    return backup.backupId;
  }

  String _formatBackupBalance(wmpb.WalletBackup backup) {
    if (backup.latestKnownBalance.isEmpty) {
      return 'Balance unavailable';
    }

    final confirmedSats = backup.latestKnownBalance.fold<int>(
      0,
      (total, balance) => total + balance.confirmedSats.toInt(),
    );
    final pendingSats = backup.latestKnownBalance.fold<int>(
      0,
      (total, balance) => total + balance.pendingSats.toInt(),
    );
    final confirmed = formatBitcoin(satoshiToBTC(confirmedSats));
    if (pendingSats == 0) {
      return confirmed;
    }

    final pending = formatBitcoin(satoshiToBTC(pendingSats));
    return '$confirmed + $pending pending';
  }

  String _formatBalanceBreakdown(wmpb.WalletBackup backup) {
    if (backup.latestKnownBalance.isEmpty) {
      return 'No latestKnownBalance metadata';
    }
    return backup.latestKnownBalance
        .map((balance) {
          final name = balance.displayName.isNotEmpty ? balance.displayName : _binaryDisplayName(balance.binary);
          final confirmed = formatBitcoin(satoshiToBTC(balance.confirmedSats.toInt()));
          if (balance.pendingSats.toInt() == 0) {
            return '$name: $confirmed';
          }

          final pending = formatBitcoin(satoshiToBTC(balance.pendingSats.toInt()));
          return '$name: $confirmed + $pending pending';
        })
        .join('  ');
  }

  String _binaryDisplayName(BinaryType binary) {
    return switch (binary) {
      BinaryType.BINARY_TYPE_BITCOIND => 'Bitcoin Core',
      BinaryType.BINARY_TYPE_THUNDER => 'Thunder',
      BinaryType.BINARY_TYPE_ZSIDE => 'ZSide',
      BinaryType.BINARY_TYPE_BITNAMES => 'BitNames',
      BinaryType.BINARY_TYPE_BITASSETS => 'BitAssets',
      BinaryType.BINARY_TYPE_TRUTHCOIN => 'Truthcoin',
      BinaryType.BINARY_TYPE_PHOTON => 'Photon',
      BinaryType.BINARY_TYPE_COINSHIFT => 'CoinShift',
      BinaryType.BINARY_TYPE_SIDEPOT => 'Sidepot',
      _ => binary.name,
    };
  }

  Widget _buildLocalBackups(SailThemeData theme) {
    if (_loadingBackups) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(theme.colors.primary),
              ),
            ),
            const SizedBox(width: 12),
            SailText.secondary13('Loading local wallet backups...'),
          ],
        ),
      );
    }

    if (_backupListError != null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colors.error.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SailText.primary13(
          _backupListError!,
          color: theme.colors.error,
        ),
      );
    }

    if (_localBackups.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SailText.secondary13('No local wallet backups found'),
      );
    }

    return Column(
      children: _localBackups.map((backup) {
        final selected = _selectedBackup?.backupId == backup.backupId;
        final selectable = backup.valid;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GestureDetector(
            onTap: selectable ? () => _selectLocalBackup(backup) : null,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: selected ? theme.colors.primary.withValues(alpha: 0.08) : theme.colors.background,
                border: Border.all(
                  color: selected ? theme.colors.primary : theme.colors.border,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SailSVG.fromAsset(
                        backup.encrypted ? SailSVGAsset.lock : SailSVGAsset.wallet,
                        width: 18,
                        height: 18,
                        color: selected ? theme.colors.primary : theme.colors.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SailText.primary13(
                          _formatBackupDate(backup),
                          bold: true,
                          color: selectable ? null : theme.colors.textSecondary,
                        ),
                      ),
                      Flexible(
                        child: SailText.primary13(
                          _formatBackupBalance(backup),
                          monospace: true,
                          color: selectable ? null : theme.colors.textSecondary,
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SailText.secondary12(
                    backup.valid ? _formatBalanceBreakdown(backup) : backup.errorMessage,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    if (_isRestoring || _success) {
      final progress = _RestoreProgressCard(
        success: _success,
        steps: _steps,
        currentStepIndex: _currentStepIndex,
        autoBackupPath: _autoBackupPath,
        addedWallets: _addedWallets,
        error: _error,
        onClose: () async {
          await context.router.maybePop();
        },
      );

      if (!widget.showScaffold) {
        return progress;
      }

      return Scaffold(
        backgroundColor: theme.colors.background,
        body: Center(child: progress),
      );
    }

    if (widget.showScaffold && SailStyleValues.phoneLayout(context)) {
      return Scaffold(
        backgroundColor: theme.colors.background,
        body: SafeArea(
          child: SailPanelPage(
            title: 'Restore from backup',
            subtitle: 'Restore your wallet from a local backup or a backup file. This will restore your master seed and all sidechain wallets.',
            actions: _restoreActions(),
            children: [_buildRestoreOptionsBody(theme)],
          ),
        ),
      );
    }

    final options = _buildRestoreOptions(theme);
    if (!widget.showScaffold) {
      return options;
    }

    return Scaffold(
      backgroundColor: theme.colors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: SizedBox(width: 600, child: options),
        ),
      ),
    );
  }

  Widget _buildRestoreOptions(SailThemeData theme) {
    return Column(
      mainAxisAlignment: widget.showScaffold ? MainAxisAlignment.center : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: widget.showScaffold ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (widget.showTitle)
          _PageTitle(
            title: 'Restore from backup',
            subtitle: 'Restore your wallet from a local backup or a backup file. This will restore your master seed and all sidechain wallets.',
          ),
        if (widget.showScaffold)
          Expanded(
            child: SingleChildScrollView(
              child: _buildRestoreOptionsBody(theme),
            ),
          )
        else
          _buildRestoreOptionsBody(theme),
        const SizedBox(height: 24),
        _restoreActions(),
      ],
    );
  }

  Widget _restoreActions() {
    return Row(
      mainAxisAlignment: widget.showBackButton ? MainAxisAlignment.spaceBetween : MainAxisAlignment.end,
      children: [
        if (widget.showBackButton)
          SailButton(
            label: '\u2190 Back',
            variant: ButtonVariant.secondary,
            onPressed: () async {
              await context.router.maybePop();
            },
          ),
        SailButton(
          label: 'Restore selected backup',
          variant: ButtonVariant.primary,
          disabled: _selectedFile == null && _selectedBackup == null,
          onPressed: _startRestore,
        ),
      ],
    );
  }

  Widget _buildRestoreOptionsBody(SailThemeData theme) {
    final phone = SailStyleValues.phoneLayout(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Supported formats
        Container(
          padding: phone ? EdgeInsets.zero : const EdgeInsets.all(16),
          decoration: phone
              ? null
              : BoxDecoration(
                  color: theme.colors.backgroundSecondary,
                  borderRadius: BorderRadius.circular(8),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary13(
                'Backup restore',
                bold: true,
              ),
              const SizedBox(height: 12),
              const BulletPoint(
                '.zip - Full backup (wallet, multisig, transactions)',
              ),
              const BulletPoint(
                '.json - Just wallet.json (master seed only)',
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        SailText.primary13('Local wallet backups:', bold: true),
        const SizedBox(height: 8),
        _buildLocalBackups(theme),
        const SizedBox(height: 24),

        // File selection
        SailText.primary13('Select backup file:', bold: true),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: _selectBackupFile,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(
                color: _selectedFile != null ? theme.colors.primary : theme.colors.border,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SailText.secondary13(
                    _selectedFile?.path ?? 'Click to choose backup file...',
                  ),
                ),
                SailSVG.fromAsset(
                  SailSVGAsset.fileArrowUp,
                  width: 20,
                  height: 20,
                  color: theme.colors.textSecondary,
                ),
              ],
            ),
          ),
        ),

        if (_error != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colors.error.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: SailText.primary13(
              _error!,
              color: theme.colors.error,
            ),
          ),
        ],
      ],
    );
  }
}

/// Asks for the password of an encrypted backup. [backupName] tells the user
/// which backup it is. [error] shows under the field. Null means the user cancelled.
Future<String?> showBackupPasswordDialog(BuildContext context, {required String backupName, String? error}) {
  return showSailDialog<String>(
    context: context,
    builder: (_) => _BackupPasswordDialog(backupDate: backupName, error: error),
  );
}

class _BackupPasswordDialog extends StatefulWidget {
  final String backupDate;
  final String? error;

  const _BackupPasswordDialog({required this.backupDate, this.error});

  @override
  State<_BackupPasswordDialog> createState() => _BackupPasswordDialogState();
}

class _BackupPasswordDialogState extends State<_BackupPasswordDialog> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_controller.text.isEmpty) {
      return;
    }
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Dialog(
      backgroundColor: theme.colors.background,
      shape: SailSheetScope.of(context)
          ? null
          : RoundedRectangleBorder(
              borderRadius: theme.isBitwindowV2 ? theme.chrome.radiusLarge : BorderRadius.circular(12),
            ),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 400),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailText.primary20('Encrypted wallet backup', bold: true),
            const SizedBox(height: 16),
            SailText.secondary13(widget.backupDate),
            const SizedBox(height: 20),
            SailText.primary13('Password', bold: true),
            const SizedBox(height: 8),
            SailTextField(
              controller: _controller,
              hintText: 'Enter wallet password',
              obscureText: true,
              autofocus: true,
              errorText: widget.error,
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: SailText.primary13('Cancel'),
                ),
                const SizedBox(width: 8),
                SailButton(
                  label: 'Restore',
                  variant: ButtonVariant.primary,
                  disabled: _controller.text.isEmpty,
                  onPressed: () async => _submit(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RestoreProgressCard extends StatelessWidget {
  final bool success;
  final List<RestoreProgressStep> steps;
  final int currentStepIndex;
  final String? autoBackupPath;
  final bool addedWallets;
  final String? error;
  final Future<void> Function() onClose;

  const _RestoreProgressCard({
    required this.success,
    required this.steps,
    required this.currentStepIndex,
    required this.onClose,
    this.autoBackupPath,
    this.addedWallets = false,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final isCompleted = success;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 550, maxHeight: 650),
      child: SailCard(
        title: 'Restoring Wallet',
        subtitle: isCompleted
            ? addedWallets
                  ? 'Restored the backup. Your other wallets stay.'
                  : 'Wallet restored successfully!'
            : 'Please wait while your wallet is restored...',
        error: !isCompleted && error != null ? 'Restore failed: $error' : null,
        withCloseButton: true,
        child: SingleChildScrollView(
          child: SailColumn(
            spacing: SailStyleValues.padding08,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ...steps.asMap().entries.map((entry) {
                final index = entry.key;
                final step = entry.value;
                final isActive = index == currentStepIndex && !step.isCompleted && !step.isFailed;
                return ProgressStepTile(
                  name: step.name,
                  isCompleted: step.isCompleted,
                  isFailed: step.isFailed,
                  duration: step.duration,
                  isActive: isActive,
                );
              }),
              if (isCompleted && autoBackupPath != null) ...[
                const SailSpacing(SailStyleValues.padding16),
                Container(
                  padding: const EdgeInsets.all(SailStyleValues.padding12),
                  decoration: BoxDecoration(
                    color: theme.colors.backgroundSecondary,
                    borderRadius: context.sailTheme.chrome.radiusSmall,
                    border: Border.all(color: theme.colors.border),
                  ),
                  child: SailColumn(
                    spacing: SailStyleValues.padding08,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailText.primary13('Previous wallet backed up to:'),
                      SelectableText(
                        autoBackupPath!,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colors.textSecondary,
                          fontFamily: SailFonts.mono,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (isCompleted || error != null) const SailSpacing(SailStyleValues.padding08),
              if (isCompleted || error != null)
                SailButton(
                  label: 'Close',
                  variant: isCompleted ? ButtonVariant.primary : ButtonVariant.secondary,
                  onPressed: onClose,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
