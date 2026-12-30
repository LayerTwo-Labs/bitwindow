import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/pages/voting_dashboard_page.dart';
import 'package:truthcoin/providers/simulator_provider.dart';
import 'package:truthcoin/providers/voting_provider.dart';
import 'package:truthcoin/widgets/voting_simulator_dialog.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../modern_fakes.dart';
import '../modern_harness.dart';
import '../providers/simulator_provider_test.dart' show answer;
import '../test_utils.dart';

void main() {
  late TestTruthcoinRPC rpc;

  setUpAll(loadSailFonts);
  setUp(() async {
    rpc = (await registerTruthcoinFakes()).rpc;
    withVoting(rpc);
    rpc.voteSimulateResponse = answer;
    GetIt.I.get<VotingProvider>().autoReveal = true;
  });
  tearDown(() => GetIt.I.reset());

  const page = VotingDashboardPage();
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;
  Future<void> leaveToast(WidgetTester tester) => tester.pump(const Duration(seconds: 10));

  testWidgets('the answers of a period go out as one ballot after a check', (tester) async {
    await pumpModern(tester, page);
    expect(find.text('0 of 4 answered'), findsOneWidget);
    expect(enabled(tester, 'Submit Ballot'), isFalse);

    await tapModern(tester, key('decision_d1'));
    await tapModern(tester, key('answer_Yes'));
    await modernShot('voting_answer');
    await tapModern(tester, button('Next Decision'));
    await typeModern(tester, find.descendant(of: key('answer_number'), matching: find.byType(EditableText)), '142000');
    await modernShot('voting_number');
    await tapModern(tester, key('modern_panel_back'));
    expect(find.text('Your answer: Yes'), findsOneWidget);
    expect(find.text('Your answer: 142000'), findsOneWidget);
    expect(find.text('Waits for your answer'), findsNWidgets(2));
    expect(find.text('A ballot answers every decision of the period. 2 to go.'), findsOneWidget);
    await modernShot('voting');

    await tapModern(tester, button('Rest Inconclusive'));
    expect(find.text('Your answer: Inconclusive'), findsNWidgets(2));
    await tapModern(tester, button('Submit Ballot'));
    await modernShot('voting_confirm');
    expect(find.text('Check your answers before you send the ballot to the chain.'), findsOneWidget);
    expect(rpc.lastVotes, isNull);
    await tapModern(tester, button('Confirm Submit'));

    expect(rpc.lastVotes, [
      {'decision_id': 'd1', 'vote_value': 1.0},
      {'decision_id': 'd2', 'vote_value': 142000.0},
      {'decision_id': 'd3', 'vote_value': null},
      {'decision_id': 'd4', 'vote_value': null},
    ]);
    expect(rpc.lastVoteSubmitVoter, firstAddress);
    expect(find.text('Ballot sealed'), findsWidgets);
    expect(button('Submit Ballot'), findsNothing);
    await modernShot('voting_sealed');
    await leaveToast(tester);
  });

  testWidgets('a decision opens again after Next decision and Back', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, key('decision_d1'));
    await tapModern(tester, button('Next Decision'));
    await tapModern(tester, key('modern_panel_back'));
    expect(key('answer_panel'), findsNothing);
    await tapModern(tester, key('decision_d1'));
    expect(key('answer_panel'), findsOneWidget);
    expect(key('answer_Yes'), findsOneWidget);
  });

  testWidgets('a decision that a new scenario removes leaves its panel without actions', (tester) async {
    final sim = GetIt.I.get<SimulatorProvider>();
    await pumpModern(tester, page);
    await tapModern(tester, key('voting_simulator'));
    await tapModern(tester, key('sim_add_decision'));
    await tapModern(tester, key('pill_Scaled'));
    await tapModern(tester, button('Save'));
    final last = sim.scenario.decisions.length - 1;
    await tapModern(tester, key('sim_decision_$last'));
    expect(key('sim_decision_panel'), findsOneWidget);
    sim.startOver();
    await settleModern(tester);
    expect(find.text('This decision is no longer in the period.'), findsOneWidget);
    expect(button('Remove Decision'), findsNothing);
  });

  testWidgets('a second tap takes an answer away', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, key('decision_d3'));
    await tapModern(tester, key('answer_Team B'));
    expect(find.text('Your answer: Team B'), findsOneWidget);
    await tapModern(tester, key('answer_Team B'));
    expect(find.text('Your answer: Team B'), findsNothing);
  });

  testWidgets('another voter address answers from the menu', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, key('ballot_voter'));
    await tapModern(tester, find.textContaining('· 300'));
    expect(rpc.voteVoterCalls.last, secondAddress);
  });

  testWidgets('an address with no Votecoin gets a warning', (tester) async {
    rpc
      ..voterAddressesResponse = []
      ..voteVoterResponse = {'address': 'tb1qvoter', 'votecoin_balance': 0};
    await pumpModern(tester, page);
    expect(find.text('This address holds no Votecoin, so its ballot has no weight.'), findsOneWidget);
    await tapModern(tester, key('voting_send'));
    expect(find.text('This wallet holds no Votecoin.'), findsOneWidget);
  });

  testWidgets('a sealed ballot of the closed period waits for its reveal', (tester) async {
    rpc.votePeriodById[40] = votingPeriod(40, 'Closed', [openDecisions.first]);
    rpc.voteListResponse = [];
    GetIt.I.get<VotingProvider>().sealedBallots.add((40, firstAddress));
    await pumpModern(tester, page);
    await tapModern(tester, key('voting_reveal'));
    expect(find.textContaining('Your ballot is revealed for you shortly'), findsOneWidget);
    expect(find.text('The reveal window is short. An unrevealed ballot is lost.'), findsOneWidget);
    await modernShot('voting_reveal');

    await tapModern(tester, button('Reveal Ballot'));
    expect(rpc.lastRevealVoter, firstAddress);
    expect(find.text('Your answers for period 40 now count.'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('a failed reveal shows its reason', (tester) async {
    rpc.votePeriodById[40] = votingPeriod(40, 'Closed', [openDecisions.first]);
    rpc
      ..voteListResponse = []
      ..revealError = 'node is down';
    GetIt.I.get<VotingProvider>().sealedBallots.add((40, firstAddress));
    await pumpModern(tester, page);
    await tapModern(tester, key('voting_reveal'));
    await tapModern(tester, button('Reveal Ballot'));
    expect(find.textContaining('The reveal failed'), findsOneWidget);
  });

  testWidgets('a past period shows each vote beside its consensus', (tester) async {
    await pumpModern(tester, page);
    expect(find.text('You claimed no decision yet'), findsOneWidget);
    await tapModern(tester, key('past_40'));
    expect(find.text('2 answers · 1 agrees with the consensus'), findsOneWidget);
    expect(find.text('Did it rain in Paris?'), findsOneWidget);
    await modernShot('voting_past');
  });

  testWidgets('a period with nothing to answer names the next decisions', (tester) async {
    rpc.votePeriodById[41] = votingPeriod(41, 'Active', []);
    rpc.votePeriodById[42] = votingPeriod(42, 'Pending', openDecisions);
    await pumpModern(tester, page);
    expect(find.textContaining('Voting on the 4 decisions of period 42'), findsOneWidget);
    expect(find.text('yes or no'), findsNWidgets(2));
    await modernShot('voting_empty');
  });

  testWidgets('a send of Votecoin asks first, and a send above the balance is blocked', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, key('voting_send'));
    await typeModern(tester, key('count_field'), '5000');
    expect(find.text('5,000'), findsOneWidget);
    expect(find.text('The address holds 1,200 Votecoin.'), findsOneWidget);
    await tapModern(tester, key('count_max'));
    expect(find.text('1,200'), findsWidgets);
    expect(find.text('1200'), findsNothing);
    final to = find.descendant(of: key('votecoin_to'), matching: find.byType(EditableText));
    await typeModern(tester, to, 'tb1qfriend');
    await modernShot('voting_send');
    await tapModern(tester, button('Send Votecoin'));
    expect(find.text('Vote Weight You Keep'), findsOneWidget);
    await tapModern(tester, button('Confirm Send'));
    expect((rpc.lastVotecoinDest, rpc.lastVotecoinAmount), ('tb1qfriend', 1200));
    expect(rpc.lastVotecoinSender, firstAddress);
    expect(key('send_votecoin_panel'), findsNothing);
    await leaveToast(tester);
  });

  testWidgets('a narrow window fits the simulator table', (tester) async {
    await pumpModern(tester, page, size: const Size(760, 900));
    await tapModern(tester, key('voting_simulator'));
    final table = tester.getRect(
      find.ancestor(of: find.text('Certainty 80.0%'), matching: find.byType(SingleChildScrollView)).first,
    );
    expect(tester.getRect(find.text('Certainty 80.0%')).right, lessThanOrEqualTo(table.right));
    expect(tester.getRect(find.text('Reputation')).right, lessThanOrEqualTo(table.right));
  });

  testWidgets('the simulator edits voters, decisions and votes', (tester) async {
    final sim = GetIt.I.get<SimulatorProvider>();
    await pumpModern(tester, page);
    await tapModern(tester, key('voting_simulator'));
    expect(find.text('Certainty 80.0%'), findsOneWidget);

    final before = sim.scenario.votes[0][0];
    await tapModern(tester, key('vote-0-0'));
    expect(sim.scenario.votes[0][0], isNot(before));

    await tapModern(tester, key('sim_voter_1'));
    await typeModern(tester, find.descendant(of: key('sim_name'), matching: find.byType(EditableText)), 'Zoe');
    await typeModern(tester, find.descendant(of: key('sim_reveal'), matching: find.byType(EditableText)), '7');
    expect((sim.scenario.voters[1].name, sim.scenario.voters[1].revealHeight), ('Zoe', 7));
    await modernShot('simulator_voter');

    final decisions = sim.scenario.decisions.length;
    await tapModern(tester, key('sim_add_decision'));
    await tapModern(tester, key('pill_Categorical'));
    await tapModern(tester, button('Save'));
    expect(find.text('A categorical decision needs at least 2 options'), findsOneWidget);
    await modernShot('simulator_decision');
    await tapModern(tester, key('pill_Scaled'));
    await tapModern(tester, button('Save'));
    expect(sim.scenario.decisions.length, decisions + 1);

    await tapModern(tester, button('Submit Period 1'));
    expect(sim.rounds, hasLength(2));
    await tapModern(tester, find.text('Presets'));
    await modernShot('simulator_presets');
  });

  for (final dark in [false, true]) {
    testWidgets('each voter in the reputation chart has its own color (dark: $dark)', (tester) async {
      await pumpModern(tester, page, dark: dark);
      await tapModern(tester, key('voting_simulator'));
      await tapModern(tester, button('Submit Period 1'));
      final legend = find.descendant(of: find.byType(SimRounds), matching: find.byType(RichText));
      final colors = [for (final text in legend.evaluate()) (text.widget as RichText).text.style?.color];
      final voters = GetIt.I.get<SimulatorProvider>().scenario.voters.length;
      expect(colors, hasLength(voters));
      expect(colors.toSet(), hasLength(voters));
    });
  }

  testWidgets('the simulator loads a period of the chain', (tester) async {
    rpc.voteVotersResponse = rpc.voterAddressesResponse;
    await pumpModern(tester, page);
    await tapModern(tester, key('voting_simulator'));
    await tapModern(tester, key('sim_menu'));
    await tapModern(tester, find.text('Load Period'));
    await tapModern(tester, key('sim_period_40'));
    expect(GetIt.I.get<SimulatorProvider>().scenario.decisions, hasLength(2));
  });

  testWidgets('a node with no simulation says so', (tester) async {
    rpc.voteSimulateError = 'Method not found';
    await pumpModern(tester, page);
    await tapModern(tester, key('voting_simulator'));
    expect(find.textContaining('This node cannot simulate votes'), findsOneWidget);
    await tapModern(
      tester,
      find.byWidgetPredicate((widget) => widget is ModernRoundButton && widget.tooltip == 'Back'),
    );
    expect(find.text('Past Decisions'), findsOneWidget);
  });

  testWidgets('an error of the node shows on the page', (tester) async {
    rpc.shouldThrowOnVotePeriod = true;
    await pumpModern(tester, page);
    expect(find.textContaining('Failed to load'), findsWidgets);
  });

  testWidgets('a phone shows the Auto Reveal subtitle in full', (tester) async {
    await pumpModern(tester, page, size: phoneSize, phone: true);
    await tapModern(tester, key('voting_ballot'));
    final subtitle = find.text('Reveals the ballot when the period closes');
    await tester.ensureVisible(subtitle);
    expect(textLinesModern(tester, subtitle).$2, isFalse);
  });

  testWidgets('pictures', (tester) async {
    await modernShots(
      tester,
      'voting_page',
      () => page,
      open: () async {
        if (find.byKey(const ValueKey('ballot_panel')).evaluate().isEmpty) {
          await tapModern(tester, key('voting_ballot'));
        }
      },
    );
  });

  testWidgets('pictures of the simulator', (tester) async {
    for (final (name, size, phone, dark) in const [
      ('simulator', desktopSize, false, false),
      ('simulator_narrow', Size(760, 900), false, true),
      ('simulator_phone', phoneSize, true, false),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pumpModern(tester, page, size: size, phone: phone, dark: dark);
      await tapModern(tester, key('voting_simulator'));
      await modernShot(name);
      expect(tester.takeException(), isNull);
    }
  });
}
