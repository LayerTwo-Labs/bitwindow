import 'package:auto_route/auto_route.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/pages/tabs/portfolio_page.dart';
import 'package:truthcoin/routing/router.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../modern_fakes.dart';
import '../modern_harness.dart';
import '../test_utils.dart';

void main() {
  late TestTruthcoinRPC rpc;
  late FakeNavigator navigator;

  setUpAll(loadSailFonts);
  setUp(() async => (rpc: rpc, navigator: navigator) = await registerTruthcoinFakes());
  tearDown(() => GetIt.I.reset());

  const page = PortfolioPage();
  final row = find.byKey(const ValueKey('position_$firstAddress-market_001-1'));
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;
  PageRouteInfo opened() => (navigator.opened.single.initialChildren ?? []).single;

  testWidgets('a position opens its panel, and Sell sells its shares', (tester) async {
    rpc.marketSellResponse = {
      'proceeds_sats': 2600,
      'trading_fee_sats': 13,
      'net_proceeds_sats': 2587,
      'new_price': 0.58,
      'txid': 'sell_txid',
    };
    await pumpModern(tester, page);
    expect(find.text('Yes · 4,200 shares'), findsOneWidget);
    await tapModern(tester, row);
    expect(find.text('4,200 shares of Yes'), findsOneWidget);
    expect(find.text('0.62 sats'), findsOneWidget);
    await modernShot('portfolio');

    await tapModern(tester, button('Sell'));
    expect(find.text('You hold 4,200 shares'), findsOneWidget);
    await tapModern(tester, find.byKey(const ValueKey('count_max')));
    await modernShot('portfolio_sell');
    await tapModern(tester, button('Sell Yes'));
    await tapModern(tester, button('Confirm Sell'));
    expect(rpc.lastSellMinProceeds, 2587 - 51);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Show market and an own market open the market', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, row);
    await tapModern(tester, button('Show Market'));
    expect((opened().args as MarketDetailRouteArgs).initialOutcomeIndex, 1);

    navigator.opened.clear();
    await tapModern(tester, find.byKey(const ValueKey('own_market_002')));
    expect((opened().args as MarketDetailRouteArgs).marketId, 'market_002');
  });

  testWidgets('Show market on a phone closes the sheet of the position', (tester) async {
    await pumpModern(tester, page, size: phoneSize, phone: true);
    await tapModern(tester, row);
    expect(find.byKey(const ValueKey('position_panel')), findsOneWidget);
    await tapModern(tester, button('Show Market'));
    expect(find.byKey(const ValueKey('position_panel')), findsNothing);
    expect((opened().args as MarketDetailRouteArgs).initialOutcomeIndex, 1);
  });

  testWidgets('a sell that cannot read the positions shows the error', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, row);
    rpc
      ..shouldThrowOnMarketPositions = true
      ..errorMessage = 'positions are down';
    await tapModern(tester, button('Sell'));
    expect(find.textContaining('positions are down'), findsOneWidget);
    expect(find.text('You hold fewer shares than the sell asks for.'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a wallet with no share leads to the markets', (tester) async {
    rpc
      ..marketPositionsByAddress = {
        for (final address in [firstAddress, secondAddress]) address: holdings(address, []),
      }
      ..marketGetById = {};
    await pumpModern(tester, page);
    expect(find.text('You hold no share yet'), findsOneWidget);
    await modernShot('portfolio_empty');
    await tapModern(tester, find.text('Open the Markets'));
    expect(opened().routeName, MarketExplorerRoute.name);
  });

  testWidgets('a failed read shows its error, and Try again reads', (tester) async {
    rpc.shouldThrowOnMarketPositions = true;
    await pumpModern(tester, page);
    expect(find.textContaining('Failed to load the positions'), findsOneWidget);
    rpc.shouldThrowOnMarketPositions = false;
    await tapModern(tester, find.text('Try Again'));
    expect(row, findsOneWidget);
  });

  testWidgets('a private key is checked, imported, and shows its address', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, find.byKey(const ValueKey('portfolio_import')));
    expect(find.text('Your Seed Phrase Does Not Back Up This Key'), findsOneWidget);
    final field = find.descendant(
      of: find.byKey(const ValueKey('import_key_panel')),
      matching: find.byType(EditableText),
    );
    await typeModern(tester, field, 'abcd');
    expect(find.text('A key is 64 characters long. This one is 4.'), findsOneWidget);
    expect(enabled(tester, 'Import Key'), isFalse);
    await modernShot('portfolio_import');

    await typeModern(tester, field, 'ab' * 32);
    await tapModern(tester, button('Import Key'));
    expect(find.text('Key Imported'), findsOneWidget);
    expect(find.text(shortId(rpc.importedAddress)), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    await modernShot('portfolio_imported');
    await tapModern(tester, button('Done'));
    expect(find.text('Key Imported'), findsNothing);
  });

  testWidgets('a phone shows the full text of each market row', (tester) async {
    await pumpModern(tester, page, size: phoneSize, phone: true);
    for (final id in ['position_$firstAddress-market_001-1', 'own_market_001', 'own_market_002']) {
      final row = find.byKey(ValueKey(id));
      await tester.ensureVisible(row);
      for (final text in find.descendant(of: row, matching: find.byType(RichText)).evaluate()) {
        expect(tester.renderObject<RenderParagraph>(find.byWidget(text.widget)).didExceedMaxLines, isFalse);
      }
    }
  });

  testWidgets('a phone gives a market title the full row, and keeps the liquidity on one line', (tester) async {
    await pumpModern(tester, page, size: phoneSize, phone: true);
    for (final id in ['position_$firstAddress-market_001-1', 'own_market_001']) {
      final row = find.byKey(ValueKey(id));
      await tester.ensureVisible(row);
      final title = find.descendant(of: row, matching: find.text('Will the coin close above 200,000 in 2027?'));
      expect(textLinesModern(tester, title).$1, lessThanOrEqualTo(2));
    }
    final subtitle = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.byKey(const ValueKey('own_market_001')), matching: find.textContaining('Liquidity')),
    );
    final text = subtitle.text.toPlainText();
    final start = text.indexOf('Liquidity ') + 'Liquidity '.length;
    final boxes = subtitle.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: text.length));
    expect({for (final box in boxes) box.top}, hasLength(1));
  });

  testWidgets('pictures', (tester) async {
    await modernShots(tester, 'portfolio_page', () => page, open: () => tapModern(tester, row));
  });
}
