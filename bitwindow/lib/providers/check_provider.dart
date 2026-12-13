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
import 'package:sidechain_core/rpcs/orchestrator_rpc.dart';

/// What a sweep of a key to a new address of the active wallet moves, and its fee.
class SweepQuote {
  final String privateKeyWif;
  final String destinationAddress;
  final SweepPreview preview;

  const SweepQuote({required this.privateKeyWif, required this.destinationAddress, required this.preview});

  /// Why the key cannot be swept, or null.
  String? get problem {
    if (!preview.hasFunds) {
      return 'This key holds no coins.';
    }
    final reason = preview.invalidReason;
    return reason.isEmpty ? null : '${reason[0].toUpperCase()}${reason.substring(1)}.';
  }

  bool get canSweep => problem == null;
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

  Timer? _fundingPollTimer;
  final SyncedTipWatch _tip = SyncedTipWatch();

  CheckProvider() {
    _syncProvider.addListener(_onNewBlock);
    _walletReader.addListener(_onWalletChanged);
    _init();
  }

  Future<void> _init() async {
    await fetch();
    _startFundingPolling();
  }

  /// Reads each check until a block holds its sweep. Its coins can come, go
  /// back to the payer or go to the key holder in the mempool, and a sweep in
  /// the mempool can be replaced or dropped, with no new block.
  void _startFundingPolling() {
    _fundingPollTimer?.cancel();
    _fundingPollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (modelError != null) {
        await fetch();
        return;
      }
      final open = _checks.where((c) => !c.sweepConfirmed).toList();
      if (open.isEmpty) {
        return;
      }
      await _read((walletId) => _readFunding(walletId, open));
    });
  }

  /// Reads the coins of each check in [checks] from the chain, and shows each
  /// check as the server stored it after the read.
  Future<void> _readFunding(String walletId, List<Cheque> checks) async {
    final read = await Future.wait(
      checks.map((check) => _bitwindowRPC.wallet.checkChequeFunding(walletId, check.id.toInt())),
    );
    final byId = {for (final response in read) response.cheque.id: response.cheque};
    _showChecks(walletId, [for (final check in _checks) byId[check.id] ?? check]);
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

  /// Reads what [privateKeyWif] holds and what a sweep to a new address of
  /// the active wallet costs.
  Future<SweepQuote> quoteSweep(String privateKeyWif) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      throw Exception('No active wallet');
    }
    final destination = (await GetIt.I.get<OrchestratorRPC>().wallet.getNewAddress(walletId)).address;
    final preview = await _bitwindowRPC.wallet.previewSweep(privateKeyWif, destinationAddress: destination);
    return SweepQuote(privateKeyWif: privateKeyWif, destinationAddress: destination, preview: preview);
  }

  /// Sends every coin of the key of [quote] to its address, at its fee rate.
  /// After a sweep or a refused sweep it reads the checks again, as the key
  /// can be the key of a check of this wallet.
  Future<SweepChequeResult> sweepCheck(SweepQuote quote) async {
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      throw Exception('No active wallet');
    }
    if (!quote.canSweep) {
      throw Exception(quote.problem);
    }
    try {
      return await _bitwindowRPC.wallet.sweepCheque(
        walletId,
        quote.privateKeyWif,
        quote.destinationAddress,
        quote.preview.feeSatPerVbyte,
      );
    } finally {
      await fetch();
    }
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
    _fundingPollTimer?.cancel();
    super.dispose();
  }
}
