import 'package:sidechain_core/providers/network_scoped.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/classes/rpc_connection.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/providers/node_mode_provider.dart';
import 'package:sidechain_core/providers/sync_provider.dart';
import 'package:sidechain_core/providers/wallet_reader_provider.dart';
import 'package:sidechain_core/rpcs/bitwindow_api.dart';

/// Whether the chain holds other coins for [check] than the app shows.
bool fundingChanged(Cheque check, CheckChequeFundingResponse chain) {
  final swept = check.sweptTxid.isNotEmpty;
  if (chain.fundedTxids.isEmpty) {
    return !swept && check.fundedTxids.isNotEmpty;
  }
  return swept ||
      check.funded != chain.funded ||
      check.actualAmountSats != chain.actualAmountSats ||
      !setEquals(check.fundedTxids.toSet(), chain.fundedTxids.toSet());
}

class CheckProvider extends ChangeNotifier implements NetworkScoped {
  @override
  Future<void> onNetworkChanged() async {
    clear();
  }

  final Logger log = Logger(level: Level.debug);
  final BitwindowRPC _bitwindowRPC = GetIt.I.get<BitwindowRPC>();
  final WalletReaderProvider _walletReader = GetIt.I.get<WalletReaderProvider>();
  SyncProvider get _syncProvider => GetIt.I.get<SyncProvider>();

  List<Cheque> _checks = [];
  bool _isLoading = false;
  String? modelError;
  (List<Cheque>, String?) _shown = (const [], null);

  List<Cheque> get checks => _checks;
  bool get isLoading => _isLoading;

  Timer? _unfundedPollTimer;
  final SyncedTipWatch _tip = SyncedTipWatch();

  CheckProvider() {
    _syncProvider.addListener(_onNewBlock);
    _walletReader.addListener(_onWalletChanged);
    _init();
  }

  Future<void> _init() async {
    await fetch();
    _startUnfundedPolling();
  }

  void _startUnfundedPolling() {
    _unfundedPollTimer?.cancel();
    _unfundedPollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (modelError != null) {
        await fetch();
        return;
      }
      final unfunded = _checks.where((c) => !c.funded && c.sweptTxid.isEmpty).toList();
      if (unfunded.isEmpty) {
        return;
      }
      await _read((walletId) => _readFunding(walletId, unfunded));
    });
  }

  /// Reads the coins of each check in [checks] from the chain. The server
  /// stores what it finds, so one new list holds each change.
  Future<void> _readFunding(String walletId, List<Cheque> checks) async {
    final chain = await Future.wait(
      checks.map((check) => _bitwindowRPC.wallet.checkChequeFunding(walletId, check.id.toInt())),
    );
    for (var i = 0; i < checks.length; i++) {
      if (fundingChanged(checks[i], chain[i])) {
        _showChecks(walletId, (await _bitwindowRPC.wallet.listCheques(walletId)).cheques);
        return;
      }
    }
  }

  bool _isActive(String walletId) => _walletReader.activeWalletId == walletId;

  /// Shows the checks of [walletId], unless the user switched to another wallet.
  void _showChecks(String walletId, List<Cheque> checks) {
    if (_isActive(walletId)) {
      _checks = checks;
      _show();
    }
  }

  Future<void> _read(Future<void> Function(String walletId) read) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      return;
    }

    _isLoading = true;
    try {
      await read(walletId);
      if (_isActive(walletId)) {
        modelError = null;
      }
    } catch (e) {
      if (!_isActive(walletId)) {
        return;
      }
      if (e.toString() != modelError && !isExpectedBootError(e)) {
        log.e('Failed to read checks: $e');
      }
      modelError = e.toString();
    } finally {
      _isLoading = false;
      _show();
    }
  }

  void _show() {
    final (checks, error) = _shown;
    if (error == modelError && listEquals(checks, _checks)) {
      return;
    }
    _shown = (_checks, modelError);
    notifyListeners();
  }

  void _onNewBlock() {
    final sync = _syncProvider;
    final tipMoved = NodeModeProvider.runsLocalBackends
        ? _tip.moved(sync, synced: sync.isSynced)
        : _tip.movedOnChainSource(sync);
    if (tipMoved) {
      fetch();
    }
  }

  void _onWalletChanged() {
    clear();
    fetch();
  }

  void clear() {
    _checks = [];
    modelError = null;
    _show();
  }

  Future<void> fetch() => _read((walletId) async {
    final list = await _bitwindowRPC.wallet.listCheques(walletId);
    _showChecks(walletId, list.cheques);
    await _readFunding(walletId, list.cheques);
    if (list.scanError.isNotEmpty) {
      throw WalletException(list.scanError);
    }
  });

  Future<Cheque> createCheck(int expectedAmountSats) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      throw Exception('No active wallet');
    }
    final resp = await _bitwindowRPC.wallet.createCheque(walletId, expectedAmountSats);
    final check = await _bitwindowRPC.wallet.getCheque(walletId, resp.id.toInt());

    _showChecks(walletId, [check, ..._checks]);
    return check;
  }

  Future<Cheque> getCheck(int id) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      throw Exception('No active wallet');
    }
    return _bitwindowRPC.wallet.getCheque(walletId, id);
  }

  Future<String> sweepCheck(String privateKeyWif, String destinationAddress, int feeSatPerVbyte) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      throw Exception('No active wallet');
    }
    final result = await _bitwindowRPC.wallet.sweepCheque(
      walletId,
      privateKeyWif,
      destinationAddress,
      feeSatPerVbyte,
    );
    await fetch();
    return result.txid;
  }

  Future<void> deleteCheck(int id) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      throw Exception('No active wallet');
    }
    try {
      await _bitwindowRPC.wallet.deleteCheque(walletId, id);
    } catch (_) {
      // The server refuses a check that got coins since the last read.
      await fetch();
      rethrow;
    }
    _showChecks(walletId, _checks.where((c) => c.id != id).toList());
  }

  @override
  void dispose() {
    _syncProvider.removeListener(_onNewBlock);
    _walletReader.removeListener(_onWalletChanged);
    _unfundedPollTimer?.cancel();
    super.dispose();
  }
}
