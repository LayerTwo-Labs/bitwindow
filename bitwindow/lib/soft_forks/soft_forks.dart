import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:collection/collection.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;

/// A soft fork that the node enforces through its own enforcer daemon.
class SoftFork {
  final String name;
  final String bips;
  final String summary;
  final List<String> rules;
  final String binaryName;

  /// True for a soft fork that BitWindow turns on by itself.
  final bool byDefault;

  /// True for a soft fork that no release of BitWindow can turn on yet.
  final bool comingSoon;

  const SoftFork({
    required this.name,
    required this.bips,
    required this.summary,
    required this.rules,
    required this.binaryName,
    this.byDefault = false,
    this.comingSoon = false,
  });
}

const bip300301 = SoftFork(
  name: 'BIP300301',
  bips: 'Drivechain · BIP 300, BIP 301',
  summary: 'Sidechains: deposits, withdrawals that miners vote on, and blind merged mining.',
  rules: ['Sidechain Slots', 'Deposits', 'Withdrawal Bundles', 'Blind Merged Mining'],
  binaryName: 'bip300301_enforcer',
  byDefault: true,
);

const bip360 = SoftFork(
  name: 'BIP360+',
  bips: 'Post-quantum and covenants · BIP 360, 347, 119, 345',
  summary: 'Post-quantum P2QH outputs, and the CAT, CTV and VAULT opcodes in Taproot leaves.',
  rules: [
    'ML-DSA-65',
    'ML-DSA-87',
    'SLH-DSA-SHA2-192s',
    'SLH-DSA-SHAKE-256s',
    'OP_CAT',
    'OP_CHECKTEMPLATEVERIFY',
    'OP_VAULT',
  ],
  binaryName: 'bip360p_enforcer',
  comingSoon: true,
);

/// The soft forks a user can enforce.
const softForks = [bip300301, bip360];

const remoteEnforcerDetail = 'Remote Enforcer';

/// True when the status detail of [fork] opens the remote enforcer dialog.
bool remoteEnforcerEditable(SoftFork fork) => fork == bip300301 && !GetIt.I.get<NodeModeProvider>().isFull;

/// How many soft forks the node enforces, such as "1 enforced".
String enforcedForksText() => '${softForks.where((fork) => softForkStatus(fork).label == 'Enforcing').length} enforced';

/// The state of the enforcer of [fork].
SidechainStatus softForkStatus(SoftFork fork) {
  if (fork.comingSoon) {
    return const SidechainStatus('Coming soon');
  }
  final nodeMode = GetIt.I.get<NodeModeProvider>();
  final sync = GetIt.I.isRegistered<SyncProvider>() ? GetIt.I.get<SyncProvider>() : null;
  if (!nodeMode.isFull) {
    if (!nodeMode.remoteEnforcerAvailable) {
      return const SidechainStatus('Off', detail: remoteEnforcerDetail);
    }
    if (sync?.enforcerError case final error?) {
      return SidechainStatus('Not reachable', detail: error, tone: SailStatusTone.error);
    }
    if (sync?.enforcerSyncInfo == null) {
      return const SidechainStatus('Connecting', detail: remoteEnforcerDetail, tone: SailStatusTone.warning);
    }
    return _syncStatus(sync!.enforcerSyncInfo!, remoteEnforcerDetail);
  }

  final binaries = GetIt.I.get<BinaryProvider>();
  final enforcer = binaries.binaries.whereType<Enforcer>().firstOrNull;
  if (enforcer == null) {
    return const SidechainStatus('Not running');
  }
  if (binaries.isStopping(enforcer)) {
    return const SidechainStatus('Stopping', tone: SailStatusTone.warning);
  }
  if (binaries.isConnected(enforcer)) {
    final info = sync?.enforcerSyncInfo;
    return info == null ? const SidechainStatus('Enforcing', tone: SailStatusTone.success) : _syncStatus(info, null);
  }
  if (binaries.isInitializing(enforcer)) {
    return const SidechainStatus('Starting', tone: SailStatusTone.warning);
  }
  final error = binaries.connectionError(enforcer) ?? binaries.startupError(enforcer);
  if (error != null) {
    return SidechainStatus('Not running', detail: error, tone: SailStatusTone.error);
  }
  return const SidechainStatus('Not running');
}

SidechainStatus _syncStatus(SyncInfo sync, String? source) {
  if (!sync.isSynced && sync.progressGoal > 0) {
    return SidechainStatus(
      'Syncing',
      detail:
          '${formatWithThousandSpacers(sync.progressCurrent.toInt())} of ${formatWithThousandSpacers(sync.progressGoal.toInt())}',
      tone: SailStatusTone.warning,
    );
  }
  final block = sync.progressCurrent > 0 ? 'block ${formatWithThousandSpacers(sync.progressCurrent.toInt())}' : null;
  final detail = [?source, ?block];
  return SidechainStatus(
    'Enforcing',
    detail: detail.isEmpty ? null : detail.join(' · '),
    tone: SailStatusTone.success,
  );
}
