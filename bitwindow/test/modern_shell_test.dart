import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/solana_provider.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_home_hero.dart';
import 'package:bitwindow/widgets/modern_phone_shell.dart';
import 'package:bitwindow/widgets/modern_top_bar.dart';
import 'package:bitwindow/widgets/modern_wallet_menu.dart';
import 'package:bitwindow/widgets/node_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/providers/binaries/app_run_host.dart';
import 'package:sidechain_core/providers/price_provider.dart';

import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

class _NoPrice extends ChangeNotifier implements PriceProvider {
  @override
  double? get usdPrice => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Host extends Fake implements AppRunHost {
  @override
  bool hosts(String daemon) => daemon == BitAssets().name.toLowerCase();
}

void main() {
  late SyncProvider sync;
  late FakeCore core;
  late FakeUpdate update;
  late ChainRail rail;
  late ShellPage? l1Page;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final fakes = await registerModernFakes();
    core = fakes.core;
    update = fakes.update;
    sync = fakes.sync;
    rail = ChainRail();
    l1Page = ShellPage.home;
  });

  tearDown(() async {
    sync.dispose();
    await GetIt.I.reset();
  });

  ChainNavActions actions() => ChainNavActions(
    rail: rail,
    l1Page: () => l1Page,
    openL1: (page) {
      l1Page = page;
      rail.showL1();
    },
    openDrivechain: () {
      l1Page = null;
      rail.showL1();
    },
  );

  Widget desktop({VoidCallback? onSearch, VoidCallback? onSettings, bool locked = false}) {
    final columns = GlobalKey<ModernColumnsState>();
    return Builder(
      builder: (context) => ChainRailLayout(
        actions: actions(),
        sidechains: true,
        child: Column(
          children: [
            ModernTopBar(
              locked: locked,
              onSearch: onSearch ?? () {},
              onNode: () => showNodePanel(context, actions(), beside: columns),
              onSettings: onSettings ?? () {},
              wallet: ModernWalletTrigger(wallet: testWallet, toggle: () {}),
            ),
            Expanded(
              child: nodeColumns(columns, const SingleChildScrollView(child: ModernHomeHero())),
            ),
          ],
        ),
      ),
    );
  }

  Widget phone({VoidCallback? onSearch, VoidCallback? onWallet, bool locked = false}) => ModernPhoneShell(
    actions: actions(),
    sidechains: true,
    walletName: 'wallet1',
    onSearch: onSearch ?? () {},
    onWallet: onWallet ?? () {},
    locked: locked,
    child: const SingleChildScrollView(padding: EdgeInsets.symmetric(horizontal: 16), child: ModernHomeHero()),
  );

  Finder key(String name) => find.byKey(ValueKey(name));

  for (final dark in [false, true]) {
    testWidgets('the desktop shell fits each window width, ${dark ? 'dark' : 'light'}', (tester) async {
      for (final width in [1440.0, 1000.0, modernPhoneMaxWidth]) {
        await pumpModern(tester, desktop(), size: Size(width, 900), dark: dark);
        expect(tester.takeException(), isNull, reason: '$width');
        expect(tester.getTopRight(key('top_bar_wallet')).dx, lessThanOrEqualTo(width - 24));
        await modernShot('desktop-${width.toInt()}${dark ? '-dark' : ''}');
      }
    });
  }

  testWidgets('a narrow top bar keeps Search beside a long wallet name', (tester) async {
    await pumpModern(
      tester,
      Builder(
        builder: (context) => Align(
          alignment: Alignment.topCenter,
          child: ModernTopBar(
            onSearch: () {},
            onNode: () {},
            onSettings: () {},
            wallet: ModernWalletTrigger(
              wallet: WalletMetadata(
                id: 'w9',
                name: 'Savings for the family holiday',
                gradient: testWallet.gradient,
                createdAt: DateTime(2026),
                lastUsed: DateTime(2026),
              ),
              toggle: () {},
            ),
          ),
        ),
      ),
      size: const Size(468, 200),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(key('top_bar_search')).width, modernControlHeight);
    expect(tester.getTopRight(key('top_bar_wallet')).dx, 468 - 24);
    await modernShot('top-bar-narrow');
  });

  testWidgets('a narrow top bar fits large text while the wallet changes', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpModern(
      tester,
      Align(
        alignment: Alignment.topCenter,
        child: ModernTopBar(onSearch: () {}, onNode: () {}, onSettings: () {}, wallet: const ModernWalletSwitching()),
      ),
      size: const Size(468, 200),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home shows no zero balance before the first read', (tester) async {
    (GetIt.I.get<BalanceProvider>() as FakeBalance).initialized = false;
    await pumpModern(tester, const SingleChildScrollView(child: ModernHomeHero()), size: const Size(700, 600));
    final skeleton = find.ancestor(of: key('home_balance'), matching: find.byType(SailSkeletonizer));
    expect(skeleton, findsOneWidget);
    expect(tester.widget<SailSkeletonizer>(skeleton).enabled, isTrue);
    expect(key('home_flip'), findsNothing);
    expect(find.text(formatUsd(1.5 * 18.21)), findsNothing);
    await modernShot('home-hero-loading');
  });

  testWidgets('Home does not sync after a failed first read', (tester) async {
    (GetIt.I.get<BalanceProvider>() as FakeBalance)
      ..initialized = false
      ..error = 'no chain source';
    await pumpModern(tester, const SingleChildScrollView(child: ModernHomeHero()), size: const Size(700, 600));
    for (final skeleton in tester.widgetList<SailSkeletonizer>(find.byType(SailSkeletonizer))) {
      expect(skeleton.enabled, isFalse);
    }
    expect(find.text('-'), findsOneWidget);
  });

  testWidgets('the keyboard hides the tab bar of a phone', (tester) async {
    addTearDown(tester.view.resetViewInsets);
    await pumpModern(tester, Scaffold(body: phone()), size: const Size(390, 844), phone: true);
    expect(find.byType(ModernTabBar), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    await tester.pumpAndSettle();
    expect(find.byType(ModernTabBar), findsNothing);
  });

  testWidgets('All chains keeps the last balance of a chain that does not run', (tester) async {
    GetIt.I
      ..unregister<AccountsProvider>()
      ..registerSingleton<AccountsProvider>(
        AccountsProvider.fixed(
          accounts: const [AccountInfo(key: bitcoinAccountKey, name: 'eCash', balanceSats: 100000000)],
          stoppedBalances: {Thunder().registryKey: 200000000},
        ),
      );
    await pumpModern(tester, const SingleChildScrollView(child: AllChainsCard()), size: const Size(500, 300));
    expect(find.text('3.0000,0000 ECX'), findsOneWidget);
  });

  testWidgets('All chains holds its amount at the right edge on a wide card', (tester) async {
    await pumpModern(tester, const SingleChildScrollView(child: AllChainsCard()), size: const Size(760, 300));
    final card = tester.getRect(find.byKey(const ValueKey('home_all_chains')));
    // Right of the amount: the gap, the chevron and the card padding.
    expect(tester.getRect(find.textContaining('ECX')).right, closeTo(card.right - 12 - 14 - 20, 1));
  });

  testWidgets('All chains fits a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpModern(tester, const SingleChildScrollView(child: AllChainsCard()), size: const Size(320, 300));
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byKey(const ValueKey('home_all_chains'))).right, lessThanOrEqualTo(320));
    expect(tester.getRect(find.textContaining('ECX')).right, lessThan(320));
    await modernShot('all-chains-large-text');
  });

  testWidgets('All chains of a wallet with no seed is its bitcoin', (tester) async {
    (GetIt.I.get<WalletReaderProvider>() as FakeWallet).open(testWalletData('w5', 'Vault', device: 'trezor'));
    await pumpModern(tester, const SingleChildScrollView(child: AllChainsCard()), size: const Size(500, 300));
    expect(find.text('1.5000,0000 ECX'), findsOneWidget);
  });

  test('the wallet menu counts no sidechain of a wallet with no seed', () {
    final wallet = GetIt.I.get<WalletReaderProvider>() as FakeWallet;
    wallet
      ..wallets = [testWalletData('w1', 'wallet1'), testWalletData('w5', 'Shared', seedless: true)]
      ..open(testWalletData('w1', 'wallet1'));
    final accounts = AccountsProvider.fixed(
      accounts: const [AccountInfo(key: bitcoinAccountKey, name: 'eCash', balanceSats: 1000)],
      walletTotals: const {
        'w1': WalletTotal(sidechains: 0, totalSats: 1000),
        'w5': WalletTotal(sidechains: 1, totalSats: 20000),
      },
    );
    expect(accounts.ownTotals['w5']!.sidechains, 0);
    expect(accounts.ownTotals['w5']!.totalSats, isNot(20000));
    expect(accounts.ownTotals['w1']!.totalSats, 1000);
  });

  test('a chain that starts does not hold back the balance of another chain', () {
    AccountInfo chain(String key, int sats, {bool loaded = true}) =>
        AccountInfo(key: key, name: key, slot: 1, balanceSats: sats, loaded: loaded);
    final sidechains = [chain('thunder', 20000), chain('bitnames', 0, loaded: false)];
    expect(AccountsProvider.storedBalances({'thunder': 100000, 'bitnames': 7}, sidechains), {
      'thunder': 20000,
      'bitnames': 7,
    });
    expect(AccountsProvider.storedBalances({'thunder': 100000}, sidechains), {'thunder': 20000});
  });

  test('a chain that runs in the app needs no download', () {
    bool yours() => chainGroups().yours.any((m) => m.chain is BitAssets);
    expect(yours(), isFalse);
    GetIt.I.registerSingleton<AppRunHost>(_Host());
    expect(yours(), isTrue);
  });

  test('a chain that the app holds needs no download', () {
    addTearDown(() => SailApp.activeStyle = null);
    SailApp.activeStyle = SailThemeStyle.bitwindowV2;
    expect(sidechainNodeStatus(BitAssets()).label, 'Not downloaded');
    GetIt.I.registerSingleton<AppRunHost>(_Host());
    expect(sidechainNodeStatus(BitAssets()).label, 'Not running');
    SailApp.activeStyle = SailThemeStyle.classic;
    expect(sidechainNodeStatus(BitAssets()).label, 'Not downloaded');
  });

  testWidgets('a watch-only wallet says so beside its balance', (tester) async {
    registerWalletFakes();
    if (GetIt.I.isRegistered<AccountsProvider>()) {
      GetIt.I.unregister<AccountsProvider>();
    }
    GetIt.I.registerSingleton<AccountsProvider>(
      AccountsProvider.fixed(
        accounts: const [],
        walletTotals: {testWallet.id: const WalletTotal(sidechains: 0, totalSats: 100000000, watchOnly: true)},
      ),
    );
    await pumpModern(
      tester,
      ModernWalletRow(wallet: testWallet, onTap: () async {}),
      size: const Size(400, 100),
    );
    expect(find.text('Watch-only · 1.0000,0000 ECX'), findsOneWidget);
  });

  testWidgets('the top bar opens the search and the settings', (tester) async {
    final opened = <String>[];
    await pumpModern(
      tester,
      desktop(onSearch: () => opened.add('search'), onSettings: () => opened.add('settings')),
      size: const Size(1440, 900),
    );
    await tester.tap(key('top_bar_search'));
    await tester.tap(key('top_bar_settings'));
    await tester.pumpAndSettle();
    expect(opened, ['search', 'settings']);
  });

  testWidgets('a locked top bar ignores a tap', (tester) async {
    var opened = false;
    await pumpModern(tester, desktop(locked: true, onSearch: () => opened = true), size: const Size(1440, 900));
    await tester.tap(key('top_bar_search'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(opened, isFalse);
  });

  testWidgets('the node pill reads Synced, and shows an error of Bitcoin Core', (tester) async {
    await pumpModern(tester, desktop(), size: const Size(1440, 900));
    Finder inPill(String text) => find.descendant(of: key('top_bar_node'), matching: find.text(text));
    expect(inPill('Synced'), findsOneWidget);

    core.fail('disk full');
    await tester.pump();
    expect(inPill('Synced'), findsNothing);
    expect(
      tester
          .widget<SailStatusDot>(
            find.descendant(of: key('top_bar_node'), matching: find.byType(SailStatusDot)),
          )
          .tone,
      SailStatusTone.error,
    );
  });

  for (final width in [768.0, 760.0]) {
    testWidgets('the node pill shows a long status in full at $width px', (tester) async {
      (GetIt.I.get<BitwindowRPC>() as FakeBitwindow)
        ..connected = false
        ..notifyListeners();
      await pumpModern(tester, desktop(), size: Size(width, 900));
      final text = find.descendant(of: key('top_bar_node'), matching: find.text('Waiting for BitWindow'));
      expect(text, findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
      expect(key('top_bar_price'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with a remote node the pill follows the remote node', (tester) async {
    GetIt.I.get<NodeModeProvider>().mode = wmpb.NodeMode.NODE_MODE_LIGHT;
    final sync = GetIt.I.get<SyncProvider>();
    await pumpModern(tester, desktop(), size: const Size(1440, 900));
    Finder inPill(String text) => find.descendant(of: key('top_bar_node'), matching: find.text(text));
    expect(inPill('Connecting'), findsOneWidget);

    sync
      ..chainSourceError = 'no route'
      ..notifyListeners();
    await tester.pump();
    expect(inPill('Not connected'), findsOneWidget);

    sync
      ..chainSourceError = null
      ..chainSourceSyncInfo = sync.mainchainSyncInfo
      ..notifyListeners();
    await tester.pump();
    expect(inPill('Synced'), findsOneWidget);

    sync
      ..chainSourceError = 'no route'
      ..chainSourceSyncInfo = null
      ..notifyListeners();
    await pumpModern(tester, phone(), size: const Size(390, 844), phone: true);
    expect(tester.widget<ChainTile>(find.byType(ChainTile)).tone, SailStatusTone.error);
  });

  testWidgets('the wallet scan fits the node panel of a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.25;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const scan = 'Scanning external addresses — 12 checked, 3 used';
    GetIt.I.get<SyncProvider>().walletSyncStatus = scan;
    await pumpModern(
      tester,
      NodePanel(actions: actions(), close: () async {}),
      size: const Size(320, 1400),
      phone: true,
    );
    expect(find.text(scan), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the node panel lists the programs that run, and closes', (tester) async {
    update.updateAvailable = true;
    await pumpModern(tester, desktop(), size: const Size(1440, 1000));
    await tester.tap(key('top_bar_node'));
    await tester.pumpAndSettle();
    await modernShot('node-panel');
    expect(tester.getRect(find.byType(NodePanel)).left, greaterThan(tester.getRect(find.byType(ModernHomeHero)).right));

    Finder inPanel(String text) => find.descendant(of: find.byType(NodePanel), matching: find.text(text));
    expect(tester.takeException(), isNull);
    for (final text in ['Update Available', 'Network', 'Node Mode', 'Peers', '8 connected', 'View Logs', 'Reset']) {
      expect(inPanel(text), findsOneWidget, reason: text);
    }
    expect(inPanel('Synced · block 902 118'), findsNWidgets(2));
    expect(inPanel('Thunder'), findsOneWidget);
    expect(inPanel('BitNames'), findsNothing);

    await tester.tap(key('modern_panel_close'));
    await tester.pumpAndSettle();
    expect(find.byType(NodePanel), findsNothing);
  });

  test('a remote enforcer behind the wallet source is not synced', () {
    SyncInfo at(double height) => SyncInfo(progressCurrent: height, progressGoal: height, lastBlockAt: null);
    sync
      ..enforcerSyncInfo = at(8700)
      ..chainSourceSyncInfo = at(8725);
    expect(enforcerSync(sync, light: true)!.isSynced, isFalse);
    expect(enforcerSync(sync, light: false)!.isSynced, isTrue);
    sync.chainSourceSyncInfo = at(8700);
    expect(enforcerSync(sync, light: true)!.isSynced, isTrue);
  });

  testWidgets('the node panel counts no peers of a stopped Bitcoin Core', (tester) async {
    core.connected = false;
    await pumpModern(tester, desktop(), size: const Size(1440, 1000));
    await tester.tap(key('top_bar_node'));
    await tester.pumpAndSettle();
    expect(find.text('8 connected'), findsNothing);
    expect(find.text('Bitcoin Core does not run'), findsOneWidget);
  });

  testWidgets('a chain in the node panel opens at More', (tester) async {
    await pumpModern(tester, desktop(), size: const Size(1440, 1000));
    await tester.tap(key('top_bar_node'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(NodePanel), matching: find.text('Thunder')));
    await tester.pumpAndSettle();
    expect(rail.chain, Thunder().registryKey);
    expect(rail.chainPage, ShellPage.more);
  });

  for (final dark in [false, true]) {
    testWidgets('the phone shell has the picker at the top and Search at the far right, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await pumpModern(tester, phone(), size: const Size(390, 844), phone: true, dark: dark);
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(key('phone_chain_picker')).dx, 16);
      double x(String name) => tester.getCenter(key(name)).dx;
      final tabs = ['phone_tab_home', 'phone_tab_activity', 'phone_tab_drivechain', 'phone_tab_more', 'phone_search'];
      expect([for (final tab in tabs) x(tab)], orderedEquals([for (final tab in tabs) x(tab)]..sort()));
      await modernShot('phone${dark ? '-dark' : ''}');
    });
  }

  testWidgets('a narrow phone shows each tab label in full inside its tab', (tester) async {
    await pumpModern(tester, phone(), size: const Size(320, 700), phone: true);
    await tester.tap(key('phone_tab_drivechain'));
    await tester.pumpAndSettle();
    for (final (tab, label) in [
      ('phone_tab_home', 'Home'),
      ('phone_tab_activity', 'Activity'),
      ('phone_tab_drivechain', 'Drivechain'),
      ('phone_tab_more', 'More'),
    ]) {
      final text = find.descendant(of: key(tab), matching: find.text(label));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      final inner = tester.getRect(key(tab)).deflate(2);
      final shown = tester.getRect(text);
      expect(shown.left >= inner.left && shown.right <= inner.right, isTrue, reason: label);
    }
  });

  testWidgets('the phone tabs stay on a sidechain, and a change of chain keeps the tab', (tester) async {
    await pumpModern(tester, phone(), size: const Size(390, 900), phone: true);
    await tester.tap(key('phone_tab_activity'));
    await tester.tap(key('phone_chain_picker'));
    await tester.pumpAndSettle();
    await modernShot('phone-picker');
    expect(tester.takeException(), isNull);

    await tester.tap(key('picker_${Thunder().registryKey}'));
    await tester.pumpAndSettle();
    expect(rail.chain, Thunder().registryKey);
    expect(rail.chainPage, ShellPage.activity);
    expect(find.text('Thunder'), findsOneWidget);
    expect(key('phone_tab_drivechain'), findsOneWidget);

    await tester.tap(key('phone_tab_drivechain'));
    await tester.pumpAndSettle();
    expect(rail.chain, isNull);
    expect(l1Page, isNull);
  });

  testWidgets('the picker shows each name and balance whole on a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    GetIt.I
      ..unregister<AccountsProvider>()
      ..registerSingleton<AccountsProvider>(
        AccountsProvider.fixed(
          accounts: const [AccountInfo(key: bitcoinAccountKey, name: 'eCash', balanceSats: 123456789012)],
        ),
      );
    await pumpModern(tester, phone(), size: const Size(320, 844), phone: true);
    await tester.tap(key('phone_chain_picker'));
    await tester.pumpAndSettle();
    await modernShot('phone-picker-large-text');
    final row = key('picker_l1');
    for (final text in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: row, matching: find.byType(RichText)),
    )) {
      expect(text.didExceedMaxLines, isFalse, reason: text.text.toPlainText());
      expect(text.size.width, greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity) - 1));
    }
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('the side nav shows Solana after the own chains, ${dark ? 'dark' : 'light'}', (tester) async {
      GetIt.I.registerSingleton<SolanaProvider>(_Solana());
      await pumpModern(tester, desktop(), size: const Size(1440, 900), dark: dark);
      await modernShot('desktop-solana${dark ? '-dark' : ''}');
      expect(key('chain_rail_solana'), findsOneWidget);
      expect(
        tester.getTopLeft(key('chain_rail_solana')).dy,
        greaterThan(tester.getTopLeft(key('chain_rail_${Thunder().registryKey}')).dy),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the picker shows the Solana balance after the own chains, and a tap opens the site', (tester) async {
    final solana = _Solana();
    GetIt.I.registerSingleton<SolanaProvider>(solana);
    await pumpModern(tester, phone(), size: const Size(390, 900), phone: true);
    await tester.tap(key('phone_chain_picker'));
    await tester.pumpAndSettle();
    await modernShot('phone-picker-solana');

    final row = key('picker_solana');
    expect(find.descendant(of: row, matching: find.text('Solana')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('2.5')), findsOneWidget);
    expect(tester.getTopLeft(row).dy, greaterThan(tester.getTopLeft(key('picker_${Thunder().registryKey}')).dy));

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(solana.opened, 1);
    expect(row, findsNothing);
  });

  testWidgets('the picker opens the wallet menu and the node panel', (tester) async {
    var wallets = 0;
    await pumpModern(tester, phone(onWallet: () => wallets++), size: const Size(390, 900), phone: true);
    await tester.tap(key('phone_chain_picker'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('picker_wallet'));
    await tester.tap(key('picker_wallet'));
    await tester.pumpAndSettle();
    expect(wallets, 1);

    await tester.tap(key('phone_chain_picker'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('picker_node'));
    await tester.tap(key('picker_node'));
    await tester.pumpAndSettle();
    expect(find.byType(NodePanel), findsOneWidget);
    await modernShot('phone-node');
  });

  testWidgets('the phone hides its bars while the home page is edited', (tester) async {
    await pumpModern(tester, phone(locked: true), size: const Size(390, 844), phone: true);
    expect(find.byType(ModernTabBar), findsNothing);
    expect(key('phone_chain_picker'), findsNothing);
  });

  testWidgets('the Home balance flips to its USD value on a tap, and back on the next tap', (tester) async {
    await pumpModern(tester, desktop(), size: const Size(1440, 900));
    final balance = GetIt.I.get<FormatterProvider>().formatBTC(1.5);
    final usd = formatUsd(1.5 * 18.21);
    String big() => tester.widget<ModernText>(key('home_balance')).text;
    expect(big(), balance);
    expect(find.text(usd), findsOneWidget);

    await tester.tap(key('home_flip'));
    await tester.pumpAndSettle();
    expect(big(), usd);
    expect(find.text(balance), findsOneWidget);

    await tester.tap(key('home_flip'));
    await tester.pumpAndSettle();
    expect(big(), balance);
    await modernShot('home-hero-flip');
  });

  testWidgets('Home shows only the balance, with no flip, while no price is known', (tester) async {
    await GetIt.I.unregister<PriceProvider>();
    GetIt.I.registerSingleton<PriceProvider>(_NoPrice());
    await pumpModern(tester, desktop(), size: const Size(1440, 900));
    expect(tester.widget<ModernText>(key('home_balance')).text, GetIt.I.get<FormatterProvider>().formatBTC(1.5));
    expect(key('home_flip'), findsNothing);
    expect(key('top_bar_price'), findsNothing);
  });

  testWidgets('the top bar shows the coin price', (tester) async {
    await pumpModern(tester, desktop(), size: const Size(1440, 900));
    expect(find.descendant(of: key('top_bar_price'), matching: find.text(pricePillText(18.21)!)), findsOneWidget);
    expect(pricePillText(18.21), '${activeTicker.symbol} \$18.21');
    expect(pricePillText(0), isNull);
    expect(pricePillText(null), isNull);
  });

  testWidgets('the USD line grows with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpModern(tester, desktop(), size: const Size(1440, 900));
    expect(tester.getSize(find.text(formatUsd(1.5 * 18.21))).height, 30);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the top bar shows the price only while Search keeps its label', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    (GetIt.I.get<BitwindowRPC>() as FakeBitwindow)
      ..connected = false
      ..notifyListeners();
    var shown = 0;
    for (final width in [700.0, 760.0, 800.0, 900.0, 1100.0]) {
      await pumpModern(
        tester,
        Align(
          alignment: Alignment.topCenter,
          child: ModernTopBar(
            onSearch: () {},
            onNode: () {},
            onSettings: () {},
            wallet: ModernWalletTrigger(
              wallet: WalletMetadata(
                id: 'w9',
                name: 'Savings for the family holiday',
                gradient: testWallet.gradient,
                createdAt: DateTime(2026),
                lastUsed: DateTime(2026),
              ),
              toggle: () {},
            ),
          ),
        ),
        size: Size(width + 2 * modernPageMargin, 200),
      );
      expect(tester.takeException(), isNull, reason: '$width');
      if (tester.any(key('top_bar_price'))) {
        shown++;
        final label = find.descendant(of: key('top_bar_search'), matching: find.text('Search'));
        expect(tester.renderObject<RenderParagraph>(label).didExceedMaxLines, isFalse, reason: '$width');
      }
    }
    expect(shown, greaterThan(0));
  });

  testWidgets('the phone header shows the coin price', (tester) async {
    await pumpModern(tester, phone(), size: const Size(390, 844), phone: true);
    expect(tester.takeException(), isNull);
    expect(find.descendant(of: key('top_bar_price'), matching: find.text(pricePillText(18.21)!)), findsOneWidget);
  });

  test('Classic keeps its tabs: no More tab', () {
    expect([
      for (final tab in bitwindowNavTabs(drivechain: true, classic: true)) tab.nav.label,
    ], isNot(contains('More')));
  });

  testWidgets('Classic shows no side nav and no phone tab bar', (tester) async {
    late BuildContext seen;
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.classic),
        child: Builder(
          builder: (context) {
            seen = context;
            return const SizedBox();
          },
        ),
      ),
    );
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    expect(phoneShellShown(seen), isFalse);
  });
}

class _Solana extends ChangeNotifier implements SolanaProvider {
  int opened = 0;

  @override
  bool get shown => true;

  @override
  int? get balanceSats => 250000000;

  @override
  Future<void> open() async => opened++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
