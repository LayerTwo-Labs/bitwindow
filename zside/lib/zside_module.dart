import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:zside/gen/version.dart';
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/transactions_provider.dart';
import 'package:zside/providers/zside_provider.dart';
import 'package:zside/routing/router.dart';
import 'package:zside/widgets/homepage_widget_catalog.dart';
import 'package:zside/widgets/zside_pools_card.dart';

class ZSideModule extends SidechainModule {
  @override
  Sidechain get chain => ZSide();

  @override
  String get appName => 'ZSide';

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
    if (!getIt.isRegistered<ZSideRPC>()) {
      getIt.registerSingleton<ZSideRPC>(ZSideLive());
    }
    return getIt.get<ZSideRPC>();
  }

  @override
  Future<void> registerChainProviders(GetIt getIt, Directory applicationDir, Logger log) async {
    if (!getIt.isRegistered<ZSideProvider>()) {
      getIt.registerLazySingleton<ZSideProvider>(() => ZSideProvider(), dispose: (provider) => provider.dispose());
    }
    if (!getIt.isRegistered<CastProvider>()) {
      getIt.registerLazySingleton<CastProvider>(() => CastProvider(), dispose: (provider) => provider.dispose());
    }
    if (!getIt.isRegistered<TransactionsProvider>()) {
      getIt.registerLazySingleton<TransactionsProvider>(
        () => TransactionsProvider(),
        dispose: (provider) => provider.dispose(),
      );
    }
  }

  @override
  VoidCallback watchChainEvents(GetIt getIt, void Function(ChainEvent event) notify) {
    final formatter = getIt.get<FormatterProvider>();
    final subscription = getIt.get<ZSideProvider>().meltsCompleted.listen(
      (melt) => notify(meltEvent(melt, formatter.formatBTC)),
    );
    return () => unawaited(subscription.cancel());
  }

  @override
  Map<String, String> confPorts(String network) {
    switch (network) {
      case 'regtest':
        return {
          'rpc-addr': '127.0.0.1:16098',
          'net-addr': '0.0.0.0:14098',
          'mainchain-grpc-url': 'http://localhost:50051',
        };
      case 'mainnet':
        return {
          'rpc-addr': '127.0.0.1:26098',
          'net-addr': '0.0.0.0:24098',
          'mainchain-grpc-url': 'http://localhost:50051',
        };
      case 'signet':
      default:
        return {
          'rpc-addr': '127.0.0.1:6098',
          'net-addr': '0.0.0.0:4098',
          'mainchain-grpc-url': 'http://localhost:50051',
        };
    }
  }

  @override
  bool get hasConfEditor => false;

  @override
  List<String> get defaultHomepageWidgets => [
    'balance_card',
    'transparent_receive_card',
    'shielded_receive_card',
    'send_card',
    'transactions_table',
  ];

  @override
  Map<String, HomepageWidgetInfo> get widgetCatalog => ZSideWidgetCatalog.getCatalogMap();

  @override
  bool get homepageCardsRight => true;

  @override
  String get historyNote => 'Shielded transfers do not show here.';

  @override
  String get homeTabLabel => 'Home';

  @override
  List<String> get homepageSourceFiles => const ['zside_bill_page.dart'];

  @override
  List<ChainAction> get homeActions => const [
    ChainAction(label: 'Shield', icon: SailSVGAsset.shield, chainTab: 0),
    ChainAction(label: 'Melt', icon: SailSVGAsset.iconMelt, chainTab: 1),
  ];

  @override
  List<Widget> homeSections(BuildContext context, {required void Function(int chainTab) openTab}) => const [
    ZSidePoolsCard(),
  ];

  @override
  List<ShellTab> get tabs => const [
    ShellTab(label: 'Shield/Deshield', route: ZSideTransferTabRoute(), sourceFiles: ['zside_transfer_page.dart']),
    ShellTab(label: 'Melt/Cast', route: ZSideMeltCastTabRoute(), sourceFiles: ['zside_melt_cast_page.dart']),
  ];

  @override
  List<AutoRoute> get tabRoutes => [
    AutoRoute(page: ZSideTransferTabRoute.page),
    AutoRoute(page: ZSideMeltCastTabRoute.page),
  ];

  @override
  List<AutoRoute> get pageRoutes => [
    AutoRoute(page: ZSideBillRoute.page),
  ];
}

/// The notification of a completed melt.
ChainEvent meltEvent(CompletedMelt melt, String Function(double btc) formatBTC) {
  final coins = melt.shielded == 1 ? '1 UTXO' : '${melt.shielded} UTXOs';
  final failed = melt.failed == 0 ? '' : ' ${melt.failed} failed.';
  return ChainEvent(
    id: 'zside-melt-${melt.startedAt.microsecondsSinceEpoch}',
    title: 'Melt Complete on ZSide',
    content: 'ZSide shielded $coins, ${formatBTC(melt.amount)} in all.$failed',
    tab: const ZSideMeltCastTabRoute(),
  );
}
