import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:truthcoin/models/simulation.dart';
import 'package:truthcoin/pages/voting_simulator_page.dart';
import 'package:truthcoin/providers/simulator_provider.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../providers/simulator_provider_test.dart' show answer;
import '../test_utils.dart';

void main() {
  late TestTruthcoinRPC rpc;
  late SimulatorProvider sim;

  setUp(() async {
    rpc = await setupMarketVotingTests();
    rpc.voteSimulateResponse = answer;
    sim = SimulatorProvider(debounce: Duration.zero);
    GetIt.I.registerSingleton<SimulatorProvider>(sim);
  });

  tearDown(() async {
    await resetGetIt();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpSailPage(const VotingSimulatorPage());
    await tester.binding.setSurfaceSize(const Size(1600, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the outcomes and reputation that the node answers', (tester) async {
    await open(tester);

    expect(rpc.voteSimulateCalls, hasLength(1));
    expect(find.text('Outcomes'), findsOneWidget);
    expect(find.text('80.0%'), findsOneWidget);
    expect(find.text('+0.10%'), findsOneWidget);
    expect(find.text('-0.10%'), findsOneWidget);
  });

  testWidgets('a tap on an answer changes the vote and asks again', (tester) async {
    await open(tester);
    expect(sim.scenario.votes[0][0], 1);

    await tester.tap(find.text('No').first);
    await tester.pumpAndSettle();

    expect(sim.scenario.votes[0][0], 0);
    expect(rpc.voteSimulateCalls, hasLength(2));
    expect(((rpc.voteSimulateCalls.last['votes'] as List)[0] as List)[0], 0);

    // A second tap on the picked answer takes the vote away.
    await tester.tap(find.text('No').first);
    await tester.pumpAndSettle();
    expect(sim.scenario.votes[0][0], isNull);
  });

  testWidgets('Add voter adds a row without votes', (tester) async {
    await open(tester);
    final voters = sim.scenario.voters.length;

    await tester.tap(find.text('Add voter'));
    await tester.pumpAndSettle();

    expect(sim.scenario.voters.length, voters + 1);
    expect(sim.scenario.votes.last.every((vote) => vote == null), isTrue);
    expect(sim.scenario.units.reduce((a, b) => a + b), votecoinTotal);
  });

  testWidgets('Next period draws the reputation of each round', (tester) async {
    await open(tester);
    expect(find.text('Reputation by round'), findsNothing);

    await tester.tap(find.text('Next period'));
    await tester.pumpAndSettle();

    expect(find.text('Reputation by round'), findsOneWidget);
    expect(sim.rounds, hasLength(2));
  });

  testWidgets('a node without vote_simulate shows one card', (tester) async {
    rpc.voteSimulateError = 'Method not found';
    await open(tester);

    expect(find.text('This node cannot simulate votes'), findsOneWidget);
    expect(find.text('Scenario'), findsNothing);
  });
}
