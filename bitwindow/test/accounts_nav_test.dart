import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/accounts/accounts_page.dart';
import 'package:bitwindow/pages/accounts/activity_page.dart';
import 'package:bitwindow/pages/accounts/other_slots.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/accounts/sidechain_account_page.dart';
import 'package:bitwindow/pages/accounts/withdrawal_explorer_tab.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/navigation_registry.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'account_fixtures.dart';
import 'test_utils.dart';

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'qa';

  @override
  WalletData? get activeWallet => null;

  @override
  bool get hasNoWallet => false;

  @override
  String? resolveFundingWalletId(String? walletId) => null;

  @override
  List<WalletData> fundingWallets() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Slots extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = List.filled(256, null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records the start and download calls the rows make.
class _Binaries extends BinaryProvider {
  final started = <(String, bool)>[];
  final downloaded = <String>[];

  // ignore: invalid_use_of_visible_for_testing_member
  _Binaries(Directory appDir, List<Binary> binaries) : super.test(appDir: appDir, binaries: binaries);

  @override
  Future<void> start(Binary binary, {bool background = false}) async => started.add((binary.name, background));

  @override
  Future<void> download(Binary binary, {bool shouldUpdate = false}) async => downloaded.add(binary.name);
}

BitAssets _downloadedBitAssets() {
  final base = BitAssets();
  return base.copyWith(
    metadata: base.metadata.copyWith(
      remoteTimestamp: null,
      downloadedTimestamp: DateTime(2026, 1),
      binaryPath: File('/tmp/bitassets'),
      updateable: true,
    ),
  );
}

/// The Accounts tab of BitWindow with its real pages, next to a Wallet tab and the old slot list as texts.
class _AccountsRouter extends AppRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      path: '/',
      initial: true,
      page: SidechainsRoute.page,
      children: [
        AutoRoute(path: '', page: AccountsRoute.page, initial: true),
        AutoRoute(path: 'activity', page: ActivityRoute.page),
        AutoRoute(
          path: 'slots',
          page: PageInfo(SidechainSlotsRoute.name, builder: (_) => const Text('slot table')),
        ),
        AutoRoute(
          path: ':chain',
          page: PageInfo(SidechainHostRoute.name, builder: (_) => const Text('hosted chain')),
        ),
      ],
    ),
    AutoRoute(
      path: '/wallet',
      page: PageInfo(WalletRoute.name, builder: (_) => const Text('wallet tab')),
    ),
  ];
}

/// Writes a PNG of the Accounts card when ACCOUNTS_SHOT_DIR is set, for a look by eye.
Future<void> _shot(WidgetTester tester, String name) async {
  if (Platform.environment['ACCOUNTS_SHOT_DIR'] case final dir?) {
    await expectLater(find.byKey(const Key('accounts_card')), matchesGoldenFile('$dir/$name.png'));
  }
}

void main() {
  group('nav', () {
    List<String?> labels(List<({int id, PageRouteInfo route, TopNavRoute nav})> tabs) => [
      for (final t in tabs) t.nav.label ?? t.nav.drawerLabel,
    ];

    test('the nav shows its tabs in order, and Sidechains holds the Accounts pages', () {
      final tabs = bitwindowNavTabs(drivechain: true);
      expect(labels(tabs), [
        'Overview',
        'Send/Receive',
        'Sidechains',
        'Network',
        'Tools',
        'Console',
        'Chat',
        'Settings',
      ]);
      expect(tabs[1].route.routeName, WalletRoute.name);
      expect(tabs[2].id, TabIndices.sidechains);
      expect(tabs[2].route.routeName, SidechainsRoute.name);
      expect(labels(tabs), isNot(contains('Activity')));
      expect(labels(tabs), isNot(contains('Accounts')));
    });

    test('a network with no drivechain has no Sidechains tab', () {
      expect(labels(bitwindowNavTabs(drivechain: false)), [
        'Overview',
        'Send/Receive',
        'Network',
        'Tools',
        'Console',
        'Chat',
        'Settings',
      ]);
    });

    test('the Wallet tab keeps its route, and Sidechains holds Accounts, Activity, the slot list and the chains', () {
      final root = AppRouter().routes.firstWhere((r) => r.name == RootRoute.name);
      final wallet = root.children!.firstWhere((r) => r.name == WalletRoute.name);
      expect(wallet.path, 'wallet');
      expect(root.children!.where((r) => r.name == ActivityRoute.name), isEmpty);
      final accounts = root.children!.firstWhere((r) => r.name == SidechainsRoute.name);
      expect(accounts.path, 'sidechains');
      expect(
        [for (final r in accounts.children!) r.name],
        [
          AccountsRoute.name,
          ActivityRoute.name,
          SidechainSlotsRoute.name,
          SidechainHostRoute.name,
        ],
      );
      expect(accounts.children!.first.initial, isTrue);
    });
  });

  group('Sidechains tab', () {
    late AppRouter router;
    late Directory appDir;
    late _Binaries binaries;

    setUp(() async {
      await GetIt.I.reset();
      appDir = await Directory.systemTemp.createTemp('accounts-nav');
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
      final slots = _Slots();
      slots.sidechains[9] = SidechainOverview(
        ListSidechainsResponse_Sidechain(
          title: 'Thunder',
          slot: 9,
          description: 'Fast payments',
          nversion: 1,
          chaintipTxid: 'ab' * 32,
          balanceSatoshi: Int64.ZERO,
        ),
        [],
        [],
      );
      slots.sidechains[4] = SidechainOverview(
        ListSidechainsResponse_Sidechain(title: 'BitAssets', slot: 4, balanceSatoshi: Int64.ZERO),
        [],
        [],
      );
      slots.sidechains[2] = SidechainOverview(
        ListSidechainsResponse_Sidechain(title: 'BitNames', slot: 2, balanceSatoshi: Int64.ZERO),
        [],
        [],
      );
      GetIt.I.registerSingleton<SidechainProvider>(slots);
      GetIt.I.registerSingleton<ThunderRPC>(MockThunderRPC());
      binaries = _Binaries(appDir, [Thunder(), BitNames(), _downloadedBitAssets()]);
      GetIt.I.registerSingleton<BinaryProvider>(binaries);
      GetIt.I.registerSingleton<AccountsProvider>(
        AccountsProvider.fixed(
          accounts: fixtureAccounts,
          activity: fixtureActivity(),
          utxos: fixtureUtxos(),
          bundles: fixtureBundles(),
        ),
      );
      ActivityPage.clock = () => fixtureNow;
      selectedAccount.value = null;
      await registerTestDependencies();
      await loadBundledFonts();
    });

    tearDown(() async {
      ActivityPage.clock = DateTime.now;
      selectedAccount.value = null;
      await GetIt.I.reset();
      await appDir.delete(recursive: true);
    });

    Future<void> pumpTab(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1416, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      router = _AccountsRouter();
      if (GetIt.I.isRegistered<AppRouter>()) {
        GetIt.I.unregister<AppRouter>();
      }
      GetIt.I.registerSingleton<AppRouter>(router);
      await tester.pumpWidget(
        SailApp(
          dense: false,
          builder: (context) => MaterialApp.router(
            routerConfig: router.config(),
            builder: (context, child) => Scaffold(body: child),
          ),
          initMethod: (_) async => (),
          accentColor: SailColorScheme.black,
          log: GetIt.I.get<Logger>(),
        ),
      );
      await tester.pumpAndSettle();
    }

    String top() => router.topRoute.name;

    // Rows: Bitcoin, Thunder, zSide.
    Future<void> openThunderMenu(WidgetTester tester) async {
      await tester.tap(find.byType(SailRowMenuButton).at(1));
      await tester.pumpAndSettle();
    }

    testWidgets('the tab opens on the Accounts home', (tester) async {
      await pumpTab(tester);
      expect(top(), AccountsRoute.name);
      expect(find.byType(AccountsHome), findsOneWidget);
    });

    testWidgets('See all activity opens the Activity page inside the Sidechains tab', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.byKey(const Key('see_all_activity')));
      await tester.pumpAndSettle();
      expect(top(), ActivityRoute.name);
      expect(router.stack.single.name, SidechainsRoute.name);
      expect(find.byType(ActivityPage), findsOneWidget);
    });

    testWidgets('a bundle link on the Activity page opens the Withdrawal explorer of the Accounts home', (
      tester,
    ) async {
      await pumpTab(tester);
      await openActivity();
      await tester.pumpAndSettle();

      await openBundle(fixtureLeadingBundle);
      await tester.pumpAndSettle();
      expect(top(), AccountsRoute.name);
      expect(find.byType(WithdrawalExplorerTab), findsOneWidget);
    });

    testWidgets('the add row opens the slot list of the old Sidechains page in the same tab', (tester) async {
      await pumpTab(tester);
      expect(find.text('Opens the sidechain list: start, download, add or remove a sidechain.'), findsOneWidget);
      await tester.tap(find.text('Add new sidechain'));
      await tester.pumpAndSettle();
      expect(top(), SidechainSlotsRoute.name);
      expect(find.text('slot table'), findsOneWidget);
    });

    testWidgets('Show all slots is off at first, and shows no other slots', (tester) async {
      await pumpTab(tester);
      expect(find.text('Show all slots'), findsOneWidget);
      expect(tester.widget<SailSwitch>(find.byKey(const Key('show_all_slots'))).value, isFalse);
      expect(find.text('Other slots'), findsNothing);
      expect(find.text('BitNames'), findsNothing);
      await _shot(tester, 'built-A1');
    });

    testWidgets('Show all slots lists the other slots with Start or Download, and keeps the choice', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.byKey(const Key('show_all_slots')));
      await tester.pumpAndSettle();

      expect(find.text('Other slots'), findsOneWidget);
      expect(find.text('Sidechain · slot 2'), findsOneWidget);
      expect(find.text('Sidechain · slot 4'), findsOneWidget);
      expect(find.text('Not running'), findsOneWidget);
      expect(find.text('Downloaded'), findsOneWidget);
      expect(find.text('Not downloaded'), findsOneWidget);
      expect(find.byKey(const Key('start_slot_4')), findsOneWidget);
      expect(find.byKey(const Key('download_slot_2')), findsOneWidget);
      expect(find.text('Sidechain · slot 9'), findsOneWidget, reason: 'Thunder shows one time, as an account');
      expect(
        tester.getTopLeft(find.text('Other slots')).dy,
        greaterThan(tester.getTopLeft(find.text('Add new sidechain')).dy),
      );
      await _shot(tester, 'built-A2');
      expect((await GetIt.I<ClientSettings>().getValue(ShowAllSlotsSetting())).value, isTrue);

      await tester.pumpWidget(const SizedBox());
      await pumpTab(tester);
      expect(find.text('Other slots'), findsOneWidget, reason: 'the choice stays after the page opens again');
    });

    testWidgets('Start and Download on an other slot call the actions of the old slot list', (tester) async {
      await GetIt.I<ClientSettings>().setValue(ShowAllSlotsSetting(newValue: true));
      await pumpTab(tester);

      await tester.tap(find.byKey(const Key('download_slot_2')));
      await tester.pumpAndSettle();
      expect(binaries.downloaded, ['Bitnames']);

      await tester.tap(find.byKey(const Key('start_slot_4')));
      await tester.pumpAndSettle();
      expect(binaries.started, [('BitAssets', true)], reason: 'the node starts with its view inside BitWindow');
      expect(top(), SidechainHostRoute.name);
    });

    testWidgets('the row menu of an other slot holds no account actions', (tester) async {
      await GetIt.I<ClientSettings>().setValue(ShowAllSlotsSetting(newValue: true));
      await pumpTab(tester);
      // Rows with a menu: Bitcoin, Thunder, zSide, BitNames (slot 2), BitAssets (slot 4).
      await tester.tap(find.byType(SailRowMenuButton).at(4));
      await tester.pumpAndSettle();
      for (final label in ['Deposit to an address', 'See withdrawals', 'Logs']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      for (final label in ['Open BitAssets', 'Restart BitAssets', 'Stop BitAssets']) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(find.text('Move'), findsOneWidget, reason: 'only the strip button');
    });

    testWidgets('a sidechain row opens its account page, and the Bitcoin row opens the Wallet tab', (tester) async {
      await pumpTab(tester);
      await tester.tap(find.text('Thunder').first);
      await tester.pumpAndSettle();
      expect(find.byType(SidechainAccountPage), findsOneWidget);

      await openAccountsHomeForTest(tester);
      await tester.tap(find.text('Bitcoin').first);
      await tester.pumpAndSettle();
      expect(find.text('wallet tab'), findsOneWidget);
    });

    testWidgets('Open in the row menu opens the chain inside BitWindow', (tester) async {
      await pumpTab(tester);
      await openThunderMenu(tester);
      await tester.tap(find.text('Open Thunder'));
      await tester.pumpAndSettle();
      expect(top(), SidechainHostRoute.name);
      expect(find.text('hosted chain'), findsOneWidget);
    });

    testWidgets('the row menu of a sidechain holds the row actions of the old slot list', (tester) async {
      await pumpTab(tester);
      await openThunderMenu(tester);
      for (final label in [
        'Open Thunder',
        'Deposit to an address',
        'Restart Thunder',
        'Stop Thunder',
        'See withdrawals',
        'Details',
        'Show chaintip transaction',
        'Node settings',
        'Logs',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Move'), findsNWidgets(2), reason: 'the strip button and the menu item');
    });

    testWidgets('Details in the row menu opens the sidechain details', (tester) async {
      await pumpTab(tester);
      await openThunderMenu(tester);
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
      expect(find.byType(SidechainDetailsDialog), findsOneWidget);
      expect(find.text('Fast payments'), findsOneWidget);
    });

    testWidgets('Deposit to an address in the row menu opens the deposit dialog of the slot', (tester) async {
      await pumpTab(tester);
      await openThunderMenu(tester);
      await tester.tap(find.text('Deposit to an address'));
      await tester.pump();
      expect(find.byType(DepositModal), findsOneWidget);
      expect(find.descendant(of: find.byType(DepositModal), matching: find.text('Deposit to Thunder')), findsOneWidget);
    });
  });
}

Future<void> openAccountsHomeForTest(WidgetTester tester) async {
  selectedAccount.value = null;
  await tester.pumpAndSettle();
}
