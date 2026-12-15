/// All Votecoin, in units. The reputations of a scenario sum to it.
const int votecoinTotal = 1000000;

enum SimDecisionKind { binary, scaled, category }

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

  const SimOutcome({required this.outcome, required this.categoricalWinner, required this.hadVotes});
}

/// The answer of vote_simulate.
class SimResult {
  final List<SimOutcome> decisions;

  /// Votecoin units of each voter before and after.
  final List<(int, int)> scores;
  final List<double> firstLoading;
  final double certainty;

  const SimResult({
    required this.decisions,
    required this.scores,
    required this.firstLoading,
    required this.certainty,
  });

  factory SimResult.fromJson(Map<String, dynamic> json) => SimResult(
    decisions: [
      for (final decision in (json['decisions'] as List? ?? const []).cast<Map<String, dynamic>>())
        SimOutcome(
          outcome: (decision['outcome'] as num).toDouble(),
          categoricalWinner: (decision['categorical_winner'] as num?)?.toInt(),
          hadVotes: decision['had_votes'] as bool? ?? false,
        ),
    ],
    scores: [
      for (final change in (json['score_changes'] as List? ?? const []).cast<Map<String, dynamic>>())
        ((change['old_score'] as num).toInt(), (change['new_score'] as num).toInt()),
    ],
    firstLoading: [for (final loading in json['first_loading'] as List? ?? const []) (loading as num).toDouble()],
    certainty: (json['certainty'] as num? ?? 0).toDouble(),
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

/// Scenarios to start from.
final simPresets = <(String, SimScenario)>[
  (
    'Honest majority',
    _binary(
      const [SimVoter('Alice', 30), SimVoter('Bob', 25), SimVoter('Carol', 25), SimVoter('Mallory', 20)],
      _questions,
      const [_truth, _truth, _truth, _lie],
    ),
  ),
  (
    '51% liars',
    _binary(
      const [SimVoter('Alice', 25), SimVoter('Bob', 24), SimVoter('Mallory', 26), SimVoter('Trent', 25)],
      _questions,
      const [_truth, _truth, _lie, _lie],
    ),
  ),
  (
    'Colluding minority',
    _binary(
      const [SimVoter('Alice', 35), SimVoter('Bob', 30), SimVoter('Mallory', 18), SimVoter('Trent', 17)],
      _questions,
      const [_truth, _truth, _lie, _lie],
    ),
  ),
  (
    'Abstainers',
    _binary(
      const [SimVoter('Alice', 30), SimVoter('Bob', 30), SimVoter('Carol', 20), SimVoter('Dave', 20)],
      _questions,
      const [
        _truth,
        _truth,
        [_yes, null, null, null],
        [null, null, null, null],
      ],
    ),
  ),
  (
    'One whale',
    _binary(
      const [SimVoter('Whale', 60), SimVoter('Alice', 15), SimVoter('Bob', 15), SimVoter('Carol', 10)],
      _questions,
      const [_lie, _truth, _truth, _truth],
    ),
  ),
  (
    'Tied vote',
    _binary(
      const [SimVoter('Alice', 25), SimVoter('Bob', 25), SimVoter('Carol', 25), SimVoter('Dave', 25)],
      _questions,
      const [_truth, _truth, _lie, _lie],
    ),
  ),
  (
    'Late revealers',
    _binary(
      const [
        SimVoter('Alice', 30),
        SimVoter('Bob', 30, revealHeight: 5),
        SimVoter('Mallory', 20),
        SimVoter('Trent', 20, revealHeight: 5),
      ],
      _questions,
      const [_truth, _truth, _lie, _lie],
    ),
  ),
];
