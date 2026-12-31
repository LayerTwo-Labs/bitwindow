import 'dart:math';

import 'package:sail_ui/sail_ui.dart';

/// The default fee of a swap tx.
const swapFeeSats = 1000;

const swapZeroBondWarning = 'with no bond, anyone can lock this offer until timeout for free';
const swapDustText =
    'standard BTC nodes do not relay a payment this small; you may be unable to pay and then lose the bond';
const swapAddressInUseText = 'next address already reserved by someone else: Modify to move on';
const swapOneOutputText =
    'one BTC output per reservation; never subtract the fee from the amount; pay from a normal wallet, not a large '
    'exchange batch';
const swapLatePayText =
    'A payment after the deadline still counts if it is proven before the maker reclaims, but the bond then goes to '
    'the maker';
const swapPayEarlyText =
    'Pay early: there is no grace period, and the maker may reclaim as soon as CoinShift sees the BTC block after the '
    'deadline without your proof';

/// Start of the node's reason when it knows no real BTC tip.
const swapUnknownTipReason = 'unknown real BTC tip';

/// Start of the node's reason when the reservation is already paid.
const swapAlreadyPaidReason = 'already paid in ';

/// The deadline line of the Pay panel.
String swapPayByLine(int payDeadline) =>
    'Send your BTC payment by BTC block $payDeadline so its proof reaches CoinShift before block ${payDeadline + 1}';

/// Sats as an 8-decimal amount, no unit.
String swapAmount(int sats) => formatBitcoin(satoshiToBTC(sats), symbol: '');

String swapPrice(double btcPerEcx) => btcPerEcx.toStringAsPrecision(6);

String swapBond(int bondSats, double percent) => '${percent.toStringAsFixed(1)}% ($bondSats sats)';

/// The bond in percent; a bond that rounds to 0.0% reads "<0.1%".
String swapBondPercent(int bondSats, double percent) =>
    bondSats > 0 && percent < 0.05 ? '<0.1%' : '${percent.toStringAsFixed(1)}%';

/// "BTC tip 12 (test, guest 13)": the tip in CoinShift, which BTC chain it is (`test` or `mainnet`), and the
/// guest's own tip when a guest runs.
String swapBtcTipLine(int? tip, {String? tag, int? guest}) {
  final notes = [?tag, if (guest != null) 'guest $guest'];
  return 'BTC tip ${tip ?? '—'}${notes.isEmpty ? '' : ' (${notes.join(', ')})'}';
}

/// The tag of the BTC header mode (`test` or `mainnet`), or null when the node cannot say.
Future<String?> readBtcTag(CoinShiftRPC rpc) async {
  try {
    return (await rpc.getBtcChainInfo()).tag;
  } catch (_) {
    return null;
  }
}

/// The tag of the BTC header mode, read beside the swap refresh: the tag only labels the tip, so a slow or
/// unreachable BTC source must not hold up the swap state. One read runs at a time, until a tag arrives.
class BtcTagReader {
  BtcTagReader(this._rpc, this._changed);

  final CoinShiftRPC _rpc;
  final void Function() _changed;
  String? tag;
  bool _reading = false;

  void read() {
    if (tag != null || _reading) return;
    _reading = true;
    readBtcTag(_rpc).then((value) {
      _reading = false;
      if (value == null) return;
      tag = value;
      _changed();
    });
  }
}

/// A BTC height and the blocks left until it.
String swapHeightLeft(int height, int? tip) => tip == null ? '$height' : '$height (${max(0, height - tip)} left)';

/// The text of a failed swap call, with the node's swap errors in words and its outpoints as `<txid>:<vout>`.
String swapErrorText(Object error) {
  final s = error
      .toString()
      .replaceFirst(RegExp(r'^Exception: '), '')
      // The transport's "[unknown] rpc error -1: " says nothing to the user.
      .replaceFirst(RegExp(r'^\[[a-z_]+\] '), '')
      .replaceFirst(RegExp(r'^rpc error -?\d+: '), '')
      // The node's generic UTXO errors still name outpoints as "regular <txid> <vout>".
      .replaceAllMapped(RegExp(r'\bregular (\S+) (\d+)\b'), (m) => '${m[1]}:${m[2]}');
  if (s.contains('BlockUnknown') || s.contains('not in CoinShift yet')) {
    return 'BTC block not in CoinShift yet: the wallet relays the headers and proves on its own';
  }
  final locked =
      RegExp(r'payout locked: (\d+) of (\d+)').firstMatch(s) ?? RegExp(r'confs: (\d+), need: (\d+)').firstMatch(s);
  if (locked != null) {
    return 'Payout unlocks (final) after ${int.parse(locked[2]!) - int.parse(locked[1]!)} more BTC confirmations';
  }
  if (s.contains('PayoutLocked')) return 'Payout unlocks (final) after more BTC confirmations';
  if (s.contains('AlreadyFinal') || s.contains('the swap is final')) {
    return 'This swap is final; nothing can change it';
  }
  return s;
}

/// One reservation: its state entry, its history entry, or both.
class SwapRowView {
  final SwapReservation? reservation;
  final SwapHistoryEntry? entry;

  SwapRowView({this.reservation, this.entry}) : assert(reservation != null || entry != null);

  // History statuses that say more than the state.
  static const _historyFirst = {
    SwapHistoryStatus.pendingL2,
    SwapHistoryStatus.proving,
    SwapHistoryStatus.paidOut,
    SwapHistoryStatus.reclaimed,
    SwapHistoryStatus.gone,
  };

  bool get _fromState => reservation != null && (entry == null || !_historyFirst.contains(entry!.status));

  String get id => reservation?.id ?? entry!.id;
  String get shortId => swapShortId(id);
  SwapTerms get terms => reservation?.terms ?? entry!.terms;
  int get escrowSats => reservation?.escrowSats ?? entry!.escrowSats;
  int get payDeadline => reservation?.payDeadline ?? entry!.payDeadline;
  int get timeoutAt => reservation?.timeoutAt ?? entry!.timeoutAt;
  String? get watchAddress => reservation?.watchAddress ?? entry?.watchAddress;
  bool get late => (reservation?.late ?? false) || (entry?.late ?? false);
  bool get reclaimable => reservation?.reclaimable ?? false;
  SwapBtcOutPoint? get paid => entry?.paid;

  SwapHistoryStatus get status {
    if (!_fromState) return entry!.status;
    return switch (reservation!.state) {
      SwapReservationState.reserved => SwapHistoryStatus.reserved,
      SwapReservationState.proven => SwapHistoryStatus.proven,
      SwapReservationState.notProven => SwapHistoryStatus.notProven,
      SwapReservationState.finalized => SwapHistoryStatus.finalized,
      SwapReservationState.unknown => SwapHistoryStatus.unknown,
    };
  }

  int get confirmations => _fromState ? (reservation!.proof?.confirmations ?? 0) : (entry!.confirmations ?? 0);
  int get minConfs => _fromState ? (reservation!.proof?.minConfs ?? terms.minConfs) : entry!.minConfs;
  String get displayState => _fromState ? reservation!.displayState : entry!.displayState;

  /// The pay deadline still matters: not yet proven, or the proof is pending or lost.
  bool get awaitsProof => const {
    SwapHistoryStatus.pendingL2,
    SwapHistoryStatus.reserved,
    SwapHistoryStatus.proving,
    SwapHistoryStatus.notProven,
  }.contains(status);

  /// Nothing can change the swap any more.
  bool get closed => const {
    SwapHistoryStatus.finalized,
    SwapHistoryStatus.paidOut,
    SwapHistoryStatus.reclaimed,
    SwapHistoryStatus.gone,
  }.contains(status);
}

/// Our reservations in [role], newest first, then the ones only in state.
List<SwapRowView> swapRows(List<SwapReservation> reservations, List<SwapHistoryEntry> history, SwapRole role) {
  final inState = {
    for (final r in reservations)
      if (r.roles.contains(role)) r.id: r,
  };
  return [
    for (final e in history)
      if (e.roles.contains(role)) SwapRowView(entry: e, reservation: inState.remove(e.id)),
    for (final r in inState.values) SwapRowView(reservation: r),
  ];
}

/// The taker's next step for [row], from its instructions [i] when known; [manualTip] when the user typed the BTC tip.
String swapNextAction(SwapRowView row, SwapPaymentInstructions? i, {bool regtest = false, bool manualTip = false}) {
  final action = _nextAction(row, i, regtest: regtest, manualTip: manualTip);
  return action.isEmpty ? action : action[0].toUpperCase() + action.substring(1);
}

String _nextAction(SwapRowView row, SwapPaymentInstructions? i, {required bool regtest, required bool manualTip}) {
  final n = row.minConfs;
  switch (row.status) {
    case SwapHistoryStatus.pendingL2:
      return 'wait for the next L2 block: the reservation is only in the mempool';
    case SwapHistoryStatus.reserved:
      return _reservedAction(row, i, regtest: regtest, manualTip: manualTip);
    case SwapHistoryStatus.proving:
      return 'proving: wait for the next L2 block';
    case SwapHistoryStatus.proven:
      return 'proven (${row.confirmations} of $n): final after $n confirmations; until then a BTC reorg can undo the '
          'proof';
    case SwapHistoryStatus.notProven:
      return 'not proven: the BTC block was replaced before finality; a new proof is submitted automatically';
    case SwapHistoryStatus.finalized:
      return 'final: the payout is yours; a BTC reorg can no longer change it';
    case SwapHistoryStatus.paidOut:
      return '';
    case SwapHistoryStatus.reclaimed:
      return 'reclaimed by the maker';
    case SwapHistoryStatus.gone:
      return 'gone: the reservation no longer exists';
    case SwapHistoryStatus.unknown:
      return 'unknown';
  }
}

String _reservedAction(SwapRowView row, SwapPaymentInstructions? i, {required bool regtest, required bool manualTip}) {
  if (i == null) return 'reserved';
  if (i.safeToPay) return 'Pay Now';
  final paid = i.paid ?? row.paid;
  if (paid != null) {
    if (manualTip || i.btcTipGuest == null) return '$swapAlreadyPaidReason$paid: prove';
    // The node cannot say whether the payment is mined yet, so no line claims a relay.
    final line = 'paid in $paid: the proof is sent automatically once the payment is in a BTC block CoinShift has';
    return regtest ? '$line; on regtest, use "Mine 1 BTC Block and Relay"' : line;
  }
  final reason = i.reason ?? '';
  if (reason.startsWith('wait ')) return 'wait ${max(0, i.l2BurialsNeeded - i.l2Burials)} more L2 blocks (or rush)';
  if (reason.contains('BTC blocks behind')) return 'Relay BTC Headers';
  return reason.isEmpty ? 'reserved' : reason;
}
