import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:coinshift/gen/version.dart';
import 'package:coinshift/pages/tabs/buy_ecx_page.dart';
import 'package:coinshift/pages/tabs/sell_ecx_page.dart';
import 'package:coinshift/routing/router.dart';
import 'package:coinshift/widgets/homepage_widget_catalog.dart';
import 'package:coinshift/widgets/swap/swap_nav.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

class CoinShiftModule extends SidechainModule {
  @override
  Sidechain get chain => CoinShift();

  @override
  String get appName => 'CoinShift';

  @override
  SidechainAppVersion get version => const SidechainAppVersion(
    version: AppVersion.version,
    versionString: AppVersion.versionString,
    buildDate: AppVersion.buildDate,
    commitFull: AppVersion.commitFull,
    appName: AppVersion.appName,
  );

  @override
  RootStackRouter registerRouter(GetIt getIt) {
    if (!getIt.isRegistered<AppRouter>()) {
      getIt.registerSingleton<AppRouter>(AppRouter());
    }
    return getIt.get<AppRouter>();
  }

  @override
  SidechainRPC registerRPC(GetIt getIt) {
    if (!getIt.isRegistered<CoinShiftRPC>()) {
      getIt.registerSingleton<CoinShiftRPC>(CoinShiftLive());
    }
    return getIt.get<CoinShiftRPC>();
  }

  @override
  Future<void> registerChainProviders(GetIt getIt, Directory applicationDir, Logger log) async =>
      registerSwapViews(getIt);

  @override
  Map<String, String> confPorts(String network) {
    switch (network) {
      case 'regtest':
        return {
          'rpc-addr': '127.0.0.1:16255',
          'net-addr': '0.0.0.0:14255',
          'mainchain-grpc-url': 'http://localhost:50051',
        };
      case 'mainnet':
        return {
          'rpc-addr': '127.0.0.1:26255',
          'net-addr': '0.0.0.0:24255',
          'mainchain-grpc-url': 'http://localhost:50051',
        };
      case 'signet':
      default:
        return {
          'rpc-addr': '127.0.0.1:6255',
          'net-addr': '0.0.0.0:4255',
          'mainchain-grpc-url': 'http://localhost:50051',
        };
    }
  }

  @override
  List<String> get defaultHomepageWidgets => [
    'balance_card',
    'receive_card',
    'send_card',
    'coinshift_table',
    'utxo_table',
  ];

  @override
  Map<String, HomepageWidgetInfo> get widgetCatalog => CoinShiftWidgetCatalog.getCatalogMap();

  @override
  List<ChainAction> get homeActions => const [
    ChainAction(label: 'Buy ECX', icon: SailSVGAsset.coins, chainTab: 2),
    ChainAction(label: 'Sell ECX', icon: SailSVGAsset.dollarSign, chainTab: 1),
  ];

  @override
  List<ShellTab> get tabs => const [
    ShellTab(label: 'Headers', route: BtcHeadersRoute(), modernIcon: SailSVGAsset.blocks, usesWallet: false),
    ShellTab(label: 'Sell ECX', route: SellEcxRoute()),
    ShellTab(label: 'Buy ECX', route: BuyEcxRoute()),
  ];

  @override
  List<AutoRoute> get tabRoutes => [
    AutoRoute(page: BtcHeadersRoute.page),
    AutoRoute(page: SellEcxRoute.page),
    AutoRoute(page: BuyEcxRoute.page),
  ];
}

/// Registers the swap view models and [CoinShiftSwapNav].
void registerSwapViews(GetIt getIt) {
  if (!getIt.isRegistered<SellEcxViewModel>()) {
    getIt.registerLazySingleton<SellEcxViewModel>(() => SellEcxViewModel(), dispose: (m) => m.dispose());
  }
  if (!getIt.isRegistered<BuyEcxViewModel>()) {
    getIt.registerLazySingleton<BuyEcxViewModel>(() => BuyEcxViewModel(), dispose: (m) => m.dispose());
  }
  if (!getIt.isRegistered<CoinShiftSwapNav>()) {
    getIt.registerLazySingleton<CoinShiftSwapNav>(() => CoinShiftSwapNav());
  }
}
