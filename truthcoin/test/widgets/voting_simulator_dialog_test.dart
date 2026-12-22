import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/simulation.dart';
import 'package:truthcoin/widgets/option_label_fields.dart';
import 'package:truthcoin/widgets/voting_simulator_dialog.dart';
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
    await tester.pumpSailPage(const VotingSimulatorDialog());
    await tester.binding.setSurfaceSize(const Size(1600, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the outcomes and reputation that the node answers', (tester) async {
    await open(tester);

    expect(rpc.voteSimulateCalls, hasLength(1));
    expect(find.text('Outcome'), findsOneWidget);
    expect(find.text('Certainty 80.0%'), findsOneWidget);
    expect(find.text('+0.10%'), findsOneWidget);
    expect(find.text('-0.10%'), findsOneWidget);
  });

  testWidgets('a click on a cell steps the vote and asks again', (tester) async {
    await open(tester);
    expect(sim.scenario.votes[0][0], 1);

    Future<void> click() async {
      await tester.tap(find.byKey(const ValueKey('vote-0-0')));
      await tester.pumpAndSettle();
    }

    await click();
    expect(sim.scenario.votes[0][0], 0);
    expect(rpc.voteSimulateCalls, hasLength(2));
    expect(((rpc.voteSimulateCalls.last['votes'] as List)[0] as List)[0], 0);

    await click();
    expect(sim.scenario.votes[0][0], 0.5);
    await click();
    expect(sim.scenario.votes[0][0], isNull);
  });

  testWidgets('a categorical decision keeps a comma in an option', (tester) async {
    await open(tester);
    await tester.tap(find.text('Add decision'));
    // The button spins while the dialog is open, so the page never settles.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Categorical'));
    await tester.pump();

    final inputs = find.descendant(of: find.byType(OptionLabelFields), matching: find.byType(EditableText));
    await tester.enterText(inputs.at(0), 'Paris, Texas');
    await tester.enterText(inputs.at(1), 'Amadeus');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(sim.scenario.decisions.last.options, ['Paris, Texas', 'Amadeus']);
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
    expect(find.text('Reputation at the start of each period'), findsNothing);

    await tester.tap(find.text('Submit period 1'));
    await tester.pumpAndSettle();

    expect(find.text('Reputation at the start of each period'), findsOneWidget);
    expect(sim.rounds, hasLength(2));
    expect(find.text('Submit period 2'), findsOneWidget);

    await tester.tap(find.text('Fill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Same as last period'));
    await tester.pumpAndSettle();
    expect(sim.scenario.votes, sim.lastVotes);

    // Kept reputation shows as a percentage, not in units.
    expect(find.text('${sim.scenario.units.first}'), findsNothing);

    await tester.tap(find.text('Back to period 1'));
    await tester.pumpAndSettle();
    expect(find.text('Submit period 1'), findsOneWidget);
    expect(find.text('Back to period 1'), findsNothing);
    expect(sim.rounds, isEmpty);
  });

  testWidgets('Fill casts a plain pattern and Clear votes blocks Submit', (tester) async {
    await open(tester);

    Future<void> fill(String pattern) async {
      await tester.tap(find.text('Fill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(pattern));
      await tester.pumpAndSettle();
    }

    await fill('Last voter disagrees');
    expect(sim.scenario.votes.first, isNot(sim.scenario.votes.last));
    expect(sim.scenario.votes[0], sim.scenario.votes[1]);

    await fill('Clear votes');
    expect(sim.hasVotes, isFalse);
    final before = sim.rounds.length;
    await tester.tap(find.text('Submit period 1'));
    await tester.pumpAndSettle();
    expect(sim.rounds.length, before);
  });

  testWidgets('says why a decision is unresolved', (tester) async {
    rpc.voteSimulateResponse = (scenario) {
      final reply = answer(scenario);
      final decisions = (reply['decisions'] as List).cast<Map<String, dynamic>>();
      decisions[0] = {...decisions[0], 'outcome': 0.5, 'had_votes': true, 'weighted_mean': 0.54};
      return {...reply, 'decisions': decisions, 'catch_tolerance': 0.2};
    };
    await open(tester);

    expect(find.text('54.0%'), findsOneWidget);
    expect(find.textContaining('40% to 60% of reputation votes Yes'), findsOneWidget);
  });

  testWidgets('Presets fits a preset to the voters present', (tester) async {
    await open(tester);
    await tester.tap(find.text('Add voter'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Presets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('51% liars'));
    await tester.pumpAndSettle();

    expect(sim.scenario.voters.length, 5);
    expect(sim.scenario.votes.where((row) => row.first == 0).length, 2);
  });

  testWidgets('Set reveal blocks shows the column and edits a height', (tester) async {
    await open(tester);
    expect(find.text('Reveal block'), findsNothing);

    await tester.tap(find.byType(SailRowMenuButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set reveal blocks'));
    await tester.pumpAndSettle();

    expect(find.text('Reveal block'), findsOneWidget);
    await tester.enterText(find.widgetWithText(SailTextField, '1').first, '7');
    await tester.pumpAndSettle();
    expect(sim.scenario.voters.first.revealHeight, 7);
    expect(find.text('Reveal block'), findsOneWidget);
  });

  testWidgets('a node without vote_simulate shows one card', (tester) async {
    rpc.voteSimulateError = 'Method not found';
    await open(tester);

    expect(find.textContaining('This node cannot simulate votes'), findsOneWidget);
    expect(find.text('Outcome'), findsNothing);
  });
}
