import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:truthcoin/models/simulation.dart';

void main() {
  group('SimScenario', () {
    test('units sum to all votecoin and leave every voter one', () {
      const scenario = SimScenario(
        voters: [SimVoter('a', 1), SimVoter('b', 1), SimVoter('c', 1), SimVoter('dust', 0.0000001)],
        decisions: [SimDecision.binary('q')],
        votes: [
          [null],
          [null],
          [null],
          [null],
        ],
      );

      final units = scenario.units;
      expect(units.reduce((a, b) => a + b), votecoinTotal);
      expect(units.last, 1);
      expect(units[0] - units[2], inInclusiveRange(0, 1));
    });

    test('weights that are units already stay as they are', () {
      const scenario = SimScenario(
        voters: [SimVoter('a', 600001), SimVoter('b', 399999)],
        decisions: [SimDecision.binary('q')],
        votes: [
          [1],
          [0],
        ],
      );

      expect(scenario.units, [600001, 399999]);
    });

    test('the request names decision types as the node reads them', () {
      const scenario = SimScenario(
        voters: [SimVoter('a', 1, revealHeight: 4)],
        decisions: [
          SimDecision.binary('b'),
          SimDecision.scaled('s', min: 0, max: 10, increment: 2),
          SimDecision.category('c', ['x', 'y']),
        ],
        votes: [
          [1, 4, null],
        ],
      );

      expect(scenario.toRequest(), {
        'voters': [
          {'reputation': votecoinTotal, 'reveal_height': 4},
        ],
        'decisions': [
          'Binary',
          {
            'Scaled': {'min': 0.0, 'max': 10.0, 'increment': 2.0},
          },
          {
            'Category': {
              'options': ['x', 'y'],
            },
          },
        ],
        'votes': [
          [1, 4, null],
        ],
      });
    });

    test('JSON reads back the same scenario', () {
      for (final (_, make) in simPresets) {
        final preset = make(simDefaultVoters);
        final copy = SimScenario.fromJson(jsonDecode(jsonEncode(preset.toJson())) as Map<String, dynamic>);
        expect(copy.toJson(), preset.toJson());
      }
    });

    test('a preset fits any number of voters', () {
      for (final count in [1, 2, 3, 7, 40]) {
        final names = [for (var i = 0; i < count; i++) 'v$i'];
        for (final (name, make) in simPresets) {
          final preset = make(names);
          expect(preset.voters.length, count, reason: name);
          expect(preset.votes.length, count, reason: name);
          expect(preset.units.reduce((a, b) => a + b), votecoinTotal, reason: name);
        }
      }
      final liars = simPresets[1].$2(['a', 'b', 'c', 'd', 'e', 'f']);
      expect(liars.votes.where((row) => row.first == 0).length, 3);
      expect(liars.units.sublist(3).reduce((a, b) => a + b), 510000);
    });

    test('rejects votes that do not fit the voters and decisions', () {
      final json = simPresets.first.$2(simDefaultVoters).toJson()..['votes'] = [<double?>[]];
      expect(() => SimScenario.fromJson(json), throwsFormatException);
      expect(() => SimScenario.fromJson({'voters': 3}), throwsFormatException);
    });

    test('a replaced decision loses its votes, a removed one its column', () {
      final scenario = simPresets.first.$2(simDefaultVoters);
      final replaced = scenario.withDecision(const SimDecision.binary('new'), 1);
      expect(replaced.votes.every((row) => row[1] == null), isTrue);
      expect(replaced.votes[0][0], scenario.votes[0][0]);

      final removed = scenario.removeDecision(0);
      expect(removed.decisions.length, scenario.decisions.length - 1);
      expect(removed.votes[0], scenario.votes[0].sublist(1));
    });
  });

  test('a binary decision at 0.5 marks no vote as lost', () {
    const decision = SimDecision.binary('q');
    const unresolved = SimOutcome(outcome: 0.5, categoricalWinner: null, hadVotes: true);
    const yes = SimOutcome(outcome: 1, categoricalWinner: null, hadVotes: true);
    const empty = SimOutcome(outcome: 0.5, categoricalWinner: null, hadVotes: false);

    expect(decision.lostTo(1, unresolved), isFalse);
    expect(decision.lostTo(0, unresolved), isFalse);
    expect(decision.lostTo(0, yes), isTrue);
    expect(decision.lostTo(0.5, yes), isTrue);
    expect(decision.lostTo(1, yes), isFalse);
    expect(decision.lostTo(0, empty), isFalse);
  });

  test('SimResult reads the answer of vote_simulate', () {
    final result = SimResult.fromJson({
      'decisions': [
        {'outcome': 1.0, 'categorical_winner': null, 'had_votes': true},
        {'outcome': 2, 'categorical_winner': 2, 'had_votes': true},
      ],
      'score_changes': [
        {'old_score': 400000, 'new_score': 430000},
        {'old_score': 600000, 'new_score': 570000},
      ],
      'first_loading': [0.5, -0.5],
      'certainty': 0.9,
      'algorithm_version': 'SVD-PCA-v1.0',
    });

    expect(result.decisions[1].categoricalWinner, 2);
    expect(result.scores, [(400000, 430000), (600000, 570000)]);
    expect(result.firstLoading, [0.5, -0.5]);
    expect(result.certainty, 0.9);
  });
}
