import 'package:flutter/widgets.dart';

/// An L1 deposit of the wallet into a sidechain that the sidechain does not let spend yet.
typedef WaitingPeg = ({String txid, String address, int sats, int confirmations});

/// The L1 moves that BitWindow does for a sidechain page. A sidechain app on its own has none.
abstract class ParentChainMoves implements Listenable {
  /// The deposits of the wallet into [slot] with at most [maturity] L1 confirmations.
  List<WaitingPeg> waitingPegs(int slot, int maturity);

  /// Opens Move, from L1 into [slot].
  Future<void> peg(BuildContext context, int slot);

  /// Opens Move, from L1 to the BitNames deposit address of [ownerAddress], which holds [name].
  Future<void> payNickname(BuildContext context, {required String name, required String ownerAddress});
}
