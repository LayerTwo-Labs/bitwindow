import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitassets/bitassets_module.dart';
import 'package:bitnames/bitnames2_module.dart';
import 'package:bitnames/widgets/key_tool.dart';
import 'package:bitnames/widgets/restore_wallet.dart';
import 'package:bitwindow/main.dart' show windowPage;
import 'package:bitwindow/pages/chain_pages.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_chain_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:thunder/thunder_module.dart';
import 'package:truthcoin/routing/router.dart' show MarketDetailRoute, MarketsTabRoute;
import 'package:truthcoin/truthcoin_module.dart';
import 'package:zside/zside_module.dart';

import 'fake_sidechain_windows.dart';
import 'modern_harness.dart' show testWalletData;
import 'test_utils.dart';

class _Downloads extends DownloadProvider {
  final progress = <BinaryType, DownloadProgress>{};

  _Downloads() : super(startTimer: false);

  void show(DownloadProgress status) {
    progress[status.binary] = status;
    notifyListeners();
  }

  @override
  DownloadProgress? statusFor(BinaryType binary) => progress[binary];
}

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

  /// The identifier, title and arguments of each window that was opened.
  final opened = <(String, String, Map<String, dynamic>)>[];

  @override
  Future<WindowInfo?> open(SailWindow windowType, {Map<String, dynamic> arguments = const {}}) async {
    opened.add((windowType.identifier, windowType.name, arguments));
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The tab routes of every hosted chain, with a text in place of each page.
List<AutoRoute> _tabRoutes() => [
  for (final name in {
    for (final module in hostedModules)
      for (final route in embeddedTabRoutes(module)) route.routeName,
  })
    if (name == ChainMoreRoute.name)
      AutoRoute(page: ChainMoreRoute.page)
    else
      AutoRoute(
        page: PageInfo(name, builder: (_) => Text('page $name')),
        initial: name == SidechainHomepageRoute.name,
      ),
];

/// A sidechain window with a text in place of each tab.
class _WindowRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      path: '/conf',
      page: PageInfo(SidechainConfEditorRoute.name, builder: (_) => const Text('conf editor')),
    ),
    AutoRoute(path: '/:chain', page: SidechainHostRoute.page, children: _tabRoutes()),
  ];
}

AutoRoute _route(List<AutoRoute> routes, String name) => routes.firstWhere((route) => route.name == name);

/// A BTC header chain from 0 to [tip], whose tip hash starts 7b6e41ce.
List<BtcHeaderInfo> _btcHeaders(int tip) => [
  for (var h = 0; h <= tip; h++)
    BtcHeaderInfo(
      height: h,
      hash: h == tip ? '7b6e41ce${'0' * 56}' : h.toRadixString(16).padLeft(64, 'a'),
      prevHash: '',
      version: 1129531185,
      merkleRoot: '',
      time: 1796969658 + h,
      bits: '207fffff',
      nonce: 0,
      chainwork: (2 * (h + 1)).toRadixString(16).padLeft(64, '0'),
      medianTimePast: 1796969658,
      arrivedL2Height: h == 0 ? -1 : h,
      inBestChain: true,
      raw: '',
    ),
];

List<String> _textsInOrder(WidgetTester tester, List<String> labels) {
  final found = [
    for (final label in labels.toSet())
      for (final element in find.text(label).evaluate()) (label, tester.getTopLeft(find.byWidget(element.widget)).dx),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final (label, _) in found) label];
}

/// Refuses every outgoing socket, so no test reaches a node of the real install.
final class _NoNetwork extends IOOverrides {
  Future<Never> _refuse(dynamic host, int port) =>
      Future.error(SocketException('Connection refused: tests never connect', port: port));

  @override
  Future<Socket> socketConnect(host, int port, {sourceAddress, int sourcePort = 0, Duration? timeout}) =>
      _refuse(host, port);

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(host, int port, {sourceAddress, int sourcePort = 0}) =>
      _refuse(host, port);
}

void main() {
  IOOverrides? outer;
  setUpAll(() {
    outer = IOOverrides.current;
    IOOverrides.global = _NoNetwork();
  });
  tearDownAll(() => IOOverrides.global = outer);

  const thunderTabs = [
    'Parent Chain',
    'Explorer',
    'BMM',
    'Overview',
    'Throughput',
    'Console',
    'Settings',
    'Withdrawal Explorer',
  ];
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

  group('window router', () {
    final host = _route(SidechainWindowRouter().routes, SidechainHostRoute.name);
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

    test('the window holds the conf editor and the pages of the hosted chains', () {
      final names = {for (final route in SidechainWindowRouter().routes) route.name};
      expect(names, contains(SidechainConfEditorRoute.name));
      for (final route in hostedPageRoutes()) {
        expect(names, contains(route.name));
      }
    });

    test('the main window holds no chain view', () {
      final root = _route(AppRouter().routes, RootRoute.name);
      final sidechains = _route(root.children!, SidechainsRoute.name);
      expect(sidechains.children, anyOf(isNull, isEmpty), reason: 'the Sidechains tab is one page');
      expect([for (final r in AppRouter().routes) r.name], isNot(contains(SidechainHostRoute.name)));
    });

    test('every hosted chain opens by its registry key', () {
      for (final module in hostedModules) {
        expect(hostedModuleByKey(module.chain.registryKey), same(module));
      }
      expect(hostedModuleByKey('bbc'), isNull);
    });

    test('a route crosses windows as JSON with its path params and children', () {
      final route = MarketsTabRoute(children: [MarketDetailRoute(marketId: 'm1')]);
      final decoded = decodeRoute(jsonDecode(jsonEncode(encodeRoute(route))) as Map<String, dynamic>);
      expect(decoded.routeName, MarketsTabRoute.name);
      expect(decoded.initialChildren!.single.routeName, MarketDetailRoute.name);
      expect(decoded.initialChildren!.single.rawPathParams, {'marketId': 'm1'});
    });

    test('a window request opens the chain at its tab, with a page on top', () {
      final routes = sidechainWindowRoutes({
        'chain': 'thunder',
        'tab': encodeRoute(const ConsoleTabRoute()),
        'page': encodeRoute(const PageRouteInfo('SomePage')),
      });
      expect([for (final r in routes) r.routeName], [SidechainHostRoute.name, 'SomePage']);
      expect((routes.first.args as SidechainHostRouteArgs).chain, 'thunder');
      expect(routes.first.initialChildren!.single.routeName, ConsoleTabRoute.name);
    });
  });

  group('tab rows', () {
    test(
      'the big tabs are the fixed sidechain tabs, the chain tabs, then Parent Chain, each fixed tab with an icon',
      () {
        SailApp.activeStyle = SailThemeStyle.bitwindowV2;
        addTearDown(() => SailApp.activeStyle = null);
        final thunderTabs = hostedTabs(ThunderModule());
        expect(
          [for (final t in thunderTabs) t.label],
          ['Home', 'Explorer', 'Console', 'Settings', 'Throughput', 'Parent Chain'],
        );
        expect(thunderTabs.every((t) => t.icon != null), isTrue);
        final thunderIndex = ShellTabIndex.of(ThunderModule());
        expect(thunderTabs.last.group, thunderIndex.parentChainTabs);

        final bitAssets = [for (final t in hostedTabs(BitAssetsModule())) t.label];
        expect(bitAssets.sublist(4), [
          'BitAssets',
          'Messaging',
          'Dutch Auction',
          'AMM',
          'Asset Explorer',
          'Auctions',
          'Parent Chain',
        ]);
        for (final module in hostedModules) {
          final labels = [for (final t in hostedTabs(module)) t.label, ...ParentChainSubTabs.labels];
          expect(labels.toSet(), hasLength(labels.length), reason: '${module.chain.name}: no two tabs share a label');
        }
        expect([for (final t in hostedTabs(ZSideModule())) t.label].sublist(4), [
          'Shield/Deshield',
          'Melt/Cast',
          'Parent Chain',
        ]);
      },
    );

    tearDown(() => GetIt.I.reset());

    final thunder = ThunderModule();
    final index = ShellTabIndex.of(thunder);

    testWidgets('the sidechain tabs come first, then Parent Chain, and no parent chain tab shows on its own', (
      tester,
    ) async {
      var selected = -1;
      await tester.pumpSailPage(
        ChainTabs(module: thunder, activeIndex: index.homepage, onSelect: (tab) => selected = tab),
        style: SailThemeStyle.bitwindowV2,
      );

      expect(_textsInOrder(tester, ['Parent Chain', 'Home', 'Explorer', 'Console', 'Settings']), [
        'Home',
        'Explorer',
        'Console',
        'Settings',
        'Parent Chain',
      ]);
      expect(find.text('BMM'), findsNothing);
      expect(find.text('Transfer'), findsNothing);

      await tester.tap(find.text('Parent Chain'));
      expect(selected, index.parentChain);
      await tester.tap(find.text('Console'));
      expect(selected, index.console);
    });

    testWidgets('Classic puts Parent Chain first', (tester) async {
      await tester.pumpSailPage(
        ChainTabs(module: thunder, activeIndex: index.homepage, onSelect: (_) {}),
        style: SailThemeStyle.classic,
      );

      expect(_textsInOrder(tester, ['Parent Chain', 'Home', 'Explorer', 'Console', 'Settings']), [
        'Parent Chain',
        'Home',
        'Explorer',
        'Console',
        'Settings',
      ]);
      expect(
        [for (final t in hostedTabs(thunder)) t.label],
        [
          'Parent Chain',
          'Home',
          'Explorer',
          'Console',
          'Settings',
          'Throughput',
        ],
      );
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
              trailing: SailText.secondary13('Total Sidechain Wealth: 2.13038800 BTC'),
            ),
          ],
        ),
      );

      expect(_textsInOrder(tester, ['Transfer', 'Withdrawal Explorer', 'BMM']), [
        'Transfer',
        'Withdrawal Explorer',
        'BMM',
      ]);
      expect(find.text('Total Sidechain Wealth: 2.13038800 BTC'), findsOneWidget);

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

  group('chain window', () {
    late Directory appDir;
    late FakeSidechainWindows windows;
    late _WindowRouter router;

    setUp(() async {
      await GetIt.I.reset();
      appDir = await Directory.systemTemp.createTemp('chain-window');
      router = _WindowRouter();
      windows = FakeSidechainWindows();
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
      GetIt.I.registerSingleton<WindowProvider>(_Window(appDir));
      GetIt.I.registerSingleton<SidechainWindows>(windows);
      GetIt.I.registerSingleton<SidechainProvider>(_Slots());
      GetIt.I.registerSingleton<OrchestratorRPC>(MockOrchestratorRPC());
      GetIt.I.registerSingleton<ThunderRPC>(MockThunderRPC());
      GetIt.I.registerSingleton<BitAssetsRPC>(_BitAssetsRPC());
      GetIt.I.registerSingleton<CoinShiftRPC>(MockCoinShiftRPC()..btcHeaders = _btcHeaders(12));
      // ignore: invalid_use_of_visible_for_testing_member
      GetIt.I.registerSingleton<BinaryProvider>(
        BinaryProvider.test(appDir: appDir, binaries: [Thunder(), BitAssets(), CoinShift()]),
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
          modules: const [],
          applicationDir: appDir,
          log: GetIt.I.get<Logger>(),
          navigatorFor: (module) => HostChainNavigator(module.chain, () => router),
          chainEvents: false,
        ),
      );
      GetIt.I.registerSingleton<WalletReaderProvider>(WalletReaderProvider(appDir));
      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setConnected(true);
    });

    tearDown(() async {
      await GetIt.I.reset();
      await appDir.delete(recursive: true);
    });

    // The scope reads the conf through real I/O, which a fake clock never runs.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 200 && find.byType(HostedChainView).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    Future<void> pumpWindow(
      WidgetTester tester, {
      String chain = 'thunder',
      PageRouteInfo? tab,
      Size size = const Size(1440, 1024),
      SailThemeStyle? style,
    }) async {
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 2));
      });
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        SidechainWindowApp(
          arguments: {'chain': chain, if (tab != null) 'tab': encodeRoute(tab)},
          log: GetIt.I.get<Logger>(),
          router: router,
          look: style == null
              ? null
              : SailAppLook(theme: SailThemeValues.light, font: SailFontValues.inter, fontScale: 1, style: style),
        ),
      );
      await settle(tester);
    }

    void run(bool up) => (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setConnected(up);

    testWidgets('a chain window opens with the scope of its chain, at its homepage', (tester) async {
      await pumpWindow(tester);

      expect(GetIt.I.get<SidechainModule>(), isA<ThunderModule>());
      expect(GetIt.I.get<ChainNavigator>(), isA<HostChainNavigator>());
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
      for (final label in ['Parent Chain', 'Home', 'Explorer', 'Console', 'Settings']) {
        expect(find.text(label), findsWidgets);
      }

      await tester.tap(find.text('Console'));
      await tester.pumpAndSettle();
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
    });

    testWidgets('a new chain in the arguments changes the route and keeps the window', (tester) async {
      await pumpWindow(tester);
      final state = tester.state(find.byType(SidechainWindowApp));

      await tester.pumpWidget(
        SidechainWindowApp(arguments: const {'chain': 'bitnames2'}, log: GetIt.I.get<Logger>(), router: router),
      );
      await settle(tester);

      expect(tester.state(find.byType(SidechainWindowApp)), same(state));
      expect(GetIt.I.get<SidechainModule>(), isA<Bitnames2Module>());
    });

    testWidgets('a chain window opens at the tab that its arguments name', (tester) async {
      await pumpWindow(tester, tab: const ConsoleTabRoute());
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
    });

    testWidgets('a request from the main window shows a tab in the open window', (tester) async {
      await pumpWindow(tester);

      await showSidechainRoute(jsonEncode({'chain': 'thunder', 'tab': encodeRoute(const ConsoleTabRoute())}));
      await tester.pumpAndSettle();
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
    });

    testWidgets('the chain navigator opens tabs and pages in the window', (tester) async {
      await pumpWindow(tester);

      await GetIt.I.get<ChainNavigator>().openTab(const ConsoleTabRoute());
      await tester.pumpAndSettle();
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);

      unawaited(GetIt.I.get<ChainNavigator>().push(SidechainConfEditorRoute()));
      await tester.pumpAndSettle();
      expect(find.text('conf editor'), findsOneWidget);
    });

    testWidgets('a chain in the rail of the main window opens tabs and pages in its view, and pops them', (
      tester,
    ) async {
      windows.rail = ChainRail()..inUse = true;
      await windows.rail!.show({'chain': 'thunder'});
      GetIt.I.get<HostedChains>().dispose();
      GetIt.I.unregister<HostedChains>();
      GetIt.I.registerSingleton<HostedChains>(
        HostedChains(
          binaries: GetIt.I.get<BinaryProvider>(),
          modules: const [],
          applicationDir: appDir,
          log: GetIt.I.get<Logger>(),
          navigatorFor: (module) => ChainWindowNavigator(module.chain),
          chainEvents: false,
        ),
      );
      await pumpWindow(tester);

      await GetIt.I.get<ChainNavigator>().openTab(const ConsoleTabRoute());
      await tester.pumpAndSettle();
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);

      unawaited(GetIt.I.get<ChainNavigator>().push(SidechainConfEditorRoute()));
      await tester.pumpAndSettle();
      expect(find.text('conf editor'), findsOneWidget);

      await GetIt.I.get<ChainNavigator>().pop();
      await tester.pumpAndSettle();
      expect(find.text('conf editor'), findsNothing);
      expect(windows.opened, isEmpty);
    });

    testWidgets('a closed window drops the view scope, and a running chain keeps its session', (tester) async {
      await pumpWindow(tester);
      expect(GetIt.I.isRegistered<SidechainModule>(), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => GetIt.I.get<HostedChains>().settled());
      expect(GetIt.I.isRegistered<SidechainModule>(), isFalse);
      expect(GetIt.I.hasScope('sidechain-thunder'), isTrue);
    });

    testWidgets('a running chain shows the menu bar, the big tabs and the status bar, and no rail', (tester) async {
      await pumpWindow(tester);

      expect(find.byType(SailMenuBar), findsOneWidget);
      for (final menu in ['File', 'View', 'Tools', 'Settings', 'Help']) {
        expect(find.text(menu), findsWidgets, reason: menu);
      }
      expect(find.byType(QtTab), findsNWidgets(6));
      expect(find.byType(SailRowMenuButton), findsNothing, reason: 'the menu bar holds the chain menu');
      expect(find.byKey(const ValueKey('chain_rail_list')), findsNothing);
      expect(find.byKey(const ValueKey('chain_entry_thunder')), findsNothing);
      expect(find.byKey(const ValueKey('chain_status_bar')), findsOneWidget);
      expect(find.textContaining('Node '), findsNothing, reason: 'the node runs');
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
      expect(find.byType(ChainStoppedCard), findsNothing);
    });

    testWidgets('a running CoinShift keeps its BTC tip on the Headers tab, not in the status bar', (tester) async {
      (GetIt.I.get<CoinShiftRPC>() as MockCoinShiftRPC).setConnected(true);
      await pumpWindow(tester, chain: 'coinshift');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(find.textContaining('BTC: '), findsNothing);
      expect(find.text('Headers'), findsOneWidget);
    });

    testWidgets('Thunder shows no BTC tip', (tester) async {
      await pumpWindow(tester);
      expect(find.textContaining('BTC: '), findsNothing);
    });

    testWidgets('Ctrl+Right and Alt+N switch the big tabs in their on-screen order', (tester) async {
      await pumpWindow(tester);

      Future<void> chord(LogicalKeyboardKey mod, LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(mod);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(mod);
        await tester.pumpAndSettle();
      }

      await chord(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit1);
      expect(find.text('page ${ParentChainRoute.name}'), findsOneWidget, reason: 'Classic puts Parent Chain first');
      await tester.tap(find.text('BMM'));
      await tester.pumpAndSettle();
      await chord(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget, reason: 'Home follows Parent Chain');
      await chord(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
      expect(find.text('page ${ExplorerRoute.name}'), findsOneWidget);
      await chord(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit4);
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
      await chord(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit5);
      expect(find.text('page ${SidechainSettingsRoute.name}'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await chord(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowLeft);
      }
      expect(find.text('page ${ParentChainRoute.name}'), findsOneWidget, reason: 'Parent Chain lands on Transfer');
    });

    Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Future<void> altLetter(WidgetTester tester, LogicalKeyboardKey letter) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(letter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    testWidgets('the keyboard drives the menu bar: Alt selects File, Down opens it, Esc twice leaves', (tester) async {
      await pumpWindow(tester);

      await key(tester, LogicalKeyboardKey.altLeft);
      expect(find.text('Stop Thunder'), findsNothing, reason: 'Alt selects File without opening it');
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(find.text('Stop Thunder'), findsOneWidget);
      expect(find.text('Exit'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.escape);
      await key(tester, LogicalKeyboardKey.escape);
      expect(find.text('Stop Thunder'), findsNothing);
    });

    testWidgets('Alt+V then W opens Withdrawal Explorer, Alt+V then C opens Console', (tester) async {
      await pumpWindow(tester);

      await altLetter(tester, LogicalKeyboardKey.keyV);
      await key(tester, LogicalKeyboardKey.keyW);
      expect(find.text('page ${WithdrawalExplorerRoute.name}'), findsOneWidget);
      expect(tester.widget<QtTab>(find.widgetWithText(QtTab, 'Parent Chain')).active, isTrue);

      await altLetter(tester, LogicalKeyboardKey.keyV);
      await key(tester, LogicalKeyboardKey.keyC);
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
    });

    testWidgets('Ctrl+Q exits the window', (tester) async {
      await pumpWindow(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(windows.closed, 1);
    });

    testWidgets('an open dialog mutes the menu bar and the tab keys', (tester) async {
      await pumpWindow(tester);

      await altLetter(tester, LogicalKeyboardKey.keyH);
      await key(tester, LogicalKeyboardKey.keyA);
      expect(find.text('About Thunder'), findsOneWidget, reason: 'Help > About opens the dialog');

      await altLetter(tester, LogicalKeyboardKey.keyV);
      expect(find.text('Withdrawal Explorer'), findsNothing, reason: 'the View menu stays shut');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget, reason: 'the tab stays');
    });

    testWidgets('the menus follow the chain: a stop turns Stop into Download', (tester) async {
      await pumpWindow(tester);
      await altLetter(tester, LogicalKeyboardKey.keyF);
      expect(find.text('Stop Thunder'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.escape);
      await key(tester, LogicalKeyboardKey.escape);

      run(false);
      await tester.pumpAndSettle();
      await altLetter(tester, LogicalKeyboardKey.keyF);
      expect(find.text('Stop Thunder'), findsNothing);
      expect(find.text('Download Thunder'), findsWidgets);
    });

    testWidgets('while the home page is edited, the View menu does not leave it', (tester) async {
      await pumpWindow(tester);
      GetIt.I.get<SidechainHomepageProvider>().startEdit();
      await tester.pumpAndSettle();

      await altLetter(tester, LogicalKeyboardKey.keyV);
      await key(tester, LogicalKeyboardKey.keyC);
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
      expect(GetIt.I.get<SidechainHomepageProvider>().editing, isTrue);
    });

    testWidgets('the File menu shows the Sidechains tab of the main window, and opens another running chain', (
      tester,
    ) async {
      GetIt.I.get<BitAssetsRPC>().connected = true;
      await pumpWindow(tester);

      await tester.tap(find.text('File'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All Sidechains'));
      await tester.pumpAndSettle();
      expect(windows.shownSidechains, 1);

      await tester.tap(find.text('File'));
      await tester.pumpAndSettle();
      expect(find.text('Thunder'), findsNothing, reason: 'the chain of the window is not in the list');
      await tester.tap(find.text('BitAssets'));
      await tester.pumpAndSettle();
      expect(windows.chains, ['BitAssets']);
      expect(GetIt.I.get<SidechainModule>(), isA<ThunderModule>(), reason: 'the window keeps its chain');
    });

    testWidgets('a stopped chain offers Download in the File menu, and only Parent Chain in View and the tab keys', (
      tester,
    ) async {
      run(false);
      await pumpWindow(tester);

      await tester.tap(find.text('File'));
      await tester.pumpAndSettle();
      expect(find.text('Download Thunder'), findsNWidgets(2), reason: 'the menu item and the stopped card');
      await key(tester, LogicalKeyboardKey.escape);
      await key(tester, LogicalKeyboardKey.escape);

      await altLetter(tester, LogicalKeyboardKey.keyV);
      await key(tester, LogicalKeyboardKey.keyH);
      expect(find.byType(ChainStoppedCard), findsOneWidget, reason: 'Home is disabled');
      await key(tester, LogicalKeyboardKey.keyT);
      expect(find.text('page ${ParentChainRoute.name}'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('page ${ParentChainRoute.name}'), findsOneWidget, reason: 'the keys skip the dimmed tabs');
    });

    Finder navPage(ShellPage page) => find.byKey(ValueKey('chain_page_${page.name}'));

    /// The one window that opened is the Key Tool, and its page builds.
    Future<void> expectToolWindow<T extends Widget>(WidgetTester tester, String label, SailThemeStyle style) async {
      expect(find.byType(T), findsNothing, reason: 'the chain window stays as it is');
      final (type, title, arguments) = (GetIt.I.get<WindowProvider>() as _Window).opened.single;
      expect(title, label);
      await tester.pumpWidget(
        SailApp(
          dense: false,
          look: SailAppLook(theme: SailThemeValues.light, font: SailFontValues.inter, fontScale: 1, style: style),
          builder: (context) => MaterialApp(home: Scaffold(body: windowPage(type, arguments, File('log')))),
          initMethod: (_) async => (),
          accentColor: SailColorScheme.black,
          log: GetIt.I.get<Logger>(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(T), findsOneWidget);
    }

    testWidgets('the Tools menu of BitNames II opens the Key Tool in its own window', (tester) async {
      await pumpWindow(tester, chain: 'bitnames2', style: SailThemeStyle.classic);
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Key Tool'));
      await tester.pumpAndSettle();
      await expectToolWindow<KeyTool>(tester, 'Key Tool', SailThemeStyle.classic);
      expect(ThunderModule().tools, isEmpty);
    });

    testWidgets('the More page of a modern BitNames II window opens the Key Tool in its own window', (tester) async {
      await pumpWindow(tester, chain: 'bitnames2', style: SailThemeStyle.bitwindowV2);
      await tester.tap(navPage(ShellPage.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Key Tool'));
      await tester.pumpAndSettle();
      await expectToolWindow<KeyTool>(tester, 'Key Tool', SailThemeStyle.bitwindowV2);
    });

    for (final style in [SailThemeStyle.classic, SailThemeStyle.bitwindowV2]) {
      testWidgets('a ${style.name} BitNames II window opens Restore Wallet in its own window', (tester) async {
        await pumpWindow(tester, chain: 'bitnames2', style: style);
        await tester.tap(style == SailThemeStyle.classic ? find.text('Tools') : navPage(ShellPage.more));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restore Wallet'));
        await tester.pumpAndSettle();
        await expectToolWindow<RestoreWallet>(tester, 'Restore Wallet', style);
      });
    }

    testWidgets('a modern window has a side nav with the pages of the chain, and no big tabs', (tester) async {
      GetIt.I.get<BitAssetsRPC>().connected = true;
      await pumpWindow(tester, style: SailThemeStyle.bitwindowV2);

      expect(find.byType(QtTab), findsNothing);
      expect(find.byKey(const ValueKey('chain_status_bar')), findsNothing);
      expect(tester.widget<ChainPageItem>(navPage(ShellPage.home)).selected, isTrue);

      await tester.tap(navPage(ShellPage.activity));
      await tester.pumpAndSettle();
      expect(find.text('page ${ChainActivityRoute.name}'), findsOneWidget);

      await tester.tap(navPage(ShellPage.more));
      await tester.pumpAndSettle();
      expect(find.byType(ChainMorePage), findsOneWidget);
      expect(tester.widget<ChainPageItem>(navPage(ShellPage.more)).selected, isTrue);

      await tester.tap(find.text('BitAssets'));
      expect(windows.chains, ['BitAssets']);
      await tester.tap(find.text('All Sidechains'));
      expect(windows.shownSidechains, 1);
    });

    Future<void> openMore(WidgetTester tester) async {
      await pumpWindow(tester, style: SailThemeStyle.bitwindowV2);
      await tester.tap(navPage(ShellPage.more));
      await tester.pumpAndSettle();
    }

    testWidgets('a failed stop on More shows its error', (tester) async {
      await openMore(tester);
      await tester.tap(find.text('Stop Thunder'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not stop Thunder'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
    });

    testWidgets('More shows the progress of a download', (tester) async {
      final downloads = _Downloads();
      GetIt.I.registerSingleton<DownloadProvider>(downloads);
      run(false);
      await openMore(tester);
      expect(find.text('Download Thunder'), findsOneWidget);
      downloads.show(const DownloadProgress(binary: BinaryType.BINARY_TYPE_THUNDER, mbDownloaded: 62, mbTotal: 100));
      await tester.pump();
      expect(find.text('Download Thunder'), findsNothing);
      expect(find.textContaining('62%'), findsOneWidget);
    });

    testWidgets('a tab under More keeps More selected, also from the arguments of the window', (tester) async {
      await pumpWindow(tester, tab: const ConsoleTabRoute(), style: SailThemeStyle.bitwindowV2);
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
      expect(tester.widget<ChainPageItem>(navPage(ShellPage.more)).selected, isTrue);
    });

    testWidgets('a narrow modern window has the tab bar', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(420, 800);
      addTearDown(tester.view.reset);
      await pumpWindow(tester, size: const Size(420, 800), style: SailThemeStyle.bitwindowV2);

      expect(find.byType(ModernSideNav), findsNothing);
      await tester.tap(find.byKey(const ValueKey('phone_tab_more')));
      await tester.pumpAndSettle();
      expect(find.byType(ChainMorePage), findsOneWidget);
      await tester.tap(find.text('Sidechains'));
      expect(windows.shownSidechains, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wallet with no seed sees no wallet page in the window', (tester) async {
      GetIt.I.get<WalletReaderProvider>()
        ..wallets = [testWalletData('w5', 'Vault', seedless: true)]
        ..activeWalletId = 'w5';
      await pumpWindow(tester, style: SailThemeStyle.bitwindowV2);
      expect(find.byType(SeedlessCard), findsOneWidget);
      await tester.tap(navPage(ShellPage.activity));
      await tester.pumpAndSettle();
      expect(find.byType(SeedlessCard), findsOneWidget);
      await tester.tap(navPage(ShellPage.more));
      await tester.pumpAndSettle();
      expect(find.byType(SeedlessCard), findsNothing);
      expect(homepageEditable(tester.element(find.byType(HostedChainView)), ThunderModule()), isFalse);

      await pumpWindow(tester, style: SailThemeStyle.classic);
      expect(find.byType(SeedlessCard), findsNothing);
      expect(homepageEditable(tester.element(find.byType(HostedChainView)), ThunderModule()), isTrue);
    });

    testWidgets('a Modern homepage has an editor only when a widget can go on it', (tester) async {
      await pumpWindow(tester, style: SailThemeStyle.bitwindowV2);
      final context = tester.element(find.byType(HostedChainView));
      expect(homepageEditable(context, ThunderModule()), isFalse);
      expect(homepageEditable(context, TruthcoinModule()), isTrue);
    });

    testWidgets('Parent Chain opens Transfer, and its row opens Withdrawal Explorer and BMM', (tester) async {
      await pumpWindow(tester);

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
      await pumpWindow(tester);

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
      await pumpWindow(tester);

      expect(find.byType(ChainStoppedCard), findsOneWidget);
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsNothing);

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
      await pumpWindow(tester);

      expect(find.byKey(const ValueKey('chain_stopped_update')), findsNothing);
      expect(
        tester.widget<SailButton>(find.byKey(const ValueKey('chain_stopped_start'))).variant,
        ButtonVariant.primary,
      );
      expect(tester.widget<SailButton>(find.widgetWithText(SailButton, 'View Logs')).variant, ButtonVariant.link);
    });

    testWidgets('a chain that starts shows the starting card, not the homepage, until it runs', (tester) async {
      run(false);
      installThunder(updateAvailable: false);
      await pumpWindow(tester);
      expect(find.byKey(const ValueKey('chain_stopped_start')), findsOneWidget);

      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setInitializing(true);
      await tester.pump();

      expect(find.text('Thunder is starting'), findsOneWidget);
      expect(find.byKey(const ValueKey('chain_stopped_start')), findsNothing);
      expect(find.widgetWithText(SailButton, 'View Logs'), findsOneWidget);
      expect(tester.widget<QtTab>(find.widgetWithText(QtTab, 'Home')).onTap, isNull);

      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setInitializing(false);
      run(true);
      await tester.pump();
      await tester.pump();

      expect(find.text('Thunder is starting'), findsNothing);
      expect(find.byKey(const ValueKey('chain_stopped_start')), findsNothing);
      expect(tester.widget<QtTab>(find.widgetWithText(QtTab, 'Home')).onTap, isNotNull);
    });

    testWidgets('a stopped chain with an update offers Update first, as the primary button', (tester) async {
      run(false);
      installThunder(updateAvailable: true);
      await pumpWindow(tester);

      final update = find.byKey(const ValueKey('chain_stopped_update'));
      final start = find.byKey(const ValueKey('chain_stopped_start'));
      expect(tester.widget<SailButton>(update).variant, ButtonVariant.primary);
      expect(tester.widget<SailButton>(start).variant, ButtonVariant.outline);
      expect(tester.getCenter(update).dx, lessThan(tester.getCenter(start).dx));
    });

    testWidgets('a phone opens the chain with no rail, and the buttons under the title', (tester) async {
      SailStyleValues.phoneLayoutOverride = true;
      addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
      await pumpWindow(tester);
      await tester.binding.setSurfaceSize(const Size(402, 874));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SailMenuBar), findsNothing, reason: 'no menu bar on a phone');
      expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
      expect(find.text('Open in separate window'), findsNothing);
      final title = tester.getRect(find.text('Thunder').first);
      final deposit = tester.getRect(find.widgetWithText(SailButton, 'Deposit'));
      expect(deposit.top, greaterThan(title.bottom));
      expect(deposit.left, closeTo(title.left, 1));
      final menu = tester.getRect(
        find.byWidgetPredicate((w) => w is SailButton && w.icon == SailSVGAsset.ellipsisVertical),
      );
      expect(menu.height, lessThan(deposit.height + 4), reason: 'the menu button is about as tall as the others');
    });
  });

  group('embedded chain', () {
    late Directory appDir;
    late ChainRail rail;
    late _WindowRouter router;

    setUp(() async {
      await GetIt.I.reset();
      appDir = await Directory.systemTemp.createTemp('embedded-chain');
      router = _WindowRouter();
      rail = ChainRail()..inUse = true;
      GetIt.I.registerSingleton<ChainRail>(rail);
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
      GetIt.I.registerSingleton<WindowProvider>(_Window(appDir));
      GetIt.I.registerSingleton<SidechainWindows>(FakeSidechainWindows()..rail = rail);
      GetIt.I.registerSingleton<WalletReaderProvider>(WalletReaderProvider(appDir));
      GetIt.I.registerSingleton<SidechainProvider>(_Slots());
      GetIt.I.registerSingleton<OrchestratorRPC>(MockOrchestratorRPC());
      GetIt.I.registerSingleton<ThunderRPC>(MockThunderRPC()..setConnected(true));
      GetIt.I.registerSingleton<BinaryProvider>(
        // ignore: invalid_use_of_visible_for_testing_member
        BinaryProvider.test(appDir: appDir, binaries: [Thunder()]),
      );
      GetIt.I.registerSingleton<SyncProvider>(SyncProvider(startTimer: false));
      GetIt.I.registerSingleton<BalanceProvider>(BalanceProvider(connections: [GetIt.I.get<ThunderRPC>()]));
      await registerTestDependencies();
      if (!GetIt.I.isRegistered<NotificationProvider>()) {
        GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
      }
      GetIt.I.registerSingleton<HostedChains>(
        HostedChains(
          binaries: GetIt.I.get<BinaryProvider>(),
          modules: const [],
          applicationDir: appDir,
          log: GetIt.I.get<Logger>(),
          navigatorFor: (module) => HostChainNavigator(module.chain, () => router),
          chainEvents: false,
        ),
      );
    });

    tearDown(() async {
      await GetIt.I.reset();
      await appDir.delete(recursive: true);
    });

    Future<void> pumpEmbedded(WidgetTester tester, {ShellPage page = ShellPage.home, bool phone = false}) async {
      SailStyleValues.phoneLayoutOverride = phone;
      addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 2));
      });
      await tester.binding.setSurfaceSize(phone ? const Size(390, 700) : const Size(1200, 800));
      await rail.openPage('thunder', page);
      await tester.pumpWidget(
        EmbeddedChain(
          child: SidechainWindowApp(
            arguments: rail.request!,
            log: GetIt.I.get<Logger>(),
            router: router,
            look: SailAppLook(
              theme: SailThemeValues.light,
              font: SailFontValues.inter,
              fontScale: 1,
              style: SailThemeStyle.bitwindowV2,
            ),
          ),
        ),
      );
      for (var i = 0; i < 200 && find.byType(HostedChainView).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    for (final phone in [false, true]) {
      testWidgets('Home shows no nav and no status bar of its own, ${phone ? 'phone' : 'desktop'}', (tester) async {
        await pumpEmbedded(tester, phone: phone);

        expect(tester.takeException(), isNull);
        expect(find.text('page ${SidechainHomepageRoute.name}'), findsOneWidget);
        expect(find.byType(TopNav), findsNothing);
        expect(find.byKey(const ValueKey('chain_status_bar')), findsNothing);
        expect(rail.chainPage, ShellPage.home);
      });
    }

    testWidgets('the nav opens Activity, also while the node does not run', (tester) async {
      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setConnected(false);
      await pumpEmbedded(tester, page: ShellPage.activity);

      expect(find.text('page ${ChainActivityRoute.name}'), findsOneWidget);
      expect(find.byType(ChainStoppedCard), findsNothing);
      expect(rail.chainPage, ShellPage.activity);
    });

    testWidgets('More holds the tools of the chain, and stays selected on the tool it opens', (tester) async {
      await pumpEmbedded(tester, page: ShellPage.more);

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('chain_status_bar')), findsOneWidget);
      for (final label in [
        'Explorer',
        'Throughput',
        'Console',
        'Settings',
        'Withdrawal Explorer',
        'BMM',
        'Stop Thunder',
        'Node Settings',
        'View Logs',
        'Debug Window',
      ]) {
        expect(find.byKey(ValueKey('more_$label')), findsOneWidget, reason: label);
      }

      await tester.ensureVisible(find.byKey(const ValueKey('more_Console')));
      await tester.tap(find.byKey(const ValueKey('more_Console')));
      await tester.pumpAndSettle();
      expect(find.text('page ${ConsoleTabRoute.name}'), findsOneWidget);
      expect(rail.chainPage, ShellPage.more);
    });

    testWidgets('a wallet with no seed opens no page of another wallet, but keeps the tools', (tester) async {
      final wallets = GetIt.I.get<WalletReaderProvider>();
      await pumpEmbedded(tester);
      final homepage = GetIt.I.get<SidechainHomepageProvider>()..startEdit();
      expect(homepage.editing, isTrue);
      wallets
        ..wallets = [testWalletData('w5', 'Vault', seedless: true)]
        ..activeWalletId = 'w5'
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.textContaining('Vault has no seed on this computer'), findsOneWidget);
      expect(homepage.editing, isFalse, reason: 'the card covers the Done button');
      for (final (page, shown) in [(ShellPage.activity, false), (ShellPage.more, true)]) {
        await rail.openPage('thunder', page);
        await tester.pumpAndSettle();
        expect(find.byType(SeedlessCard), shown ? findsNothing : findsOneWidget, reason: '$page');
      }
      for (final (label, blocked) in [('Throughput', false), ('Transfer', true)]) {
        await rail.openPage('thunder', ShellPage.more);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(ValueKey('more_$label')));
        await tester.tap(find.byKey(ValueKey('more_$label')));
        await tester.pumpAndSettle();
        expect(find.byType(SeedlessCard), blocked ? findsOneWidget : findsNothing, reason: label);
      }
    });

    testWidgets('the buttons of a stopped chain block a second tap', (tester) async {
      (GetIt.I.get<ThunderRPC>() as MockThunderRPC).setConnected(false);
      await pumpEmbedded(tester);
      final buttons = find.descendant(of: find.byType(ChainStoppedCard), matching: find.byType(ModernTaskButton));
      expect(buttons, findsWidgets);
      expect(find.descendant(of: find.byType(ChainStoppedCard), matching: find.byType(SailButton)), findsNothing);
    });

    testWidgets('a page over the chain mutes the tab keys of the chain', (tester) async {
      await pumpEmbedded(tester);
      Future<void> next() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      rail.showOver(const SizedBox());
      await tester.pumpAndSettle();
      await next();
      expect(rail.chainPage, ShellPage.home);

      rail.closeOver();
      await tester.pumpAndSettle();
      await next();
      expect(rail.chainPage, isNot(ShellPage.home));
    });

    testWidgets('the nav changes the page of the open chain', (tester) async {
      await pumpEmbedded(tester);

      await rail.openPage('thunder', ShellPage.more);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('more_Console')), findsOneWidget);
      expect(rail.chainPage, ShellPage.more);
    });
  });

  group('main window', () {
    late FakeSidechainWindows windows;

    setUp(() async {
      await GetIt.I.reset();
      windows = FakeSidechainWindows();
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
      GetIt.I.registerSingleton<SidechainWindows>(windows);
    });

    tearDown(() => GetIt.I.reset());

    testWidgets('a click on a chain notification opens the window of the chain at its tab', (tester) async {
      await tester.pumpSailPage(const Text('main'));
      final handler = sidechainTabHandler(
        moduleFor: hostedModuleByKey,
        navigatorFor: (module) => ChainWindowNavigator(module.chain),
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

      expect(await handler(tester.element(find.text('main')), item), isTrue);
      expect(windows.opened, [('Thunder', ConsoleTabRoute.name, null)]);
    });

    test('a chain page from the main window opens on top in the window of the chain', () async {
      await ChainWindowNavigator(Truthcoin()).push(const PageRouteInfo('MarketCreationRoute'));
      expect(windows.opened, [('Truthcoin', null, 'MarketCreationRoute')]);
    });
  });
}
