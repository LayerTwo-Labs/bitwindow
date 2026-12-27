import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:truthcoin/models/market.dart';
import 'package:truthcoin/pages/market_explorer_page.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:truthcoin/widgets/modern/modern_markets.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../modern_fakes.dart';
import '../modern_harness.dart';
import '../test_utils.dart';

void main() {
  late TestTruthcoinRPC rpc;
  late FakeNavigator navigator;

  setUpAll(loadSailFonts);

  setUp(() async {
    final fakes = await registerTruthcoinFakes();
    rpc = fakes.rpc;
    navigator = fakes.navigator;
    rpc
      ..slotStatusResponse = {'is_period_testing': false, 'blocks_per_period': 100, 'current_period': 41}
      ..votePeriodById = {
        41: {
          'period_id': 41,
          'status': 'Active',
          'decisions': [
            for (var i = 0; i < 4; i++)
              {'decision_id_hex': 'd$i', 'header': 'Question $i', 'is_standard': true, 'decision_type': 'Binary'},
          ],
        },
      }
      ..channelListMineResponse = {
        'channels': [
          {
            'channel_id': 'c1',
            'party': firstAddress,
            'channel': {
              'market_id': 'market_001',
              'parties': [firstAddress, 'them'],
            },
            'record': <String, dynamic>{},
          },
        ],
        'pending_opens': [],
      };
  });

  tearDown(() => GetIt.I.reset());

  Finder market(int i) => find.byKey(ValueKey('market_market_00$i'));
  PageRouteInfo opened() => navigator.opened.last;

  testWidgets('the rows show the lead price, and a tap opens the market', (tester) async {
    await pumpModern(tester, const MarketExplorerPage());

    expect(find.descendant(of: market(1), matching: find.text('62%')), findsOneWidget);
    expect(find.descendant(of: market(2), matching: find.text('Party A')), findsOneWidget);
    expect(find.descendant(of: market(4), matching: find.text('expected')), findsOneWidget);
    expect(find.descendant(of: market(4), matching: find.text('4')), findsOneWidget);
    expect(find.text('Closed Markets'), findsOneWidget);
    expect(find.descendant(of: market(5), matching: find.textContaining('Resolved')), findsOneWidget);

    await tapModern(tester, market(1));
    final route = (opened().initialChildren ?? opened().flattened).last;
    expect(route.args, isA<MarketDetailRouteArgs>().having((args) => args.marketId, 'market', 'market_001'));
  });

  testWidgets('the other actions tell what waits, and open their page', (tester) async {
    await pumpModern(tester, const MarketExplorerPage());

    expect(find.text('2 open positions'), findsOneWidget);
    expect(find.text('4 decisions wait for your answer'), findsOneWidget);
    expect(find.text('1 open'), findsOneWidget);

    for (final (key, route) in [
      ('portfolio', PortfolioRoute.name),
      ('voting', VotingDashboardRoute.name),
      ('channels', ChannelsRoute.name),
    ]) {
      await tapModern(tester, find.byKey(ValueKey('markets_$key')));
      expect(opened().routeName, route);
    }
    await tapModern(tester, find.byKey(const ValueKey('markets_create')));
    expect(opened().flattened.last.routeName, MarketCreationRoute.name);
  });

  testWidgets('a failed read of the wallet shows in the rows', (tester) async {
    rpc
      ..shouldThrowOnChannel = true
      ..shouldThrowOnMarketPositions = true;
    await pumpModern(tester, const MarketExplorerPage());

    expect(find.textContaining('Failed to load the channels'), findsOneWidget);
    expect(find.textContaining('Failed to load the positions'), findsOneWidget);
  });

  testWidgets('the menu filters by state and topic, and sorts', (tester) async {
    await pumpModern(tester, const MarketExplorerPage());
    final provider = GetIt.I.get<MarketProvider>();

    await tapModern(tester, find.byKey(const ValueKey('tool_filter')));
    await tapModern(tester, find.text('Resolved 1'));
    expect(market(1), findsNothing);
    expect(market(5), findsOneWidget);
    expect(find.text('Open Markets'), findsNothing);
    await tapModern(tester, find.byKey(const ValueKey('filter_Resolved')));
    expect(provider.stateFilter, isNull);

    await tapModern(tester, find.byKey(const ValueKey('tool_filter')));
    await tapModern(tester, find.text('bitcoin'));
    expect(provider.tagFilter, 'bitcoin');
    await tapModern(tester, find.byKey(const ValueKey('filter_bitcoin')));

    await tapModern(tester, find.byKey(const ValueKey('tool_filter')));
    await tapModern(tester, find.text('A to Z'));
    expect(provider.sortBy, MarketSort.title);
  });

  testWidgets('a search with no match offers to clear the filters', (tester) async {
    await pumpModern(tester, const MarketExplorerPage());
    await tapModern(tester, find.byKey(const ValueKey('tool_search')));
    await typeModern(tester, find.byType(EditableText), 'no such market');
    expect(find.text('No market matches the filter'), findsOneWidget);

    await tapModern(tester, find.text('Clear Filters'));
    expect(market(1), findsOneWidget);
  });

  testWidgets('a closed page stops its watch on the search field', (tester) async {
    final model = MarketExplorerViewModel();
    addTearDown(model.dispose);
    await pumpModern(tester, MarketsView(model: model));
    await tester.pumpWidget(const SizedBox());
    model.searchController.text = 'btc';
    expect(GetIt.I.get<MarketProvider>().searchQuery, '');
  });

  testWidgets('no market offers to create one, and an error offers to try again', (tester) async {
    rpc.marketListResponse = [];
    await pumpModern(tester, const MarketExplorerPage());
    await tapModern(tester, find.text('Create the First Market'));
    expect(opened().flattened.last.routeName, MarketCreationRoute.name);

    rpc.shouldThrowOnMarketList = true;
    await tapModern(tester, find.byKey(const ValueKey('tool_filter')));
    await tapModern(tester, find.text('Refresh'));
    expect(find.textContaining('Test error'), findsWidgets);

    rpc
      ..shouldThrowOnMarketList = false
      ..marketListResponse = marketSummaries;
    await tapModern(tester, find.text('Try Again'));
    expect(market(1), findsOneWidget);
    expect(GetIt.I.get<MarketProvider>().markets.where((m) => m.marketState == MarketState.trading), hasLength(4));
  });

  testWidgets('pictures', (tester) async {
    await modernShots(tester, 'markets', () => const MarketExplorerPage());
  });
}
