import 'dart:async';
import 'dart:math';

import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:protobuf/well_known_types/google/protobuf/wrappers.pb.dart';
import 'package:sail_ui/sail_ui.dart';

typedef MineBlocks = Future<void> Function(String address, int blocks);

/// Mines regtest blocks to the user's wallet, on demand or on a timer.
class RegtestMiningProvider extends ChangeNotifier implements NetworkScoped {
  /// Blocks a coinbase needs on top of it before the wallet can spend it.
  static const coinbaseMaturity = 101;
  static const bootstrapChunk = 20;

  RegtestMiningProvider({
    MineBlocks? mine,
    Future<int> Function()? chainHeight,
    Future<String> Function()? address,
    String Function()? knownAddress,
  }) : _mine = mine ?? _generateToAddress,
       _chainHeight = chainHeight ?? _enforcerHeight,
       _address = address ?? _walletAddress,
       _known = knownAddress ?? (() => _knownAddress);

  final MineBlocks _mine;
  final Future<int> Function() _chainHeight;
  final Future<String> Function() _address;
  final String Function() _known;

  bool mining = false;
  String? error;
  int blocksFound = 0;
  bool autoMine = false;
  int intervalSeconds = 60;

  /// True while a regtest script owns mining; every other mining waits.
  bool held = false;

  Timer? _timer;
  Future<void>? _inFlight;
  bool _watching = false;
  bool _bootstrapEnabled = true;
  bool _bootstrapped = false;
  bool _bootstrapping = false;
  bool _wasReady = false;

  static bool get isRegtest =>
      GetIt.I.isRegistered<EnforcerRPC>() &&
      GetIt.I.get<BitcoinConfProvider>().network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  bool get ready => isRegtest && GetIt.I.get<EnforcerRPC>().connected;

  static String get _knownAddress =>
      GetIt.I.isRegistered<TransactionProvider>() ? GetIt.I.get<TransactionProvider>().address : '';

  /// Follows the enforcer and the wallet; with [bootstrap], mines the first spendable coins.
  void start({bool bootstrap = true}) {
    if (_watching) {
      return;
    }
    _watching = true;
    _bootstrapEnabled = bootstrap;
    if (GetIt.I.isRegistered<EnforcerRPC>()) {
      GetIt.I.get<EnforcerRPC>().addListener(_onChange);
    }
    if (GetIt.I.isRegistered<TransactionProvider>()) {
      GetIt.I.get<TransactionProvider>().addListener(_onChange);
    }
    _onChange();
  }

  void _onChange() {
    final now = ready;
    if (now != _wasReady) {
      _wasReady = now;
      notifyListeners();
    }
    unawaited(_bootstrap());
  }

  /// Below coinbase maturity, mines the missing blocks to the user in one call.
  Future<void> _bootstrap() async {
    if (!_bootstrapEnabled || _bootstrapped || _bootstrapping || mining || held || !ready || _known().isEmpty) {
      return;
    }
    _bootstrapping = true;
    try {
      final height = await _chainHeight();
      if (!ready || mining || held) {
        return;
      }
      _bootstrapped = true;
      // Small calls stay inside the daemon's response timeout; a failed one lets a later trigger retry.
      for (var left = coinbaseMaturity - height; left > 0; left -= bootstrapChunk) {
        await _mineBlocks(min(bootstrapChunk, left));
        if (error != null) {
          _bootstrapped = false;
          return;
        }
      }
    } catch (e) {
      GetIt.I.get<Logger>().w('regtest bootstrap: could not read the chain height: $e');
    } finally {
      _bootstrapping = false;
    }
  }

  /// Mines one block. A call while a block is in flight is dropped.
  Future<void> mineOne() => _mineBlocks(1);

  Future<void> _mineBlocks(int blocks) {
    if (mining || held) {
      return Future.value();
    }
    return _inFlight = _mineNow(blocks);
  }

  Future<void> _mineNow(int blocks) async {
    mining = true;
    error = null;
    notifyListeners();
    try {
      await _mine(await _address(), blocks);
      blocksFound += blocks;
    } catch (e, stackTrace) {
      GetIt.I.get<Logger>().e('mine $blocks block(s)', error: e, stackTrace: stackTrace);
      error = 'Could not mine a block: ${extractConnectException(e)}';
    } finally {
      mining = false;
      notifyListeners();
    }
  }

  /// Takes mining for a script: auto-mine goes off and a block in flight finishes first.
  Future<void> hold() async {
    held = true;
    setAutoMine(false);
    await _inFlight;
    mining = true;
    error = null;
    notifyListeners();
  }

  void release() {
    if (!held) {
      return;
    }
    held = false;
    mining = false;
    notifyListeners();
    if (_watching) {
      unawaited(_bootstrap());
    }
  }

  /// Lets the bootstrap mine to maturity again, as on a chain a reset emptied.
  void rearmBootstrap() => _bootstrapped = false;

  /// Mines [blocks] for the script that holds mining. Throws on failure.
  Future<void> mineHeld(int blocks) async {
    if (!held) {
      throw StateError('mining is not held');
    }
    await _mine(await _address(), blocks);
    blocksFound += blocks;
    notifyListeners();
  }

  void setAutoMine(bool on) {
    autoMine = on;
    _restartTimer();
    notifyListeners();
  }

  void setInterval(int seconds) {
    final next = max(1, seconds);
    if (next == intervalSeconds) {
      return;
    }
    intervalSeconds = next;
    _restartTimer();
    notifyListeners();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (!autoMine) {
      return;
    }
    _timer = Timer.periodic(Duration(seconds: intervalSeconds), (_) {
      if (ready) {
        unawaited(mineOne());
      }
    });
  }

  @override
  Future<void> onNetworkChanged() async {
    _timer?.cancel();
    _timer = null;
    autoMine = false;
    if (held) {
      held = false;
      mining = false;
    }
    error = null;
    blocksFound = 0;
    _bootstrapped = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_watching) {
      if (GetIt.I.isRegistered<EnforcerRPC>()) {
        GetIt.I.get<EnforcerRPC>().removeListener(_onChange);
      }
      if (GetIt.I.isRegistered<TransactionProvider>()) {
        GetIt.I.get<TransactionProvider>().removeListener(_onChange);
      }
    }
    super.dispose();
  }

  static Future<void> _generateToAddress(String address, int blocks) async {
    await GetIt.I.get<EnforcerRPC>().mining.generateToAddress(
      GenerateToAddressRequest(
        blocks: UInt32Value(value: blocks),
        address: address,
      ),
    );
  }

  static Future<int> _enforcerHeight() async {
    final tip = await GetIt.I.get<EnforcerRPC>().validator.getChainTip(GetChainTipRequest());
    return tip.blockHeaderInfo.height;
  }

  static Future<String> _walletAddress() async {
    final known = _knownAddress;
    if (known.isNotEmpty) {
      return known;
    }
    final wallet = GetIt.I.get<OrchestratorRPC>().wallet;
    final status = await wallet.getWalletStatus();
    if (status.activeWalletId.isEmpty) {
      throw Exception('no wallet to mine to');
    }
    return (await wallet.getNewAddress(status.activeWalletId)).address;
  }
}
