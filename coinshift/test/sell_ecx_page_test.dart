import 'package:coinshift/pages/tabs/sell_ecx_page.dart';
import 'package:coinshift/widgets/swap/export_descriptor_dialog.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'swap_fixture.dart';
import 'test_utils.dart';

const _maker = {SwapRole.maker};

/// A mock with an offered and an expired offer and a reservation in every state.
Future<MockCoinShiftRPC> _setUp() async {
  final rpc = await setUpSwaps();
  rpc.swapOffers = [
    swapOffer(swapId(1), mine: true),
    swapOffer(swapId(2), mine: true, state: SwapOfferState.expired, addressInUse: true),
    swapOffer(swapId(3)),
  ];
  rpc.swapReservations = [
    mockSwapReservation(swapId(11), roles: _maker),
    mockSwapReservation(swapId(12), roles: _maker, state: SwapReservationState.proven, confirmations: 1),
    mockSwapReservation(swapId(13), roles: _maker, state: SwapReservationState.notProven, proven: false),
    mockSwapReservation(swapId(14), roles: _maker, state: SwapReservationState.finalized, confirmations: 3),
    mockSwapReservation(swapId(17), roles: _maker, state: SwapReservationState.finalized, late: true),
    mockSwapReservation(swapId(18), roles: _maker, reclaimable: true, payDeadline: 105),
  ];
  rpc.swapHistory = [
    mockSwapHistoryEntry(swapId(15), roles: _maker, status: SwapHistoryStatus.paidOut),
    mockSwapHistoryEntry(swapId(16), roles: _maker, status: SwapHistoryStatus.reclaimed),
    mockSwapHistoryEntry(swapId(19), status: SwapHistoryStatus.reserved),
  ];
  rpc.swapBtcBalance = SwapBtcBalance(
    network: 'regtest',
    receivedSats: 41000,
    pendingSats: 23000,
    offers: [
      SwapBtcOfferBalance(
        accountIndex: 0,
        accountKey: '02${'11' * 32}',
        offerIds: [swapId(1)],
        receivedSats: 41000,
        pendingSats: 23000,
        payments: const [
          SwapBtcPayment(id: 'p:0', btcTxid: 'aa', vout: 0, sats: 41000, state: SwapBtcPaymentState.received),
          SwapBtcPayment(id: 'p:1', btcTxid: 'bb', vout: 0, sats: 23000, state: SwapBtcPaymentState.pending),
          SwapBtcPayment(id: 'p:2', btcTxid: 'cc', vout: 0, sats: 9000, state: SwapBtcPaymentState.reclaimed),
        ],
      ),
    ],
  );
  return rpc;
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpSailPage(const SellEcxPage());
  await tester.pump(const Duration(milliseconds: 50));
}

SellEcxViewModel get _model => GetIt.I.get<SellEcxViewModel>();

// The form button stays busy while the confirm dialog is open, so pumpAndSettle never settles.
Future<void> _openConfirm(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(SailButton, label).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

SailButton _button(WidgetTester tester, String label) =>
    tester.widget<SailButton>(find.widgetWithText(SailButton, label).last);

void main() {
  test('Modify keeps the bond in sats while its % is unchanged', () async {
    await _setUp();
    final model = SellEcxViewModel();
    addTearDown(model.dispose);
    model.offers = [
      SwapOffer(
        id: swapId(1),
        maker: mockSwapMaker,
        escrowSats: 30000000,
        terms: mockSwapTerms(bondSats: 100001),
        mine: true,
      ),
    ];
    model.openModify(swapId(1));
    expect(model.bondPercentController.text, '0.333337');
    expect(model.formBondSats, 100001);
    model.bondPercentController.text = '1';
    expect(model.formBondSats, 300000);
    model.openCreate();
    model.escrowController.text = '30000000';
    expect(model.formBondSats, 300000);
  });

  testWidgets('lists my offers and my offers\' reservations with their columns and states', (tester) async {
    await _setUp();
    await _pump(tester);

    for (final column in [
      'State',
      'Offer',
      'Price (BTC/ECX)',
      'Bond',
      'Window',
      'Confs',
      'Lifetime',
      'L2 Burials',
      'Watch Address',
      'Pay By',
      'Timeout',
      'Received',
      'Pending',
      'Payments',
      'Exported',
    ]) {
      expect(find.text(column), findsWidgets, reason: column);
    }
    expect(find.text('Offered'), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
    expect(find.text('03030303…:0'), findsNothing, reason: 'not my offer');
    expect(find.text('210 (100 left)'), findsNWidgets(2));
    expect(find.text('1.0% (1000 sats)'), findsNWidgets(2));
    expect(find.text('02020202…:0: $swapAddressInUseText'), findsOneWidget);

    for (final label in [
      'Reserved',
      'Proven (1 of 3 confirmations)',
      'Not proven',
      'Final',
      'Paid out',
      'Reclaimed',
      'Final; late: bond paid to you',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('19191919…:0'), findsNothing, reason: 'a taker-only reservation');
    expect(find.text('Available ${swapAmount(50000)} ECX'), findsOneWidget);
    expect(find.text('Locked in swaps ${swapAmount(300000)} ECX'), findsOneWidget);
  });

  testWidgets('Create Offer opens the form with the defaults, warns on dust and no bond, and creates', (tester) async {
    final rpc = await _setUp();
    await _pump(tester);

    await tester.tap(find.widgetWithText(SailButton, 'Create Offer').first);
    await tester.pumpAndSettle();
    expect(_model.bondPercentController.text, '1');
    expect(_model.minConfsController.text, '3');
    expect(_model.windowController.text, '10');
    expect(_model.lifetimeController.text, '210');

    _model.escrowController.text = '100000';
    _model.btcController.text = '300';
    await tester.pump();
    expect(find.textContaining(swapDustText), findsOneWidget);
    expect(find.text('1000 sats'), findsOneWidget);
    expect(find.text(swapZeroBondWarning), findsNothing);

    _model.bondPercentController.text = '0';
    await tester.pump();
    expect(find.text(swapZeroBondWarning), findsOneWidget);

    _model.bondPercentController.text = '1';
    _model.btcController.text = '50000';
    await tester.pump();
    expect(find.textContaining(swapDustText), findsNothing);
    await _openConfirm(tester, 'Create Offer');
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_create_offer'), isEmpty, reason: 'the confirm dialog comes first');
    for (final (label, value) in [
      ('You Sell', '${swapAmount(100000)} ECX'),
      ('You Get', '${swapAmount(50000)} BTC'),
      ('Bond', '${swapAmount(1000)} ECX'),
      ('Lifetime', 'BTC block 210'),
      ('Window', '10 BTC blocks'),
      ('Min Confs', '3'),
      ('BTC Tip', '110'),
    ]) {
      expect(find.widgetWithText(SailDetailLine, label), findsOneWidget, reason: label);
      expect(find.widgetWithText(SailDetailLine, value), findsWidgets, reason: value);
    }
    await tester.tap(find.widgetWithText(SailButton, 'Create Offer').last);
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_create_offer').single.$2, [100000, 50000, 210, 1000, 10, 3, null]);
    const created = 'Offer created: mock_txid_swap_create_offer';
    expect(find.text(created), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(created), findsOneWidget, reason: 'the offer is only in the mempool');

    rpc.confirmSwapOffer(rpc.pendingSwapOffers.keys.single);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(created), findsNothing, reason: 'My Offers shows it now');
    expect(_model.offers.map((o) => o.id), contains('mock_txid_swap_create_offer:0'));
  });

  testWidgets('closing the confirm dialog creates no offer', (tester) async {
    final rpc = await _setUp();
    await _pump(tester);
    await tester.tap(find.widgetWithText(SailButton, 'Create Offer').first);
    await tester.pumpAndSettle();
    _model.escrowController.text = '100000';
    _model.btcController.text = '50000';
    await tester.pump();
    await _openConfirm(tester, 'Create Offer');
    expect(find.widgetWithText(SailDetailLine, 'You Sell'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SailDetailLine, 'You Sell'), findsNothing);
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_create_offer'), isEmpty);
  });

  testWidgets('an action message goes at the next user action; an error too', (tester) async {
    final rpc = await _setUp();
    await _pump(tester);
    await tester.tap(find.text('01010101…:0').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SailButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Offer cancelled: mock_txid_swap_cancel_offer'), findsOneWidget);
    await tester.tap(find.text('02020202…:0'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Offer cancelled'), findsNothing);

    rpc.swapErrors['swap_cancel_offer'] = Exception(
      'offer ${swapId(2)} is reserved by ${swapId(11)}: wait for the swap to end',
    );
    await tester.tap(find.widgetWithText(SailButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('offer ${swapId(2)} is reserved by ${swapId(11)}: wait for the swap to end'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('is reserved by'), findsOneWidget, reason: 'a poll keeps an error');
    await tester.tap(find.text('11111111…:0'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is reserved by'), findsNothing);
  });

  testWidgets('Reclaim is off until reclaimable, then reclaims with the chosen mode', (tester) async {
    final rpc = await _setUp();
    await _pump(tester);

    await tester.tap(find.text('11111111…:0'));
    await tester.pumpAndSettle();
    expect(_button(tester, 'Reclaim').disabled, isTrue);
    final tooltip = tester.widget<SailTooltip>(
      find.ancestor(of: find.widgetWithText(SailButton, 'Reclaim'), matching: find.byType(SailTooltip)),
    );
    expect(tooltip.message, contains('BTC block 121'));
    expect(tooltip.message, contains('the taker may still prove'));

    await tester.tap(find.text('18181818…:0'));
    await tester.pumpAndSettle();
    expect(_button(tester, 'Reclaim').disabled, isFalse);
    await tester.tap(find.widgetWithText(SailButton, 'Reclaim'));
    await tester.pumpAndSettle();
    expect(find.text('Withdraw'), findsOneWidget);
    await tester.tap(find.text('Re-offer'));
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_reclaim').single.$2, [swapId(18), 'reoffer', null, null]);
    expect(find.textContaining('Re-offered as'), findsOneWidget);
  });

  testWidgets('the BTC balance card shows received and pending, and Export shows the descriptor on Show', (
    tester,
  ) async {
    final rpc = await _setUp();
    await _pump(tester);

    expect(find.text(swapAmount(41000)), findsOneWidget);
    expect(find.text(swapAmount(23000)), findsOneWidget);
    expect(find.text('BTC received ${swapAmount(41000)} BTC'), findsOneWidget);
    expect(find.text('Pending ${swapAmount(23000)} BTC'), findsOneWidget);
    expect(find.text('1 received, 1 pending, 1 reclaimed'), findsOneWidget);

    await tester.tap(find.widgetWithText(SailButton, 'Export Descriptor'));
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_export_offer_descriptor').single.$2, [swapId(1)]);
    final descriptor = mockSwapDescriptorExport.descriptor;
    expect(find.text(descriptor), findsNothing);
    expect(find.text('•' * 24), findsNWidgets(2));
    expect(find.widgetWithText(SailButton, 'Copy'), findsNothing);
    expect(find.textContaining('Copy Core commands'), findsNothing);
    expect(find.text('[0, 1]'), findsOneWidget);
    final core = find.textContaining('bitcoin-cli createwallet coinshift-offer-0 false true');
    expect(core, findsOneWidget);
    final sequence = tester.widget<Text>(core).data!;
    for (final step in [
      'bitcoin-cli -rpcwallet=coinshift-offer-0 importdescriptors',
      'bitcoin-cli -rpcwallet=coinshift-offer-0 getbalances',
      "bitcoin-cli -rpcwallet=coinshift-offer-0 sendall '[\"<your address>\"]'",
    ]) {
      expect(sequence, contains(step));
    }
    expect(sequence, isNot(contains('tprv')));
    expect(find.textContaining('gap limit to at least 2'), findsOneWidget);

    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text(descriptor), findsOneWidget);
    expect(find.text(mockSwapDescriptorExport.coreImport), findsOneWidget);
    expect(tester.widget<Text>(core).data, isNot(contains(mockSwapDescriptorExport.coreImport)));
    expect(tester.widget<Text>(core).data, isNot(contains('tprv')));

    await tester.tap(find.text('Sweep Into BTC Guest Wallet'));
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_regtest_sweep_to_guest').single.$2, [swapId(1)]);
    expect(find.textContaining('mock_btc_txid_sweep_to_guest'), findsOneWidget);
  });

  test('a BTC balance row without a live offer names its reservations, else its account', () {
    SwapBtcOfferBalance row(List<String> offers, List<String> payments) => SwapBtcOfferBalance(
      accountIndex: 4,
      accountKey: '02${'11' * 32}',
      offerIds: offers,
      receivedSats: 0,
      pendingSats: 0,
      payments: [
        for (final id in payments)
          SwapBtcPayment(id: id, btcTxid: 'aa', vout: 0, sats: 50000, state: SwapBtcPaymentState.received),
      ],
    );
    expect(btcBalanceLabel(row([swapId(1)], [swapId(2)])), '01010101…:0');
    expect(btcBalanceLabel(row([], [swapId(2), swapId(3)])), 'Reserved: 02020202…:0, 03030303…:0');
    expect(btcBalanceLabel(row([], [])), 'Account 4');
  });

  test('a child address reads Unpaid, or Paid with grouped sats', () {
    expect(swapPaidText(null), 'Unpaid');
    expect(swapPaidText(50000), 'Paid 50 000 sats');
  });

  test('the texts of the app start with a capital letter', () {
    for (final text in [
      swapZeroBondWarning,
      swapDustText,
      swapRelayReserveWarning,
      swapAddressInUseText,
      swapLatePayText,
      swapPayEarlyText,
      swapPayByLine(120),
      swapErrorText(Exception('payout locked: 1 of 3')),
      swapErrorText(Exception('AlreadyFinal')),
    ]) {
      expect(text[0], text[0].toUpperCase(), reason: text);
    }
  });

  test('the Payments cell counts each state; a reclaimed payment never reads not proven', () {
    SwapBtcPayment p(SwapBtcPaymentState state) =>
        SwapBtcPayment(id: 'r:0', btcTxid: 'aa', vout: 0, sats: 1, state: state);
    expect(btcPaymentsLabel(const []), '0');
    expect(btcPaymentsLabel([p(SwapBtcPaymentState.reclaimed)]), '1 reclaimed');
    expect(
      btcPaymentsLabel([
        p(SwapBtcPaymentState.notProven),
        p(SwapBtcPaymentState.received),
        p(SwapBtcPaymentState.notProven),
        p(SwapBtcPaymentState.unknown),
      ]),
      '1 received, 2 not proven, 1 unknown',
    );
  });

  testWidgets('a Reclaim turns the reservation\'s BTC payment from not proven to reclaimed', (tester) async {
    final rpc = await _setUp();
    rpc.swapBtcBalance = SwapBtcBalance(
      network: 'regtest',
      offers: [
        SwapBtcOfferBalance(
          accountIndex: 0,
          accountKey: '02${'11' * 32}',
          payments: [
            SwapBtcPayment(id: swapId(18), btcTxid: 'aa', vout: 0, sats: 50000, state: SwapBtcPaymentState.notProven),
          ],
        ),
      ],
    );
    await _pump(tester);
    expect(find.text('1 not proven'), findsOneWidget);
    await tester.tap(find.text('18181818…:0'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SailButton, 'Reclaim'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    expect(find.text('1 reclaimed'), findsOneWidget);
    expect(find.text('1 not proven'), findsNothing);
  });

  testWidgets('an offer row opens Cancel, Modify and Export descriptor', (tester) async {
    final rpc = await _setUp();
    await _pump(tester);

    await tester.tap(find.text('01010101…:0').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SailButton, 'Modify'));
    await tester.pumpAndSettle();
    expect(_model.btcController.text, '50000');
    _model.btcController.text = '60000';
    await tester.pump();
    await _openConfirm(tester, 'Modify Offer');
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_modify_offer'), isEmpty);
    expect(find.widgetWithText(SailDetailLine, '${swapAmount(60000)} BTC'), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, 'Modify Offer').last);
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_modify_offer').single.$2, [
      swapId(1),
      60000,
      1000,
      10,
      3,
      210,
      null,
    ]);

    await tester.tap(find.text('02020202…:0'));
    await tester.pumpAndSettle();
    expect(find.text(swapAddressInUseText), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_cancel_offer').single.$2, [swapId(2), null]);
  });
}
