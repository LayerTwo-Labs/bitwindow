import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:truthcoin/widgets/homepage_widget_catalog.dart';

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
    withVoting(rpc);
  });
  tearDown(() => GetIt.I.reset());

  Widget cards() {
    final catalog = TruthcoinWidgetCatalog.getCatalogMap();
    return SingleChildScrollView(
      child: Column(
        spacing: modernGap,
        children: [
          for (final id in ['market_summary', 'positions_summary', 'voting_status'])
            catalog[id]!.builder(catalog[id]!.sizes.first),
        ],
      ),
    );
  }

  testWidgets('the cards show the markets, the positions and the vote', (tester) async {
    await pumpModern(tester, cards());
    expect(find.byType(SailCard), findsNothing);
    expect(find.text('Who wins the 2028 election?'), findsOneWidget);
    expect(find.text('Active Markets'), findsOneWidget);
    expect(find.text('Participation'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);

    await tapModern(tester, find.text('View All Markets'));
    await tapModern(tester, find.text('Go to Voting'));
    await tapModern(tester, find.text('Who wins the 2028 election?'));
    expect(navigator.opened.map((route) => route.routeName), [
      MarketsTabRoute.name,
      VotingDashboardRoute.name,
      MarketsTabRoute.name,
    ]);
  });

  testWidgets('no market offers Create market, and a position failure shows', (tester) async {
    rpc
      ..marketListResponse = []
      ..shouldThrowOnMarketPositions = true;
    await pumpModern(tester, cards());
    expect(find.text('No markets yet'), findsOneWidget);
    expect(find.textContaining('Failed to load positions'), findsOneWidget);
    await modernShot('homepage_empty');
    await tapModern(tester, find.text('Create Market'));
    expect(navigator.opened, hasLength(1));
  });

  testWidgets('pictures', (tester) async => modernShots(tester, 'homepage', cards));
}
