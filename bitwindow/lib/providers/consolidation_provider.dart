import 'dart:async';

import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/consolidation.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:collection/collection.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/gen/consolidation/v1/consolidation.pb.dart' as pb;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show GetTransactionDetailsResponse;
import 'package:sidechain_core/providers/bitcoin_conf_provider.dart';
import 'package:sidechain_core/providers/network_scoped.dart';
import 'package:sidechain_core/providers/wallet_reader_provider.dart';
import 'package:sidechain_core/rpcs/bitwindow_api.dart';
import 'package:sidechain_core/rpcs/orchestrator_rpc.dart';
import 'package:sidechain_core/rpcs/orchestrator_wallet_rpc.dart';

enum ConsolidationRunStatus {
  /// The run waits for the runs before it.
  queued,

  /// BitWindow freezes the coins and broadcasts the transaction.
  sending,

  /// The transaction sits in the mempool and the coins stay frozen.
  pending,

  /// A block holds the transaction and the coins are gone.
  confirmed,

  /// The send failed. BitWindow unfroze the coins.
  failed,

  /// The user stopped the consolidation before this run started.
  stopped,
}

/// One transaction of a consolidation plan, and what happened to it.
class ConsolidationRun {
  /// The id of the stored run. Empty until bitwindowd stores it.
  String id;
  final int index;
  final List<String> outpoints;
  final int coinCount;
  int vbytes;
  int outputSats;

  ConsolidationRunStatus status;

  /// The wallet address the run pays to. Null before its send.
  String? address;
  String? txid;
  String? error;

  /// True while this run's coins carry a freeze mark.
  bool coinsFrozen;

  /// True when bitwindowd does not hold the newest state of this run.
  bool unsaved = false;

  ConsolidationRun({
    this.id = '',
    required this.index,
    required this.outpoints,
    required this.coinCount,
    required this.vbytes,
    required this.outputSats,
    this.status = ConsolidationRunStatus.queued,
    this.address,
    this.txid,
    this.error,
    this.coinsFrozen = false,
  });

  factory ConsolidationRun.fromProto(int index, pb.Run run) => ConsolidationRun(
    id: run.id,
    index: index,
    outpoints: run.outpoints.toList(),
    coinCount: run.outpoints.length,
    vbytes: run.vbytes.toInt(),
    outputSats: run.outputSats.toInt(),
    status: _statuses.entries.firstWhere((e) => e.value == run.status).key,
    address: run.address.isEmpty ? null : run.address,
    txid: run.txid.isEmpty ? null : run.txid,
    error: run.error.isEmpty ? null : run.error,
    coinsFrozen: run.coinsFrozen,
  );

  static const Map<ConsolidationRunStatus, pb.RunStatus> _statuses = {
    ConsolidationRunStatus.queued: pb.RunStatus.RUN_STATUS_QUEUED,
    ConsolidationRunStatus.sending: pb.RunStatus.RUN_STATUS_SENDING,
    ConsolidationRunStatus.pending: pb.RunStatus.RUN_STATUS_PENDING,
    ConsolidationRunStatus.confirmed: pb.RunStatus.RUN_STATUS_CONFIRMED,
    ConsolidationRunStatus.failed: pb.RunStatus.RUN_STATUS_FAILED,
    ConsolidationRunStatus.stopped: pb.RunStatus.RUN_STATUS_STOPPED,
  };

  pb.Run toProto() => pb.Run(
    id: id,
    outpoints: outpoints,
    status: _statuses[status],
    vbytes: Int64(vbytes),
    outputSats: Int64(outputSats),
    address: address ?? '',
    txid: txid ?? '',
    error: error ?? '',
    coinsFrozen: coinsFrozen,
  );

  /// A run that will not broadcast again can give its coins back. A queued or
  /// sending run may not: the loop broadcasts it later without a new freeze,
  /// so the coins must stay reserved until then.
  ///
  /// A stopped run normally releases on its own. It reaches here only when
  /// that release failed, and those coins must still have a way back.
  bool get canUnfreeze =>
      coinsFrozen &&
      (status == ConsolidationRunStatus.pending ||
          status == ConsolidationRunStatus.failed ||
          status == ConsolidationRunStatus.stopped);
}

/// Runs a [ConsolidationPlan] one transaction at a time and tracks each one.
///
/// bitwindowd stores each run together with the freeze marks of its coins, so
/// the runs come back after a restart.
class ConsolidationProvider extends ChangeNotifier implements NetworkScoped {
  BitwindowRPC get _rpc => GetIt.I.get<BitwindowRPC>();
  OrchestratorWalletRPC get _wallet => GetIt.I.get<OrchestratorRPC>().wallet;
  CoinSelectionProvider get _coinSelection => GetIt.I.get<CoinSelectionProvider>();
  TransactionProvider get _transactions => GetIt.I.get<TransactionProvider>();
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();
  BitcoinConfProvider get _conf => GetIt.I.get<BitcoinConfProvider>();

  /// The chain the backend serves now. It changes before the reset callbacks
  /// run, so a write guard reads it instead of a reset counter.
  ///
  /// Every eCash fork carries the same network value, so the fork id joins it.
  /// Without that, a switch between two forks reads as no change at all.
  String get _chain => '${_conf.network.name}/${_conf.ecashNetworkId}';
  Logger get _log => GetIt.I.get<Logger>();

  List<ConsolidationRun> runs = [];
  bool running = false;
  bool _stopRequested = false;

  /// Rises on every active wallet change. The database stays the same, so
  /// cleanup still works after one.
  int _walletGeneration = 0;

  /// The wallet the current runs belong to.
  String? _walletId;

  /// Runs of a chain and wallet the user left. Their loop can still end, and a
  /// network switch puts the old chain's database out of reach, so the newest
  /// state of these runs can live here only.
  final Map<String, List<ConsolidationRun>> _runsByOwner = {};

  /// The chain and wallet [runs] belongs to.
  String? _runsOwner;

  /// The chain and wallet whose stored runs this provider read.
  String? _loadedOwner;
  String? _loadingOwner;

  /// Why the stored runs of the active wallet did not read.
  String? loadError;

  ConsolidationProvider() {
    _rpc.addListener(_load);
    _transactions.addListener(_onTransactions);
    _walletReader.addListener(_onActiveWalletChanged);
    _walletId = _walletReader.activeWalletId;
    _load();
  }

  @override
  void dispose() {
    _rpc.removeListener(_load);
    _transactions.removeListener(_onTransactions);
    _walletReader.removeListener(_onActiveWalletChanged);
    super.dispose();
  }

  /// Reads the stored runs of the active wallet one time.
  Future<void> _load() async {
    final owner = _ownerKey;
    final walletId = _walletId;
    if (walletId == null || _loadedOwner == owner || _loadingOwner == owner) {
      return;
    }
    _loadingOwner = owner;
    try {
      final stored = await _rpc.consolidation.listRuns(walletId);
      if (_ownerKey != owner || _loadedOwner == owner) {
        return;
      }
      runs = stored.mapIndexed(ConsolidationRun.fromProto).toList();
      _runsOwner = owner;
      _loadedOwner = owner;
      loadError = null;
      _settleInterruptedRuns();
      notifyListeners();
      _syncConfirmations();
    } catch (e) {
      if (_ownerKey == owner && _loadedOwner != owner) {
        loadError = errorText(e);
        notifyListeners();
      }
    } finally {
      if (_loadingOwner == owner) {
        _loadingOwner = null;
      }
    }
  }

  /// Ends the stored runs that no loop drives any more.
  void _settleInterruptedRuns() {
    for (final run in runs) {
      switch (run.status) {
        case ConsolidationRunStatus.queued:
          run.status = ConsolidationRunStatus.stopped;
        case ConsolidationRunStatus.sending:
          run.status = ConsolidationRunStatus.failed;
          run.error = _joinError(run.error, 'BitWindow closed during this send.\n$_nodeMayHoldIt');
          run.coinsFrozen = true;
        default:
          continue;
      }
      unawaited(_saveOrShow(run));
    }
  }

  static const String _nodeMayHoldIt =
      'The coins stay frozen, because the node may still hold the transaction. '
      'Unfreeze them once you know it does not.';

  /// A run holds one wallet's coins and one wallet's id. Another wallet must
  /// not see those runs, and the loop must not send from the old wallet.
  void _onActiveWalletChanged() {
    final active = _walletReader.activeWalletId;
    if (active == _walletId) {
      return;
    }
    _walletId = active;
    _walletGeneration++;
    _reset();
  }

  /// Outpoints a transaction still waits to spend. The loop broadcasts a
  /// queued transaction without a new freeze, so releasing one of its coins
  /// elsewhere would break that send.
  Set<String> get reservedOutpoints => {
    for (final run in runs)
      if (run.coinsFrozen &&
          (run.status == ConsolidationRunStatus.queued || run.status == ConsolidationRunStatus.sending))
        ...run.outpoints,
  };

  /// Transactions of this wallet that wait for a block, but that the node
  /// dropped from its mempool.
  Set<String> _droppedTxids = {};

  /// True when the node dropped the transaction of [run] from its mempool.
  bool isDropped(ConsolidationRun run) =>
      run.status == ConsolidationRunStatus.pending && _droppedTxids.contains(run.txid);

  /// Gives the dropped transaction of [run] to the node again. A failure shows
  /// on the run.
  Future<void> sendAgain(ConsolidationRun run) async {
    final walletId = _walletId;
    final txid = run.txid;
    if (walletId == null || txid == null) {
      return;
    }
    run.error = _dropLine(run.error, _sendAgainFailed);
    notifyListeners();
    try {
      await _wallet.sendAgain(walletId: walletId, txid: txid);
    } catch (e) {
      run.error = _joinError(run.error, '$_sendAgainFailed${errorText(e)}');
      notifyListeners();
      return;
    }
    await _transactions.fetch();
  }

  static const String _sendAgainFailed = 'BitWindow could not send the transaction again: ';

  int get sentCount => runs.where((r) => r.txid != null).length;
  int get confirmedCount => runs.where((r) => r.status == ConsolidationRunStatus.confirmed).length;
  int get failedCount => runs.where((r) => r.status == ConsolidationRunStatus.failed).length;

  /// Why no new plan can start, or null when one can.
  ///
  /// The runs of the last plan carry its transaction ids, its confirmation
  /// tracking, and its Unfreeze actions. A new plan replaces that list, so
  /// the old one must settle first.
  String? get startBlockReason {
    if (running) {
      return 'A consolidation runs.';
    }
    if (loadError != null) {
      return 'BitWindow could not read the last consolidation: $loadError';
    }
    if (_loadedOwner != _ownerKey) {
      return 'BitWindow reads the last consolidation.';
    }
    if (runs.any((r) => r.status == ConsolidationRunStatus.pending || r.coinsFrozen)) {
      return 'The last consolidation still waits. Let it confirm, or unfreeze its coins, before you start another.';
    }
    return null;
  }

  /// Broadcasts every transaction of [plan]. Each run freezes its coins before
  /// the send, and unfreezes them again when the send fails.
  Future<void> start({required String walletId, required ConsolidationPlan plan}) async {
    final blocked = startBlockReason;
    if (blocked != null) {
      throw StateError(blocked);
    }
    if (plan.isEmpty) {
      throw ArgumentError.value(plan, 'plan', 'holds no transaction');
    }

    runs = plan.batches
        .mapIndexed(
          (index, batch) => ConsolidationRun(
            index: index,
            outpoints: batch.outpoints,
            coinCount: batch.inputs.length,
            vbytes: batch.vbytes,
            outputSats: batch.outputSats,
          ),
        )
        .toList();
    _runsOwner = _ownerKey;
    running = true;
    _stopRequested = false;
    notifyListeners();

    // Hold the list and the guards. A network or wallet change replaces them,
    // and this loop must not touch the new state.
    final active = runs;
    final chain = _chain;
    final walletGeneration = _walletGeneration;

    // Freeze every coin of the plan before the first broadcast. A coin of a
    // queued transaction is already committed, so the Send tab must not offer
    // it while an earlier transaction goes out.
    try {
      final queued = [for (final run in active) run.toProto()..coinsFrozen = true];
      final ids = await _rpc.consolidation.replaceRuns(walletId, queued);
      for (final (i, run) in active.indexed) {
        run.id = ids[i];
        run.coinsFrozen = true;
      }
    } catch (e) {
      for (final run in active) {
        run.status = ConsolidationRunStatus.failed;
        run.error = errorText(e);
      }
      _finish(active);
      return;
    }

    try {
      await _coinSelection.refresh();
      for (var i = 0; i < active.length; i++) {
        if (_chain != chain || _walletGeneration != walletGeneration) {
          return;
        }
        if (_stopRequested) {
          active[i].status = ConsolidationRunStatus.stopped;
          notifyListeners();
          continue;
        }
        await _send(walletId, active[i], plan.batches[i]);
      }
    } finally {
      // A run that never broadcast gives its coins back.
      await _releaseUnsentRuns(active, chain);
      if (_finish(active) && _chain == chain && _walletGeneration == walletGeneration) {
        await _coinSelection.fetch();
        await _transactions.fetch();
      }
    }
  }

  /// Hands the shared state back, but only while [active] is still the list
  /// this provider tracks. A reset gives it to a replacement run, and a loop
  /// that ends late must not take it from that run.
  bool _finish(List<ConsolidationRun> active) {
    if (!identical(runs, active)) {
      return false;
    }
    running = false;
    notifyListeners();
    return true;
  }

  /// Unfreezes every run that still waits or stopped before it sent. A network
  /// change puts the metadata database out of reach, so nothing happens then.
  Future<void> _releaseUnsentRuns(List<ConsolidationRun> runs, String chain) async {
    for (final run in runs) {
      final unsent = run.status == ConsolidationRunStatus.queued || run.status == ConsolidationRunStatus.stopped;
      if (!unsent || !run.coinsFrozen) {
        continue;
      }

      // Each unfreeze awaits, so the chain can move between two of them. A run
      // this cannot release still records itself, or a queued run comes back
      // frozen with no action at all.
      if (_chain != chain) {
        run.status = ConsolidationRunStatus.failed;
        run.error = _frozenOnTheOldChain;
        run.unsaved = true;
        continue;
      }
      await _stop(run);
    }
    notifyListeners();
  }

  static const String _frozenOnTheOldChain =
      'The chain changed before this transaction went out. '
      'The coins stay frozen on the old chain, so unfreeze them there.';

  /// Drops every run when the user changes network. The coins of a broadcast
  /// transaction stay frozen in the old network's database, where they belong.
  @override
  Future<void> onNetworkChanged() async => _reset();

  /// Ends the current run loop and drops its runs.
  void _reset() {
    _stopRequested = true;

    // Park the old records under the chain and wallet they belong to, and
    // pick up whatever the new one left behind.
    final previousOwner = _runsOwner;
    if (previousOwner != null && runs.isNotEmpty) {
      _runsByOwner[previousOwner] = runs;
    }
    _runsOwner = _ownerKey;
    final parked = _runsByOwner.remove(_ownerKey);
    runs = parked ?? [];
    _loadedOwner = parked == null ? null : _ownerKey;
    loadError = null;

    running = false;
    notifyListeners();

    _saveUnsavedRuns();
    _load();
  }

  /// Runs belong to one chain and one wallet together.
  String get _ownerKey => '$_chain|$_walletId';

  /// Gives the coins of a stuck run back to the wallet. The transaction may
  /// still confirm, so the user takes that risk on purpose.
  ///
  /// A failed write keeps the coins marked and the action on the run, and the
  /// run shows the error.
  Future<void> unfreeze(ConsolidationRun run) async {
    try {
      await _save(run, frozen: false);
    } catch (e) {
      run.error = _joinError(_dropLine(run.error, _unfreezeFailed), '$_unfreezeFailed${errorText(e)}');
      notifyListeners();
      return;
    }
    run.error = _dropLine(_dropLine(run.error, _unfreezeFailed), _nodeMayHoldIt);
    // The transaction may confirm while the writes run. A confirmed run must
    // not read as failed, because nothing promotes it back.
    if (run.status == ConsolidationRunStatus.pending) {
      run.status = ConsolidationRunStatus.failed;
      run.error = 'You unfroze the coins. The transaction may still confirm.';
    }
    notifyListeners();
    await _saveOrShow(run);
  }

  /// Points the run of [oldTxid] at [newTxid], the transaction that replaced
  /// it from the bump dialog. An Electrum history drops the replaced
  /// transaction and names no replacement, so the list cannot show it.
  Future<void> followReplacement({required String walletId, required String oldTxid, required String newTxid}) async {
    final run = runs.firstWhereOrNull((r) => r.txid == oldTxid);
    if (run == null || walletId != _walletId) {
      return;
    }
    await _follow(run, newTxid);
  }

  /// Points [run] at [txid], the transaction that took the place of its own.
  ///
  /// A fee bump or a cancel pays the coins back to this wallet, so the run
  /// waits for it. A transaction that pays nothing to this wallet spent a coin
  /// of the run elsewhere, so the run ends and its other coins come back.
  Future<void> _follow(ConsolidationRun run, String txid) async {
    final walletId = _walletId;
    if (walletId == null) {
      return;
    }
    run.txid = txid;
    // A confirmed run that lost its block holds its coins again while it waits.
    run.coinsFrozen = run.coinsFrozen || run.status == ConsolidationRunStatus.confirmed;
    run.status = ConsolidationRunStatus.pending;
    notifyListeners();
    final paysThisWallet = await _readDetails(walletId, run, txid);
    if (run.txid != txid) {
      return;
    }
    if (paysThisWallet == false) {
      run.status = ConsolidationRunStatus.failed;
      run.error = _spentElsewhere;
      try {
        await _save(run, frozen: false);
      } catch (e) {
        run.error = _joinError(_dropLine(run.error, _unfreezeFailed), '$_unfreezeFailed${errorText(e)}');
      }
      notifyListeners();
      return;
    }
    _syncConfirmations();
    await _saveOrShow(run);
  }

  static const String _spentElsewhere =
      'Another transaction spent a coin of this run and paid nothing to this wallet. '
      'BitWindow unfroze the other coins.';

  /// Stops the consolidation after the transaction that runs now.
  void requestStop() {
    _stopRequested = true;
    notifyListeners();
  }

  Future<void> clear() async {
    if (running) {
      throw StateError('a consolidation still runs');
    }
    // These runs are the only record of the coins they hold. Dropping them
    // would leave those coins frozen with nothing to release them.
    if (runs.any((r) => r.coinsFrozen)) {
      throw StateError('some coins are still frozen. Unfreeze them before you clear these runs.');
    }
    final cleared = runs;
    try {
      final walletId = _walletId;
      if (walletId != null) {
        await _rpc.consolidation.replaceRuns(walletId, []);
      }
    } catch (e) {
      cleared.first.error = _joinError(_dropLine(cleared.first.error, _clearFailed), '$_clearFailed${errorText(e)}');
      notifyListeners();
      return;
    }
    if (identical(runs, cleared)) {
      runs = [];
    }
    notifyListeners();
  }

  static const String _clearFailed = 'BitWindow could not clear the runs: ';

  Future<void> _send(String walletId, ConsolidationRun run, ConsolidationBatch batch) async {
    final chain = _chain;
    final walletGeneration = _walletGeneration;

    run.status = ConsolidationRunStatus.sending;
    notifyListeners();

    final String address;
    try {
      // start() froze every coin of the plan already.
      address = (await _wallet.getNewAddress(walletId, addressType: addressTypeFor(batch.destinationKind))).address;
    } catch (e) {
      // Nothing reached the node yet, so the coins go back.
      await _failAndUnfreeze(run, chain, e);
      return;
    }

    run.address = address;

    // A change here cancels the send before any broadcast.
    if (_chain != chain) {
      // The metadata database moved out of reach. Writing would put the old
      // chain's outpoints into the new one, so the freezes stay.
      //
      // The run still has to record what happened. A run parked as sending
      // has no action at all, so the user could never release these coins
      // after returning to this chain.
      run.status = ConsolidationRunStatus.failed;
      run.error = _frozenOnTheOldChain;
      run.unsaved = true;
      notifyListeners();
      return;
    }
    if (_walletGeneration != walletGeneration) {
      // The same database still holds these outpoints, so give the coins back.
      await _stop(run);
      return;
    }

    // The orchestrator refuses to spend a frozen coin, so the run releases its
    // own coins just before its own broadcast.
    try {
      await _save(run, frozen: false);
    } catch (e) {
      run.status = ConsolidationRunStatus.failed;
      run.error = 'BitWindow could not release the coins for the send: ${errorText(e)}';
      notifyListeners();
      await _saveOrShow(run);
      return;
    }
    if (_chain != chain) {
      run.status = ConsolidationRunStatus.failed;
      run.error = 'The chain changed before the send. BitWindow did not send this transaction.';
      run.unsaved = true;
      notifyListeners();
      return;
    }
    if (_walletGeneration != walletGeneration) {
      await _stop(run);
      return;
    }

    String? sentTxid;
    try {
      final response = await _wallet.sendTransaction(
        walletId: walletId,
        destinations: {address: batch.inputSats},
        feeRateSatPerVbyte: batch.feeRateSatPerVbyte.toDouble(),
        subtractFeeFromAmount: true,
        requiredInputs: batch.inputs,
      );

      // Record the result even when the chain or wallet moved. This writes to
      // the run alone, never to a database, and a run parked as sending has no
      // action at all: it cannot unfreeze, clear, or start another plan.
      sentTxid = response.txid;
      run.txid = sentTxid;
      run.status = ConsolidationRunStatus.pending;
    } catch (e) {
      // A lost reply does not mean a lost transaction. The node may hold it,
      // so the coins freeze again and the user releases them on purpose.
      run.status = ConsolidationRunStatus.failed;
      run.error = '${errorText(e)}\n$_nodeMayHoldIt';
    }
    notifyListeners();
    await _freezeAgain(run, chain);
    if (sentTxid == null) {
      _syncConfirmations();
    } else if (_chain == chain) {
      await _readDetails(walletId, run, sentTxid);
      await _saveOrShow(run);
    }
  }

  /// Reads the real size and output of the transaction [txid] of [run]. A
  /// replacement can add a coin and its change, which are not part of the run.
  ///
  /// Returns whether the transaction pays this wallet, or null when the read failed.
  Future<bool?> _readDetails(String walletId, ConsolidationRun run, String txid) async {
    try {
      final details = (await _wallet.getTransactionDetails(walletId: walletId, txid: txid)).details;
      return _applyDetails(run, details);
    } catch (error) {
      run.error = _joinError(run.error, errorText(error));
      notifyListeners();
      return null;
    }
  }

  /// Puts the size and output of [details] on [run]. Returns whether the
  /// transaction pays this wallet.
  bool _applyDetails(ConsolidationRun run, GetTransactionDetailsResponse details) {
    final merged = details.outputs.where((o) => o.address == run.address);
    final paid = merged.isEmpty ? details.outputs.where((o) => o.isMine) : merged;
    if (paid.isEmpty) {
      return false;
    }
    run.outputSats = paid.fold(0, (sum, o) => sum + o.valueSats.toInt());
    run.vbytes = details.vsizeVbytes;
    notifyListeners();
    return true;
  }

  /// Failed runs that [_adopt] reads now.
  final Set<ConsolidationRun> _adopting = {};

  /// Gives each failed run with no txid the wallet transaction that pays its
  /// address. A run gets a new address of its own, so only its send pays it.
  void _adoptLostSends() {
    for (final run in runs) {
      final address = run.address;
      if (run.status != ConsolidationRunStatus.failed ||
          run.txid != null ||
          address == null ||
          address.isEmpty ||
          _adopting.contains(run)) {
        continue;
      }
      final txids = [
        for (final t in _transactions.walletTransactions)
          if (t.payments.any((p) => p.address == address)) t.txid,
      ];
      if (txids.isEmpty) {
        continue;
      }
      _adopting.add(run);
      unawaited(_adopt(run, txids).whenComplete(() => _adopting.remove(run)));
    }
  }

  /// Moves the failed [run] to the first of [txids] that spends a coin of the
  /// run: the node took the send, and only its reply got lost. A run whose
  /// coins the user released takes only a transaction a block holds.
  Future<void> _adopt(ConsolidationRun run, List<String> txids) async {
    final walletId = _walletId;
    if (walletId == null) {
      return;
    }
    final owner = _ownerKey;
    for (final txid in txids) {
      final GetTransactionDetailsResponse details;
      try {
        details = (await _wallet.getTransactionDetails(walletId: walletId, txid: txid)).details;
      } catch (error) {
        final text = errorText(error);
        run.error = _joinError(_dropLine(run.error, text), text);
        notifyListeners();
        return;
      }
      if (_ownerKey != owner ||
          !runs.contains(run) ||
          run.txid != null ||
          run.status != ConsolidationRunStatus.failed) {
        return;
      }
      final spendsRun = details.inputs.any((i) => run.outpoints.contains('${i.prevTxid}:${i.prevVout}'));
      if (!spendsRun) {
        continue;
      }
      if (!run.coinsFrozen && details.confirmations <= 0) {
        return;
      }
      run.txid = txid;
      run.status = ConsolidationRunStatus.pending;
      run.error = null;
      _applyDetails(run, details);
      notifyListeners();
      _syncConfirmations();
      await _saveOrShow(run);
      return;
    }
  }

  /// Puts back the freeze a run released for its own broadcast. The coins stay
  /// frozen until a block holds the transaction.
  Future<void> _freezeAgain(ConsolidationRun run, String chain) async {
    if (_chain != chain) {
      run.error = _joinError(run.error, 'The chain changed before BitWindow could freeze the coins again.');
      run.unsaved = true;
      notifyListeners();
      return;
    }
    try {
      await _save(run, frozen: true);
    } catch (e) {
      run.error = _joinError(run.error, 'BitWindow could not freeze the coins again: ${errorText(e)}');
      _log.e('consolidation run ${run.index + 1}: freeze after the send: $e');
    }
    notifyListeners();
  }

  /// Marks a run failed and gives its coins back. Only for a failure before
  /// the broadcast, where no transaction can exist.
  Future<void> _failAndUnfreeze(ConsolidationRun run, String chain, Object error) async {
    // Record first, always. A guard protects a database write, never the run's
    // own record: a run with no record has no action, and its coins no way out.
    run.status = ConsolidationRunStatus.failed;
    run.error = errorText(error);

    // A chain change moves the metadata database. Unfreezing would write the
    // old chain's outpoints into the new one, so the coins stay marked there.
    if (_chain != chain) {
      run.error = '${run.error}\n$_frozenOnTheOldChain';
      run.unsaved = true;
      notifyListeners();
      return;
    }

    try {
      await _save(run, frozen: false);
    } catch (unfreezeError) {
      run.error = '${run.error}\nBitWindow could not unfreeze the coins: ${errorText(unfreezeError)}';
      _log.e('consolidation run ${run.index + 1}: unfreeze after a failed freeze: $unfreezeError');
    }
    notifyListeners();
  }

  /// Stores the run, and the freeze marks of its coins as [frozen] says. It
  /// throws when the write fails, and the run keeps its old marks.
  ///
  /// The Send tab filters coins through the metadata cache, so the cache
  /// refreshes when the marks change.
  Future<void> _save(ConsolidationRun run, {bool? frozen}) async {
    final marks = frozen ?? run.coinsFrozen;
    try {
      await _rpc.consolidation.saveRun(run.toProto()..coinsFrozen = marks);
    } catch (_) {
      run.unsaved = true;
      rethrow;
    }
    run.unsaved = false;
    // A block can take the transaction during the write.
    run.coinsFrozen = marks && run.status != ConsolidationRunStatus.confirmed;
    await _coinSelection.refresh();
  }

  /// Stores the run. A stopped run gives its coins back. A failure shows on the run.
  Future<void> _saveOrShow(ConsolidationRun run) async {
    run.error = _dropLine(_dropLine(run.error, _saveFailed), _unfreezeFailed);
    try {
      await _save(run, frozen: run.status == ConsolidationRunStatus.stopped ? false : null);
    } catch (e) {
      run.error = _joinError(run.error, '$_saveFailed${errorText(e)}');
      _log.e('consolidation run ${run.index + 1}: save: $e');
    }
    notifyListeners();
  }

  static const String _saveFailed = 'BitWindow could not save this run: ';

  /// Stops a run that did not broadcast, and gives its coins back.
  Future<void> _stop(ConsolidationRun run) async {
    run.status = ConsolidationRunStatus.stopped;
    try {
      await _save(run, frozen: false);
    } catch (e) {
      // The coins stay marked, so the run keeps its Unfreeze action.
      run.error = _joinError(_dropLine(run.error, _unfreezeFailed), '$_unfreezeFailed${errorText(e)}');
    }
    notifyListeners();
  }

  static String _joinError(String? first, String second) => first == null ? second : '$first\n$second';

  static const String _unfreezeFailed = 'BitWindow could not unfreeze the coins: ';

  /// [error] without its lines that start with [prefix], or null when no line stays.
  static String? _dropLine(String? error, String prefix) {
    if (error == null) {
      return null;
    }
    final kept = error.split('\n').where((line) => !line.startsWith(prefix)).join('\n');
    return kept.isEmpty ? null : kept;
  }

  /// Moves each waiting run to the transaction that took the place of its own,
  /// whoever made it: the bump dialog, the console, or another wallet.
  void _followReplacements() {
    final replacements = _transactions.replacements;
    if (replacements.isEmpty) {
      return;
    }
    for (final run in runs) {
      final txid = run.txid;
      if (txid == null ||
          (run.status != ConsolidationRunStatus.pending && run.status != ConsolidationRunStatus.confirmed)) {
        continue;
      }
      final newest = _newestReplacement(txid, replacements);
      if (newest != txid) {
        unawaited(_follow(run, newest));
      }
    }
  }

  /// The end of the chain of replacements that starts at [txid], or [txid]
  /// when the chain runs in a circle.
  static String _newestReplacement(String txid, Map<String, String> replacements) {
    final seen = {txid};
    var newest = txid;
    for (var next = replacements[newest]; next != null; next = replacements[newest]) {
      if (!seen.add(next)) {
        return txid;
      }
      newest = next;
    }
    return newest;
  }

  void _syncDropped() {
    if (_transactions.walletTransactions.isEmpty) {
      return;
    }
    final dropped = {
      for (final tx in _transactions.walletTransactions)
        if (tx.notInMempool && !tx.abandoned) tx.txid,
    };
    if (setEquals(dropped, _droppedTxids)) {
      return;
    }
    _droppedTxids = dropped;
    notifyListeners();
  }

  void _onTransactions() {
    _load();
    _syncConfirmations();
    if (!running) {
      _saveUnsavedRuns();
    }
  }

  /// Stores the runs whose last write failed, for example because drivechaind
  /// was not up after a restart.
  void _saveUnsavedRuns() {
    for (final run in runs.where((r) => r.unsaved)) {
      unawaited(_saveOrShow(run));
    }
  }

  void _syncConfirmations() {
    _followReplacements();
    _syncDropped();

    // An empty list carries no information. Reading it as "nothing confirms"
    // would revert every run on each refetch.
    if (runs.isEmpty || _transactions.walletTransactions.isEmpty) {
      return;
    }
    _adoptLostSends();

    final confirmed = <String>{};
    final known = <String>{};
    for (final tx in _transactions.walletTransactions) {
      known.add(tx.txid);
      if (tx.hasConfirmationTime() && tx.confirmationTime.height > 0) {
        confirmed.add(tx.txid);
      }
    }

    final changed = <ConsolidationRun>[];
    for (final run in runs) {
      final txid = run.txid;
      if (txid == null) {
        continue;
      }
      final holdsIt = confirmed.contains(txid);

      if (run.status == ConsolidationRunStatus.pending && holdsIt) {
        run.status = ConsolidationRunStatus.confirmed;
        // A block holds the transaction, so the coins are spent. There is
        // nothing left to unfreeze.
        run.coinsFrozen = false;
        changed.add(run);
      } else if (run.status == ConsolidationRunStatus.confirmed && known.contains(txid) && !holdsIt) {
        // The list still carries the transaction, and it lost its block, so a
        // reorganisation moved it. Its coins may carry a freeze mark again.
        //
        // A transaction that fell out of the list says nothing: the history
        // is bounded, and an old consolidation ages out of it.
        run.status = ConsolidationRunStatus.pending;
        run.coinsFrozen = true;
        changed.add(run);
      }
    }

    if (changed.isEmpty) {
      return;
    }
    notifyListeners();
    for (final run in changed) {
      unawaited(_saveOrShow(run));
    }
  }
}
