import 'dart:async';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/pages/market_detail_page.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../modern_fakes.dart';
import '../modern_harness.dart';
import '../test_utils.dart';

void main() {
  late TestTruthcoinRPC rpc;

  setUpAll(loadSailFonts);
  setUp(() async => rpc = (await registerTruthcoinFakes()).rpc);
  tearDown(() => GetIt.I.reset());

  const page = MarketDetailPage(marketId: 'market_001');
  final count = find.byKey(const ValueKey('count_field'));
  final confirm = find.byKey(const ValueKey('confirm_panel'));
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;

  Future<void> leaveToast(WidgetTester tester) => tester.pump(const Duration(seconds: 10));

  testWidgets('a buy shows its terms, asks, and sends the cost limit', (tester) async {
    await pumpModern(tester, page);
    expect(enabled(tester, 'Buy Yes'), isFalse);

    await typeModern(tester, count, '100');
    expect(find.text('0.63 sats'), findsOneWidget);
    await modernShot('market');

    await tapModern(tester, button('Buy Yes'));
    expect(confirm, findsOneWidget);
    expect(find.text('Most You Pay'), findsOneWidget);
    await modernShot('market_confirm');
    await tapModern(tester, find.byKey(const ValueKey('modern_panel_back')));
    expect(confirm, findsNothing);
    expect(rpc.lastBuyMaxCost, isNull);

    await tapModern(tester, button('Buy Yes'));
    await tapModern(tester, button('Confirm Buy'));
    expect(rpc.lastBuyMaxCost, 65);
    expect(find.textContaining('Bought shares'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('another outcome during the confirm step stops the buy', (tester) async {
    await pumpModern(tester, page);
    await typeModern(tester, count, '100');
    await tapModern(tester, button('Buy Yes'));
    await tapModern(tester, find.byKey(const ValueKey('outcome_0')));
    await tapModern(tester, button('Confirm Buy'));

    expect(rpc.lastBuyMaxCost, isNull);
    expect(find.text('The trade changed. Check it again.'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('a buy above the balance and a failed preview block the button', (tester) async {
    rpc.marketBuyResponse = {...rpc.marketBuyResponse, 'cost_sats': 200000000};
    await pumpModern(tester, page);
    await tapModern(tester, find.byKey(const ValueKey('pill_+1,000')));
    expect(find.text('The total cost is above the wallet balance.'), findsOneWidget);
    expect(enabled(tester, 'Buy Yes'), isFalse);

    rpc.shouldThrowOnMarketBuy = true;
    await tapModern(tester, find.byKey(const ValueKey('pill_+100')));
    expect(find.textContaining('Preview failed'), findsOneWidget);
    expect(enabled(tester, 'Buy Yes'), isFalse);
  });

  testWidgets('a position opens its sell, and Max fills in the shares', (tester) async {
    rpc.marketSellResponse = {
      'proceeds_sats': 2600,
      'trading_fee_sats': 13,
      'net_proceeds_sats': 2587,
      'new_price': 0.58,
      'txid': 'sell_txid',
    };
    await pumpModern(tester, page);
    await tapModern(tester, find.byKey(const ValueKey('position_${firstAddress}_1')));
    expect(find.text('You hold 4,200 shares'), findsOneWidget);

    await typeModern(tester, count, '5000');
    expect(find.text('You hold fewer shares than the sell asks for.'), findsOneWidget);
    expect(enabled(tester, 'Sell Yes'), isFalse);

    await tapModern(tester, find.byKey(const ValueKey('count_max')));
    await modernShot('market_sell');
    await tapModern(tester, button('Sell Yes'));
    expect(find.text('Least You Receive'), findsOneWidget);
    await tapModern(tester, button('Confirm Sell'));
    expect(rpc.lastSellMinProceeds, 2587 - 51);
    await leaveToast(tester);
  });

  testWidgets('a phone shows a position on one title line with its full subtitle', (tester) async {
    await pumpModern(tester, page, size: phoneSize, phone: true);
    final row = find.byKey(const ValueKey('position_${firstAddress}_1'));
    await tester.ensureVisible(row);
    expect(textLinesModern(tester, find.descendant(of: row, matching: find.text('4,200 Yes shares'))), (1, false));
    expect(
      textLinesModern(tester, find.descendant(of: row, matching: find.textContaining('Average price'))).$2,
      isFalse,
    );
  });

  testWidgets('the creator adds liquidity', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, find.byKey(const ValueKey('market_liquidity')));
    expect(enabled(tester, 'Add Liquidity'), isFalse);
    await typeModern(tester, count, '50000');
    await modernShot('market_liquidity');
    await tapModern(tester, button('Add Liquidity'));

    expect(rpc.lastAmplifyMarketId, 'market_001');
    expect(rpc.lastAmplifyAmountSats, 50000);
    expect(find.byKey(const ValueKey('liquidity_panel')), findsNothing);
    await leaveToast(tester);
  });

  testWidgets('the liquidity panel stays open while the add runs', (tester) async {
    final gate = rpc.amplifyGate = Completer<void>();
    await pumpModern(tester, page);
    await tapModern(tester, find.byKey(const ValueKey('market_liquidity')));
    await typeModern(tester, count, '50000');
    await tapModern(tester, button('Add Liquidity'));
    await tester.tap(find.byKey(const ValueKey('modern_panel_close')), warnIfMissed: false);
    await settleModern(tester);
    expect(find.byKey(const ValueKey('liquidity_panel')), findsOneWidget);

    gate.complete();
    await settleModern(tester);
    expect(find.byKey(const ValueKey('liquidity_panel')), findsNothing);
    await leaveToast(tester);
  });

  testWidgets('three outcomes stand in a menu, and the one of the link is selected', (tester) async {
    await pumpModern(tester, const MarketDetailPage(marketId: 'market_002', initialOutcomeIndex: 1));
    expect(button('Buy Party B'), findsOneWidget);
    await tapModern(tester, find.byKey(const ValueKey('outcome_2')));
    expect(button('Buy Party C'), findsOneWidget);
    expect(find.text('Party C 24%'), findsOneWidget);
    await modernShot('market_outcomes');
  });

  testWidgets('the answers of two questions narrow the outcomes', (tester) async {
    rpc.marketGetById['market_001'] =
        jsonDecode(File('test/fixtures/market_two_dimensions.json').readAsStringSync()) as Map<String, dynamic>;
    await pumpModern(tester, page);
    expect(find.text('4 of 4 outcomes match'), findsOneWidget);
    expect(find.text('Not picked'), findsNWidgets(2));

    await tapModern(tester, find.text('Any Answer').first);
    await tapModern(tester, find.text('Yes').last);
    expect(find.text('2 of 4 outcomes match'), findsOneWidget);
    expect(find.text('2 outcomes hidden by your picks.'), findsOneWidget);
    await modernShot('market_questions');

    await tapModern(tester, find.text('Clear'));
    expect(find.text('4 of 4 outcomes match'), findsOneWidget);
  });

  testWidgets('a resolved market takes no trade', (tester) async {
    await pumpModern(tester, const MarketDetailPage(marketId: 'market_005'));
    expect(find.text('Trading Closed'), findsOneWidget);
    expect(find.text('The market state is Resolved.'), findsOneWidget);
  });

  testWidgets('errors show, and Try again reads the market', (tester) async {
    rpc
      ..shouldThrowOnMarketGet = true
      ..shouldThrowOnMarketPositions = true
      ..marketPriceHistoryAnswer = () async => throw Exception('history is down');
    await pumpModern(tester, page);
    expect(find.textContaining('Test error'), findsWidgets);

    rpc.shouldThrowOnMarketGet = false;
    await tapModern(tester, find.text('Try Again'));
    expect(find.textContaining('Failed to load the positions'), findsOneWidget);
    expect(find.textContaining('history is down'), findsOneWidget);
  });

  testWidgets('pictures', (tester) async {
    await modernShots(
      tester,
      'market_page',
      () => page,
      open: () async {
        if (count.evaluate().isEmpty) {
          await tapModern(tester, find.byKey(const ValueKey('outcome_1')));
        }
        await typeModern(tester, count, '100');
      },
    );
  });
}
