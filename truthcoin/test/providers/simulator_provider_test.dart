import 'package:flutter_test/flutter_test.dart';
import 'package:truthcoin/models/simulation.dart';
import 'package:truthcoin/providers/simulator_provider.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../test_utils.dart';

/// An answer that moves 1000 units from the last voter to the first.
Map<String, dynamic> answer(Map<String, dynamic> scenario) {
  final voters = (scenario['voters'] as List).cast<Map<String, dynamic>>();
  return {
    'decisions': [
      for (final _ in scenario['decisions'] as List) {'outcome': 1.0, 'categorical_winner': null, 'had_votes': true},
    ],
    'score_changes': [
      for (final (i, voter) in voters.indexed)
        {
          'old_score': voter['reputation'],
          'new_score':
              (voter['reputation'] as int) +
              (i == 0
                  ? 1000
                  : i == voters.length - 1
                  ? -1000
                  : 0),
        },
    ],
    'first_loading': <double>[],
    'certainty': 0.8,
  };
}

void main() {
  late TestTruthcoinRPC rpc;
  late SimulatorProvider sim;

  setUp(() async {
    rpc = await setupMarketVotingTests();
    rpc.voteSimulateResponse = answer;
    sim = SimulatorProvider();
  });

  tearDown(() async {
    sim.dispose();
    await resetGetIt();
  });

  test('edits in a row ask the node once', () async {
    sim.dispose();
    sim = SimulatorProvider(debounce: const Duration(milliseconds: 30));
    sim.edit(sim.scenario.withVote(0, 0, 0));
    sim.edit(sim.scenario.withVote(0, 1, 1));
    expect(rpc.voteSimulateCalls, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(rpc.voteSimulateCalls, hasLength(1));
    expect(((rpc.voteSimulateCalls.single['votes'] as List)[0] as List).take(2), [0, 1]);
    expect(sim.result!.certainty, 0.8);
  });

  test('a node without the method is marked unsupported', () async {
    rpc.voteSimulateError = 'Method not found';
    await sim.run();
    expect(sim.unsupported, isTrue);
    expect(sim.result, isNull);

    rpc.voteSimulateError = 'votecoin total is 3 units';
    await sim.run();
    expect(sim.unsupported, isFalse);
    expect(sim.error, contains('votecoin total'));
  });

  test('the next period starts from the new reputation with no votes', () async {
    await sim.run();
    final before = sim.scenario.units;
    sim.nextPeriod();
    await Future<void>.delayed(Duration.zero);

    expect(sim.rounds, [
      before,
      [before.first + 1000, ...before.sublist(1, before.length - 1), before.last - 1000],
    ]);
    expect(sim.scenario.units, sim.rounds.last);
    expect(sim.scenario.votes.expand((row) => row).every((vote) => vote == null), isTrue);
  });

  test('fill casts a pattern on the decisions that take it and keeps reputation', () async {
    sim.edit(sim.scenario.withDecision(const SimDecision.category('c', ['x', 'y']), 1));
    final units = sim.scenario.units;

    sim.fill([
      for (final _ in sim.scenario.voters) [0.5],
    ]);

    expect(sim.scenario.units, units);
    for (final row in sim.scenario.votes) {
      expect(row, [0.5, null, 0.5, 0.5]);
    }
  });

  test('a scaled vote outside its range is named without asking the node', () async {
    sim.edit(sim.scenario.withDecision(const SimDecision.scaled('Price', min: 0, max: 100), 0));
    await sim.run();
    final calls = rpc.voteSimulateCalls.length;

    sim.edit(sim.scenario.withVote(0, 0, 150));
    await sim.run();

    expect(sim.error, '${sim.scenario.voters[0].name}: "Price" takes 0 to 100');
    expect(rpc.voteSimulateCalls.length, calls);
  });

  test('back returns to the submitted period with its votes', () async {
    await sim.run();
    final first = sim.scenario;
    sim.nextPeriod();
    expect(sim.canGoBack, isTrue);

    sim.back();

    expect(sim.scenario, same(first));
    expect(sim.rounds, isEmpty);
    expect(sim.canGoBack, isFalse);
  });

  test('a period of the chain fills the scenario', () async {
    rpc.votePeriodById[7] = {
      'period_id': 7,
      'decisions': [
        {'decision_id_hex': '80070001', 'header': 'Second', 'is_standard': true, 'decision_type': 'Binary'},
        {
          'decision_id_hex': '80070000',
          'header': 'First',
          'is_standard': true,
          'decision_type': {
            'Scaled': {'min': 0.0, 'max': 10.0, 'increment': 1.0},
          },
        },
      ],
      'consensus': {
        'score_changes': {
          'bbb': {'old_score': 400000, 'new_score': 390000},
          'aaa': {'old_score': 600000, 'new_score': 610000},
        },
      },
    };
    rpc.voteListResponse = [
      {'voter_address': 'aaa', 'decision_id': '80070000', 'vote_value': 4.0, 'block_height': 12},
      {'voter_address': 'bbb', 'decision_id': '80070001', 'vote_value': 1.0, 'block_height': 15},
    ];

    expect(await sim.loadPeriod(7), isNull);

    expect([for (final decision in sim.scenario.decisions) decision.question], ['First', 'Second']);
    expect(sim.scenario.decisions.first.kind, SimDecisionKind.scaled);
    expect(sim.scenario.units, [600000, 400000]);
    expect([for (final voter in sim.scenario.voters) voter.revealHeight], [12, 15]);
    expect(sim.scenario.votes, [
      [4.0, null],
      [null, 1.0],
    ]);
  });

  test('a period without consensus reads balances as percent', () async {
    rpc.votePeriodById[8] = {
      'period_id': 8,
      'decisions': [
        {'decision_id_hex': '80080000', 'header': 'Only', 'is_standard': true, 'decision_type': 'Binary'},
      ],
    };
    rpc.voteVotersResponse = [
      {'address': 'aaa', 'votecoin_balance': 300},
      {'address': 'bbb', 'votecoin_balance': 100},
    ];

    expect(await sim.loadPeriod(8), isNull);

    expect([for (final voter in sim.scenario.voters) voter.weight], [75, 25]);
    expect(sim.scenario.units, [750000, 250000]);
  });

  test('lists the periods that hold decisions, newest first', () async {
    rpc.slotStatusResponse = {'current_period': 3};
    rpc.votePeriodById = {
      1: {'period_id': 1, 'status': 'Closed', 'decisions': <dynamic>[]},
      2: {
        'period_id': 2,
        'status': 'Resolved',
        'decisions': [<String, dynamic>{}, <String, dynamic>{}],
      },
      3: {
        'period_id': 3,
        'status': 'Active',
        'decisions': [<String, dynamic>{}],
      },
    };

    expect(await sim.periods(), [(id: 3, status: 'Active', decisions: 1), (id: 2, status: 'Resolved', decisions: 2)]);
  });

  test('a missing period says so and keeps the scenario', () async {
    final before = sim.scenario;
    expect(await sim.loadPeriod(99), contains('not found'));
    expect(sim.scenario, same(before));
  });
}
