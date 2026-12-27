import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/env.dart';
import 'package:sidechain_core/rpcs/rpc_sidechain.dart';

class AddressProvider extends ChangeNotifier {
  final SidechainRPC rpc;

  String? receiveAddress;
  String? depositAddress;
  bool initialized = false;
  String? _error;
  String? _depositError;

  String? get error => rpc.connected ? _error : null;
  String? get depositError => rpc.connected ? _depositError : null;

  bool _isFetching = false;

  /// Counts the disconnects, so an answer of an earlier node does not land.
  int _run = 0;
  bool _up;
  bool _disposed = false;
  Timer? _retryTimer;

  /// [rpc] defaults to the sidechain RPC in GetIt.
  AddressProvider({SidechainRPC? rpc})
    : rpc = rpc ?? GetIt.I.get<SidechainRPC>(),
      _up = (rpc ?? GetIt.I.get<SidechainRPC>()).connected {
    // fetching on each rpc update makes sure
    // we fetch an address immediately after the rpc
    // is connected
    this.rpc.addListener(_followNode);
    // fetch immediately in case rpc is connected
    fetch();
    _startRetryTimer();
  }

  void _startRetryTimer() {
    if (Environment.isInTest) {
      return;
    }

    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (receiveAddress != null && depositAddress != null) {
        timer.cancel();
        _retryTimer = null;
        return;
      }
      fetch();
    });
  }

  /// A node that comes back can hold another wallet, so its old addresses go.
  void _followNode() {
    final stopped = _up && !rpc.connected;
    _up = rpc.connected;
    if (stopped) {
      _run++;
      receiveAddress = null;
      depositAddress = null;
      _isFetching = false;
      _startRetryTimer();
      _notify();
    }
    unawaited(fetch());
  }

  Future<void> fetch() async {
    if (_isFetching) {
      return;
    }
    final run = _run;
    _isFetching = true;
    _error = null;
    _depositError = null;

    if (receiveAddress == null) {
      try {
        final address = await rpc.getSideAddress();
        if (run != _run) {
          return;
        }
        receiveAddress = address;
        initialized = true;
        _notify();
      } catch (e) {
        if (run != _run) {
          return;
        }
        if (e.toString() != _error) {
          _error = e.toString();
          _notify();
        }
      }
    }

    if (depositAddress == null) {
      try {
        final address = await rpc.getDepositAddress();
        if (run != _run) {
          return;
        }
        depositAddress = address;
        initialized = true;
        _notify();
      } catch (e) {
        if (run != _run) {
          return;
        }
        if (e.toString() != _depositError) {
          _depositError = e.toString();
          _notify();
        }
      }
    }

    _isFetching = false;
  }

  /// Asks the node for a new deposit address. An error shows in [depositError].
  Future<void> newDepositAddress() async {
    final run = _run;
    String? address;
    String? error;
    try {
      address = await rpc.getDepositAddress();
    } catch (e) {
      error = e.toString();
    }
    if (run != _run) {
      return;
    }
    depositAddress = address ?? depositAddress;
    _depositError = error;
    _notify();
  }

  /// Asks the node for a new receive address.
  Future<void> newReceiveAddress() async {
    final run = _run;
    final address = await rpc.getSideAddress();
    if (run != _run) {
      return;
    }
    receiveAddress = address;
    _error = null;
    _notify();
  }

  /// A fetch can end after [dispose], when no listener is left to tell.
  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    rpc.removeListener(_followNode);
    super.dispose();
  }
}
