import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:sail_ui/sail_ui.dart';

/// The slot of the Solana sidechain on eCash.
const solanaSlot = 8;

/// True when the Solana row shows: eCash, slot 8 active, a wallet with its own seed, and a published site.
bool solanaShown({
  required BitcoinNetwork network,
  required bool slotActive,
  required WalletData? wallet,
  required String siteUrl,
}) =>
    network == BitcoinNetwork.BITCOIN_NETWORK_ECASH &&
    slotActive &&
    wallet != null &&
    !wallet.isWatchOnly &&
    !wallet.isMultisig &&
    !wallet.isSeedless &&
    !wallet.isHardware &&
    siteUrl.isNotEmpty;

/// The Solana balance of the active wallet, read from the orchestrator.
class SolanaProvider extends ChangeNotifier {
  static const _readInterval = Duration(seconds: 10);

  BitcoinConfProvider get _conf => GetIt.I.get<BitcoinConfProvider>();
  SidechainProvider get _sidechains => GetIt.I.get<SidechainProvider>();
  WalletReaderProvider get _wallets => GetIt.I.get<WalletReaderProvider>();

  /// The balance in sats of the wallet of [_walletId], or null before a good read.
  int? _balanceSats;
  String? _walletId;

  /// Why the last read failed, or null.
  String? error;

  Timer? _timer;

  /// The wallet that the timer reads.
  String? _readFor;
  late final Listenable _sources = Listenable.merge([_conf, _sidechains, _wallets]);

  SolanaProvider() {
    _sources.addListener(_onChange);
    _onChange();
  }

  /// The Solana web site of the network, from the catalog. Empty when the catalog publishes none.
  String get siteUrl => _conf.networks.firstWhereOrNull((n) => n.isCurrent)?.solanaSiteUrl ?? '';

  bool get shown => solanaShown(
    network: _conf.network,
    slotActive: _sidechains.sidechains[solanaSlot] != null,
    wallet: _wallets.activeWallet,
    siteUrl: siteUrl,
  );

  /// The balance of the active wallet, or null before a good read.
  int? get balanceSats => _walletId == _wallets.activeWalletId ? _balanceSats : null;

  void _onChange() {
    if (!shown) {
      _timer?.cancel();
      _timer = null;
      _readFor = null;
      return;
    }
    if (_readFor == _wallets.activeWalletId) {
      return;
    }
    _readFor = _wallets.activeWalletId;
    _timer?.cancel();
    unawaited(read());
    _timer = Timer.periodic(_readInterval, (_) => unawaited(read()));
  }

  Future<void> read() async {
    final walletId = _wallets.activeWalletId;
    if (walletId == null || !shown) {
      return;
    }
    try {
      final sats = await GetIt.I.get<OrchestratorRPC>().wallet.getSolanaBalance(walletId);
      _balanceSats = sats;
      _walletId = walletId;
      error = null;
    } catch (e) {
      error = e.toString();
    }
    notifyListeners();
  }

  /// Opens the Solana web site in the browser.
  Future<void> open() => openUrl(Uri.parse(siteUrl));

  @override
  void dispose() {
    _timer?.cancel();
    _sources.removeListener(_onChange);
    super.dispose();
  }
}
