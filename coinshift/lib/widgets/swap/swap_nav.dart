import 'package:coinshift/pages/tabs/buy_ecx_page.dart';
import 'package:coinshift/routing/router.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/shell/shell.dart';

/// Opens the swap tabs, as their buttons and the regtest scripts do.
class CoinShiftSwapNav {
  ChainNavigator get _nav => GetIt.I.get<ChainNavigator>();

  Future<void> openSell() => _nav.openTab(const SellEcxRoute());

  Future<void> openBuy() => _nav.openTab(const BuyEcxRoute());

  Future<void> openHeaders() => _nav.openTab(const BtcHeadersRoute());

  /// Opens Buy ECX with the Pay panel of reservation [id].
  Future<void> selectReservation(String id) async {
    await openBuy();
    await GetIt.I.get<BuyEcxViewModel>().select(id);
  }
}
