import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:coinshift/pages/tabs/btc_headers_page.dart';
import 'package:coinshift/pages/tabs/buy_ecx_page.dart';
import 'package:coinshift/pages/tabs/sell_ecx_page.dart';
import 'package:coinshift/routing/router.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import '../../sail_ui/test/modern_harness.dart';
import 'swap_fixture.dart';
import 'test_utils.dart';

const _maker = {SwapRole.maker};

/// Records the tabs it opens.
class _Nav implements ChainNavigator {
  final tabs = <String>[];

  @override
  Future<void> openTab(PageRouteInfo tab) async => tabs.add(tab.routeName);

  @override
  Future<void> push(PageRouteInfo route) async => throw UnimplementedError();

  @override
  Future<void> pop() async => throw UnimplementedError();
}

Future<MockCoinShiftRPC> _setUp({int tip = 902118, int availableSats = 120000000, int? guest}) async {
  final rpc = await setUpSwaps(tip: 110, guest: guest, availableSats: availableSats);
  rpc.btcHeaders = [
    for (var i = 60; i >= 0; i--)
      BtcHeaderInfo(
        height: tip - i,
        hash: '${'0' * 16}${(tip - i).toRadixString(16)}${'9f3c' * 10}'.padRight(64, 'e').substring(0, 64),
        prevHash: '0' * 64,
        version: 1,
        merkleRoot: '',
        time: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 240 - i * 600,
        bits: '170331db',
        nonce: 0,
        chainwork: '9f4a${'7' * 40}0021'.padLeft(64, '0'),
        medianTimePast: 0,
        arrivedL2Height: 4310 - i,
        inBestChain: true,
        raw: '',
      ),
  ];
  rpc.swapParams = SwapParams.fromJson(const {
    'network': 'regtest',
    'min_confs': [1, 100],
    'default_min_confs': 6,
    'window': [2, 1000],
    'default_window': 144,
    'default_lifetime': 782,
    'max_prove_fee_cap_sats': 10000,
    'max_tip_lag': 1,
    'l2_burials': 3,
    'dust_sats': 330,
    'pay_margin': 2,
  });
  GetIt.I.registerSingleton<BitcoinConfProvider>(FakeEcashConf());
  rpc.walletBalance = CoinShiftWalletBalance(availableSats: availableSats, lockedInSwapsSats: 20000000);
  await registerTestDependencies();
  GetIt.I.registerSingleton<FormatterProvider>(FormatterProvider(GetIt.I.get<SettingsProvider>()));
  GetIt.I.registerSingleton<ChainNavigator>(_Nav());
  GetIt.I.registerSingleton<WalletReaderProvider>(FakeWalletReader());
  return rpc;
}

SwapTerms _terms({int btcSats = 1000000, int bondSats = 2500000, int reserveUntil = 902900}) => SwapTerms(
  account: mockSwapTerms().account,
  btcSats: btcSats,
  bondSats: bondSats,
  window: 144,
  minConfs: 6,
  reserveUntil: reserveUntil,
);

SwapOffer _offer(
  int n, {
  bool mine = false,
  int escrowSats = 50000000,
  SwapTerms? terms,
  SwapOfferState state = SwapOfferState.offered,
  bool addressInUse = false,
  bool dustWarning = false,
}) => SwapOffer(
  id: swapId(n),
  maker: mine ? mockSwapMaker : 'other_maker',
  escrowSats: escrowSats,
  terms: terms ?? _terms(),
  mine: mine,
  state: state,
  l2Burials: 3,
  addressInUse: addressInUse,
  dustWarning: dustWarning,
);

SwapReservation _reservation(
  int n, {
  Set<SwapRole> roles = const {SwapRole.taker},
  bool reclaimable = false,
  SwapReservationState state = SwapReservationState.reserved,
}) => mockSwapReservation(
  swapId(n),
  roles: roles,
  reclaimable: reclaimable,
  state: state,
  payDeadline: 902180,
  escrowSats: 20000000,
  terms: _terms(btcSats: 400000, bondSats: 1000000),
);

Future<MockCoinShiftRPC> _seller() async {
  final rpc = await _setUp();
  return rpc
    ..swapOffers = [
      _offer(1, mine: true),
      _offer(2, mine: true, state: SwapOfferState.expired, addressInUse: true),
      _offer(3),
    ]
    ..swapReservations = [
      _reservation(11, roles: _maker),
      _reservation(12, roles: _maker, reclaimable: true),
      _reservation(13, roles: _maker, state: SwapReservationState.finalized),
    ]
    ..swapBtcBalance = SwapBtcBalance(
      network: 'regtest',
      receivedSats: 400000,
      pendingSats: 23000,
      offers: [
        SwapBtcOfferBalance(
          accountIndex: 0,
          accountKey: '02${'11' * 32}',
          offerIds: [swapId(1)],
          receivedSats: 400000,
          pendingSats: 23000,
          payments: const [
            SwapBtcPayment(id: 'p:0', btcTxid: 'aa', vout: 0, sats: 400000, state: SwapBtcPaymentState.received),
            SwapBtcPayment(id: 'p:1', btcTxid: 'bb', vout: 0, sats: 23000, state: SwapBtcPaymentState.pending),
          ],
        ),
      ],
    );
}

Future<MockCoinShiftRPC> _buyer({int? guest, int availableSats = 120000000}) async {
  final rpc = await _setUp(guest: guest ?? 902118, availableSats: availableSats);
  return rpc
    ..swapOffers = [
      _offer(1),
      _offer(2, mine: true, escrowSats: 100000000, terms: _terms(btcSats: 2100000, bondSats: 5000000)),
      _offer(3, state: SwapOfferState.expired),
    ]
    ..swapReservations = [_reservation(9)]
    ..swapHistory = [
      mockSwapHistoryEntry(swapId(9), payDeadline: 902180, escrowSats: 20000000, terms: _terms(btcSats: 400000)),
    ];
}

Future<void> _pump(WidgetTester tester, Widget page, {String window = 'desktop'}) async {
  final w = modernWindows[window]!;
  await pumpModern(tester, page, size: w.size, phone: w.phone, dark: w.dark, shell: true, onBack: () async {});
  await _settle(tester);
}

// The 5 s poll of the models never ends, so a pumpAndSettle has no use for a skeleton either.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  // A field scrolls into view when it takes the focus.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

List<Object?>? _call(MockCoinShiftRPC rpc, String method) => rpc.swapCalls.where((c) => c.$1 == method).lastOrNull?.$2;

Finder _editable(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));

ModernButton _button(WidgetTester tester, String label) =>
    tester.widget<ModernButton>(find.widgetWithText(ModernButton, label));

void main() {
  setUpAll(loadModernFonts);

  final clipboard = <String>[];
  setUp(() {
    clipboard.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
  });

  group('Sell ECX', () {
    testWidgets('lists the offers, their reservations and the balance', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage());

      expect(find.text('0.5000 ECX for 0.0100 BTC'), findsNWidgets(2));
      expect(find.text('Open until block 902 900'), findsOneWidget);
      expect(find.text(swapAddressInUseText), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text('Reserved · Waits for the BTC payment'), findsOneWidget);
      expect(find.text('Closed Reservations'), findsOneWidget);
      expect(find.text('1.2000,0000 ECX'), findsOneWidget);
      expect(find.text('0.0002,3000 BTC'), findsOneWidget);
      expect(find.text('902 118'), findsOneWidget);
      expect(find.byKey(ValueKey('offer_${swapId(3)}')), findsNothing, reason: 'not my offer');
    });

    testWidgets('an empty wallet says so, and a failed read shows its error', (tester) async {
      final rpc = await _setUp();
      await _pump(tester, const SellEcxPage());
      expect(find.text('No offers'), findsOneWidget);

      rpc.swapErrors['swap_offers'] = Exception('node down');
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
      expect(find.text('Could not read the swaps: node down'), findsOneWidget);
    });

    testWidgets('Create Offer sends the terms after the review', (tester) async {
      final rpc = await _seller();
      await _pump(tester, const SellEcxPage());
      await _tap(tester, find.text('Create Offer'));
      expect(_button(tester, 'Create Offer').onPressed, isNull);

      await tester.enterText(find.byKey(const ValueKey('amount_field')), '0.5');
      await tester.enterText(_editable('offer_btc'), '0.01');
      await _settle(tester);
      expect(find.text('0.0050,0000 ECX (1%)'), findsOneWidget);
      await modernShot('coinshift_create_desktop');

      await _tap(tester, find.widgetWithText(ModernButton, 'Create Offer'));
      expect(_call(rpc, 'swap_create_offer'), isNull);
      expect(find.text('0.5000,0000 ECX'), findsOneWidget);
      expect(find.text('0.0100,0000 BTC'), findsOneWidget);
      await modernShot('coinshift_review_desktop');

      await _tap(tester, find.widgetWithText(ModernButton, 'Confirm'));
      final model = GetIt.I.get<SellEcxViewModel>();
      expect(_call(rpc, 'swap_create_offer')!.take(2), [50000000, 1000000]);
      expect(model.panel, SellPanel.closed);
      expect(find.text('Confirm'), findsNothing);
      expect(find.textContaining('Offer created'), findsOneWidget);
    });

    testWidgets('a wrong term shows its reason and stops the form', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage());
      final model = GetIt.I.get<SellEcxViewModel>()..openCreate();
      await _settle(tester);
      model.escrowController.text = '50000000';
      model.btcController.text = '1000000';
      model.lifetimeController.text = '5';
      await _settle(tester);
      expect(find.text('Lifetime must be a BTC height above the tip'), findsOneWidget);
      expect(_button(tester, 'Create Offer').onPressed, isNull);

      model.lifetimeController.text = '903000';
      model.bondPercentController.text = '0';
      model.btcController.text = '100';
      await _settle(tester);
      expect(find.text(swapZeroBondWarning), findsOneWidget);
      expect(find.textContaining(swapDustText), findsOneWidget);
      expect(_button(tester, 'Create Offer').onPressed, isNotNull);
    });

    testWidgets('a failed offer keeps the review with its error', (tester) async {
      final rpc = await _seller();
      rpc.swapErrors['swap_create_offer'] = Exception('not enough ECX');
      await _pump(tester, const SellEcxPage());
      await _tap(tester, find.text('Create Offer'));
      GetIt.I.get<SellEcxViewModel>()
        ..escrowController.text = '50000000'
        ..btcController.text = '1000000';
      await _settle(tester);
      await _tap(tester, find.widgetWithText(ModernButton, 'Create Offer'));
      await _tap(tester, find.widgetWithText(ModernButton, 'Confirm'));
      expect(find.text('Not enough ECX'), findsOneWidget);
      expect(find.widgetWithText(ModernButton, 'Confirm'), findsOneWidget);
    });

    Future<void> menu(WidgetTester tester, int offer, String item) async {
      await tester.tap(find.byKey(ValueKey('offer_${swapId(offer)}')), buttons: kSecondaryButton);
      await _settle(tester);
      await _tap(tester, find.descendant(of: find.byType(SailMenuItem), matching: find.text(item)));
    }

    testWidgets('Modify on the open offer and Create Offer on the open form keep the typed terms', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage());
      final model = GetIt.I.get<SellEcxViewModel>();
      await menu(tester, 1, 'Modify');
      await tester.enterText(_editable('offer_btc'), '0.09');
      await menu(tester, 1, 'Modify');
      expect(model.formBtcSats, 9000000);

      await _tap(tester, find.byType(ModernLink).first);
      expect(model.panel, SellPanel.create);
      await tester.enterText(_editable('offer_btc'), '0.02');
      await _tap(tester, find.byType(ModernLink).first);
      expect(model.formBtcSats, 2000000);
    });

    testWidgets('a cancel that fails shows its error in the open form', (tester) async {
      final rpc = await _seller();
      rpc.swapErrors['swap_cancel_offer'] = Exception('offer is spent');
      await _pump(tester, const SellEcxPage());
      await menu(tester, 1, 'Modify');
      await menu(tester, 2, 'Cancel');
      expect(find.text('Offer is spent'), findsOneWidget);
    });

    testWidgets('a lifetime that ends during the review shows its reason', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage());
      await menu(tester, 1, 'Modify');
      await _tap(tester, find.widgetWithText(ModernButton, 'Modify Offer'));
      GetIt.I.get<SellEcxViewModel>()
        ..btcTip = 902900
        ..lifetimeController.notifyListeners();
      await tester.pump();
      expect(find.text('Lifetime must be a BTC height above the tip'), findsOneWidget);
      expect(_button(tester, 'Confirm').onPressed, isNull);
    });

    testWidgets('the offer panel changes, exports and cancels the offer', (tester) async {
      final rpc = await _seller();
      await _pump(tester, const SellEcxPage());
      await _tap(tester, find.byKey(ValueKey('offer_${swapId(1)}')));
      expect(find.text('0.0250,0000 ECX (5.0%)'), findsOneWidget);
      await modernShot('coinshift_offer_mine_desktop');

      await _tap(tester, find.byKey(const ValueKey('offer_export')));
      expect(find.text(rpc.swapDescriptorExport.descriptor), findsNothing);
      await _tap(tester, find.widgetWithText(ModernButton, 'Show'));
      expect(find.text(rpc.swapDescriptorExport.descriptor), findsOneWidget);
      await modernShot('coinshift_export_desktop');
      await _tap(tester, find.widgetWithText(ModernButton, 'Sweep Into BTC Guest Wallet'));
      expect(find.textContaining('Swept into the BTC guest wallet'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('modern_panel_back')));

      await _tap(tester, find.widgetWithText(ModernButton, 'Modify'));
      expect(find.text('You Sell'), findsOneWidget);
      expect(find.byKey(const ValueKey('amount_field')), findsNothing, reason: 'the ECX amount stays');
      expect(find.text('0.0250,0000 ECX (5%)'), findsOneWidget);
      await _tap(tester, find.widgetWithText(ModernButton, 'Modify Offer'));
      await _tap(tester, find.widgetWithText(ModernButton, 'Confirm'));
      expect(_call(rpc, 'swap_modify_offer')!.first, swapId(1));

      await _tap(tester, find.byKey(ValueKey('offer_${swapId(2)}')));
      await _tap(tester, find.widgetWithText(ModernButton, 'Cancel Offer'));
      expect(_call(rpc, 'swap_cancel_offer')!.first, swapId(2));
      expect(find.widgetWithText(ModernButton, 'Cancel Offer'), findsNothing);
      expect(find.textContaining('Offer cancelled'), findsOneWidget);
    });

    testWidgets('Reclaim is off before the timeout, and asks how to reclaim after it', (tester) async {
      final rpc = await _seller();
      await _pump(tester, const SellEcxPage());
      await _tap(tester, find.byKey(ValueKey('reservation_${swapId(11)}')));
      expect(_button(tester, 'Reclaim').onPressed, isNull);
      expect(find.textContaining('Reclaimable once CoinShift sees BTC block 902181'), findsOneWidget);

      await _tap(tester, find.byKey(ValueKey('reservation_${swapId(12)}')));
      await _tap(tester, find.widgetWithText(ModernButton, 'Reclaim'));
      await modernShot('coinshift_reclaim_desktop');
      await _tap(tester, find.widgetWithText(ModernButton, 'Re-offer'));
      expect(_call(rpc, 'swap_reclaim')!.first, swapId(12));
      expect(find.widgetWithText(ModernButton, 'Re-offer'), findsNothing);
    });

    testWidgets('a running reclaim holds the panel and its other way', (tester) async {
      final rpc = await _seller();
      final gate = Completer<void>();
      rpc.reclaimGate = gate.future;
      await _pump(tester, const SellEcxPage());
      await _tap(tester, find.byKey(ValueKey('reservation_${swapId(12)}')));
      await _tap(tester, find.widgetWithText(ModernButton, 'Reclaim'));
      await tester.tap(find.widgetWithText(ModernButton, 'Withdraw'));
      await tester.pump();
      expect(_button(tester, 'Re-offer').onPressed, isNull);
      await tester.tap(find.widgetWithText(ModernButton, 'Re-offer'), warnIfMissed: false);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(rpc.swapCalls.where((c) => c.$1 == 'swap_reclaim'), hasLength(1));
    });

    testWidgets('the BTC panel closes when the wallet changes', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage());
      await _tap(tester, find.byKey(const ValueKey('btc_balance')));
      expect(find.text('1 received, 1 pending'), findsOneWidget);
      (GetIt.I.get<WalletReaderProvider>() as FakeWalletReader).select('w2');
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('1 received, 1 pending'), findsNothing);
    });

    testWidgets('BTC by offer shows the payments and exports the descriptor', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage());
      await _tap(tester, find.byKey(const ValueKey('btc_balance')));
      expect(find.text('1 received, 1 pending'), findsOneWidget);
      double? size(String text) => tester
          .renderObject<RenderParagraph>(find.descendant(of: find.text(text), matching: find.byType(RichText)).first)
          .text
          .style
          ?.fontSize;
      expect(size('Payments'), size('Received'));
      expect(size('1 received, 1 pending'), size('Received'));
      await modernShot('coinshift_btc_balance_desktop');
      await _tap(tester, find.byKey(const ValueKey('export_0')));
      expect(find.text('Descriptor'), findsOneWidget);
    });

    testWidgets('a second tap on an offer closes its panel', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage());
      final row = find.byKey(ValueKey('offer_${swapId(1)}'));
      await _tap(tester, row);
      expect(find.widgetWithText(ModernButton, 'Modify'), findsOneWidget);
      await _tap(tester, row);
      expect(find.widgetWithText(ModernButton, 'Modify'), findsNothing);
      await _tap(tester, row);
      await _tap(tester, find.byKey(const ValueKey('modern_panel_close')));
      expect(GetIt.I.get<SellEcxViewModel>().panel, SellPanel.closed);
    });
  });

  group('Buy ECX', () {
    testWidgets('lists my reservations and the offers, and hides mine', (tester) async {
      await _buyer(guest: 902119);
      await _pump(tester, const BuyEcxPage());
      expect(find.text('0.2000 ECX for 0.0040 BTC'), findsOneWidget);
      expect(find.text('Pay by block 902 180'), findsOneWidget);
      expect(find.text('62'), findsOneWidget);
      expect(find.text('BTC tip 902 118 (guest 902 119)'), findsOneWidget);
      expect(find.text('Expired · 5.0% bond · 144 blocks'), findsOneWidget);
      expect(find.text('Mine · 5.0% bond · 144 blocks'), findsOneWidget);

      await _tap(tester, find.byKey(const ValueKey('tool_filter')));
      await _tap(tester, find.text('Not Mine'));
      expect(find.text('Mine · 5.0% bond · 144 blocks'), findsNothing);
    });

    testWidgets('a phone keeps the price unit of an offer on one line', (tester) async {
      await _buyer();
      await _pump(tester, const BuyEcxPage(), window: 'phone');
      const subtitle = 'Expired · 5.0% bond · 0.0200 BTC/ECX';
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(subtitle), matching: find.byType(RichText)),
      );
      final unit = RegExp('BTC/\u2060?ECX').firstMatch(text.text.toPlainText())!;
      final boxes = text.getBoxesForSelection(TextSelection(baseOffset: unit.start, extentOffset: unit.end));
      expect({for (final box in boxes) box.top}, hasLength(1));
    });

    testWidgets('an empty order book says so', (tester) async {
      await _setUp();
      await _pump(tester, const BuyEcxPage());
      expect(find.text('No offers'), findsOneWidget);
      expect(find.text('No reservations'), findsOneWidget);
    });

    testWidgets('Reserve sends the choices and opens the Pay panel', (tester) async {
      final rpc = await _buyer();
      await _pump(tester, const BuyEcxPage());
      await _tap(tester, find.byKey(ValueKey('offer_${swapId(1)}')));
      await modernShot('coinshift_reserve_desktop');
      expect(find.text('BTC block 902 900 (782 left)'), findsOneWidget);
      expect(find.text('1 000 sats'), findsOneWidget);
      expect(find.textContaining('sees BTC block 902 263 without'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('rush')));
      expect(find.text(swapRushWarning), findsOneWidget);
      await _tap(tester, find.widgetWithText(ModernButton, 'Reserve'));
      expect(_call(rpc, 'swap_reserve')!.first, swapId(1));
      expect(find.widgetWithText(ModernButton, 'Reserve'), findsNothing);
      expect(find.text('Pay'), findsOneWidget);
      expect(GetIt.I.get<BuyEcxViewModel>().selectedId, isNotNull);
    });

    testWidgets('on a phone the Pay page replaces the offer page', (tester) async {
      await _buyer();
      await _pump(tester, const BuyEcxPage(), window: 'phone');
      await _tap(tester, find.byKey(ValueKey('offer_${swapId(1)}')));
      await _tap(tester, find.widgetWithText(ModernButton, 'Reserve'));
      await _settle(tester);
      expect(find.text('Pay'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('modern_panel_close')));
      expect(find.text('CoinShift'), findsOneWidget);
      expect(find.widgetWithText(ModernButton, 'Reserve'), findsNothing);
      expect(GetIt.I.get<BuyEcxViewModel>().selectedId, isNull);
    });

    testWidgets('each blocker stops Reserve and shows its reason', (tester) async {
      final rpc = await _buyer(availableSats: 100, guest: 902200);
      rpc.swapOffers = [_offer(4, addressInUse: true, dustWarning: true)];
      await _pump(tester, const BuyEcxPage());
      await _tap(tester, find.byKey(ValueKey('offer_${swapId(4)}')));
      expect(find.textContaining('Not enough free ECX'), findsOneWidget);
      expect(find.text('The next address of this offer is already reserved by someone else'), findsOneWidget);
      expect(find.text('Confirm that you understand the dust warning'), findsOneWidget);
      expect(_button(tester, 'Reserve').onPressed, isNull);
      await _tap(tester, find.byKey(const ValueKey('accept_dust')));
      expect(find.text('Confirm that you understand the dust warning'), findsNothing);
      await _tap(tester, find.byKey(const ValueKey('relay_first')));
      expect(rpc.relayCalls, 1);
    });

    testWidgets('the Pay panel copies the address, stores the TxID and proves', (tester) async {
      final rpc = await _buyer();
      await _pump(tester, const BuyEcxPage());
      await _tap(tester, find.byKey(ValueKey('reservation_${swapId(9)}')));
      expect(find.text('Pay Now'), findsOneWidget);
      await modernShot('coinshift_pay_desktop');
      await _tap(tester, find.byKey(const ValueKey('pay_address')));
      expect(clipboard.last, mockSwapAddress);
      await tester.pump(const Duration(seconds: 6));

      await _tap(tester, find.widgetWithText(ModernButton, 'Prove'));
      expect(find.textContaining('Enter <txid>[:vout]'), findsOneWidget);

      await tester.enterText(
        _editable('pay_txid'),
        '${'ab' * 32}:1',
      );
      await _tap(tester, find.text('Save TxID'));
      expect(_call(rpc, 'swap_mark_paid')!.take(2), [swapId(9), 'ab' * 32]);
      await _tap(tester, find.byKey(const ValueKey('relay')));
      expect(find.text('No BTC headers to relay'), findsOneWidget);
    });

    testWidgets('another page can open the Pay panel of a reservation', (tester) async {
      await _buyer();
      await _pump(tester, const BuyEcxPage());
      await GetIt.I.get<BuyEcxViewModel>().select(swapId(9));
      await _settle(tester);
      expect(find.byKey(ValueKey('pay_${swapId(9)}')), findsOneWidget);
    });

    testWidgets('without a BTC node the panel asks for the real tip', (tester) async {
      final rpc = await _buyer();
      rpc.btcGuestConnected = false;
      await _pump(tester, const BuyEcxPage());
      await _tap(tester, find.byKey(ValueKey('reservation_${swapId(9)}')));
      expect(find.text('Real BTC Tip'), findsOneWidget);
      expect(find.byKey(const ValueKey('pay_address')), findsNothing);
      await tester.enterText(
        _editable('real_btc_tip'),
        '902118',
      );
      await _tap(tester, find.text('Use Tip'));
      expect(find.byKey(const ValueKey('pay_address')), findsOneWidget);
    });
  });

  group('Headers', () {
    testWidgets('lists the headers, and a panel copies the hash', (tester) async {
      final rpc = await _setUp();
      await _pump(tester, const BtcHeadersPage());
      expect(find.text('61 headers shown'), findsOneWidget);
      expect(find.text('L2 block 4 310'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('header_902118')));
      expect(find.text('Block 902 118'), findsOneWidget);
      expect(find.text('0x170331db'), findsOneWidget);
      await _tap(tester, find.widgetWithText(ModernButton, 'Copy Hash'));
      expect(clipboard.last, rpc.btcHeaders.last.hash);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a failed read shows its error', (tester) async {
      final rpc = await _setUp();
      rpc.btcHeaders = [];
      await _pump(tester, const BtcHeadersPage());
      expect(find.textContaining('Could not read the BTC headers'), findsOneWidget);
    });
  });

  testWidgets('the tabs open the other pages', (tester) async {
    await _setUp();
    await _pump(tester, const BtcHeadersPage());
    await _tap(tester, find.byKey(const ValueKey('pill_Buy ECX')));
    await _tap(tester, find.byKey(const ValueKey('pill_Sell ECX')));
    expect((GetIt.I.get<ChainNavigator>() as _Nav).tabs, [BuyEcxRoute.name, SellEcxRoute.name]);
  });

  for (final window in modernWindows.keys) {
    testWidgets('the pages and a panel fit a $window window', (tester) async {
      await _seller();
      await _pump(tester, const SellEcxPage(), window: window);
      await modernShot('coinshift_sell_$window');
      await _tap(tester, find.text('Create Offer'));
      await modernShot('coinshift_create_empty_$window');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      await _buyer();
      await _pump(tester, const BuyEcxPage(), window: window);
      await modernShot('coinshift_buy_$window');
      await _tap(tester, find.byKey(ValueKey('reservation_${swapId(9)}')));
      await modernShot('coinshift_buy_pay_$window');
      expect(find.text('400 000 sats'), findsOneWidget);
      expect(
        find.text('Send your BTC payment by BTC block 902 180 so its proof reaches CoinShift before block 902 181'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      await _setUp();
      await _pump(tester, const BtcHeadersPage(), window: window);
      await _tap(tester, find.byKey(const ValueKey('header_902118')));
      await modernShot('coinshift_headers_$window');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
