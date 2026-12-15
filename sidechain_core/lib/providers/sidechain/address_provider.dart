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
  bool _disposed = false;
  Timer? _retryTimer;

  /// [rpc] defaults to the sidechain RPC in GetIt.
  AddressProvider({SidechainRPC? rpc}) : rpc = rpc ?? GetIt.I.get<SidechainRPC>() {
    // fetching on each rpc update makes sure
    // we fetch an address immediately after the rpc
    // is connected
    this.rpc.addListener(fetch);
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

  Future<void> fetch() async {
    if (_isFetching) {
      return;
    }
    _isFetching = true;
    _error = null;
    _depositError = null;

    if (receiveAddress == null) {
      try {
        receiveAddress = await rpc.getSideAddress();
        initialized = true;
        _notify();
      } catch (e) {
        if (e.toString() != _error) {
          _error = e.toString();
          _notify();
        }
      }
    }

    if (depositAddress == null) {
      try {
        depositAddress = await rpc.getDepositAddress();
        initialized = true;
        _notify();
      } catch (e) {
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
    try {
      depositAddress = await rpc.getDepositAddress();
      _depositError = null;
    } catch (e) {
      _depositError = e.toString();
    }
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
    rpc.removeListener(fetch);
    super.dispose();
  }
}
