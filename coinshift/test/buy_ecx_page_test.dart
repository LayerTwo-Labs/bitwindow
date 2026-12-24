import 'package:coinshift/pages/tabs/buy_ecx_page.dart';
import 'package:coinshift/widgets/swap/reserve_dialog.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'btc_mock.dart';
import 'swap_fixture.dart';
import 'test_utils.dart';

Future<MockCoinShiftRPC> _setUp({int? guest, int availableSats = 77000}) async {
  final rpc = await setUpSwaps(guest: guest, availableSats: availableSats);
  rpc.swapOffers = [
    swapOffer(swapId(1)),
    swapOffer(swapId(2), mine: true),
    swapOffer(swapId(3), l2Burials: 1),
  ];
  return rpc;
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpSailPage(const BuyEcxPage());
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _openReserve(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('reserve_$id')));
  await tester.pumpAndSettle();
}

SailButton _button(WidgetTester tester, String label) =>
    tester.widget<SailButton>(find.widgetWithText(SailButton, label).last);

Finder get _anyAddress => find.textContaining('bcrt1p');

void main() {
  // The Classic theme's font, so widths are real.
  setUpAll(() async {
    final mono = FontLoader(SailFonts.mono);
    for (final weight in ['Regular', 'Bold']) {
      mono.addFont(rootBundle.load('packages/sail_ui/assets/fonts/IBMPlexMono-$weight.ttf'));
    }
    await mono.load();
  });

  testWidgets('an expired offer\'s button reads Expired and is off', (tester) async {
    final rpc = await _setUp();
    rpc.swapOffers = [...rpc.swapOffers, swapOffer(swapId(5), state: SwapOfferState.expired)];
    await _pump(tester);
    final expired = tester.widget<SailButton>(find.byKey(ValueKey('reserve_${swapId(5)}')));
    expect(expired.label, 'Expired');
    expect(expired.disabled, isTrue);
    expect(tester.widget<SailButton>(find.byKey(ValueKey('reserve_${swapId(1)}'))).disabled, isFalse);

    await _openReserve(tester, swapId(2));
    expect(find.text('${swapId(2)} (mine)'), findsOneWidget);
    expect(find.textContaining(mockSwapMaker), findsNothing);
  });

  test('a bond that rounds to 0.0% reads <0.1%', () {
    expect(swapBondPercent(1000, 1), '1.0%');
    expect(swapBondPercent(1, 0.001), '<0.1%');
    expect(swapBondPercent(0, 0), '0.0%');
  });

  test('Reserve is off for an expired offer', () {
    ReserveCheck check(SwapOfferState state) => ReserveCheck(
      offer: swapOffer(swapId(1), state: state),
      params: SwapParams.regtest,
      tip: 110,
      guest: 110,
      availableSats: 77000,
      rush: false,
      acceptDust: false,
    );
    expect(check(SwapOfferState.offered).blockers, isEmpty);
    expect(check(SwapOfferState.expired).blockers, ['the offer has expired']);
  });

  testWidgets('tags the BTC tip mainnet when CoinShift follows real Bitcoin headers', (tester) async {
    final rpc = await _setUp();
    rpc.btcChainInfo = const BtcChainInfo(
      mode: 'real',
      guestNetwork: 'bitcoin',
      anchorHeight: 979776,
      anchorHash: '00000000000000000000c067ef208d790c0c7412a13491415298d39117cb8324',
      tipHeight: 110,
    );
    await _pump(tester);

    // (the fixture's guest still answers; a real-mode orchestrator runs none)
    expect(find.textContaining('BTC tip 110 (mainnet'), findsOneWidget);
  });

  testWidgets('lists the order book, filters out my offers and shows both BTC tips', (tester) async {
    await _setUp(guest: 111);
    await _pump(tester);

    for (final column in ['Offer', 'ECX', 'BTC', 'Price', 'Bond', 'Window', 'Confs']) {
      expect(find.text(column), findsWidgets, reason: column);
    }
    for (final column in ['Maker', 'Lifetime', 'L2 burials']) {
      expect(find.text(column), findsNothing, reason: '$column is in the Reserve dialog');
    }
    expect(find.text('01010101…:0'), findsOneWidget);
    expect(find.text('02020202…:0 (mine)'), findsOneWidget);
    expect(find.text('1.0%'), findsNWidgets(3));
    expect(find.text('BTC tip 110 (test, guest 111)'), findsOneWidget);
    expect(find.text('0.500000'), findsNWidgets(3));

    await tester.tap(find.text('Not mine'));
    await tester.pumpAndSettle();
    expect(find.textContaining('02020202…:0'), findsNothing);
    expect(find.text('01010101…:0'), findsOneWidget);
  });

  testWidgets('at 1200 px with the Pay panel open, the Offers table needs no horizontal scroll', (tester) async {
    final rpc = await _setUp();
    final big = SwapOffer(
      id: swapId(4),
      maker: '4' * 34,
      escrowSats: 210000000000,
      terms: mockSwapTerms(btcSats: 105000000000, bondSats: 2100000000, reserveUntil: 900210),
      mine: true,
      l2Burials: 1000,
    );
    rpc.swapOffers = [...rpc.swapOffers, big];
    rpc.swapReservations = [mockSwapReservation(swapId(9))];
    rpc.swapHistory = [mockSwapHistoryEntry(swapId(9))];
    await _pump(tester);
    await tester.tap(find.text('09090909…:0'));
    await tester.pumpAndSettle();
    expect(find.text('Pay'), findsOneWidget);

    final offersCard = find.ancestor(of: find.text('Not mine'), matching: find.byType(SailCard));
    final scroll = tester.widget<SingleChildScrollView>(
      find.descendant(
        of: offersCard,
        matching: find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
      ),
    );
    final card = tester.getRect(offersCard);
    for (final header in ['Offer', 'ECX', 'BTC', 'Price', 'Bond', 'Window', 'Confs']) {
      final rect = tester.getRect(find.descendant(of: offersCard, matching: find.text(header)).first);
      expect(rect.right, lessThanOrEqualTo(card.right), reason: header);
    }
    expect(find.text(swapAmount(210000000000)), findsOneWidget);
    expect(find.text('04040404…:0 (mine)'), findsOneWidget);
    expect(scroll.controller!.position.maxScrollExtent, 0);
  });

  testWidgets('the Reserve dialog shows the costs and deadlines, never an address, and reserves', (tester) async {
    final rpc = await _setUp();
    await _pump(tester);
    await _openReserve(tester, swapId(1));

    expect(find.text(swapId(1)), findsOneWidget);
    expect(find.textContaining('other_maker'), findsNothing, reason: 'the dialog never shows an address');
    expect(find.text('reservable until BTC block 210 (100 left)'), findsOneWidget);
    expect(find.text('3 of 3'), findsOneWidget, reason: 'L2 burials');
    expect(find.text(swapAmount(77000)), findsOneWidget, reason: 'available ECX');
    expect(find.text('${swapAmount(1000)} ECX (1.0%)'), findsOneWidget, reason: 'bond');
    expect(find.text('${swapAmount(1000)} ECX'), findsOneWidget, reason: 'fee');
    expect(find.text('BTC block 120 (10 blocks from tip 110)'), findsOneWidget);
    expect(find.text('BTC block 121'), findsOneWidget);
    expect(find.textContaining('without your proof'), findsOneWidget);
    expect(find.text('Relay first'), findsNothing);
    expect(_anyAddress, findsNothing);
    expect(_button(tester, 'Confirm Reserve').disabled, isFalse);

    await tester.tap(find.text('Confirm Reserve'));
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_reserve').single.$2, [swapId(1), null, null, null, null, null]);
    expect(find.text('Confirm Reserve'), findsNothing, reason: 'the dialog closed');
    expect(find.text('Pay'), findsOneWidget);
    expect(find.text('the reservation is not in an L2 block yet'), findsOneWidget);
    expect(_anyAddress, findsNothing);
  });

  testWidgets('Reserve is off when ECX is short', (tester) async {
    await _setUp(availableSats: 1500);
    await _pump(tester);
    await _openReserve(tester, swapId(1));
    expect(_button(tester, 'Confirm Reserve').disabled, isTrue);
    expect(find.textContaining('not enough free ECX'), findsOneWidget);
    // header relays are free: no ECX needs to stay back for them
    expect(find.textContaining('header relay'), findsNothing);
  });

  testWidgets('a new offer needs Rush, which shows its warning', (tester) async {
    final rpc = await _setUp();
    await _pump(tester);
    await _openReserve(tester, swapId(3));
    expect(_button(tester, 'Confirm Reserve').disabled, isTrue);
    expect(find.text('offer too new: wait 2 more L2 blocks'), findsOneWidget);
    expect(find.text(swapRushWarning), findsNothing);

    await tester.tap(find.text('Rush'));
    await tester.pumpAndSettle();
    expect(_button(tester, 'Confirm Reserve').disabled, isFalse);
    expect(find.text(swapRushWarning), findsOneWidget);
    await tester.tap(find.text('Confirm Reserve'));
    await tester.pumpAndSettle();
    expect(rpc.swapCalls.where((c) => c.$1 == 'swap_reserve').single.$2, [swapId(3), null, null, null, true, null]);
  });

  testWidgets('a lagging CoinShift shows Relay first and blocks Reserve', (tester) async {
    final rpc = await _setUp(guest: 112);
    await _pump(tester);
    await _openReserve(tester, swapId(1));
    expect(find.text('CoinShift is 2 BTC blocks behind'), findsNWidgets(2));
    expect(_button(tester, 'Confirm Reserve').disabled, isTrue);
    await tester.tap(find.text('Relay first'));
    await tester.pumpAndSettle();
    expect(rpc.relayCalls, 1);
  });

  group('the Pay panel', () {
    Future<MockCoinShiftRPC> withReservation({int payDeadline = 120, SwapBtcOutPoint? paid}) async {
      final rpc = await _setUp();
      rpc.swapReservations = [mockSwapReservation(swapId(9), payDeadline: payDeadline)];
      rpc.swapHistory = [mockSwapHistoryEntry(swapId(9), payDeadline: payDeadline, paid: paid)];
      return rpc;
    }

    Future<void> select(WidgetTester tester) async {
      expect(_anyAddress, findsNothing, reason: 'My Reservations never shows an address');
      await tester.tap(find.text('09090909…:0'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the address only when safe to pay, with the pay-by line, and pays from the guest', (
      tester,
    ) async {
      final rpc = await withReservation();
      await _pump(tester);
      expect(find.text('Reserved'), findsOneWidget);
      await select(tester);

      expect(find.text(mockSwapAddress), findsOneWidget);
      expect(find.text('pay now'), findsOneWidget);
      expect(find.text('Real BTC tip'), findsNothing);
      expect(find.text(swapPayByLine(120)), findsOneWidget);
      expect(
        find.text('pay by BTC block 120, and the proof must be in CoinShift before block 121 is: pay early'),
        findsOneWidget,
      );
      expect(find.text(swapPayEarlyText), findsOneWidget);

      await tester.tap(find.text('Pay from BTC guest wallet'));
      await tester.pumpAndSettle();
      expect(rpc.swapCalls.where((c) => c.$1 == 'swap_regtest_pay_from_guest').single.$2, [swapId(9), null]);
      expect(_anyAddress, findsNothing);
      expect(find.text('Pay from BTC guest wallet'), findsNothing);
      expect(
        find.text(
          'paid in mock_btc_txid_pay_from_guest:0: the proof is sent automatically once the payment is in a BTC block '
          'CoinShift has; on regtest, use "Mine 1 BTC block and relay"',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('paid in '), findsOneWidget, reason: 'the already-paid reason is not repeated');
      expect(find.textContaining('from the BTC guest wallet: mock_btc_txid_pay_from_guest'), findsOneWidget);
    });

    testWidgets('a paid reservation never claims a relay while the guest is ahead', (tester) async {
      final rpc = await _setUp(guest: 112);
      rpc.btcGuestTip = 112;
      rpc.swapReservations = [mockSwapReservation(swapId(9))];
      rpc.swapHistory = [mockSwapHistoryEntry(swapId(9), paid: SwapBtcOutPoint(txid: 'cd' * 32, vout: 0))];
      await _pump(tester);
      await select(tester);
      expect(find.text('BTC tip of the guest'), findsOneWidget);
      expect(find.text('112'), findsOneWidget);
      expect(find.textContaining('relaying'), findsNothing);
      expect(
        find.text(
          'paid in ${'cd' * 32}:0: the proof is sent automatically once the payment is in a BTC block CoinShift has; '
          'on regtest, use "Mine 1 BTC block and relay"',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the reason and no address when not safe to pay', (tester) async {
      await withReservation(payDeadline: 111);
      await _pump(tester);
      await select(tester);
      expect(_anyAddress, findsNothing);
      expect(find.text('the pay deadline has passed'), findsWidgets);
      expect(find.text(swapPayByLine(111)), findsOneWidget);
    });

    testWidgets('a node without a BTC node takes the real BTC tip from the user', (tester) async {
      final rpc = await withReservation();
      rpc.btcGuestConnected = false;
      await _pump(tester);
      await select(tester);
      expect(_anyAddress, findsNothing);
      expect(find.text('unknown real BTC tip; configure --btc-rpc-url or enter the tip'), findsWidgets);

      final field = find.descendant(
        of: find.widgetWithText(SailTextField, 'Real BTC tip'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(field, '110');
      await tester.tap(find.text('Use tip'));
      await tester.pumpAndSettle();
      expect(rpc.swapCalls.where((c) => c.$1 == 'swap_payment_instructions').last.$2, [swapId(9), 110, false]);
      expect(find.text(mockSwapAddress), findsOneWidget);
      expect(find.text('pay now'), findsOneWidget);
      expect(find.text('Real BTC tip'), findsOneWidget);
    });

    testWidgets('a typed real BTC tip applies to one reservation and expires once CoinShift passes it', (tester) async {
      final rpc = await withReservation();
      rpc.swapReservations = [...rpc.swapReservations, mockSwapReservation(swapId(7))];
      rpc.swapHistory = [...rpc.swapHistory, mockSwapHistoryEntry(swapId(7))];
      rpc.btcGuestConnected = false;
      await _pump(tester);
      await select(tester);
      final model = GetIt.I.get<BuyEcxViewModel>();
      Object? lastTip() => rpc.swapCalls.where((c) => c.$1 == 'swap_payment_instructions').last.$2[1];

      await tester.enterText(
        find.descendant(of: find.widgetWithText(SailTextField, 'Real BTC tip'), matching: find.byType(EditableText)),
        '112',
      );
      await tester.tap(find.text('Use tip'));
      await tester.pumpAndSettle();
      expect(lastTip(), 112);

      await tester.tap(find.text('07070707…:0'));
      await tester.pumpAndSettle();
      expect(model.realBtcTip, isNull);
      expect(model.realBtcTipController.text, isEmpty);
      expect(lastTip(), isNull, reason: 'a tip typed for one reservation never goes to another');

      await tester.enterText(
        find.descendant(of: find.widgetWithText(SailTextField, 'Real BTC tip'), matching: find.byType(EditableText)),
        '110',
      );
      await tester.tap(find.text('Use tip'));
      await tester.pumpAndSettle();
      expect(lastTip(), 110);

      rpc.btcHeaders = btcChainRPC(111).btcHeaders;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(model.realBtcTip, isNull);
      expect(lastTip(), isNull, reason: 'CoinShift has BTC block 111, so a typed 110 is old');
    });

    testWidgets('a failed BTC tip read shows its error', (tester) async {
      final rpc = await _setUp();
      rpc.btcHeaders = [];
      await _pump(tester);
      expect(find.text('Could not read the BTC tip: no BTC headers'), findsOneWidget);
    });

    testWidgets('Save TxID stores the pasted txid and vout', (tester) async {
      final rpc = await withReservation();
      await _pump(tester);
      await select(tester);
      await tester.enterText(find.byType(EditableText).last, '${'ab' * 32}:1');
      await tester.tap(find.text('Save TxID'));
      await tester.pumpAndSettle();
      expect(rpc.swapCalls.where((c) => c.$1 == 'swap_mark_paid').single.$2, [swapId(9), 'ab' * 32, 1]);

      await tester.enterText(find.byType(EditableText).last, 'cd' * 32);
      await tester.tap(find.text('Save TxID'));
      await tester.pumpAndSettle();
      expect(rpc.swapCalls.where((c) => c.$1 == 'swap_mark_paid').last.$2, [swapId(9), 'cd' * 32, null]);
    });

    testWidgets('Prove sends the txid pre-filled from the stored payment', (tester) async {
      final rpc = await withReservation(paid: SwapBtcOutPoint(txid: 'cd' * 32, vout: 2));
      await _pump(tester);
      await select(tester);
      expect(GetIt.I.get<BuyEcxViewModel>().txidController.text, '${'cd' * 32}:2');
      await tester.tap(find.text('Prove'));
      await tester.pumpAndSettle();
      expect(rpc.swapCalls.where((c) => c.$1 == 'swap_prove').single.$2, [swapId(9), 'cd' * 32, 2, null]);
    });

    testWidgets('a final swap shows no blocks left, pay-by line, pay rules or relay buttons', (tester) async {
      final rpc = await _setUp();
      rpc.swapHistory = [
        mockSwapHistoryEntry(swapId(8)),
        mockSwapHistoryEntry(
          swapId(9),
          status: SwapHistoryStatus.finalized,
          confirmations: 3,
          payDeadline: 117,
          paid: SwapBtcOutPoint(txid: 'cd' * 32, vout: 0),
        ),
      ];
      await _pump(tester);
      expect(find.text('10'), findsWidgets);
      expect(find.text('7'), findsNothing);
      await select(tester);

      expect(find.text('final: the payout is yours; a BTC reorg can no longer change it'), findsOneWidget);
      expect(find.text(swapPayByLine(117)), findsNothing);
      expect(find.text(swapPayEarlyText), findsNothing);
      expect(find.text('Relay BTC headers'), findsNothing);
      expect(find.text('Prove'), findsNothing);
    });

    testWidgets('Mine 1 BTC block and relay mines on the guest, then relays', (tester) async {
      final rpc = await withReservation();
      await _pump(tester);
      await select(tester);
      await tester.tap(find.text('Mine 1 BTC block and relay'));
      await tester.pumpAndSettle();
      expect((GetIt.I.get<OrchestratorRPC>() as GuestOrchestrator).mined, 1);
      expect(rpc.relayCalls, 1);
    });
  });
}
