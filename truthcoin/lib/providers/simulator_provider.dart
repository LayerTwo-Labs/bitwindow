import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/simulation.dart';

/// Holds a made-up voting period and what the node resolves it to.
/// A voting period of the chain that can be loaded.
typedef SimPeriod = ({int id, String status, int decisions});

const _periodsListed = 50;

class SimulatorProvider extends ChangeNotifier {
  TruthcoinRPC get _rpc => GetIt.I.get<TruthcoinRPC>();

  /// How long an edit waits for the next one before the node is asked.
  final Duration debounce;

  SimulatorProvider({this.debounce = const Duration(milliseconds: 200)});

  SimScenario scenario = simPresets.first.$2(simDefaultVoters);
  SimResult? result;
  String? error;

  /// True when the node has no vote_simulate.
  bool unsupported = false;

  /// Votecoin units of each voter at the start of each round so far.
  final List<List<int>> rounds = [];

  /// The submitted periods, oldest first.
  final List<SimScenario> _history = [];

  /// The votes of the period before this one, a row per voter.
  List<List<double?>>? get lastVotes => _history.lastOrNull?.votes;

  bool get canGoBack => _history.isNotEmpty;

  /// True when at least one vote is cast.
  bool get hasVotes => scenario.votes.any((row) => row.any((vote) => vote != null));

  Timer? _timer;
  int _asked = 0;

  /// Takes an edit of the scenario and resolves it after [debounce].
  void edit(SimScenario next) {
    if (next.voters.length != scenario.voters.length) {
      rounds.clear();
      _history.clear();
    }
    scenario = next;
    notifyListeners();
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(run()));
  }

  /// Starts over from [next].
  void load(SimScenario next) {
    rounds.clear();
    _history.clear();
    edit(next);
  }

  /// Asks the node to resolve the scenario.
  Future<void> run() async {
    _timer?.cancel();
    final asked = ++_asked;
    if (scenario.problem case final problem?) {
      error = problem;
      result = null;
      notifyListeners();
      return;
    }
    try {
      final answer = SimResult.fromJson(await _rpc.voteSimulate(scenario.toRequest()));
      if (asked != _asked) return;
      result = answer;
      error = null;
      unsupported = false;
    } catch (e) {
      if (asked != _asked) return;
      final message = extractConnectException(e);
      unsupported = message.toLowerCase().contains('method not found');
      error = message;
      result = null;
    }
    notifyListeners();
  }

  /// Starts the next period: every voter keeps its new reputation and no vote is cast yet.
  void nextPeriod() {
    final scores = result?.scores;
    if (scores == null || scores.length != scenario.voters.length) return;
    if (rounds.isEmpty) rounds.add([for (final (old, _) in scores) old]);
    rounds.add([for (final (_, next) in scores) next]);

    final kept = [
      for (final (i, _) in scenario.voters.indexed)
        if (scores[i].$2 > 0) i,
    ];
    if (kept.length != scenario.voters.length) {
      rounds.clear();
      _history.clear();
    } else {
      _history.add(scenario);
    }
    scenario = SimScenario(
      voters: [for (final i in kept) scenario.voters[i].copyWith(weight: scores[i].$2.toDouble())],
      decisions: scenario.decisions,
      votes: [
        for (final _ in kept) [for (final _ in scenario.decisions) null],
      ],
    );
    notifyListeners();
    unawaited(run());
  }

  /// Returns to the period before this one, with the votes it was submitted with.
  void back() {
    if (_history.isEmpty) return;
    scenario = _history.removeLast();
    rounds.removeLast();
    if (rounds.length < 2) rounds.clear();
    notifyListeners();
    unawaited(run());
  }

  /// Starts over at period 1 with the default scenario for the voters present.
  void startOver() => load(simPresets.first.$2([for (final voter in scenario.voters) voter.name]));

  /// Removes every vote.
  void clearVotes() => edit(
    SimScenario(
      voters: scenario.voters,
      decisions: scenario.decisions,
      votes: [
        for (final _ in scenario.voters) [for (final _ in scenario.decisions) null],
      ],
    ),
  );

  /// Casts the votes of [rows], a row per voter, on every decision that takes them. A short row repeats.
  void fill(List<List<double?>> rows) {
    if (rows.length != scenario.voters.length) return;
    edit(
      SimScenario(
        voters: scenario.voters,
        decisions: scenario.decisions,
        votes: [
          for (final (i, row) in scenario.votes.indexed)
            [
              for (final (j, decision) in scenario.decisions.indexed)
                rows[i].isNotEmpty && decision.takes(rows[i][j % rows[i].length])
                    ? rows[i][j % rows[i].length]
                    : row[j],
            ],
        ],
      ),
    );
  }

  /// The latest periods of the chain that hold decisions, newest first.
  Future<List<SimPeriod>> periods() async {
    final current = ((await _rpc.slotStatus())['current_period'] as num?)?.toInt() ?? 0;
    final ids = [for (var id = current; id >= 1 && id > current - _periodsListed; id--) id];
    final found = await Future.wait([for (final id in ids) _rpc.votePeriod(periodId: id)]);
    return [
      for (final (i, period) in found.indexed)
        if ((period?['decisions'] as List?)?.isNotEmpty ?? false)
          (id: ids[i], status: period!['status']?.toString() ?? '', decisions: (period['decisions'] as List).length),
    ];
  }

  /// Fills the scenario from a voting period of the chain. Returns what went wrong, if anything.
  Future<String?> loadPeriod(int periodId) async {
    try {
      final period = await _rpc.votePeriod(periodId: periodId);
      if (period == null) return 'Period $periodId was not found';

      final summaries =
          [
            for (final decision in (period['decisions'] as List? ?? const []).cast<Map<String, dynamic>>())
              if (decision['is_standard'] != false) decision,
          ]..sort(
            (a, b) => a['decision_id_hex'].toString().compareTo(b['decision_id_hex'].toString()),
          );
      if (summaries.isEmpty) return 'Period $periodId has no decisions';

      // A resolved period names every voter with the reputation it started from.
      final changes = (period['consensus'] as Map<String, dynamic>?)?['score_changes'] as Map<String, dynamic>?;
      final holders = changes != null && changes.isNotEmpty
          ? {for (final entry in changes.entries) entry.key: ((entry.value as Map)['old_score'] as num).toInt()}
          : {
              for (final voter in await _rpc.voteVoters())
                voter['address'].toString(): ((voter['votecoin_balance'] ?? 0) as num).toInt(),
            };
      final addresses = [
        for (final entry in holders.entries)
          if (entry.value > 0) entry.key,
      ]..sort();
      if (addresses.isEmpty) return 'Period $periodId has no voters';
      final held = addresses.fold<int>(0, (sum, address) => sum + holders[address]!);
      // Exact units keep the chain's reputation; any other total shows as percent.
      double weightOf(String address) =>
          held == votecoinTotal ? holders[address]!.toDouble() : holders[address]! / held * 100;

      final votes = [
        for (final _ in addresses) [for (final _ in summaries) null as double?],
      ];
      final heights = <int, int>{};
      for (final vote in await _rpc.voteList(periodId: periodId)) {
        final i = addresses.indexOf(vote['voter_address'].toString());
        final j = summaries.indexWhere((decision) => decision['decision_id_hex'] == vote['decision_id']);
        if (i < 0 || j < 0) continue;
        votes[i][j] = (vote['vote_value'] as num).toDouble();
        heights[i] = (vote['block_height'] as num? ?? 1).toInt();
      }

      load(
        SimScenario(
          voters: [
            for (final (i, address) in addresses.indexed)
              SimVoter(
                address.length > 10 ? '${address.substring(0, 6)}…${address.substring(address.length - 4)}' : address,
                weightOf(address),
                revealHeight: heights[i] ?? 1,
              ),
          ],
          decisions: [
            for (final decision in summaries)
              SimDecision.fromNodeType(decision['header']?.toString() ?? '', decision['decision_type']),
          ],
          votes: votes,
        ),
      );
      return null;
    } catch (e) {
      return extractConnectException(e);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
