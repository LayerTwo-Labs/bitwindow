import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitassets/bitassets_module.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:thunder/thunder_module.dart';

import 'test_utils.dart';

class _BitAssetsRPC extends BitAssetsRPC {
  _BitAssetsRPC() : super(binaryType: BinaryType.BINARY_TYPE_BITASSETS);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Slots extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = List.filled(256, null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Window extends ChangeNotifier implements WindowProvider {
  @override
  final Directory appDir;

  _Window(this.appDir);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Accounts route of BitWindow, with a text in place of each page.
List<AutoRoute> _sidechainsChildren() => [
  AutoRoute(
    path: '',
    page: PageInfo(AccountsRoute.name, builder: (_) => const Text('accounts home')),
    initial: true,
  ),
  AutoRoute(
    path: 'slots',
    page: PageInfo(SidechainSlotsRoute.name, builder: (_) => const Text('slot table')),
  ),
  AutoRoute(
    path: ':chain',
    page: SidechainHostRoute.page,
    children: [
      for (final name in {
        for (final module in hostedModules)
          for (final route in shellTabRoutes(module)) route.routeName,
      })
        AutoRoute(
          page: PageInfo(name, builder: (_) => Text('page $name')),
          initial: name == SidechainHomepageRoute.name,
        ),
    ],
  ),
];

/// BitWindow tabs: the sidechains tab, and one other tab.
class _TabsRouter extends AppRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      path: '/',
      initial: true,
      page: PageInfo(
        'TabsRoot',
        builder: (_) => AutoTabsRouter(
          routes: [
            SidechainsRoute(children: [SidechainHostRoute(chain: 'thunder')]),
            const PageRouteInfo('OtherTab'),
          ],
        ),
      ),
      children: [
        AutoRoute(path: 'sidechains', page: SidechainsRoute.page, children: _sidechainsChildren()),
        AutoRoute(
          path: 'other',
          page: PageInfo('OtherTab', builder: (_) => const Text('other tab')),
        ),
      ],
    ),
  ];
}

class _HostRouter extends AppRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(path: '/', page: SidechainsRoute.page, initial: true, children: _sidechainsChildren()),
  ];
}

AutoRoute _route(List<AutoRoute> routes, String name) => routes.firstWhere((route) => route.name == name);

List<String> _textsInOrder(WidgetTester tester, List<String> labels) {
  final found = [
    for (final label in labels.toSet())
      for (final element in find.text(label).evaluate()) (label, tester.getTopLeft(find.byWidget(element.widget)).dx),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final (label, _) in found) label];
}

void main() {
  const thunderTabs = ['Parent Chain', 'Explorer', 'BMM', 'Overview', 'Console', 'Settings', 'Withdrawal Explorer'];
  const bitAssetsTabs = [
    'Parent Chain',
    'Explorer',
    'BMM',
    'Home',
    'BitAssets',
    'Messaging',
    'Dutch Auction',
    'AMM',
    'Explorer',
    'Auctions',
    'Console',
    'Settings',
    'Withdrawal Explorer',
  ];

  group('host route', () {
    final root = _route(AppRouter().routes, RootRoute.name);
    final sidechains = _route(root.children!, SidechainsRoute.name);
    final host = _route(sidechains.children!, SidechainHostRoute.name);
    final hostChildren = {for (final route in host.children!) route.name};

    for (final (module, labels) in [(ThunderModule(), thunderTabs), (BitAssetsModule(), bitAssetsTabs)]) {
      test('${module.appName} has its tabs in order, each a child of the host route', () {
        expect(shellTabLabels(module), labels);
        final routes = shellTabRoutes(module);
        expect(routes, hasLength(labels.length));
        for (final route in routes) {
          expect(hostChildren, contains(route.routeName));
        }
      });
    }

    test('every hosted chain opens by its registry key', () {
      for (final module in hostedModules) {
        expect(hostedModuleByKey(module.chain.registryKey), same(module));
      }
      expect(hostedModuleByKey('bbc'), isNull);
    });
  });

  group('tab rows', () {
    tearDown(() => GetIt.I.reset());

    final thunder = ThunderModule();
    final index = ShellTabIndex.of(thunder);

    testWidgets('Parent Chain comes first, then the sidechain tabs, and no parent chain tab shows on its own', (
      tester,
    ) async {
      var selected = -1;
      await tester.pumpSailPage(
        ChainTabs(module: thunder, activeIndex: index.homepage, onSelect: (tab) => selected = tab),
      );

      expect(_textsInOrder(tester, ['Parent Chain', 'Home', 'Explorer', 'Console', 'Settings']), [
        'Parent Chain',
        'Home',
        'Explorer',
        'Console',
        'Settings',
      ]);
      expect(find.text('BMM'), findsNothing);
      expect(find.text('Transfer'), findsNothing);

      await tester.tap(find.text('Parent Chain'));
      expect(selected, index.parentChain);
      await tester.tap(find.text('Console'));
      expect(selected, index.console);
    });

    testWidgets('the sub-tabs hold Transfer, Withdrawal Explorer and BMM, and Parent Chain keeps the open one', (
      tester,
    ) async {
      var selected = -1;
      await tester.pumpSailPage(
        Column(
          children: [
            ChainTabs(module: thunder, activeIndex: index.withdrawalExplorer, onSelect: (tab) => selected = tab),
            ParentChainSubTabs(
              index: index,
              activeIndex: index.withdrawalExplorer,
              onSelect: (tab) => selected = tab,
              trailing: SailText.secondary13('Total in the Thunder slot: 2.13038800 BTC'),
            ),
          ],
        ),
      );

      expect(_textsInOrder(tester, ['Transfer', 'Withdrawal Explorer', 'BMM']), [
        'Transfer',
        'Withdrawal Explorer',
        'BMM',
      ]);
      expect(find.text('Total in the Thunder slot: 2.13038800 BTC'), findsOneWidget);

      await tester.tap(find.text('BMM'));
      expect(selected, index.bmm);
      await tester.tap(find.text('Transfer'));
      expect(selected, index.parentChain);
      await tester.tap(find.text('Parent Chain'));
      expect(selected, index.withdrawalExplorer, reason: 'Parent Chain keeps the open parent chain tab');
    });

    testWidgets('a chain that does not run dims the sidechain tabs and keeps Parent Chain', (tester) async {
      var selected = -1;
      await tester.pumpSailPage(
        ChainTabs(
          module: thunder,
          activeIndex: index.homepage,
          onSelect: (tab) => selected = tab,
          chainTabsEnabled: false,
        ),
      );

      await tester.tap(find.text('Console'));
      expect(selected, -1);
      await tester.tap(find.text('Parent Chain'));
      expect(selected, index.parentChain);
    });
  });

  group('host page', () {
    late Directory appDir;

    setUp(() async {
      await GetIt.I.reset();
      appDir = await Directory.systemTemp.createTemp('inapp-host');
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
      GetIt.I.registerSingleton<WindowProvider>(_Window(appDir));
      GetIt.I.registerSingleton<SidechainProvider>(_Slots());
      GetIt.I.registerSingleton<ThunderRPC>(MockThunderRPC());
      GetIt.I.registerSingleton<BitAssetsRPC>(_BitAssetsRPC());
      // ignore: invalid_use_of_visible_for_testing_member
      GetIt.I.registerSingleton<BinaryProvider>(
        BinaryProvider.test(appDir: appDir, binaries: [Thunder(), BitAssets()]),
      );
      GetIt.I.registerSingleton<SyncProvider>(SyncProvider(startTimer: false));
      GetIt.I.registerSingleton<BalanceProvider>(
        BalanceProvider(connections: [GetIt.I.get<ThunderRPC>(), GetIt.I.get<BitAssetsRPC>()]),
      );
      await registerTestDependencies();
      if (!GetIt.I.isRegistered<NotificationProvider>()) {
        GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
      }
      GetIt.I.registerSingleton<HostedChains>(
        HostedChains(
          binaries: GetIt.I.get<BinaryProvider>(),
          modules: hostedModules,
          applicationDir: appDir,
          log: GetIt.I.get<Logger>(),
          navigatorFor: (module) => HostChainNavigator(module.chain),
        ),
      );
      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setConnected(true);
    });

    tearDown(() async {
      await GetIt.I.reset();
      await appDir.delete(recursive: true);
    });

    // The scope reads the conf through real I/O, which a fake clock never runs.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 100 && find.byType(LoadingIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    Future<AppRouter> pumpHost(WidgetTester tester, {AppRouter? appRouter, bool waitForChain = false}) async {
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 2));
      });
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      final router = appRouter ?? _HostRouter();
      GetIt.I.registerSingleton<AppRouter>(router);
      await tester.pumpWidget(
        SailApp(
          dense: false,
          builder: (context) => MaterialApp.router(routerConfig: router.config()),
          initMethod: (_) async => (),
          accentColor: SailColorScheme.black,
          log: GetIt.I.get<Logger>(),
        ),
      );
      if (waitForChain) {
        // The scope reads the conf through real I/O, which a fake clock never runs.
        for (var i = 0; i < 200 && find.byType(HostedChainView, skipOffstage: false).evaluate().isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump();
        }
        return router;
      }
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('a click on a chain notification opens the chain at its tab', (tester) async {
      await pumpHost(tester);
      expect(find.text('accounts home'), findsOneWidget);

      final handler = sidechainTabHandler(
        moduleFor: hostedModuleByKey,
        navigatorFor: (module) => HostChainNavigator(module.chain),
      );
      final item = NotificationItem(
        id: 'deposit-thunder-a:0',
        title: 'Deposit received on Thunder',
        content: '1 BTC',
        dialogType: DialogType.success,
        timestamp: DateTime.utc(2026, 11, 1),
        action: sidechainTabAction,
        data: const {'chain': 'thunder', 'tab': 'ConsoleTabRoute'},
      );
      var opened = false;
      unawaited(handler(tester.element(find.text('accounts home')), item).then((value) => opened = value));
      // The navigation and the session read files, which a fake clock never runs.
      for (var i = 0; i < 100 && find.text('page ${ConsoleTabRoute.name}').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await settle(tester);

      expect(opened, isTrue);
      expect(GetIt.I.get<SidechainModule>(), isA<ThunderModule>());
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
    });

    testWidgets('a chain view stops its tickers while another BitWindow tab shows', (tester) async {
      await pumpHost(tester, appRouter: _TabsRouter(), waitForChain: true);
      bool shown() => TickerMode.valuesOf(tester.element(find.byType(HostedChainView, skipOffstage: false))).enabled;
      expect(shown(), isTrue);

      AutoTabsRouter.of(tester.element(find.byType(SidechainHostPage, skipOffstage: false))).setActiveIndex(1);
      await tester.pump();
      await tester.pump();
      expect(find.text('other tab'), findsOneWidget);
      expect(shown(), isFalse);
    });

    testWidgets('a click on the active Sidechains tab goes back to the Accounts home', (tester) async {
      await pumpHost(tester, appRouter: _TabsRouter(), waitForChain: true);
      final tabs = AutoTabsRouter.of(tester.element(find.byType(SidechainHostPage, skipOffstage: false)));

      await openSidechainsTab(tabs, 1);
      await tester.pumpAndSettle();
      expect(find.text('other tab'), findsOneWidget);

      await openSidechainsTab(tabs, 0);
      await tester.pumpAndSettle();
      expect(find.byType(HostedChainView), findsOneWidget);

      await openSidechainsTab(tabs, 0);
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(find.text('accounts home'), findsOneWidget);
      expect(find.byType(SidechainHostPage), findsNothing);
    });

    Future<void> openThunder(WidgetTester tester, AppRouter router) async {
      await router.navigate(SidechainsRoute(children: [SidechainHostRoute(chain: 'thunder')]));
      await tester.pump();
      await settle(tester);
    }

    void run(bool up) => (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setConnected(up);

    testWidgets('a running chain shows the rail with a green dot, the tab row and a chain menu', (tester) async {
      final router = await pumpHost(tester);
      await openThunder(tester, router);

      expect(find.byType(ChainRail), findsOneWidget);
      expect(find.byKey(const ValueKey('chain_rail_list')), findsOneWidget);
      expect(find.byKey(const ValueKey('chain_entry_thunder')), findsOneWidget);
      expect(find.byKey(const ValueKey('chain_dot_thunder')), findsOneWidget);
      expect(find.byKey(const ValueKey('chain_entry_bitassets')), findsNothing, reason: 'a stopped chain stays off');
      expect(find.text('Running'), findsNothing, reason: 'the head holds only the tabs');
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
      expect(find.byType(ChainStoppedCard), findsNothing);

      await tester.tap(find.byType(SailRowMenuButton));
      await tester.pumpAndSettle();
      for (final label in ['Stop', 'Edit homepage', 'View logs', 'Debug window', 'Node settings']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tapAt(const Offset(1400, 1000));
      await tester.pumpAndSettle();
    });

    testWidgets('Parent Chain opens Transfer, and its row opens Withdrawal Explorer and BMM', (tester) async {
      final router = await pumpHost(tester);
      await openThunder(tester, router);

      await tester.tap(find.text('Parent Chain'));
      await tester.pumpAndSettle();
      expect(find.text('page ${ParentChainRoute.name}'), findsOneWidget);

      await tester.tap(find.text('Withdrawal Explorer'));
      await tester.pumpAndSettle();
      expect(find.text('page ${WithdrawalExplorerRoute.name}'), findsOneWidget);

      await tester.tap(find.text('BMM'));
      await tester.pumpAndSettle();
      expect(find.text('page ${BmmRoute.name}'), findsOneWidget);

      await tester.tap(find.text('Console'));
      await tester.pumpAndSettle();
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
      expect(find.text('Transfer'), findsNothing);
    });

    testWidgets('a tab shows at full opacity in the first frame after the click', (tester) async {
      final router = await pumpHost(tester);
      await openThunder(tester, router);

      await tester.tap(find.text('Parent Chain'));
      await tester.pump();

      final page = find.text('page ${ParentChainRoute.name}');
      expect(page, findsOneWidget);
      final fades = tester.widgetList<FadeTransition>(find.ancestor(of: page, matching: find.byType(FadeTransition)));
      expect(fades.map((f) => f.opacity.value), everyElement(1.0));
      await tester.pumpAndSettle();
    });

    testWidgets('a stopped chain shows the stopped card in place of a sidechain tab, and Parent Chain still opens', (
      tester,
    ) async {
      run(false);
      final router = await pumpHost(tester);
      await openThunder(tester, router);

      expect(find.byType(ChainStoppedCard), findsOneWidget);
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsNothing);
      expect(find.byKey(const ValueKey('chain_entry_thunder')), findsOneWidget, reason: 'the open chain stays');
      expect(find.byKey(const ValueKey('chain_dot_thunder')), findsNothing, reason: 'no dot on a stopped chain');

      await tester.tap(find.text('Parent Chain'));
      await tester.pumpAndSettle();
      expect(find.byType(ChainStoppedCard), findsNothing);
      expect(find.text('page ${ParentChainRoute.name}'), findsOneWidget);
    });

    void installThunder({required bool updateAvailable}) {
      final base = Thunder();
      GetIt.I.get<BinaryProvider>().binaries[0] = base.copyWith(
        metadata: base.metadata.copyWith(
          remoteTimestamp: updateAvailable ? DateTime(2026, 2) : null,
          downloadedTimestamp: DateTime(2026, 1),
          binaryPath: File('/tmp/thunder'),
          updateable: true,
        ),
      );
    }

    testWidgets('a stopped chain offers Start first, and View logs as a link', (tester) async {
      run(false);
      installThunder(updateAvailable: false);
      final router = await pumpHost(tester);
      await openThunder(tester, router);

      expect(find.byKey(const ValueKey('chain_stopped_update')), findsNothing);
      expect(
        tester.widget<SailButton>(find.byKey(const ValueKey('chain_stopped_start'))).variant,
        ButtonVariant.primary,
      );
      expect(tester.widget<SailButton>(find.widgetWithText(SailButton, 'View logs')).variant, ButtonVariant.link);
    });

    testWidgets('a chain that starts shows the starting card, not the homepage, until it runs', (tester) async {
      run(false);
      installThunder(updateAvailable: false);
      final router = await pumpHost(tester);
      await openThunder(tester, router);
      expect(find.byKey(const ValueKey('chain_stopped_start')), findsOneWidget);

      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setInitializing(true);
      await tester.pump();

      expect(find.text('Thunder is starting'), findsOneWidget);
      expect(find.byKey(const ValueKey('chain_stopped_start')), findsNothing);
      expect(find.widgetWithText(SailButton, 'View logs'), findsOneWidget);
      expect(tester.widget<ChainTab>(find.widgetWithText(ChainTab, 'Home')).onTap, isNull);

      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setInitializing(false);
      run(true);
      await tester.pump();
      await tester.pump();

      expect(find.text('Thunder is starting'), findsNothing);
      expect(find.byKey(const ValueKey('chain_stopped_start')), findsNothing);
      expect(tester.widget<ChainTab>(find.widgetWithText(ChainTab, 'Home')).onTap, isNotNull);
    });

    testWidgets('a stopped chain with an update offers Update first, as the primary button', (tester) async {
      run(false);
      installThunder(updateAvailable: true);
      final router = await pumpHost(tester);
      await openThunder(tester, router);

      final update = find.byKey(const ValueKey('chain_stopped_update'));
      final start = find.byKey(const ValueKey('chain_stopped_start'));
      expect(tester.widget<SailButton>(update).variant, ButtonVariant.primary);
      expect(tester.widget<SailButton>(start).variant, ButtonVariant.outline);
      expect(tester.getCenter(update).dx, lessThan(tester.getCenter(start).dx));
    });

    testWidgets('the list icon on the rail goes back to the Accounts home', (tester) async {
      final router = await pumpHost(tester);
      await openThunder(tester, router);

      await tester.tap(find.byKey(const ValueKey('chain_rail_list')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('accounts home'), findsOneWidget);
    });

    testWidgets('a phone opens the chain with no rail, and the buttons under the title', (tester) async {
      SailStyleValues.phoneLayoutOverride = true;
      addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
      final router = await pumpHost(tester);
      await tester.binding.setSurfaceSize(const Size(402, 874));

      await router.navigate(SidechainsRoute(children: [SidechainHostRoute(chain: 'thunder')]));
      await tester.pump();
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(ChainRail), findsNothing, reason: 'no rail on a phone');
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
      final title = tester.getRect(find.text('Thunder').first);
      final deposit = tester.getRect(find.widgetWithText(SailButton, 'Deposit'));
      expect(deposit.top, greaterThan(title.bottom));
      expect(deposit.left, closeTo(title.left, 1));
      final menu = tester.getRect(
        find.byWidgetPredicate((w) => w is SailButton && w.icon == SailSVGAsset.ellipsisVertical),
      );
      expect(menu.height, lessThan(deposit.height + 4), reason: 'the menu button is about as tall as the others');
    });

    testWidgets('a chain opens with its tabs, and a switch swaps the chain scope', (tester) async {
      final router = await pumpHost(tester);
      expect(find.text('accounts home'), findsOneWidget);

      await router.navigate(SidechainsRoute(children: [SidechainHostRoute(chain: 'thunder')]));
      await tester.pump();
      await settle(tester);

      expect(GetIt.I.get<SidechainModule>(), isA<ThunderModule>());
      expect(find.byKey(const ValueKey('chain_entry_thunder')), findsOneWidget);
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
      for (final label in ['Parent Chain', 'Home', 'Explorer', 'Console', 'Settings']) {
        expect(find.text(label), findsWidgets);
      }

      await tester.tap(find.text('Console'));
      await tester.pumpAndSettle();
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);

      await router.navigate(SidechainsRoute(children: [SidechainHostRoute(chain: 'bitassets')]));
      await tester.pump();
      await settle(tester);

      expect(GetIt.I.get<SidechainModule>(), isA<BitAssetsModule>());
      expect(GetIt.I.get<SidechainRPC>(), same(GetIt.I.get<BitAssetsRPC>()));
      expect(GetIt.I.hasScope('sidechain-thunder'), isTrue, reason: 'a running chain keeps its session');
      expect(find.text('Dutch Auction'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chain_rail_list')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(find.text('accounts home'), findsOneWidget);
      expect(GetIt.I.isRegistered<SidechainModule>(), isFalse);
    });
  });
}
