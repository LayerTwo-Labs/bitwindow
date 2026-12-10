import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;

/// What the BMM tab shows of one sidechain: its next block, the bids on it, and the auto-bidder.
class BmmRow {
  final String account;
  final String accountName;
  final int slot;
  final SailSVGAsset icon;

  /// False while the node of the chain does not run.
  final bool chainRunning;

  /// True while the auto-bidder runs.
  final bool bidding;

  /// The height of the sidechain block the round bids on, or null when unknown.
  final int? nextHeight;

  /// The mainchain height the round bids for, or null while no round is open.
  final int? mainHeight;
  final int bids;
  final int? ourBidSats;

  /// True when no bid of another bidder is higher than ours.
  final bool leads;
  final int maxBidSats;

  /// The fees the block collects, or null while no round is open.
  final int? blockWorthSats;
  final int wonToday;
  final int decidedToday;
  final String? error;

  const BmmRow({
    required this.account,
    required this.accountName,
    required this.slot,
    required this.icon,
    this.chainRunning = true,
    this.bidding = false,
    this.nextHeight,
    this.mainHeight,
    this.bids = 0,
    this.ourBidSats,
    this.leads = false,
    this.maxBidSats = 0,
    this.blockWorthSats,
    this.wonToday = 0,
    this.decidedToday = 0,
    this.error,
  });

  /// The row of a sidechain whose node does not run.
  const BmmRow.stopped({required this.account, required this.accountName, required this.slot, required this.icon})
    : chainRunning = false,
      bidding = false,
      nextHeight = null,
      mainHeight = null,
      bids = 0,
      ourBidSats = null,
      leads = false,
      maxBidSats = 0,
      blockWorthSats = null,
      wonToday = 0,
      decidedToday = 0,
      error = null;

  String get title {
    if (!chainRunning || mainHeight == null) {
      return 'No block to mine';
    }
    return nextHeight == null ? 'The next block is ready' : 'Block ${formatWithThousandSpacers(nextHeight!)} is ready';
  }

  String get subtitle {
    if (!chainRunning) {
      return '$accountName is not running';
    }
    if (mainHeight == null) {
      return 'Waits for a mainchain block';
    }
    return '$bids bid${bids == 1 ? '' : 's'} on the next mainchain block';
  }

  String get state {
    if (!bidding) {
      return 'Not bidding';
    }
    return ourBidSats != null && !leads ? 'Outbid' : 'Auto-bidding';
  }

  String get stateDetail {
    if (!chainRunning) {
      return 'Start $accountName to bid';
    }
    if (!bidding) {
      return 'Auto-bidding is off';
    }
    if (ourBidSats != null && leads) {
      return 'Your bid leads';
    }
    return 'Max bid ${satsText(maxBidSats)}';
  }

  SailStatusTone get tone {
    if (!bidding) {
      return SailStatusTone.neutral;
    }
    return ourBidSats != null && !leads ? SailStatusTone.warning : SailStatusTone.success;
  }

  /// The fees less our bid, or null while there is no bid or no round.
  int? get profitSats => ourBidSats == null || blockWorthSats == null ? null : blockWorthSats! - ourBidSats!;
}

/// "1 200 sats".
String satsText(int sats) => '${formatWithThousandSpacers(sats)} sats';

/// "+3 400 sats", or "-150 sats" for a loss.
String signedSatsText(int sats) => '${sats < 0 ? '-' : '+'}${satsText(sats.abs())}';

/// The BMM row of a running chain, read from its auto-bidder.
BmmRow bmmRow({
  required String account,
  required String accountName,
  required int slot,
  required SailSVGAsset icon,
  required BMMProvider bmm,
  required int? height,
  required DateTime now,
}) {
  final round = bmm.current;
  final ours = bmm.liveBid;
  final others = round?.otherBids ?? const <bmmpb.Bid>[];
  final today = DateTime(now.year, now.month, now.day);
  bool isToday(bmmpb.Round r) =>
      r.startedAtUnix > 0 && !DateTime.fromMillisecondsSinceEpoch(r.startedAtUnix.toInt() * 1000).isBefore(today);
  final decided = bmm.history.where((r) => isToday(r) && (r.result == 'won' || r.result == 'lost')).toList();
  return BmmRow(
    account: account,
    accountName: accountName,
    slot: slot,
    icon: icon,
    bidding: bmm.running,
    nextHeight: round == null || height == null ? null : height + 1,
    mainHeight: round == null ? null : round.prevMainHeight + 1,
    bids: bmm.currentBids.length,
    ourBidSats: ours?.bidSats.toInt(),
    leads: ours != null && others.every((b) => b.bidSats <= ours.bidSats),
    maxBidSats: bmm.maxBidSats,
    blockWorthSats: round?.blockWorthSats.toInt(),
    wonToday: decided.where((r) => r.result == 'won').length,
    decidedToday: decided.length,
    error: bmm.error ?? bmm.lastBidError,
  );
}
