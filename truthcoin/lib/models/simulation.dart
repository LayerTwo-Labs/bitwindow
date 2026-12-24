import 'dart:math' as math;

/// All Votecoin, in units. The reputations of a scenario sum to it.
const int votecoinTotal = 1000000;

enum SimDecisionKind { binary, scaled, category }

String _plain(double value) => value == value.roundToDouble() ? value.toInt().toString() : value.toString();

/// A decision of a made-up voting period.
class SimDecision {
  final String question;
  final SimDecisionKind kind;
  final double min;
  final double max;
  final double increment;
  final List<String> options;

  const SimDecision.binary(this.question)
    : kind = SimDecisionKind.binary,
      min = 0,
      max = 1,
      increment = 1,
      options = const [];

  const SimDecision.scaled(this.question, {required this.min, required this.max, this.increment = 1})
    : kind = SimDecisionKind.scaled,
      options = const [];

  const SimDecision.category(this.question, this.options)
    : kind = SimDecisionKind.category,
      min = 0,
      max = 1,
      increment = 1;

  /// The vote that answers Inconclusive.
  double get inconclusive => switch (kind) {
    SimDecisionKind.binary => 0.5,
    SimDecisionKind.scaled => (min + max) / 2,
    SimDecisionKind.category => options.length.toDouble(),
  };

  /// The decision type as the node reads it.
  Object toNodeType() => switch (kind) {
    SimDecisionKind.binary => 'Binary',
    SimDecisionKind.scaled => {
      'Scaled': {'min': min, 'max': max, 'increment': increment},
    },
    SimDecisionKind.category => {
      'Category': {'options': options},
    },
  };

  /// Reads the decision type that the node writes.
  factory SimDecision.fromNodeType(String question, Object? type) {
    if (type case {'Scaled': final Map<String, dynamic> scaled}) {
      return SimDecision.scaled(
        question,
        min: (scaled['min'] as num).toDouble(),
        max: (scaled['max'] as num).toDouble(),
        increment: (scaled['increment'] as num? ?? 1).toDouble(),
      );
    }
    if (type case {'Category': {'options': final List<dynamic> options}}) {
      return SimDecision.category(question, [for (final option in options) option.toString()]);
    }
    return SimDecision.binary(question);
  }

  /// Whether [vote] is an answer to this decision.
  bool takes(double? vote) => switch (kind) {
    _ when vote == null => false,
    SimDecisionKind.binary => vote == 0 || vote == 0.5 || vote == 1,
    SimDecisionKind.scaled => vote >= min && vote <= max,
    SimDecisionKind.category => vote == vote.roundToDouble() && vote >= 0 && vote <= inconclusive,
  };

  /// Whether [vote] differs from a resolved [outcome]. A binary decision at 0.5 has no side to lose.
  bool lostTo(double vote, SimOutcome outcome) {
    if (!outcome.hadVotes) return false;
    if (kind == SimDecisionKind.binary && outcome.outcome == inconclusive) return false;
    return vote != outcome.outcome;
  }

  Map<String, dynamic> toJson() => {'question': question, 'type': toNodeType()};

  factory SimDecision.fromJson(Map<String, dynamic> json) =>
      SimDecision.fromNodeType(json['question']?.toString() ?? '', json['type']);
}

/// A voter of a made-up voting period.
class SimVoter {
  final String name;

  /// Vote weight next to the other voters. Any positive scale.
  final double weight;

  /// Block that the ballot is revealed in. Earlier is first.
  final int revealHeight;

  const SimVoter(this.name, this.weight, {this.revealHeight = 1});

  SimVoter copyWith({String? name, double? weight, int? revealHeight}) =>
      SimVoter(name ?? this.name, weight ?? this.weight, revealHeight: revealHeight ?? this.revealHeight);

  Map<String, dynamic> toJson() => {'name': name, 'weight': weight, 'reveal_height': revealHeight};

  factory SimVoter.fromJson(Map<String, dynamic> json) => SimVoter(
    json['name']?.toString() ?? '',
    (json['weight'] as num? ?? 1).toDouble(),
    revealHeight: (json['reveal_height'] as num? ?? 1).toInt(),
  );
}

/// The voters, decisions and votes of a made-up voting period.
class SimScenario {
  final List<SimVoter> voters;
  final List<SimDecision> decisions;

  /// One row per voter and one value per decision. Null casts no vote.
  final List<List<double?>> votes;

  const SimScenario({required this.voters, required this.decisions, required this.votes});

  /// Votecoin units of each voter. They sum to [votecoinTotal], and every voter holds at least one.
  List<int> get units {
    final total = voters.fold<double>(0, (sum, voter) => sum + voter.weight);
    if (voters.isEmpty || total <= 0) return [for (final _ in voters) 0];
    // Weights that are already units stay as they are.
    if (total == votecoinTotal && voters.every((voter) => voter.weight >= 1 && voter.weight == voter.weight.floor())) {
      return [for (final voter in voters) voter.weight.toInt()];
    }

    final spare = votecoinTotal - voters.length;
    final exact = [for (final voter in voters) voter.weight / total * spare];
    final units = [for (final share in exact) 1 + share.floor()];
    var left = votecoinTotal - units.fold<int>(0, (sum, unit) => sum + unit);
    final byRemainder = [for (var i = 0; i < voters.length; i++) i]
      ..sort((a, b) => (exact[b] - exact[b].floor()).compareTo(exact[a] - exact[a].floor()));
    for (final i in byRemainder) {
      if (left-- <= 0) break;
      units[i]++;
    }
    return units;
  }

  /// The first scaled vote outside its range, in words.
  String? get problem {
    for (final (i, row) in votes.indexed) {
      for (final (j, vote) in row.indexed) {
        final decision = decisions[j];
        if (vote == null || decision.kind != SimDecisionKind.scaled) continue;
        if (vote < decision.min || vote > decision.max) {
          return '${voters[i].name}: "${decision.question}" takes ${_plain(decision.min)} to ${_plain(decision.max)}';
        }
      }
    }
    return null;
  }

  /// The request of vote_simulate.
  Map<String, dynamic> toRequest() {
    final reputation = units;
    return {
      'voters': [
        for (final (i, voter) in voters.indexed) {'reputation': reputation[i], 'reveal_height': voter.revealHeight},
      ],
      'decisions': [for (final decision in decisions) decision.toNodeType()],
      'votes': votes,
    };
  }

  SimScenario withVote(int voter, int decision, double? value) => SimScenario(
    voters: voters,
    decisions: decisions,
    votes: [
      for (final (i, row) in votes.indexed)
        i == voter ? [for (final (j, old) in row.indexed) j == decision ? value : old] : row,
    ],
  );

  SimScenario withVoter(int index, SimVoter voter) => SimScenario(
    voters: [for (final (i, old) in voters.indexed) i == index ? voter : old],
    decisions: decisions,
    votes: votes,
  );

  SimScenario addVoter(SimVoter voter) => SimScenario(
    voters: [...voters, voter],
    decisions: decisions,
    votes: [
      ...votes,
      [for (final _ in decisions) null],
    ],
  );

  SimScenario removeVoter(int index) => SimScenario(
    voters: [...voters]..removeAt(index),
    decisions: decisions,
    votes: [...votes]..removeAt(index),
  );

  /// Puts [decision] at [index], or at the end. The votes on a replaced decision are dropped.
  SimScenario withDecision(SimDecision decision, [int? index]) => SimScenario(
    voters: voters,
    decisions: index == null
        ? [...decisions, decision]
        : [for (final (j, old) in decisions.indexed) j == index ? decision : old],
    votes: [
      for (final row in votes)
        index == null ? [...row, null] : [for (final (j, old) in row.indexed) j == index ? null : old],
    ],
  );

  SimScenario removeDecision(int index) => SimScenario(
    voters: voters,
    decisions: [...decisions]..removeAt(index),
    votes: [
      for (final row in votes) [...row]..removeAt(index),
    ],
  );

  Map<String, dynamic> toJson() => {
    'voters': [for (final voter in voters) voter.toJson()],
    'decisions': [for (final decision in decisions) decision.toJson()],
    'votes': votes,
  };

  /// Throws a [FormatException] when [json] is no scenario.
  factory SimScenario.fromJson(Map<String, dynamic> json) {
    try {
      final scenario = SimScenario(
        voters: [for (final voter in json['voters'] as List) SimVoter.fromJson(voter as Map<String, dynamic>)],
        decisions: [
          for (final decision in json['decisions'] as List) SimDecision.fromJson(decision as Map<String, dynamic>),
        ],
        votes: [
          for (final row in json['votes'] as List) [for (final vote in row as List) (vote as num?)?.toDouble()],
        ],
      );
      final square =
          scenario.votes.length == scenario.voters.length &&
          scenario.votes.every((row) => row.length == scenario.decisions.length);
      if (!square) throw const FormatException('Votes need one row per voter and one value per decision');
      return scenario;
    } on TypeError {
      throw const FormatException('Not a scenario');
    }
  }
}

/// What vote_simulate resolved a decision to.
class SimOutcome {
  final double outcome;
  final int? categoricalWinner;
  final bool hadVotes;

  /// Reputation-weighted mean of the votes from 0 to 1, before the node rounds it. Null for a category.
  final double? weightedMean;

  /// True when the starting reputation sat between both sides, so the decision moves no reputation.
  final bool deadlocked;

  const SimOutcome({
    required this.outcome,
    required this.categoricalWinner,
    required this.hadVotes,
    this.weightedMean,
    this.deadlocked = false,
  });
}

/// The answer of vote_simulate.
class SimResult {
  final List<SimOutcome> decisions;

  /// Votecoin units of each voter before and after.
  final List<(int, int)> scores;
  final List<double> firstLoading;
  final double certainty;

  /// Score of each voter on the main axis of disagreement. Empty from a node that sends none.
  final List<double> firstScores;

  /// Width of the band around 0.5 in which a binary decision stays unresolved.
  final double catchTolerance;

  const SimResult({
    required this.decisions,
    required this.scores,
    required this.firstLoading,
    required this.certainty,
    this.firstScores = const [],
    this.catchTolerance = 0.2,
  });

  factory SimResult.fromJson(Map<String, dynamic> json) => SimResult(
    decisions: [
      for (final decision in (json['decisions'] as List? ?? const []).cast<Map<String, dynamic>>())
        SimOutcome(
          outcome: (decision['outcome'] as num).toDouble(),
          categoricalWinner: (decision['categorical_winner'] as num?)?.toInt(),
          hadVotes: decision['had_votes'] as bool? ?? false,
          weightedMean: (decision['weighted_mean'] as num?)?.toDouble(),
          deadlocked: decision['deadlocked'] as bool? ?? false,
        ),
    ],
    scores: [
      for (final change in (json['score_changes'] as List? ?? const []).cast<Map<String, dynamic>>())
        ((change['old_score'] as num).toInt(), (change['new_score'] as num).toInt()),
    ],
    firstLoading: [for (final loading in json['first_loading'] as List? ?? const []) (loading as num).toDouble()],
    certainty: (json['certainty'] as num? ?? 0).toDouble(),
    firstScores: [
      for (final trace in (json['voter_traces'] as List? ?? const []).cast<Map<String, dynamic>>())
        (trace['first_score'] as num).toDouble(),
    ],
    catchTolerance: (json['catch_tolerance'] as num? ?? 0.2).toDouble(),
  );
}

const _yes = 1.0;
const _no = 0.0;

SimScenario _binary(List<SimVoter> voters, List<String> questions, List<List<double?>> votes) => SimScenario(
  voters: voters,
  decisions: [for (final question in questions) SimDecision.binary(question)],
  votes: votes,
);

const _questions = ['Did it rain in Paris?', 'Did the bill pass?', 'Did the team win?', 'Did the launch slip?'];
const _truth = <double?>[_yes, _no, _yes, _no];
const _lie = <double?>[_no, _yes, _no, _yes];

/// The last [liars] of [names] hold [share] percent of reputation and vote against the truth.
SimScenario _liars(List<String> names, int liars, double share, {bool late = false}) {
  final count = liars.clamp(0, names.length - 1);
  final honest = names.length - count;
  return _binary(
    [
      for (final (i, name) in names.indexed)
        SimVoter(
          name,
          i < honest ? (count == 0 ? 100 : 100 - share) / honest : share / count,
          revealHeight: late && i.isOdd ? 5 : 1,
        ),
    ],
    _questions,
    [for (var i = 0; i < names.length; i++) i < honest ? _truth : _lie],
  );
}

int _half(List<String> names) => math.max(1, names.length ~/ 2);

/// Vote patterns to fill a period with. Each gives a row per voter that repeats over the decisions.
final simFills = <(String, List<List<double?>> Function(int voters, math.Random random))>[
  ('All agree', (voters, _) => [for (var i = 0; i < voters; i++) _truth]),
  ('Last voter disagrees', (voters, _) => [for (var i = 0; i < voters; i++) i == voters - 1 ? _lie : _truth]),
  ('Half disagree', (voters, _) => [for (var i = 0; i < voters; i++) i < (voters + 1) ~/ 2 ? _truth : _lie]),
  (
    'Random',
    (voters, random) => [
      for (var i = 0; i < voters; i++) [for (var j = 0; j < 64; j++) random.nextBool() ? _yes : _no],
    ],
  ),
];

/// The voters a new simulation starts with.
const simDefaultVoters = ['Alice', 'Bob', 'Carol', 'Marc'];

/// Scenarios to start from, each made for the voters it is given.
final simPresets = <(String, SimScenario Function(List<String> names))>[
  ('Honest majority', (names) => _liars(names, math.max(1, names.length ~/ 4), 20)),
  ('51% liars', (names) => _liars(names, _half(names), 51)),
  ('Colluding minority', (names) => _liars(names, _half(names), 35)),
  (
    'Abstainers',
    (names) {
      final voting = (names.length + 1) ~/ 2;
      return _binary(
        [for (final name in names) SimVoter(name, 100 / names.length)],
        _questions,
        [
          for (var i = 0; i < names.length; i++)
            i < voting
                ? _truth
                : (i - voting).isEven
                ? const [_yes, null, null, null]
                : const [null, null, null, null],
        ],
      );
    },
  ),
  (
    'One whale',
    (names) => _binary(
      [
        for (final (i, name) in names.indexed)
          SimVoter(name, i == 0 ? (names.length == 1 ? 100 : 60) : 40 / (names.length - 1)),
      ],
      _questions,
      [for (var i = 0; i < names.length; i++) i == 0 ? _lie : _truth],
    ),
  ),
  ('Tied vote', (names) => _liars(names, _half(names), 50)),
  ('Late revealers', (names) => _liars(names, _half(names), 40, late: true)),
];
