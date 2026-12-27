import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/navigation_registry.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_wallet_panels.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

class _Router extends AppRouter {
  final navigated = <String>[];

  @override
  Future<dynamic> navigate(PageRouteInfo route, {OnNavigationFailure? onFailure}) async {
    navigated.add(route.routeName);
  }
}

void main() {
  tearDown(() => GetIt.I.reset());

  testWidgets('a menu tab of the wallet waits for a wallet page that never built', (tester) async {
    final router = _Router();
    GetIt.I.registerSingleton<AppRouter>(router);
    GetIt.I.registerSingleton<ChainRail>(ChainRail());
    expect(WalletPage.tabKey.currentState, isNull);

    openWalletSubtab('UTXOs');

    expect(router.navigated, [WalletRoute.name]);
    expect(WalletPage.pendingSubtab, 'UTXOs');
  });

  test('Send and Receive open their panel beside Home', () {
    final router = _Router();
    GetIt.I.registerSingleton<AppRouter>(router);
    GetIt.I.registerSingleton<ChainRail>(ChainRail());
    addTearDown(() => walletPanelRequest.value = null);

    for (final panel in WalletPanel.values) {
      openWalletSubtab(panel.label);
      expect(walletPanelRequest.value, panel);
    }
    expect(router.navigated, [OverviewRoute.name, OverviewRoute.name]);
  });

  test('Classic opens Send as a tab', () {
    SailApp.activeStyle = SailThemeStyle.classic;
    addTearDown(() => SailApp.activeStyle = null);
    final router = _Router();
    GetIt.I.registerSingleton<AppRouter>(router);
    GetIt.I.registerSingleton<ChainRail>(ChainRail());

    openWalletSubtab('Send');

    expect(router.navigated, [WalletRoute.name]);
    expect(WalletPage.pendingSubtab, 'Send');
  });

  test('a wallet tool belongs to More, and the history to Activity', () {
    final rail = ChainRail();
    GetIt.I.registerSingleton<AppRouter>(_Router());
    GetIt.I.registerSingleton<ChainRail>(rail);

    openWalletSubtab('UTXOs');
    expect(rail.walletUnderMore, isTrue);
    openWalletSubtab('Overview');
    expect(rail.walletUnderMore, isFalse);
  });

  Future<BuildContext> pumpStyle(WidgetTester tester, SailThemeStyle style) async {
    late BuildContext found;
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
        child: Builder(
          builder: (context) {
            found = context;
            return const SizedBox();
          },
        ),
      ),
    );
    return found;
  }

  testWidgets('a code search hit of a wallet tool selects More', (tester) async {
    final rail = ChainRail();
    final router = _Router();
    GetIt.I.registerSingleton<AppRouter>(router);
    GetIt.I.registerSingleton<ChainRail>(rail);
    final context = await pumpStyle(tester, SailThemeStyle.bitwindowV2);

    expect(openModernWalletSource(context, navigationRegistry['wallet_utxos.dart']!.subtabLabel), isTrue);
    expect(rail.walletUnderMore, isTrue);
    expect(router.navigated, [WalletRoute.name]);
    expect(WalletPage.pendingSubtab, 'UTXOs');
  });

  testWidgets('Classic keeps its own code search path', (tester) async {
    final context = await pumpStyle(tester, SailThemeStyle.classic);
    expect(openModernWalletSource(context, navigationRegistry['wallet_utxos.dart']!.subtabLabel), isFalse);
  });
}
