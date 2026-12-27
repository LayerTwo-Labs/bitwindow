import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/sidechain_core.dart';

class SidechainTransactionsProvider extends ChangeNotifier {
  final SidechainRPC rpc;
  Logger get log => GetIt.I.get<Logger>();

  List<CoreTransaction> sidechainTransactions = [];
  List<SidechainUTXO> utxos = [];
  bool initialized = false;

  /// True once the node listed the UTXOs one time. [utxos] stays empty before that.
  bool utxosLoaded = false;

  /// Why the last read of a list failed, or null.
  String? historyError;
  String? utxosError;

  /// The active wallet at the last good read of each list.
  String? _walletId;
  String? _utxosWalletId;

  final WalletReaderProvider? _wallets = GetIt.I.isRegistered<WalletReaderProvider>()
      ? GetIt.I.get<WalletReaderProvider>()
      : null;
  String? _seenWalletId;

  String? get _activeWalletId => _wallets?.activeWalletId;

  /// False while [sidechainTransactions] comes from the wallet that was active before.
  bool get ofActiveWallet => initialized && _walletId == _activeWalletId;

  /// False until [utxos] comes from the active wallet.
  bool get utxosOfActiveWallet => utxosLoaded && _utxosWalletId == _activeWalletId;

  /// [rpc] defaults to the sidechain RPC in GetIt.
  SidechainTransactionsProvider({SidechainRPC? rpc}) : rpc = rpc ?? GetIt.I.get<SidechainRPC>() {
    this.rpc.addListener(fetch);
    _seenWalletId = _activeWalletId;
    _wallets?.addListener(_onWallet);
    fetch();
  }

  void _onWallet() {
    if (_seenWalletId == _activeWalletId) {
      return;
    }
    _seenWalletId = _activeWalletId;
    notifyListeners();
    unawaited(fetch());
  }

  /// Reads again on each new block of the parent chain or of the sidechain, and when [balance] changes.
  /// The returned function stops it.
  VoidCallback follow(SyncProvider sync, BalanceProvider balance) {
    double? height() => sync.sidechainSyncInfo(rpc.chain)?.progressCurrent;
    var last = height();
    void onSync() {
      final next = height();
      if (next != last) {
        last = next;
        unawaited(fetch());
      }
    }

    void onBlock(int _) => unawaited(fetch());
    sync.addListener(onSync);
    sync.onNewBlock(onBlock);
    balance.addListener(fetch);
    return () {
      sync.removeListener(onSync);
      sync.offNewBlock(onBlock);
      balance.removeListener(fetch);
    };
  }

  bool _isFetching = false;
  bool _disposed = false;
  // call this function from anywhere to refetch transaction list
  Future<void> fetch() async {
    if (_isFetching) {
      return;
    }
    _isFetching = true;

    var newSidechainTransactions = sidechainTransactions;
    var newUTXOs = utxos;
    final newInitialized = true;
    final readWalletId = _activeWalletId;

    var newWalletId = readWalletId;
    var newUtxosWalletId = readWalletId;
    String? newHistoryError;
    String? newUtxosError;

    try {
      newSidechainTransactions = (await rpc.listTransactions()).reversed.toList();
    } catch (e) {
      if (rpc.listsTransactions) {
        newWalletId = _walletId;
        newHistoryError = 'Could not read the transactions: $e';
      }
      log.e('could not fetch sidechain transactions: $e');
    }

    var newUTXOsLoaded = utxosLoaded;
    try {
      newUTXOs = await rpc.listUTXOs();
      newUTXOsLoaded = true;
    } catch (e) {
      newUtxosWalletId = _utxosWalletId;
      newUtxosError = 'Could not read the UTXOs: $e';
      log.e('could not fetch UTXOs: $e');
    }

    if (_disposed) {
      return;
    }
    if (_dataHasChanged(newSidechainTransactions, newUTXOs, newInitialized) ||
        newUTXOsLoaded != utxosLoaded ||
        newWalletId != _walletId ||
        newUtxosWalletId != _utxosWalletId ||
        newHistoryError != historyError ||
        newUtxosError != utxosError) {
      _walletId = newWalletId;
      _utxosWalletId = newUtxosWalletId;
      historyError = newHistoryError;
      utxosError = newUtxosError;
      sidechainTransactions = newSidechainTransactions;
      utxos = newUTXOs;
      initialized = newInitialized;
      utxosLoaded = newUTXOsLoaded;
      notifyListeners();
    }

    _isFetching = false;
    if (!_disposed && readWalletId != _activeWalletId) {
      await fetch();
    }
  }

  bool _dataHasChanged(
    List<CoreTransaction> newSidechainTransactions,
    List<SidechainUTXO> newUTXOs,
    bool newInitialized,
  ) {
    if (newInitialized != initialized) {
      return true;
    }

    if (!listEquals(sidechainTransactions, newSidechainTransactions)) {
      return true;
    }

    if (!listEquals(utxos, newUTXOs)) {
      return true;
    }

    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    rpc.removeListener(fetch);
    _wallets?.removeListener(_onWallet);
    super.dispose();
  }
}
