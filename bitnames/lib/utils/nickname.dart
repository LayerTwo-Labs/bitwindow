import 'dart:math';

import 'package:sail_ui/shell/parent_chain_moves.dart';

/// The fee of each BitNames transaction.
const int bitnamesFeeSats = 1000;

/// The BitNames coins that a claim spends: a reservation and a registration.
const int claimSats = 2 * bitnamesFeeSats;

/// The postage a new name sets.
const int defaultPostageSats = 1000;

/// L1 blocks before BitNames lets a deposit spend.
const int depositMaturity = 50;

/// The time after a reservation in which an older reservation can take the name: 432 L1 blocks.
const Duration finalDelay = Duration(days: 3);

/// A claim of a nickname that this wallet sent: a reservation, then a registration after one block.
class NicknameClaim {
  final String name;
  final String reservationTxid;
  final DateTime reservedAt;

  /// Null sets no postage.
  final int? postageSats;

  /// Null until the wallet sends the registration.
  final String? registrationTxid;

  const NicknameClaim({
    required this.name,
    required this.reservationTxid,
    required this.reservedAt,
    required this.postageSats,
    this.registrationTxid,
  });

  NicknameClaim registered(String txid) => NicknameClaim(
    name: name,
    reservationTxid: reservationTxid,
    reservedAt: reservedAt,
    postageSats: postageSats,
    registrationTxid: txid,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'reservation_txid': reservationTxid,
    'reserved_at': reservedAt.millisecondsSinceEpoch,
    'postage_sats': postageSats,
    'registration_txid': registrationTxid,
  };

  factory NicknameClaim.fromJson(Map<String, dynamic> json) => NicknameClaim(
    name: json['name'] as String,
    reservationTxid: json['reservation_txid'] as String,
    reservedAt: DateTime.fromMillisecondsSinceEpoch(json['reserved_at'] as int),
    postageSats: json['postage_sats'] as int?,
    registrationTxid: json['registration_txid'] as String?,
  );
}

/// The state of a claim, in the order the user sees it.
sealed class ClaimState {
  const ClaimState();
}

class ClaimConfirming extends ClaimState {
  /// 0 or 1 of 2.
  final int confirmations;

  const ClaimConfirming(this.confirmations);
}

class ClaimNotFinal extends ClaimState {
  final int daysLeft;

  const ClaimNotFinal(this.daysLeft);
}

class ClaimFinal extends ClaimState {
  const ClaimFinal();
}

class ClaimLost extends ClaimState {
  const ClaimLost();
}

/// The state of [claim]. [taken] is true while the chain has the name, and [owned] while this wallet holds it.
/// [reservationMined] is true while a block holds the reservation.
ClaimState claimState(
  NicknameClaim claim, {
  required bool taken,
  required bool owned,
  required bool reservationMined,
  required DateTime now,
}) {
  if (taken && !owned) {
    return claim.registrationTxid != null || reservationMined ? const ClaimLost() : const ClaimConfirming(0);
  }
  if (!owned) {
    return ClaimConfirming(claim.registrationTxid != null || reservationMined ? 1 : 0);
  }
  final finalAt = claim.reservedAt.add(finalDelay);
  if (!now.isBefore(finalAt)) {
    return const ClaimFinal();
  }
  return ClaimNotFinal(max(1, (finalAt.difference(now).inMinutes / Duration.minutesPerDay).ceil()));
}

/// "Final in ~3 days" counts days with this word.
String daysText(int days) => '$days day${days == 1 ? '' : 's'}';

/// What the find panel shows for a name.
sealed class FindResult {
  const FindResult();
}

class FindAvailable extends FindResult {
  const FindAvailable();
}

class FindYours extends FindResult {
  const FindYours();
}

class FindConfirming extends FindResult {
  final int confirmations;

  const FindConfirming(this.confirmations);
}

class FindTaken extends FindResult {
  const FindTaken();
}

/// The find result for a name that the chain has while [taken], with the state of the claim of this wallet, if any.
FindResult findResult({required bool taken, required bool owned, ClaimState? claim}) => switch (claim) {
  ClaimConfirming(:final confirmations) => FindConfirming(confirmations),
  _ when !taken => const FindAvailable(),
  _ => owned ? const FindYours() : const FindTaken(),
};

/// The deposit step of a nickname claim: coins on BitNames, a deposit that matures, or no coins.
sealed class NicknameDeposit {
  const NicknameDeposit();
}

class DepositNone extends NicknameDeposit {
  const DepositNone();
}

class DepositWaiting extends NicknameDeposit {
  final int sats;

  /// L1 blocks until BitNames lets the deposit spend.
  final int blocks;

  const DepositWaiting(this.sats, this.blocks);
}

class DepositReady extends NicknameDeposit {
  final int sats;

  const DepositReady(this.sats);
}

/// The deposit step from the spendable BitNames coins and the L1 pegs that do not spend yet. The coins are ready from
/// [claimSats]. A waiting deposit is the one that matures first.
NicknameDeposit nicknameDeposit(int spendableSats, List<WaitingPeg> pegs) {
  if (spendableSats >= claimSats) {
    return DepositReady(spendableSats);
  }
  final waiting = [for (final peg in pegs) DepositWaiting(peg.sats, depositMaturity - max(0, peg.confirmations - 1))]
    ..sort((a, b) => a.blocks.compareTo(b.blocks));
  return waiting.firstOrNull ?? const DepositNone();
}
