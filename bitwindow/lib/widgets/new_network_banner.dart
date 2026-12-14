import 'dart:async';

import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Raises one banner per network the catalog added since the last check.
class NewNetworkWatcher {
  NewNetworkWatcher() {
    unawaited(_announce());
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => unawaited(_announce()));
  }

  Timer? _poll;

  void dispose() => _poll?.cancel();

  Future<void> _announce() async {
    if (!GetIt.I.isRegistered<NotificationProvider>()) {
      return;
    }
    final List<NetworkOption> fresh;
    try {
      fresh = await GetIt.I.get<BitcoinConfProvider>().takeNewNetworks();
    } catch (e) {
      return; // Orchestrator not up yet; the next tick retries.
    }
    final provider = GetIt.I.get<NotificationProvider>();
    for (final network in fresh) {
      provider.add(
        id: 'network-available-${network.id}',
        title: '${network.displayName} is now available',
        content: 'Pick it in the network selector →',
        dialogType: DialogType.info,
        style: NotificationStyle.banner,
      );
    }
  }
}
