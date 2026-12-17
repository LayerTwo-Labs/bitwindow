import 'package:get_it/get_it.dart';
import 'package:sidechain_core/sidechain_core.dart';

/// Calls [onNewTip] each time the [chain] node reaches a new block.
class SidechainTipWatch {
  final SidechainType chain;
  final void Function() onNewTip;
  int? _tip;

  SidechainTipWatch(this.chain, this.onNewTip) {
    _tip = _read();
    _sync?.addListener(_check);
  }

  SyncProvider? get _sync => GetIt.I.isRegistered<SyncProvider>() ? GetIt.I.get<SyncProvider>() : null;

  int? _read() {
    final info = _sync?.sidechains[chain];
    if (info == null || info.mainchainSyncing) return _tip;
    return info.progressCurrent.toInt();
  }

  void _check() {
    final tip = _read();
    if (tip == _tip) return;
    _tip = tip;
    onNewTip();
  }

  void dispose() => _sync?.removeListener(_check);
}
