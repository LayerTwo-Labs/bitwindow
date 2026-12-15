import 'dart:async';

import 'package:bitwindow/utils/error_text.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/env.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';
import 'package:sidechain_core/sidechain_core.dart';

/// The peer list of Bitcoin Core. It polls while a widget listens.
class PeersProvider extends ChangeNotifier implements NetworkScoped {
  Logger get log => GetIt.I.get<Logger>();
  BitwindowRPC get bitwindowd => GetIt.I.get<BitwindowRPC>();
  OrchestratorRPC get _orchestrator => GetIt.I.get<OrchestratorRPC>();

  static const _fetchInterval = Duration(seconds: 5);
  static const lightModeError = 'The peer list needs full mode, which runs a local Bitcoin node';

  List<Peer> peers = [];

  /// The reason of the last failed read, or null after a read that worked.
  String? error;
  bool _isFetching = false;
  Timer? _fetchTimer;
  String? _loggedError;

  PeersProvider() {
    bitwindowd.addListener(_onConnection);
    unawaited(fetch());
  }

  bool _connected = false;

  /// A tooltip opens with the list of the last read, so the list is read
  /// when bitwindowd connects, before the first open.
  void _onConnection() {
    final connected = bitwindowd.connected;
    if (connected == _connected) {
      return;
    }
    _connected = connected;
    unawaited(fetch());
  }

  /// True while a widget listens, so [peers] stays fresh.
  bool get polling => hasListeners;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_fetchTimer != null) {
      return;
    }
    // A widget listens from its build, and a light-mode read notifies at once.
    scheduleMicrotask(fetch);
    if (Environment.isInTest) {
      return;
    }
    _fetchTimer = Timer.periodic(_fetchInterval, (_) => fetch());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _fetchTimer?.cancel();
      _fetchTimer = null;
    }
  }

  @override
  Future<void> onNetworkChanged() async {
    peers = [];
    error = null;
    notifyListeners();
  }

  Future<void> fetch() async {
    if (!NodeModeProvider.runsLocalBackends) {
      if (peers.isNotEmpty || error != lightModeError) {
        peers = [];
        error = lightModeError;
        notifyListeners();
      }
      return;
    }
    if (!bitwindowd.connected || _isFetching) {
      return;
    }
    _isFetching = true;
    try {
      final response = await _orchestrator.bitcoind.getPeerInfo(GetPeerInfoRequest());
      _loggedError = null;
      if (error != null || !listEquals(peers, response.peers)) {
        error = null;
        peers = List.of(response.peers);
        notifyListeners();
      }
    } catch (e) {
      if (!isExpectedBootError(e) && _loggedError != e.toString()) {
        _loggedError = e.toString();
        log.e('fetch peers: $e');
      }
      final reason = 'Could not read the peer list: ${errorReason(e)}';
      if (reason != error) {
        error = reason;
        notifyListeners();
      }
    } finally {
      _isFetching = false;
    }
  }

  @override
  void dispose() {
    _fetchTimer?.cancel();
    _fetchTimer = null;
    bitwindowd.removeListener(_onConnection);
    super.dispose();
  }
}
