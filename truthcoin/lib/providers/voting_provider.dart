import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/voting.dart';

/// Provider for voting/oracle system data
class VotingProvider extends ChangeNotifier {
  TruthcoinRPC get _rpc => GetIt.I.get<TruthcoinRPC>();
  Logger get _log => GetIt.I.get<Logger>();

  /// Keeps the sealed ballots across restarts.
  final File? file;

  /// Holds the auto reveal switch. Null leaves the switch unknown.
  final OrchestratorRPC? orchestrator;

  VotingProvider({this.file, this.orchestrator});

  factory VotingProvider.inDirectory(Directory appDir, {OrchestratorRPC? orchestrator}) {
    return VotingProvider(file: File(p.join(appDir.path, 'voting_state.json')), orchestrator: orchestrator);
  }

  SlotStatus? slotStatus;
  List<SlotListItem> slots = [];
  VotingPeriodFull? currentPeriod;
  VoterInfoFull? currentVoter;
  List<VoteInfo> votes = [];
  bool isLoading = false;
  String? error;

  /// Answers not yet sent. A null value answers Inconclusive.
  Map<String, double?> pendingVotes = {};

  /// Each period and address with a sealed ballot that waits for its reveal.
  final Set<(int, String?)> sealedBallots = {};

  /// The ballots this app revealed.
  final Set<(int, String?)> revealedBallots = {};

  /// When true, the backend reveals each sealed ballot once its period closes.
  /// Null until a read of the switch succeeds.
  bool? autoReveal;

  /// Why the last read of the auto reveal switch failed.
  String? autoRevealReadError;

  /// Why the last save of the sealed ballots failed. A restart then forgets them.
  String? saveError;

  final Set<(int, String?)> _revealing = {};

  /// Reads the saved ballots, then the auto reveal switch without a wait for it.
  Future<void> start() async {
    await _loadState();
    unawaited(readAutoReveal());
  }

  /// Reads the auto reveal switch of the backend. Returns false when the read fails.
  Future<bool> readAutoReveal() async {
    final orchestrator = this.orchestrator;
    if (orchestrator == null) return autoReveal != null;
    try {
      autoReveal = await orchestrator.getBallotAutoReveal();
      autoRevealReadError = null;
      notifyListeners();
      return true;
    } catch (e) {
      autoRevealReadError = 'Failed to read auto reveal: ${extractConnectException(e)}';
      _log.e(autoRevealReadError);
      notifyListeners();
      return false;
    }
  }

  /// Turns the reveal by the backend on or off. Returns what went wrong, or null.
  Future<String?> setAutoReveal(bool value) async {
    final before = autoReveal;
    autoReveal = value;
    notifyListeners();
    try {
      await orchestrator?.setBallotAutoReveal(value);
      autoRevealReadError = null;
      notifyListeners();
      return null;
    } catch (e) {
      autoReveal = before;
      notifyListeners();
      return 'Auto reveal did not change: ${extractConnectException(e)}';
    }
  }

  bool isRevealing(int period, String? owner) => _revealing.contains((period, owner));

  /// Sends the reveal of one sealed ballot. Returns what went wrong, or null.
  Future<String?> revealBallot(int period, String? owner) async {
    final ballot = (period, owner);
    if (_revealing.contains(ballot)) return null;
    _revealing.add(ballot);
    notifyListeners();

    String? problem;
    try {
      await _rpc.voteReveal(votingPeriod: period, voter: owner);
      sealedBallots.remove(ballot);
      revealedBallots.add(ballot);
      _log.i('Revealed the ballot of period $period');
    } catch (e) {
      final message = extractConnectException(e);
      if (message.toLowerCase().contains('already revealed')) {
        sealedBallots.remove(ballot);
        revealedBallots.add(ballot);
      } else if (message.toLowerCase().contains('in mempool')) {
        // The backend sent the reveal first. It counts with the next block.
      } else if (message.toLowerCase().contains('sealed ballot')) {
        sealedBallots.remove(ballot);
        problem = 'This wallet sealed no ballot in period $period.';
      } else {
        problem = 'The reveal failed: $message';
      }
      if (problem != null) _log.e(problem);
    }

    _revealing.remove(ballot);
    notifyListeners();
    await _saveState();
    return problem;
  }

  /// Marks the sealed ballot of [period] revealed once the node holds its votes.
  Future<void> readRevealed(int period, String? owner) async {
    final ballot = (period, owner);
    if (owner == null || !sealedBallots.contains(ballot)) return;
    try {
      if ((await _rpc.voteList(voter: owner, periodId: period)).isEmpty) return;
    } catch (_) {
      return;
    }
    sealedBallots.remove(ballot);
    revealedBallots.add(ballot);
    notifyListeners();
    await _saveState();
  }

  /// Drops the sealed ballots of periods before [period]. Their reveal window has passed.
  Future<void> forgetBefore(int period) async {
    final before = sealedBallots.length;
    sealedBallots.removeWhere((ballot) => ballot.$1 < period);
    if (sealedBallots.length == before) return;
    notifyListeners();
    await _saveState();
  }

  Future<void> _markSealed(int period, String? owner) async {
    sealedBallots.add((period, owner));
    await _saveState();
  }

  Future<void> _loadState() async {
    final file = this.file;
    if (file == null || !file.existsSync()) return;
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return;
      sealedBallots
        ..clear()
        ..addAll([
          for (final ballot in raw['sealed'] as List? ?? [])
            if (ballot is Map && ballot['period'] is int) (ballot['period'] as int, ballot['owner'] as String?),
        ]);
      notifyListeners();
    } catch (_) {
      // An unreadable file means no saved ballot. A startup must never stop for it.
    }
  }

  Future<void> _saveState() async {
    final file = this.file;
    if (file == null) return;
    try {
      await file.writeAsString(
        jsonEncode({
          'sealed': [
            for (final (period, owner) in sealedBallots) {'period': period, 'owner': owner},
          ],
        }),
      );
      saveError = null;
    } catch (e) {
      saveError = 'Failed to save the sealed ballots: $e. Reveal each ballot by hand.';
      _log.e(saveError);
    }
    notifyListeners();
  }

  /// Load slot system status
  Future<void> loadSlotStatus() async {
    try {
      final response = await _rpc.slotStatus();
      slotStatus = SlotStatus.fromJson(response);
      _log.d('Loaded slot status: period ${slotStatus!.currentPeriod}');
      notifyListeners();
    } catch (e) {
      slotStatus = null;
      _log.e('Failed to load slot status: $e');
    }
  }

  /// Load slots list
  Future<void> loadSlots({int? period, String? status}) async {
    isLoading = true;
    error = null;
    notifyListeners();

    try {
      final response = await _rpc.slotList(period: period, status: status);
      slots = response.map((s) => SlotListItem.fromJson(s)).toList();
      _log.d('Loaded ${slots.length} slots');
    } catch (e) {
      error = 'Failed to load slots: $e';
      _log.e(error);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// Load current voting period
  Future<void> loadCurrentPeriod() async {
    isLoading = true;
    error = null;
    notifyListeners();

    try {
      // vote_period(null) answers only an active period that holds a claimed
      // decision, so the app names the current period of decision_status.
      final response = await _rpc.votePeriod(periodId: slotStatus?.currentPeriod);
      if (response != null) {
        final period = VotingPeriodFull.fromJson(response);
        // Answers belong to one period.
        if (period.periodId != currentPeriod?.periodId) pendingVotes.clear();
        currentPeriod = period;
        _log.d('Loaded period ${currentPeriod!.periodId}: ${currentPeriod!.status}');
      }
    } catch (e) {
      error = 'Failed to load period: $e';
      _log.e(error);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// Load specific period
  Future<void> loadPeriod(int periodId) async {
    isLoading = true;
    error = null;
    notifyListeners();

    try {
      final response = await _rpc.votePeriod(periodId: periodId);
      if (response != null) {
        currentPeriod = VotingPeriodFull.fromJson(response);
        _log.d('Loaded period ${currentPeriod!.periodId}');
      }
    } catch (e) {
      error = 'Failed to load period: $e';
      _log.e(error);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// Load voter info for an address
  Future<void> loadVoterInfo(String address) async {
    try {
      final response = await _rpc.voteVoter(address);
      if (response != null) {
        currentVoter = VoterInfoFull.fromJson(response);
        _log.d('Loaded voter info for $address');
      } else {
        currentVoter = null;
      }
      notifyListeners();
    } catch (e) {
      _log.e('Failed to load voter info: $e');
      currentVoter = null;
      notifyListeners();
    }
  }

  /// Load votes with filters
  Future<void> loadVotes({String? voter, String? decisionId, int? periodId}) async {
    try {
      final response = await _rpc.voteList(voter: voter, decisionId: decisionId, periodId: periodId);
      votes = response.map((v) => VoteInfo.fromJson(v)).toList();
      _log.d('Loaded ${votes.length} votes');
      notifyListeners();
    } catch (e) {
      _log.e('Failed to load votes: $e');
    }
  }

  /// Add a pending vote
  void addPendingVote(String decisionId, double? value) {
    pendingVotes[decisionId] = value;
    notifyListeners();
  }

  /// Remove a pending vote
  void removePendingVote(String decisionId) {
    pendingVotes.remove(decisionId);
    notifyListeners();
  }

  /// Clear all pending votes
  void clearPendingVotes() {
    pendingVotes.clear();
    notifyListeners();
  }

  /// Submit pending votes
  /// [owner] is the address that votes, also when the node picks it.
  Future<String?> submitVotes({String? voter, String? owner}) async {
    if (pendingVotes.isEmpty) {
      error = 'No votes to submit';
      notifyListeners();
      return null;
    }
    if (autoReveal == null) await readAutoReveal();

    try {
      final votesList = pendingVotes.entries
          .map(
            (e) => {
              'decision_id': e.key,
              'vote_value': e.value,
            },
          )
          .toList();

      final txid = await _rpc.voteSubmit(votes: votesList, voter: voter);
      _log.i('Submitted ${pendingVotes.length} votes: $txid');
      if (currentPeriod case final period?) {
        await _markSealed(period.periodId, owner ?? voter);
      }
      clearPendingVotes();
      // Reload votes
      await loadCurrentPeriod();
      return txid;
    } catch (e) {
      final message = extractConnectException(e);
      if (message.toLowerCase().contains('already submitted')) {
        if (currentPeriod case final period?) {
          await _markSealed(period.periodId, owner ?? voter);
        }
        error = 'This address already sealed a ballot in this period. A period takes one ballot per address.';
      } else {
        error = 'Failed to submit votes: $message';
      }
      _log.e(error);
      notifyListeners();
      return null;
    }
  }

  /// Claim a decision slot
  Future<String?> claimSlot({
    required int periodIndex,
    required int slotIndex,
    required String question,
    required bool isStandard,
    bool isScaled = false,
    int? min,
    int? max,
  }) async {
    try {
      final txid = await _rpc.slotClaim(
        periodIndex: periodIndex,
        slotIndex: slotIndex,
        question: question,
        isStandard: isStandard,
        isScaled: isScaled,
        min: min,
        max: max,
      );
      _log.i('Claimed slot: $txid');
      // Reload slots
      await loadSlots();
      return txid;
    } catch (e) {
      error = 'Failed to claim slot: $e';
      _log.e(error);
      notifyListeners();
      return null;
    }
  }

  /// Get votecoin balance for an address
  /// Votecoin of one address. Throws when the node fails, so a caller never
  /// reads a failure as a zero balance.
  Future<int> getVotecoinBalance(String address) async {
    try {
      return await _rpc.votecoinBalance(address);
    } catch (e) {
      _log.e('Failed to get votecoin balance: $e');
      rethrow;
    }
  }

  /// Get all registered voters
  Future<List<VoterInfo>> getVoters() async {
    try {
      final response = await _rpc.voteVoters();
      return response.map((v) => VoterInfo.fromJson(v)).toList();
    } catch (e) {
      _log.e('Failed to get voters: $e');
      return [];
    }
  }

  /// Load all data for voting dashboard
  Future<void> loadDashboardData(String? userAddress) async {
    isLoading = true;
    error = null;
    notifyListeners();

    try {
      await loadSlotStatus();
      await Future.wait([
        loadCurrentPeriod(),
        if (userAddress != null) loadVoterInfo(userAddress),
      ]);
    } catch (e) {
      error = 'Failed to load dashboard: $e';
      _log.e(error);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// Get decisions that need votes
  List<DecisionSummary> get pendingDecisions {
    if (currentPeriod == null) return [];
    return currentPeriod!.decisions.where((d) {
      // Exclude decisions we've already voted on
      return !pendingVotes.containsKey(d.slotIdHex);
    }).toList();
  }

  /// Check if user has voted on a decision
  bool hasVotedOn(String decisionId) {
    return pendingVotes.containsKey(decisionId);
  }

  /// Get pending vote value for a decision
  double? getPendingVote(String decisionId) {
    return pendingVotes[decisionId];
  }
}

/// Simple VoterInfo from voters list
class VoterInfo {
  final String address;
  final int votecoinBalance;
  final int totalVotes;
  final bool isActive;

  VoterInfo({
    required this.address,
    required this.votecoinBalance,
    required this.totalVotes,
    required this.isActive,
  });

  factory VoterInfo.fromJson(Map<String, dynamic> json) {
    return VoterInfo(
      address: json['address']?.toString() ?? '',
      votecoinBalance: ((json['votecoin_balance'] ?? 0) as num).toInt(),
      totalVotes: (json['total_votes'] ?? 0) as int,
      isActive: json['is_active'] as bool? ?? false,
    );
  }
}
