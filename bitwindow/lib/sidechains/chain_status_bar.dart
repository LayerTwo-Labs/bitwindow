import 'dart:async';

import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// The withdrawal bundle text of the status bar, as the Qt sidechain wallet words it, or null while unknown.
String? bundleBanner({
  required WithdrawalHistoryProvider? history,
  required pb.GetWithdrawalsResponse? next,
  required int? blockCount,
}) {
  final leading = history?.leading;
  if (leading != null) {
    return 'Bundle: ${txidOrder(leading.m6id)}';
  }
  if (next != null && next.bundle.present) {
    final id = next.bundle.m6id;
    return id.isEmpty ? 'Bundle: Pending' : 'Bundle: $id';
  }
  if (next != null && next.lastFailedHeight > 0 && blockCount != null) {
    final wait = next.lastFailedHeight + withdrawalBundleFailureGap - blockCount;
    if (wait > 0) {
      return 'Bundle: None right now. Next in: $wait blocks.';
    }
  }
  if (history?.bundles.isNotEmpty ?? false) {
    return 'Bundle: None right now. Waiting for withdrawals.';
  }
  if (next == null && !(history?.loaded ?? false)) {
    return null;
  }
  return 'Bundle: None yet. Waiting for withdrawals.';
}

/// The facts of one hosted chain for its status bar. Reads the tip, peers and bundle every few seconds.
class ChainStatusViewModel extends BaseViewModel {
  final Sidechain Function() chain;
  final SidechainRPC _rpc = GetIt.I.get<SidechainRPC>();
  final BinaryProvider _binaries = GetIt.I.get<BinaryProvider>();
  final SyncProvider? _sync = GetIt.I.isRegistered<SyncProvider>() ? GetIt.I.get<SyncProvider>() : null;
  final OrchestratorRPC? _orchestrator = GetIt.I.isRegistered<OrchestratorRPC>()
      ? GetIt.I.get<OrchestratorRPC>()
      : null;

  /// The bundle history of the chain, or null where the window has none.
  final WithdrawalHistoryProvider? history = GetIt.I.isRegistered<WithdrawalHistoryProvider>()
      ? GetIt.I.get<WithdrawalHistoryProvider>()
      : null;

  static const pollInterval = Duration(seconds: 5);

  Timer? _timer;
  bool _reading = false;
  bool _readAgain = false;
  bool _disposed = false;
  bool _wasRunning = false;
  int? _syncHeight;

  pb.Block? tip;
  int? peers;
  pb.GetWithdrawalsResponse? next;

  ChainStatusViewModel(this.chain) {
    _wasRunning = running;
    _binaries.addListener(_onChange);
    _rpc.addListener(_onChange);
    _sync?.addListener(_onSync);
    history?.addListener(notifyListeners);
    _timer = Timer.periodic(pollInterval, (_) => unawaited(read()));
    unawaited(read());
  }

  bool get running => _rpc.connected;

  /// The block height, live from the sync poll when it has one.
  int? get blocks {
    final synced = _sync?.sidechainSyncInfo(chain())?.progressCurrent.toInt();
    return synced != null && synced > 0 ? synced : tip?.height;
  }

  /// The time of the tip block, or null while unknown.
  Timestamp? get lastBlockAt => tip == null || tip!.blockTime == 0 ? null : Timestamp(seconds: tip!.blockTime);

  String? get bundle => bundleBanner(history: history, next: next, blockCount: blocks);

  /// The tooltip of the bundle text: the votes of the leading bundle, then what a click does.
  String get bundleTooltip {
    final leading = history?.leading;
    final votes = leading == null ? null : bundleVotes(history!.votesOf(leading.m6id), history!.voteThreshold);
    return [if (votes != null) '$votes votes', 'Open Withdrawal Explorer'].join('\n');
  }

  /// The state of the node, or null while it runs.
  String? get nodeState {
    final binary = chain();
    if (_binaries.isConnected(binary)) {
      return null;
    }
    if (_binaries.isInitializing(binary)) {
      return 'Node starting';
    }
    final error = _binaries.startupError(binary);
    return error == null ? 'Node stopped' : 'Node failed to start: $error';
  }

  // Reads at once when the node comes up.
  void _onChange() {
    if (_disposed) {
      return;
    }
    if (running && !_wasRunning) {
      unawaited(read());
    }
    _wasRunning = running;
    notifyListeners();
  }

  void _onSync() {
    final height = _sync?.sidechainSyncInfo(chain())?.progressCurrent.toInt();
    if (height != _syncHeight) {
      _syncHeight = height;
      unawaited(read());
    }
  }

  Future<void> read() async {
    if (_disposed) {
      return;
    }
    if (_reading) {
      _readAgain = true;
      return;
    }
    _reading = true;
    final key = chain().registryKey;
    try {
      await Future.wait([
        _try(() async {
          final rows = await _rpc.callRAW('list_peers');
          peers = rows is List ? rows.length : null;
        }),
        _try(() async {
          final blocks = await _orchestrator?.explorer.listBlocks(key, limit: 1);
          tip = blocks == null || blocks.isEmpty ? tip : blocks.first;
        }),
        _try(() async => next = await _orchestrator?.explorer.getWithdrawals(key) ?? next),
      ]);
    } finally {
      _reading = false;
    }
    _onChange();
    if (_readAgain) {
      _readAgain = false;
      unawaited(read());
    }
  }

  // A part that fails keeps its last value.
  Future<void> _try(Future<void> Function() part) async {
    if (!running) {
      return;
    }
    try {
      await part();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _binaries.removeListener(_onChange);
    _rpc.removeListener(_onChange);
    _sync?.removeListener(_onSync);
    history?.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The bottom bar of a chain window: the node state at the left while the node does not run; the bundle,
/// blocks, peers and the age of the last block at the right while it does.
class ChainStatusBar extends StatelessWidget {
  final Sidechain Function() chain;

  /// Opens Withdrawal Explorer.
  final VoidCallback onOpenBundles;

  /// Segments of the chain itself, shown first.
  final List<Widget> leading;

  const ChainStatusBar({super.key, required this.chain, required this.onOpenBundles, this.leading = const []});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return ViewModelBuilder<ChainStatusViewModel>.reactive(
      viewModelBuilder: () => ChainStatusViewModel(chain),
      builder: (context, model, _) {
        final state = model.nodeState;
        final bundle = model.bundle;
        final blocks = model.blocks;
        final peers = model.peers;
        final segments = [
          ...leading,
          if (bundle != null)
            InkWell(
              onTap: () {
                final leading = model.history?.leading;
                if (leading != null) {
                  model.history!.reveal(leading.m6id);
                }
                onOpenBundles();
              },
              child: Tooltip(message: model.bundleTooltip, child: SailText.secondary12(bundle)),
            ),
          if (blocks != null) SailText.secondary12(formatTimeDifference(blocks, 'block')),
          if (peers != null) SailText.secondary12(formatTimeDifference(peers, 'peer')),
          if (model.lastBlockAt != null)
            LastBlockAge(
              lastBlockAt: model.lastBlockAt,
              blockInfo: 'Block ${model.tip!.height}\nHash=${model.tip!.hash}',
              compact: false,
              format: niceTimeOffset,
            ),
        ];
        return Container(
          key: const ValueKey('chain_status_bar'),
          height: theme.chrome.density.statusBarHeight,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: theme.colors.border)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
          child: Row(
            children: [
              if (state != null) ...[
                SailStatusDot(
                  tone: state == 'Node starting'
                      ? SailStatusTone.warning
                      : state.contains('failed')
                      ? SailStatusTone.error
                      : SailStatusTone.neutral,
                ),
                const SizedBox(width: SailStyleValues.padding08),
                Expanded(
                  child: SailText.secondary12(state, overflow: TextOverflow.ellipsis, maxLines: 1),
                ),
              ] else ...[
                const Spacer(),
                for (final (n, segment) in segments.indexed) ...[if (n > 0) const DividerDot(), segment],
              ],
            ],
          ),
        );
      },
    );
  }
}
