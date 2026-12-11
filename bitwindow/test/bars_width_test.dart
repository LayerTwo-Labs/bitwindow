import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/peers_provider.dart';
import 'package:bitwindow/providers/ecash_migration_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/providers/price_provider.dart';

import 'mocks/store_mock.dart';
import 'test_utils.dart';

class _Connection extends ChangeNotifier implements RPCConnection {
  _Connection(this.binary);

  @override
  Binary binary;

  @override
  bool connected = true;

  @override
  bool initializingBinary = false;

  @override
  bool stoppingBinary = false;

  @override
  String? connectionError;

  @override
  String? startupError;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Core extends _Connection implements BitcoindConnection {
  _Core() : super(BitcoinCore());
}

class _Enforcer extends _Connection implements EnforcerRPC {
  _Enforcer() : super(Enforcer());
}

class _Bitwindow extends _Connection implements BitwindowRPC {
  _Bitwindow() : super(BitWindow());
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  String ecashNetworkId = '';

  @override
  bool get networkSupportsSidechains => true;

  @override
  String? get detectedDataDir => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EnforcerConf extends ChangeNotifier implements EnforcerConfProvider {
  @override
  EnforcerConfig? currentConfig;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet extends ChangeNotifier implements WalletReaderProvider {
  @override
  bool get hasNoWallet => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements BalanceProvider {
  @override
  String? get error => null;

  @override
  final newestTransactions = ValueNotifier<List<wmpb.TransactionEntry>?>(null);

  @override
  double balance = 1.5;

  @override
  double pendingBalance = 0;

  @override
  double maturingBalance = 0;

  @override
  double sidechainBalance = 0;

  @override
  double sidechainPendingBalance = 0;

  @override
  bool get initialized => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Price extends ChangeNotifier implements PriceProvider {
  @override
  double toUsd(double amount) => amount * 100000;

  @override
  double? get usdPrice => 100000;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Update extends ChangeNotifier implements UpdateProvider {
  @override
  bool get updateAvailable => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  String address = '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Peers extends ChangeNotifier implements PeersProvider {
  @override
  List<Peer> peers = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Blockchain extends ChangeNotifier implements BlockchainProvider {
  @override
  SyncProvider get syncProvider => GetIt.I.get<SyncProvider>();

  @override
  BitcoindConnection get mainchain => GetIt.I.get<BitcoindConnection>();

  @override
  List<Block> blocks = [];

  @override
  int peerCount = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _navs = [for (final t in bitwindowNavTabs(drivechain: true)) t.nav];

/// The test route of a tab: the label with no slash, then Route.
String _routeName(TopNavRoute nav) => '${nav.label!.replaceAll('/', '')}Route';

void main() {
  late SyncProvider sync;

  setUpAll(() async {
    await loadBundledFonts();
  });

  setUp(() async {
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: MockStore(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: MockStore(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BinaryProvider>(
      BinaryProvider.test(appDir: Directory.systemTemp, binaries: [BitcoinCore(), Enforcer(), BitWindow()]),
    );
    GetIt.I.registerSingleton<LogProvider>(LogProvider());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
    GetIt.I.registerSingleton<EnforcerConfProvider>(_EnforcerConf());
    GetIt.I.registerSingleton<NodeModeProvider>(NodeModeProvider()..mode = wmpb.NodeMode.NODE_MODE_FULL);
    GetIt.I.registerSingleton<WalletReaderProvider>(_Wallet());
    GetIt.I.registerSingleton<BitcoindConnection>(_Core());
    GetIt.I.registerSingleton<EnforcerRPC>(_Enforcer());
    final bitwindow = _Bitwindow();
    GetIt.I.registerSingleton<BitwindowRPC>(bitwindow);
    GetIt.I.registerSingleton<BalanceProvider>(_Balance());
    GetIt.I.registerSingleton<PriceProvider>(_Price());
    GetIt.I.registerSingleton<UpdateProvider>(_Update());
    GetIt.I.registerSingleton<TransactionProvider>(_Transactions());
    GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
    GetIt.I.registerSingleton<ECashMigrationProvider>(ECashMigrationProvider());
    sync = SyncProvider(
      startTimer: false,
      additionalConnection: SyncConnection(rpc: bitwindow, name: 'BitWindow'),
    );
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 412000, progressGoal: 997070, lastBlockAt: null);
    sync.enforcerSyncInfo = SyncInfo(progressCurrent: 41000, progressGoal: 997070, lastBlockAt: null);
    sync.bitwindowdSyncInfo = SyncInfo(progressCurrent: 41000, progressGoal: 997070, lastBlockAt: null);
    GetIt.I.registerSingleton<SyncProvider>(sync);
    GetIt.I.registerSingleton<BlockchainProvider>(_Blockchain());
    GetIt.I.registerSingleton<PeersProvider>(_Peers());
  });

  tearDown(() async {
    sync.dispose();
    await GetIt.I.reset();
  });

  Finder sailTooltip(String message) => find.byWidgetPredicate((w) => w is SailTooltip && w.message == message);

  Future<void> pumpBars(
    WidgetTester tester,
    double width, {
    List<TopNavRoute>? tabs,
    bool phone = false,
    SailThemeStyle style = SailThemeStyle.classic,
  }) async {
    final shown = tabs ?? _navs;
    SailStyleValues.phoneLayoutOverride = phone;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final wallet = WalletMetadata(
      id: 'w1',
      name: 'wallet1',
      gradient: WalletGradient.fromWalletId('w1'),
      createdAt: DateTime(2026),
      lastUsed: DateTime(2026),
    );
    final router = RootStackRouter.build(
      routes: [
        NamedRouteDef(
          name: 'HomeRoute',
          initial: true,
          builder: (context, data) => AutoTabsRouter(
            routes: [for (final nav in shown) NamedRoute(_routeName(nav))],
            builder: (context, child) => Scaffold(
              appBar: TopNav(
                leadingWidget: WalletDropdown(
                  currentWallet: wallet,
                  availableWallets: [wallet],
                  onWalletSelected: (_) {},
                  onCreateWallet: () {},
                ),
                routes: shown,
                endWidget: SailRow(
                  children: [
                    SailDropdownButton<String>(
                      value: 'signet',
                      items: [SailDropdownItem<String>(value: 'signet', label: 'L2L Signet')],
                      onChanged: (_) {},
                    ),
                    if (!phone)
                      SailButton(
                        onPressed: () async {},
                        variant: ButtonVariant.icon,
                        icon: SailSVGAsset.telegram,
                        small: true,
                      ),
                  ],
                ),
              ),
              body: Column(
                children: [
                  Expanded(child: child),
                  const StatusBar(),
                ],
              ),
            ),
          ),
          children: [
            for (final nav in shown) NamedRouteDef(name: _routeName(nav), builder: (_, _) => const SizedBox()),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
        child: MaterialApp.router(routerConfig: router.config()),
      ),
    );
    await tester.pump();
  }

  testWidgets('the top nav shows each tab in order, with Sidechains after Send/Receive', (tester) async {
    await pumpBars(tester, 1416);

    expect(tester.takeException(), isNull);
    final labels = [for (final nav in _navs) nav.label!];
    final xs = [for (final label in labels) tester.getTopLeft(find.text(label)).dx];
    expect(xs, orderedEquals([...xs]..sort()));
    expect(labels, ['Overview', 'Send/Receive', 'Sidechains', 'Network', 'Tools', 'Console', 'Settings']);
    if (Platform.environment['ACCOUNTS_SHOT_DIR'] case final dir?) {
      await expectLater(find.byType(TopNav), matchesGoldenFile('$dir/built-nav.png'));
    }
  });

  testWidgets('the top nav and the status bar fit a 1024 px window with a wallet that syncs', (tester) async {
    await pumpBars(tester, 1024);

    expect(tester.takeException(), isNull);
    expect(find.byType(ChainLoader), findsNWidgets(3));
    expect(find.text('Last block: Unknown'), findsNothing);
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Reset'), findsNothing);
    expect(sailTooltip('Reset / Troubleshoot'), findsOneWidget);
    expect(sailTooltip('Last block: Unknown'), findsOneWidget);
    expect(find.byType(NotificationBell), findsOneWidget);
    expect(tester.getTopRight(find.byType(NotificationBell)).dx, lessThanOrEqualTo(1024));
    expect(tester.getTopRight(find.byType(ResetButton)).dx, lessThanOrEqualTo(1024));
    expect(find.byTooltip('Syncing mainchain blocks'), findsOneWidget);
  });

  for (final width in [1024.0, 1200.0]) {
    testWidgets('Reset fits at $width px during a Core outage with all balances', (tester) async {
      final core = GetIt.I.get<BitcoindConnection>() as _Core;
      core.connected = false;
      core.connectionError = 'core rpc credentials: no core credentials';
      sync.mainchainSyncInfo = SyncInfo(progressCurrent: 207, progressGoal: 207, lastBlockAt: null);
      sync.enforcerSyncInfo = SyncInfo(progressCurrent: 0, progressGoal: 1, lastBlockAt: null);
      sync.bitwindowdSyncInfo = SyncInfo(progressCurrent: 207, progressGoal: 207, lastBlockAt: null);
      final balance = GetIt.I.get<BalanceProvider>() as _Balance;
      balance.balance = 100.01240239;
      balance.pendingBalance = 0.12345678;
      balance.maturingBalance = 3525;

      await pumpBars(tester, width);

      expect(tester.takeException(), isNull);
      expect(find.byTooltip(core.connectionError!), findsOneWidget);
      expect(find.byTooltip('Unconfirmed balance'), findsOneWidget);
      expect(find.byTooltip('Maturing balance'), findsOneWidget);
      expect(tester.getTopRight(find.byType(ResetButton)).dx, lessThanOrEqualTo(width));
      await tester.tap(find.byType(ResetButton));
      await tester.pump();
      expect(AutoTabsRouter.of(tester.element(find.byType(StatusBar))).activeIndex, _navs.length - 1);
    });
  }

  testWidgets('the status bar fits a 1024 px window with a synced node and every balance', (tester) async {
    final lastBlockAt = Timestamp.fromDateTime(DateTime.now().subtract(const Duration(minutes: 59)));
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: lastBlockAt);
    sync.enforcerSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: lastBlockAt);
    sync.bitwindowdSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: lastBlockAt);
    final balance = GetIt.I.get<BalanceProvider>() as _Balance;
    balance.balance = 100;
    balance.maturingBalance = 4950;
    balance.pendingBalance = 12.3456789;

    await pumpBars(tester, 1024);

    expect(tester.takeException(), isNull);
    expect(find.text('102 blocks'), findsOneWidget);
    expect(find.text('All binaries connected'), findsNothing);
    expect(find.byTooltip('All binaries connected'), findsOneWidget);
    expect(find.byTooltip('Maturing balance'), findsOneWidget);
    expect(find.byTooltip('Confirmed balance (\$10 000 000)'), findsOneWidget);
    expect(tester.getTopRight(find.byType(ResetButton)).dx, lessThanOrEqualTo(1024));
  });

  testWidgets('the Modern status bar fits the price in a 1024 px window with every balance', (tester) async {
    final lastBlockAt = Timestamp.fromDateTime(DateTime.now().subtract(const Duration(minutes: 59)));
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: lastBlockAt);
    sync.enforcerSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: lastBlockAt);
    sync.bitwindowdSyncInfo = SyncInfo(progressCurrent: 102, progressGoal: 102, lastBlockAt: lastBlockAt);
    final balance = GetIt.I.get<BalanceProvider>() as _Balance;
    balance.balance = 100;
    balance.maturingBalance = 4950;
    balance.pendingBalance = 12.3456789;

    await pumpBars(tester, 1024, style: SailThemeStyle.bitwindowV2);

    expect(tester.takeException(), isNull);
    expect(find.text(r'BTC $100 000'), findsOneWidget);
    expect(tester.getTopRight(find.byType(ResetButton)).dx, lessThanOrEqualTo(1024));
  });

  testWidgets('the status bar fits the default 1200 px window with a maturing balance', (tester) async {
    final lastBlockAt = Timestamp.fromDateTime(DateTime.now().subtract(const Duration(minutes: 59, seconds: 58)));
    sync.mainchainSyncInfo = SyncInfo(progressCurrent: 118, progressGoal: 118, lastBlockAt: lastBlockAt);
    sync.enforcerSyncInfo = SyncInfo(progressCurrent: 118, progressGoal: 118, lastBlockAt: lastBlockAt);
    sync.bitwindowdSyncInfo = SyncInfo(progressCurrent: 118, progressGoal: 118, lastBlockAt: lastBlockAt);
    final balance = GetIt.I.get<BalanceProvider>() as _Balance;
    balance.balance = 899.99998995;
    balance.maturingBalance = 5000;

    await pumpBars(tester, 1200);

    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Maturing balance'), findsOneWidget);
    expect(find.textContaining('Last block:'), findsNothing);
    expect(find.text('Reset'), findsNothing);
    expect(tester.getTopRight(find.byType(ResetButton)).dx, lessThanOrEqualTo(1200));
  });

  testWidgets('the phone top bar fits a 360 px phone', (tester) async {
    await pumpBars(tester, 360, phone: true);

    expect(tester.takeException(), isNull);
    expect(tester.getTopRight(find.byType(NotificationBell)).dx, lessThanOrEqualTo(360));
    expect(tester.getSize(find.byType(WalletDropdown)).width, lessThan(200));
  });

  testWidgets('Reset opens the Settings tab on a network with no Sidechains tab', (tester) async {
    final tabs = [for (final t in bitwindowNavTabs(drivechain: false)) t.nav];
    await pumpBars(tester, 1280, tabs: tabs);

    await tester.tap(find.byType(ResetButton));
    await tester.pump();

    expect(AutoTabsRouter.of(tester.element(find.byType(StatusBar))).activeIndex, tabs.length - 1);
  });

  for (final width in [1024.0, 1200.0, 1280.0, 1439.0, 1440.0]) {
    testWidgets('the status bar fits a $width px window while each chain syncs', (tester) async {
      final balance = GetIt.I.get<BalanceProvider>() as _Balance;
      balance.balance = 12100;
      balance.maturingBalance = 5000;

      await pumpBars(tester, width);

      expect(tester.takeException(), isNull);
      expect(find.byType(ChainLoader), findsNWidgets(3));
      expect(find.text('Syncing mainchain blocks'), findsNothing);
      expect(find.byTooltip('Syncing mainchain blocks'), findsOneWidget);
      expect(tester.getTopRight(find.byType(ResetButton)).dx, lessThanOrEqualTo(width));
    });
  }

  testWidgets('the status text shows while a chain waits for its first sync info', (tester) async {
    sync.mainchainSyncInfo = null;

    await pumpBars(tester, 1200);

    expect(tester.takeException(), isNull);
    expect(find.text('Syncing mainchain blocks'), findsOneWidget);
  });

  testWidgets('a 1440 px window shows the full last block label', (tester) async {
    await pumpBars(tester, 1440);

    expect(tester.takeException(), isNull);
    expect(find.text('Last block: Unknown'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
  });

  testWidgets('the block age ticks and the status bar does not rebuild', (tester) async {
    sync.mainchainSyncInfo = SyncInfo(
      progressCurrent: 412000,
      progressGoal: 997070,
      lastBlockAt: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(seconds: 5))),
    );
    await pumpBars(tester, 1440);
    expect(find.text('Last block: 5s ago'), findsOneWidget);
    final bar = tester.widget<BottomNav>(find.byType(BottomNav));

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1100)));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Last block: 6s ago'), findsOneWidget);
    expect(tester.widget<BottomNav>(find.byType(BottomNav)), same(bar));
  });

  testWidgets('a Core disconnect greys the block age', (tester) async {
    await pumpBars(tester, 1280);
    bool skeleton() => tester
        .widget<SailSkeletonizer>(find.ancestor(of: find.byType(LastBlockAge), matching: find.byType(SailSkeletonizer)))
        .enabled;
    expect(skeleton(), isFalse);

    final core = GetIt.I.get<BitcoindConnection>() as _Core;
    core.connected = false;
    core.notifyListeners();
    await tester.pump();

    expect(skeleton(), isTrue);
  });
}
