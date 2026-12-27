import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

const String noResetTarget = 'Give a height or a block hash.';
const String resetToBlockText =
    'Give a height or a block hash. The node moves back to that block, then syncs forward to the tip again. '
    'The blocks stay on disk, so it downloads nothing.';
const String resetToBlockWarning =
    'That block and every block above it leave the active chain, then the node replays them from disk. '
    'The blocks stay on disk, so the replay downloads nothing.';
const String resetTargetHint =
    'A height names the block on the chain this node follows today. Paste a hash to name one exactly.';
const String noHashText = 'No hash data available (re-download to verify)';
const String hashMatchText = 'Hashes match the release server.';
const String hashNotComparedText = 'Not compared — one of the two hashes is missing.';
const String hashMismatchTitle = 'HASH MISMATCH — binary may be compromised';
const String hashMismatchText =
    'The downloaded binary does not match the expected hash from the release server. '
    'This could indicate the binary was tampered with or the download was corrupted.';

String resetToBlockTitle(String target) => switch (int.tryParse(target)) {
  final int height => 'Reset to Block ${formatWithThousandSpacers(height)}?',
  null => 'Reset to Block $target?',
};

/// What the enforcer did after a reset of Bitcoin Core.
String enforcerResetResult(ResetToBlockResponse reset) {
  if (reset.enforcerError.isNotEmpty) {
    return 'The enforcer did not follow: ${reset.enforcerError}';
  }
  if (!reset.enforcerChecked) {
    return 'The enforcer reads the chain on its next start.';
  }
  if (reset.enforcerRebuilt) {
    return 'The enforcer rebuilds from the local Core.';
  }
  return "The enforcer sits on Core's chain at ${formatWithThousandSpacers(reset.enforcerHeight)}.";
}

/// Opens the page that wipes [binary]. True when the user started the wipe.
Future<bool> wipeAndReinstall(BuildContext context, Binary binary) async {
  final binaryProvider = GetIt.I.get<BinaryProvider>();
  final appDir = binaryProvider.appDir;
  final log = GetIt.I.get<Logger>();

  // Wipe everything for this one binary. Wallet included for enforcer and
  // sidechains (moved to wallet_backups/ server-side); excluded for bitcoind
  // and bitwindow, whose L1 wallet is only ever wiped from the reset page.
  final deletions = <DeletionType>[
    DeletionType.DELETION_TYPE_DATA,
    DeletionType.DELETION_TYPE_SETTINGS,
    DeletionType.DELETION_TYPE_LOGS,
    DeletionType.DELETION_TYPE_SOFTWARE,
    if (binary.type != BinaryType.BINARY_TYPE_BITCOIND && binary.type != BinaryType.BINARY_TYPE_BITWINDOWD)
      DeletionType.DELETION_TYPE_WALLET,
  ];

  final resetStarted = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => ResetConfirmationPage(
        request: [SingleDeletion(binary: binary.type, deletions: deletions)],
        appDir: appDir,
        binaryProvider: binaryProvider,
        log: log,
      ),
    ),
  );
  return resetStarted == true;
}

/// The build, the paths and the chain of one daemon, and a reset of its chain to a block.
class ChainSettingsViewModel extends BaseViewModel {
  final BinaryProvider _binaryProvider = GetIt.I.get<BinaryProvider>();
  final RPCConnection connection;

  /// True when another host runs the daemon, so no local binary exists.
  final bool remote;

  final TextEditingController resetTarget = TextEditingController();
  List<String> _args = [];
  String? _binaryVersion;
  String? _resolvedBinaryPath;
  late bool _loadingVersion = !remote;
  bool _isUpdating = false;
  int? _chainHeight;
  int? _enforcerHeight;
  bool _chainHeightFailed = false;
  bool _enforcerFailed = false;
  String? _error;
  StreamSubscription<ResetToBlockResponse>? _resetStream;

  /// The last progress message. A finished reset keeps its result on screen.
  ResetToBlockResponse? reset;

  ChainSettingsViewModel(this.connection, {this.remote = false}) {
    _binaryProvider.addListener(notifyListeners);
    resetTarget.addListener(_clearNoTarget);
    _loadArgs();
    if (!remote) {
      loadVersion();
    }
    _loadChainHeight();
  }

  Binary get binary => _binaryProvider.binaries.firstWhere((b) => b.type == connection.binary.type);
  BitcoinNetwork get network => GetIt.I.get<BitcoinConfProvider>().network;
  bool get isUpdating => _isUpdating;

  // Show update button only if update is available and not currently updating
  bool get showUpdateButton => binary.updateAvailable && !_isUpdating;

  String get version => _loadingVersion ? 'Loading...' : (_binaryVersion ?? binary.version);

  /// The layer of the daemon and where it runs.
  String get place {
    final layer = switch (binary.chainLayer) {
      0 => 'Utility',
      1 => 'Layer 1',
      _ => 'Layer 2',
    };
    if (remote) {
      return '$layer · remote';
    }
    final port = connection.binary.port != 0
        ? connection.binary.port
        : CoreConnectionSettings.empty(GetIt.I.get<BitcoinConfProvider>().network).port;
    return '$layer · 127.0.0.1:$port';
  }

  String get releasedAt => switch (binary.metadata.remoteTimestamp) {
    final time? => formatTime(time),
    null => 'N/A',
  };

  String get installedAt => switch (binary.metadata.downloadedTimestamp) {
    final time? => formatTime(time),
    null => 'N/A',
  };

  String? get downloadFile {
    final config = binary.metadata.downloadConfig;
    final file = config.files[network]?[getOS()];
    final variants = config.variants;
    if (file == null && variants.isNotEmpty && GetIt.I.isRegistered<CoreVariantProvider>()) {
      final activeId = GetIt.I.get<CoreVariantProvider>().activeId;
      return (variants[activeId] ?? variants.values.first)[getOS()];
    }
    return file;
  }

  /// The directories and files of the daemon, and the arguments of its process.
  List<(String, String)> get paths => [
    if (binary.directories.binary[network]?[getOS()] case final directory?) ('Installation Directory', directory),
    ('Data Directory', binary.datadirNetwork()),
    ('Log Path', binary.logPath()),
    // Prefer the path the orchestrator actually resolved (and ran
    // --version against); fall back to the reported status path while
    // that's still loading.
    ('Binary Asset Path', _resolvedBinaryPath ?? binary.metadata.binaryPath?.path ?? 'N/A'),
    if (_args.isNotEmpty) ('Binary Arguments', _args.join(' \\\n')),
  ];

  /// The rollback acts on Bitcoin Core's chain, so only Core's own settings
  /// offer it. The enforcer and bitwindowd are layer 1 too, and their modal
  /// must not roll back a chain they do not own.
  bool get isBitcoinCore => connection.binary.type == BinaryType.BINARY_TYPE_BITCOIND;

  String get coreHeight => _height(_chainHeight) ?? (_chainHeightFailed ? 'Unavailable' : 'Loading...');
  String get enforcerHeight =>
      _height(_enforcerHeight) ?? (_chainHeightFailed || _enforcerFailed ? 'Unavailable' : 'Loading...');

  static String? _height(int? height) => height == null ? null : formatWithThousandSpacers(height);

  bool get resetting => _resetStream != null;
  bool get noTarget => _error == noResetTarget;

  /// Why the last reset failed.
  String? get resetError => noTarget ? null : _error;
  String get target => resetTarget.text.trim();

  /// The step of the reset that runs.
  String get resetStep => switch (reset?.phase) {
    ResetPhase.RESET_PHASE_SYNC_FORWARD => 'Syncs Forward',
    ResetPhase.RESET_PHASE_ENFORCER => 'Enforcer',
    _ => 'Moves Back',
  };

  void _clearNoTarget() {
    if (noTarget && resetTarget.text.isNotEmpty) {
      _error = null;
      notifyListeners();
    }
  }

  Future<void> _loadArgs() async {
    final loadedArgs = await connection.binaryArgs();
    // Create a mutable copy since extraBootArgs may be const
    _args = List<String>.from(loadedArgs)..removeWhere((arg) => arg.contains('pass'));
    notifyListeners();
  }

  Future<void> loadVersion() async {
    _loadingVersion = true;
    try {
      final binary = connection.binary;

      // The orchestrator owns path resolution and runs --version; the frontend
      // never guesses. Sidechains (L2) pass forceBackend so we read the real
      // Rust node version, not the Flutter test build (which has no --version).
      final name = _binaryProvider.orchestratorName(binary);
      if (name != null) {
        final resp = await GetIt.I.get<OrchestratorRPC>().getBinaryVersion(
          name,
          forceBackend: binary.chainLayer == 2,
        );
        _binaryVersion = resp.isTestBuild ? 'Test Sidechain' : resp.version;
        _resolvedBinaryPath = resp.binaryPath.isEmpty ? null : resp.binaryPath;
      } else {
        // Daemons without an orchestrator name (none today) fall back to the
        // configured version string.
        _binaryVersion = binary.version;
      }
    } catch (e) {
      _binaryVersion = 'Error: $e';
    }
    _loadingVersion = false;
    notifyListeners();
  }

  Future<void> _loadChainHeight() async {
    if (!isBitcoinCore) {
      return;
    }
    // GetSyncStatus keeps serving the last-good numbers through a daemon
    // outage, on purpose, so progress never snaps to zero. That makes its
    // height a poor liveness reading: ask the connection itself first.
    if (!connection.connected) {
      _chainHeightFailed = true;
      notifyListeners();
      return;
    }

    try {
      final status = await GetIt.I.get<OrchestratorRPC>().getSyncStatus();
      final mainchain = status.mainchain;
      final enforcer = status.enforcer;
      if (mainchain.error.isNotEmpty) {
        _chainHeightFailed = true;
      } else {
        _chainHeight = mainchain.blocks.toInt();
      }
      // A stopped enforcer reports an error, and its row says so rather than
      // showing a height it never read.
      _enforcerHeight = enforcer.error.isNotEmpty ? null : enforcer.blocks.toInt();
      _enforcerFailed = enforcer.error.isNotEmpty;
    } catch (e) {
      GetIt.I.get<Logger>().d('chain settings: could not read the height: $e');
      _chainHeightFailed = true;
    }
    notifyListeners();
  }

  /// False marks the field of an empty target.
  bool hasTarget() {
    if (target.isEmpty) {
      _error = noResetTarget;
      notifyListeners();
      return false;
    }
    return true;
  }

  /// Starts a reset. The orchestrator resolves the target, so a bad height or
  /// a bad hash fails before the stream opens.
  void runReset() {
    _error = null;
    reset = null;
    _resetStream = GetIt.I
        .get<OrchestratorRPC>()
        .resetToBlock(target: target)
        .listen(
          (msg) {
            reset = msg;
            if (msg.coreHeight != 0) {
              _chainHeight = msg.coreHeight;
            }
            if (msg.done && msg.enforcerChecked) {
              _enforcerHeight = msg.enforcerHeight;
              _enforcerFailed = false;
            }
            notifyListeners();
          },
          onError: (Object e) {
            _error = '$e';
            _resetStream = null;
            notifyListeners();
          },
          onDone: () {
            _resetStream = null;
            resetTarget.clear();
            notifyListeners();
            unawaited(_loadChainHeight());
          },
        );
    notifyListeners();
  }

  /// Installs the newer build of the daemon.
  Future<void> update() async {
    _isUpdating = true;
    notifyListeners();
    try {
      await _binaryProvider.update(binary);
    } finally {
      _isUpdating = false;
      notifyListeners();
    }
  }

  Future<void> handleUpdate(BuildContext context) async {
    if (_isUpdating) {
      return;
    }
    Navigator.of(context).pop();
    try {
      await update();
    } catch (e) {
      GetIt.I.get<Logger>().e('chain settings: could not update ${connection.binary.name}: $e');
    }
  }

  @override
  void dispose() {
    unawaited(_resetStream?.cancel());
    resetTarget.dispose();
    _binaryProvider.removeListener(notifyListeners);
    super.dispose();
  }
}
