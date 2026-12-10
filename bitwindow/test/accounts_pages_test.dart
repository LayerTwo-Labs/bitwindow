import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/accounts/account_parts.dart';
import 'package:bitwindow/pages/accounts/accounts_page.dart';
import 'package:bitwindow/pages/accounts/activity_page.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/accounts/bmm_tab.dart';
import 'package:bitwindow/pages/accounts/move_panel.dart';
import 'package:bitwindow/pages/accounts/sidechain_account_page.dart';
import 'package:bitwindow/pages/accounts/utxo_table.dart';
import 'package:bitwindow/pages/accounts/withdrawal_explorer_tab.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OrchestratorWallet implements OrchestratorWalletRPC {
  Completer<double?>? slowEstimate;

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) async => slowEstimate?.future ?? 2;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _OrchestratorWallet wallet = _OrchestratorWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm extends ChangeNotifier implements BMMProvider {
  @override
  bool running;

  @override
  bmmpb.Round? current;

  @override
  List<bmmpb.Round> history;

  @override
  final int maxBidSats;

  @override
  String? error;

  bool? started;

  _Bmm({this.running = false, this.current, this.history = const []}) : maxBidSats = 2000;

  @override
  bmmpb.Bid? get liveBid => current?.ourBids.where((b) => b.state == 'live').lastOrNull;

  @override
  String? get lastBidError => null;

  @override
  List<bmmpb.Bid> get currentBids => [...?current?.ourBids, ...?current?.otherBids];

  @override
  Future<void> startBidding() async => started = true;

  @override
  Future<void> stopBidding() async => started = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Thunder bids with a lead; zSide does not bid.
Map<String, BMMProvider> _bidders() => {
  'thunder': _Bmm(
    running: true,
    current: bmmpb.Round(
      prevMainHeight: 902117,
      blockWorthSats: Int64(4600),
      ourBids: [bmmpb.Bid(bidSats: Int64(1200), isOurs: true, state: 'live')],
      otherBids: [
        bmmpb.Bid(bidSats: Int64(800)),
        bmmpb.Bid(bidSats: Int64(500)),
      ],
    ),
    history: [
      bmmpb.Round(result: 'won', startedAtUnix: Int64(fixtureNow.millisecondsSinceEpoch ~/ 1000 - 600)),
      bmmpb.Round(result: 'lost', startedAtUnix: Int64(fixtureNow.millisecondsSinceEpoch ~/ 1000 - 1200)),
    ],
  ),
  'zside': _Bmm(),
};

const AccountInfo _bitAssets = AccountInfo(
  key: 'bitassets',
  name: 'BitAssets',
  slot: 4,
  icon: SailSVGAsset.gem,
  node: AccountNode.stopped,
  loaded: false,
);

final String? _shotDir = Platform.environment['ACCOUNTS_SHOT_DIR'];

/// Writes a PNG of the whole screen when ACCOUNTS_SHOT_DIR is set, for a look by eye.
Future<void> _shot(WidgetTester tester, String name) async {
  final dir = _shotDir;
  if (dir == null) {
    return;
  }
  final view = tester.binding.renderViews.first;
  final dpr = tester.view.devicePixelRatio;
  await tester.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & view.size * dpr, pixelRatio: 1 / dpr);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  late AccountsProvider accounts;
  late _Orchestrator orchestrator;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    orchestrator = _Orchestrator();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    accounts = AccountsProvider.fixed(
      accounts: fixtureAccounts,
      activity: fixtureActivity(),
      utxos: fixtureUtxos(),
      bundles: fixtureBundles(),
      stoppedAccounts: const [_bitAssets],
      bmm: _bidders(),
    );
    GetIt.I.registerSingleton<AccountsProvider>(accounts);
    ActivityPage.clock = () => fixtureNow;
    await loadBundledFonts();
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(rootBundle.load('packages/sail_ui/assets/fonts/Inter-$weight.ttf'));
    }
    await roboto.load();
  });

  tearDown(() async {
    ActivityPage.clock = DateTime.now;
    await GetIt.I.reset();
  });

  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(1416, 820),
    bool dark = false,
  }) async {
    Widget body = Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Padding(padding: const EdgeInsets.all(12), child: page),
      ),
    );
    if (dark) {
      final theme = SailThemeData.darkTheme(SailColorScheme.orange, false, SailFontValues.inter);
      body = SailTheme(
        data: theme,
        child: ColoredBox(color: theme.colors.background, child: body),
      );
    }
    await tester.pumpSailPage(body);
    await tester.binding.setSurfaceSize(size);
    await tester.pumpAndSettle();
  }

  testWidgets('the home lists each account, its status and balance, and the newest activity', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow));
    await _shot(tester, 'built-A');

    expect(find.text('All chains'), findsOneWidget);
    expect(find.text('Bitcoin and 2 sidechains'), findsOneWidget);
    for (final name in ['Bitcoin', 'Thunder', 'zSide']) {
      expect(find.text(name), findsWidgets);
    }
    expect(find.text('Sidechain · slot 9'), findsOneWidget);
    expect(find.text('block 903 412'), findsOneWidget);
    expect(find.text('Syncing'), findsOneWidget);
    expect(find.text('Add new sidechain'), findsOneWidget);
    for (final tab in [AccountsHome.overview, AccountsHome.withdrawalExplorer, AccountsHome.bmm]) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(find.byKey(const Key('account_picker')), findsNothing);
    expect(find.text('Recent activity'), findsOneWidget);
    expect(find.byKey(const Key('see_all_activity')), findsOneWidget);
    expect(find.text('Deposit to Thunder'), findsOneWidget);
    expect(find.text('Withdrawal to Bitcoin'), findsOneWidget);
    expect(find.text('Pending'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Move on the home opens the Move panel as a deposit', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow));

    await tester.tap(find.byKey(const Key('strip_move')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(NumericField, 'Amount').hitTestable(), '0.06');
    await tester.pumpAndSettle();

    expect(find.text('Move'), findsWidgets);
    expect(find.text('Deposit fee'), findsOneWidget);
    expect(find.descendant(of: find.byType(MovePanel), matching: find.text('Deposit')), findsOneWidget);
    expect(find.text('Bitcoin after'), findsOneWidget);
    expect(find.text('Thunder after'), findsOneWidget);
    expect(find.text('After the next Thunder block'), findsOneWidget);
    expect(find.textContaining('Bitcoin to Thunder is a deposit.'), findsOneWidget);
    expect(find.byKey(const Key('move_button')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _shot(tester, 'built-D');
  });

  testWidgets('the Activity page groups pending first and opens a receipt on a row tap', (tester) async {
    await pumpPage(tester, const ActivityPage());

    final pending = tester.getRect(find.text('Pending').first);
    final today = tester.getRect(find.text('Today').first);
    expect(pending.top, lessThan(today.top));
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('November'), findsOneWidget);

    await tester.tap(find.text('Withdrawal to Bitcoin'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityReceiptPanel), findsOneWidget);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('In bundle'), findsWidgets);
    expect(find.text('1 506 / 6 048 votes'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _shot(tester, 'built-B');

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.descendant(of: find.byType(ActivityReceiptPanel), matching: find.text('TXID')));
    await tester.pump();
    expect(copied, fixtureWithdrawalTxid);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('the type filter keeps only the rows of that type', (tester) async {
    await pumpPage(tester, const ActivityPage());

    await tester.tap(find.byKey(const Key('activity_type_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ActivityKind.miningReward.filterLabel).last);
    await tester.pumpAndSettle();

    expect(find.text('Mining reward'), findsOneWidget);
    expect(find.text('Deposit to Thunder'), findsNothing);
    expect(find.text('Received'), findsNothing);
  });

  testWidgets('a sidechain page has Overview and Explorer, its activity and its UTXOs, and Move', (tester) async {
    await pumpPage(
      tester,
      SidechainAccountPage(accountKey: 'thunder', now: () => fixtureNow),
      size: const Size(1416, 1000),
    );

    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Explorer'), findsOneWidget);
    for (final gone in ['Send', 'Receive', 'UTXOs']) {
      expect(find.widgetWithText(SailTabItem, gone), findsNothing);
    }
    expect(find.text('Thunder activity'), findsOneWidget);
    expect(find.text('Thunder · slot 9'), findsOneWidget);
    expect(find.text('In withdrawal bundle'), findsOneWidget);
    expect(find.text('Deposit from Bitcoin'), findsWidgets);
    expect(find.text('Withdrawal to Bitcoin'), findsOneWidget);
    expect(find.text('Mining reward'), findsNothing);

    final utxos = find.byKey(const Key('chain_utxos_card'));
    expect(find.descendant(of: utxos, matching: find.text('Thunder UTXOs')), findsOneWidget);
    expect(find.descendant(of: utxos, matching: find.text('Address')), findsOneWidget);
    expect(find.descendant(of: utxos, matching: find.text('5e6f…5e6f:1')), findsOneWidget);
    expect(find.descendant(of: utxos, matching: find.text('9c1e…44d2:0')), findsNothing);
    expect(find.descendant(of: utxos, matching: find.byType(ChainIconBox)), findsNothing);

    await tester.tap(find.byKey(const Key('strip_move')));
    await tester.pumpAndSettle();

    expect(find.text('Mainchain fee'), findsOneWidget);
    expect(find.text('Withdrawal'), findsOneWidget);
    expect(find.text('Sidechain fee'), findsOneWidget);
    expect(find.text('When the bundle pays out'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _shot(tester, 'built-C');
  });

  testWidgets('the From Bitcoin receive view says only a drivechain wallet can pay the address', (tester) async {
    await pumpPage(
      tester,
      SidechainAccountPage(accountKey: 'thunder', now: () => fixtureNow),
      size: const Size(1416, 1000),
    );

    await tester.tap(find.byKey(const Key('strip_receive')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('From Bitcoin'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('Only BitWindow or another drivechain wallet can pay this address.'), findsOneWidget);
    expect(find.textContaining('from any Bitcoin wallet'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the home and a sidechain page build in the dark theme', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow), dark: true);
    expect(tester.takeException(), isNull);
    expect(find.text('Sidechains'), findsWidgets);
    await _shot(tester, 'built-A-dark');

    await pumpPage(tester, SidechainAccountPage(accountKey: 'thunder', now: () => fixtureNow), dark: true);
    expect(tester.takeException(), isNull);
    expect(find.text('Thunder UTXOs'), findsOneWidget);
    await _shot(tester, 'built-C-dark');
  });

  testWidgets('the Explorer of a sidechain lists its blocks with the mainchain block that carried each', (
    tester,
  ) async {
    pb.Block? opened;
    await pumpPage(
      tester,
      ChainBlocksTable(
        now: fixtureNow,
        onTap: (b) => opened = b,
        blocks: [
          pb.Block(
            height: 12044,
            hash: 'b1',
            txCount: 3,
            mainchainHeight: 902118,
            blockTime: Int64(DateTime(2026, 12, 10, 14, 58).millisecondsSinceEpoch ~/ 1000),
            feesSats: Int64(3400),
            feesKnown: true,
          ),
          pb.Block(height: 12043, hash: 'b2', mainchainHeight: 902116),
        ],
      ),
    );

    expect(find.text('Block 12 044'), findsOneWidget);
    expect(find.text('3 transactions'), findsOneWidget);
    expect(find.text('No transactions'), findsOneWidget);
    expect(find.text('BMM bid won'), findsNWidgets(2));
    expect(find.text('Mainchain block 902 118'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text(walletAmountText(3400)), findsOneWidget);
    expect(find.byType(ChainIconBox), findsNothing);

    await tester.tap(find.text('Block 12 043'));
    await tester.pumpAndSettle();
    expect(opened?.height, 12043);
  });

  testWidgets('Swap turns a deposit into a withdrawal', (tester) async {
    await pumpPage(
      tester,
      SailPageWithPanel(
        narrowWidth: 600,
        panel: MovePanel(from: bitcoinAccountKey, onClose: () async {}),
        child: const SizedBox(),
      ),
    );
    expect(find.text('Deposit fee'), findsOneWidget);

    await tester.tap(find.byKey(const Key('move_swap')));
    await tester.pumpAndSettle();

    expect(find.text('Mainchain fee'), findsOneWidget);
    expect(find.text('Thunder to Bitcoin is a withdrawal. It waits for a bundle and its votes.'), findsOneWidget);
    final fee = tester.widget<EditableText>(find.byType(EditableText).at(1));
    expect(fee.controller.text, defaultMainchainFee, reason: 'the field shows the fee the withdrawal sends');
  });

  testWidgets('a late deposit fee estimate leaves the mainchain fee of a withdrawal alone', (tester) async {
    final estimate = orchestrator.wallet.slowEstimate = Completer<double?>();
    await pumpPage(
      tester,
      SailPageWithPanel(
        narrowWidth: 600,
        panel: MovePanel(from: bitcoinAccountKey, onClose: () async {}),
        child: const SizedBox(),
      ),
    );
    await tester.tap(find.byKey(const Key('move_swap')));
    await tester.pumpAndSettle();

    estimate.complete(50);
    await tester.pumpAndSettle();

    final field = tester.widget<NumericField>(find.widgetWithText(NumericField, 'Mainchain fee'));
    expect(field.controller!.text, defaultMainchainFee);
  });

  testWidgets('a failed balance read shows no old total', (tester) async {
    accounts.accounts = [
      const AccountInfo(
        key: bitcoinAccountKey,
        name: bitcoinAccountName,
        icon: SailSVGAsset.bitcoin,
        balanceSats: 127350000,
        node: AccountNode.synced,
        balanceError: 'connection refused',
      ),
      ...fixtureAccounts.skip(1),
    ];
    await pumpPage(
      tester,
      Column(
        children: [
          const AccountsStatusBalance(),
          Expanded(child: AccountsHome(now: () => fixtureNow)),
        ],
      ),
    );

    expect(find.text('- on 3 chains'), findsOneWidget);
    expect(find.text(walletAmountText(127350000)), findsNothing);
    expect(find.text('210 350 000 sats'), findsNothing);
  });

  testWidgets('mixed lists put the chain icon in the first cell and have no chain column', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow));

    final recent = find.ancestor(of: find.text('Recent activity'), matching: find.byType(AccountsCard));
    for (final header in ['Activity', 'Status', 'Date', 'Amount']) {
      expect(find.descendant(of: recent, matching: find.text(header)), findsOneWidget);
    }
    for (final gone in ['Chain', 'Address']) {
      expect(find.descendant(of: recent, matching: find.text(gone)), findsNothing);
    }
    final title = find.descendant(of: recent, matching: find.text('Deposit to Thunder'));
    final row = find.ancestor(of: title, matching: find.byType(ChainTitle));
    final icon = find.descendant(of: row, matching: find.byType(ChainIconBox));
    expect(icon, findsOneWidget);
    expect(tester.getRect(icon).right, lessThan(tester.getRect(title).left));
    expect(
      tester.getRect(icon).left,
      lessThan(tester.getRect(find.descendant(of: recent, matching: find.text('Activity'))).left),
    );
  });

  testWidgets('the overview lists the UTXOs of every chain, each with its chain icon', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow), size: const Size(1416, 1400));

    final card = find.byKey(const Key('utxos_card'));
    expect(find.descendant(of: card, matching: find.text('UTXOs')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.byType(AccountUtxoTable)), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Address')), findsNothing);
    for (final output in ['9c1e…44d2:0', 'b72a…0f19:1', '77d0…a9e4:1']) {
      expect(find.descendant(of: card, matching: find.text(output)), findsOneWidget);
    }
    expect(find.descendant(of: card, matching: find.text('Change')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Deposit from Bitcoin')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('1 204 blocks')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.byType(ChainIconBox)), findsNWidgets(4));
  });

  testWidgets('Deposit on a sidechain row opens Move from Bitcoin to that chain', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow));

    await tester.tap(find.byKey(const Key('deposit_zside')));
    await tester.pumpAndSettle();

    expect(find.byType(MovePanel), findsOneWidget);
    expect(find.text('zSide after'), findsOneWidget);
    expect(find.text('After the next zSide block'), findsOneWidget);

    await tester.tap(find.byKey(const Key('withdraw_thunder')));
    await tester.pumpAndSettle();
    expect(find.text('Mainchain fee'), findsOneWidget);
  });

  testWidgets('the withdrawal explorer groups the bundles of every sidechain and filters by chain', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow));
    await tester.tap(find.text(AccountsHome.withdrawalExplorer));
    await tester.pumpAndSettle();

    for (final heading in ['Next bundles', 'In voting', 'Done']) {
      expect(find.text(heading), findsOneWidget);
    }
    expect(find.text('Next bundle'), findsOneWidget);
    expect(find.text('Assembling'), findsOneWidget);
    expect(find.text('4 withdrawals'), findsOneWidget);
    expect(find.text('Leading'), findsOneWidget);
    expect(find.text('1 506 / 6 048 votes'), findsOneWidget);
    expect(find.text('Waits for votes'), findsOneWidget);
    expect(find.text('Paid out'), findsOneWidget);
    expect(find.text('6 048 / 6 048 votes'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Too few votes'), findsOneWidget);
    expect(find.text('Mainchain block 903 300'), findsOneWidget);
    expect(find.byType(ChainIconBox), findsNWidgets(5));
    await _shot(tester, 'built-T');

    await tester.tap(find.byKey(const Key('chain_filter')));
    await tester.pumpAndSettle();
    await _shot(tester, 'built-T-filter-open');
    await tester.tap(find.text('zSide').last);
    await tester.pumpAndSettle();

    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Leading'), findsNothing);
    expect(find.text('Next bundle'), findsNothing);
    expect(find.text('In voting'), findsNothing);
  });

  testWidgets('a bundle row opens its panel with progress and facts', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow));
    await tester.tap(find.text(AccountsHome.withdrawalExplorer));
    await tester.pumpAndSettle();

    await tester.tap(find.text('a3d0…77b1'));
    await tester.pumpAndSettle();

    final panel = find.byType(BundlePanel);
    expect(panel, findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Bundle a3d0…77b1')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Leading · 1 506 of 6 048 votes')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Votes: 1 506 of 6 048')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Block 903 300')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Thunder · slot 9')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('7 (1 is yours)')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('1 204 vB')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the BMM tab shows each chain, filters by chain and opens the bidder panel', (tester) async {
    await pumpPage(tester, AccountsHome(now: () => fixtureNow));
    await tester.tap(find.text(AccountsHome.bmm));
    await tester.pumpAndSettle();

    expect(find.text('Block 18 221 is ready'), findsOneWidget);
    expect(find.text('3 bids on the next mainchain block'), findsOneWidget);
    expect(find.text('Auto-bidding'), findsOneWidget);
    expect(find.text('Your bid leads'), findsOneWidget);
    expect(find.text('1 200 sats'), findsOneWidget);
    expect(find.text('Block 902 118'), findsOneWidget);
    expect(find.text('+3 400 sats'), findsOneWidget);
    expect(find.text('Not bidding'), findsNWidgets(2));
    expect(find.text('BitAssets is not running'), findsOneWidget);
    expect(find.text('Start BitAssets to bid'), findsOneWidget);
    expect(find.byType(ChainIconBox), findsNWidgets(3));

    await tester.tap(find.byKey(const Key('chain_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thunder').last);
    await tester.pumpAndSettle();
    expect(find.text('BitAssets is not running'), findsNothing);

    await tester.tap(find.text('Block 18 221 is ready'));
    await tester.pumpAndSettle();
    expect(find.byType(BmmPanel), findsOneWidget);
    expect(find.text('Thunder mining'), findsOneWidget);
    expect(find.text('4 600 sats in fees'), findsOneWidget);
    expect(find.text('1 200 sats, leads'), findsOneWidget);
    expect(find.text('1 of 2 blocks'), findsOneWidget);

    await tester.tap(find.byKey(const Key('bmm_toggle')));
    await tester.pumpAndSettle();
    expect((accounts.bmm('thunder')! as _Bmm).started, isFalse);
  });

  test('moveTargets pairs Bitcoin with sidechains, and a sidechain with Bitcoin only', () {
    expect([for (final a in moveTargets(fixtureAccounts, bitcoinAccountKey)) a.key], ['thunder', 'zside']);
    expect([for (final a in moveTargets(fixtureAccounts, 'zside')) a.key], [bitcoinAccountKey]);
  });
}
