import 'dart:math';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/utils/transaction_search.dart';
import 'package:bitwindow/utils/wallet_amount.dart';
import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// What one row of an Activity page did to the wallet of its chain.
enum ActivityEntryType {
  sent('Sent'),
  received('Received'),
  deposit('Deposits'),
  withdrawal('Withdrawals');

  /// The name of the filter.
  final String label;

  const ActivityEntryType(this.label);
}

/// One row of the Activity page of a chain.
class ActivityEntry {
  final String id;
  final ActivityEntryType type;
  final String title;

  /// The state of a pending row. Null shows the time.
  final String? state;

  /// The change of the balance of the chain, in sats.
  final int sats;

  /// Null when the chain records no time.
  final DateTime? time;
  final bool pending;

  /// True for a transaction the chain dropped.
  final bool muted;

  /// The coins go to or come from another chain.
  final bool crossChain;

  /// The transaction timestamps a file.
  final bool timestamp;

  /// The L1 transaction, or null.
  final WalletTransaction? tx;

  /// The transaction of a sidechain wallet, or null.
  final CoreTransaction? chainTx;

  /// The deposit or the withdrawal, or null.
  final ActivityItem? move;

  /// True for a transaction that left the wallet before a block took it.
  final bool gone;

  const ActivityEntry({
    required this.id,
    required this.type,
    required this.title,
    this.state,
    required this.sats,
    required this.time,
    this.pending = false,
    this.muted = false,
    this.crossChain = false,
    this.timestamp = false,
    this.tx,
    this.chainTx,
    this.move,
    this.gone = false,
  });

  /// True for a transaction that no block holds.
  bool get unconfirmed => (tx?.confirmations ?? chainTx?.confirmations ?? _depositConfirmations) == 0;

  int? get _depositConfirmations => move?.kind == ActivityKind.deposit ? move!.confirmations : null;

  /// This entry after its transaction left the wallet.
  ActivityEntry asGone() => ActivityEntry(
    id: id,
    type: type,
    title: title,
    sats: sats,
    time: time,
    muted: true,
    crossChain: crossChain,
    timestamp: timestamp,
    tx: tx == null ? null : (tx!.deepCopy()..abandoned = true),
    chainTx: chainTx,
    move: move,
    gone: true,
  );

  String get address => tx?.address ?? move?.address ?? chainTx?.address ?? '';

  int get confirmations => tx?.confirmations ?? chainTx?.confirmations ?? move?.confirmations ?? 0;

  String get txid => tx?.txid ?? move?.txid ?? chainTx?.txid ?? '';

  SailSVGAsset get icon => timestamp
      ? SailSVGAsset.clock
      : crossChain
      ? SailSVGAsset.arrowRightLeft
      : sats > 0
      ? SailSVGAsset.arrowDown
      : SailSVGAsset.arrowUp;

  /// The second line: the state, else the clock of today and yesterday, else the day.
  String detail(DateTime now) {
    final time = this.time;
    if (state case final state?) {
      return state;
    }
    if (time == null) {
      return '';
    }
    return activityTime(time, now);
  }

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || title.toLowerCase().contains(q)) {
      return true;
    }
    final amount = normalizeSearchText(query).replaceFirst(RegExp('^[-−]'), '');
    // An amount with a sign finds only that direction.
    if (RegExp(r'^[-−+][\d\s.,]*\d').hasMatch(q) && double.tryParse(amount) != null) {
      return q.startsWith('+') == sats > 0 && _holdsAmount(amount);
    }
    return (tx != null && transactionMatchesSearch(tx!, query)) ||
        (move != null && moveMatches(move!, query)) ||
        (tx?.addressLabel.toLowerCase().contains(q) ?? false) ||
        txid.contains(q) ||
        (chainTx?.address.toLowerCase().contains(q) ?? false) ||
        (amount.isNotEmpty && _holdsAmount(amount));
  }

  /// The amounts that this entry shows, with and without its fee.
  Set<int> get _amounts => {
    sats.abs(),
    if (tx case final tx?) ...[
      (tx.receivedSatoshi - tx.sentSatoshi).toInt().abs(),
      for (final payment in tx.payments) payment.amountSats.toInt().abs(),
    ],
    if (chainTx case final tx?) paidSats(sats, ownFeeSats(tx)),
    if (move case final move?) move.amountSats.abs(),
  };

  bool _holdsAmount(String text) => _amounts.any(
    (amount) => '$amount'.contains(text) || satoshiToBTC(amount).toStringAsFixed(8).contains(text),
  );
}

/// True when [query] finds [move], also by its address as the active network writes it.
bool moveMatches(ActivityItem move, String query) =>
    activityMatches(move, query) ||
    displayAddress(move.address ?? '').toLowerCase().contains(query.trim().toLowerCase());

DateTime? _txTime(WalletTransaction tx) =>
    tx.confirmationTime.hasTimestamp() && tx.confirmationTime.timestamp.seconds != 0
    ? tx.confirmationTime.timestamp.toDateTime().toLocal()
    : null;

/// The state of an L1 row that shows it in place of its time, or null.
String? _txState(WalletTransaction tx) {
  if (tx.abandoned || tx.notInMempool || tx.immature) {
    return transactionStatus(tx);
  }
  if (tx.confirmations > 0) {
    return null;
  }
  return tx.hasBmmBid() ? transactionStatus(tx) : confirmationsText(0);
}

/// [history] with one row for a withdrawal that a failed bundle gave back. The chain lists the returned coin as a
/// withdrawal of its own, whose TXID is the id of that bundle. A new bundle of the same coins can have the same id. The
/// row shows a failure of the miners until the coin is in a new bundle. The rows stand in [newestMoveFirst] order.
List<ActivityItem> followReturns(List<ActivityItem> history) {
  final moves = history.sorted(newestMoveFirst);
  final returned = <String>{};
  ActivityItem? returnOf(ActivityItem move) {
    final w = move.withdrawal!;
    if (w.bundleId == null) {
      return null;
    }
    final next = moves.firstWhereOrNull(
      (other) =>
          other.id != move.id &&
          other.slot == move.slot &&
          other.withdrawal != null &&
          sameM6id(other.withdrawal!.txid, w.bundleId!) &&
          other.address == move.address &&
          other.amountSats == move.amountSats &&
          other.mainchainFeeSats == move.mainchainFeeSats &&
          !returned.contains(other.id),
    );
    if (next != null) {
      returned.add(next.id);
    }
    return next;
  }

  final rows = <ActivityItem>[];
  for (final move in moves) {
    var row = move;
    if (move.withdrawal != null && !_isReturn(move, moves)) {
      for (var next = returnOf(move); next != null; next = returnOf(next)) {
        if (next.withdrawal!.bundleId != null || row.withdrawal!.bundleStatus != BundleStatus.failed) {
          row = move.withBundleOf(next);
        }
      }
    }
    rows.add(row);
  }
  return [
    for (final row in rows)
      if (!returned.contains(row.id)) row,
  ];
}

/// True when [move] spends the coin that a failed bundle in [moves] gave back.
bool _isReturn(ActivityItem move, List<ActivityItem> moves) => moves.any(
  (other) =>
      other.id != move.id &&
      other.slot == move.slot &&
      other.withdrawal?.bundleId != null &&
      sameM6id(other.withdrawal!.bundleId!, move.withdrawal!.txid),
);

/// The L1 transaction that paid each bundle of [moves], by txid: the one in the block of the payout that pays its sum
/// to one of its addresses.
Map<String, List<ActivityItem>> _payouts(List<WalletTransaction> transactions, List<ActivityItem> moves) {
  final bundles = groupBy(
    moves.where((move) => !move.leavesWallet && (move.withdrawal?.paidOut ?? false)),
    (ActivityItem move) => move.withdrawal!.bundleId ?? move.id,
  ).values;
  final incoming = transactions.where((tx) => tx.sentSatoshi == 0 && tx.confirmations > 0 && !tx.abandoned);
  final out = <String, List<ActivityItem>>{};
  for (final bundle in bundles) {
    final sats = bundle.map((move) => move.amountSats).sum;
    final tx = incoming.firstWhereOrNull(
      (tx) =>
          !out.containsKey(tx.txid) &&
          tx.confirmationTime.height == bundle.first.withdrawal!.paidHeight &&
          walletNetSats(tx) == sats &&
          bundle.any((move) => move.address == tx.address),
    );
    if (tx != null) {
      out[tx.txid] = bundle;
    }
  }
  return out;
}

/// The withdrawals of [moves], a result of [followReturns], that are on their way to the L1 wallet.
List<ActivityItem> withdrawalsOnTheWayIn(List<ActivityItem> moves) => [
  for (final move in moves)
    if (move.kind == ActivityKind.withdrawal && move.pending && !move.leavesWallet) move,
];

/// The Activity of the L1 wallet, with the withdrawals that are on their way to it. [moves] names the sidechain of a deposit and of a paid withdrawal.
/// [timestamps] holds the transactions that timestamp a file.
List<ActivityEntry> l1Entries(
  List<WalletTransaction> transactions,
  List<ActivityItem> moves, {
  Set<String> timestamps = const {},
}) {
  final deposits = {
    for (final move in moves)
      if (move.kind == ActivityKind.deposit) move.txid: move,
  };
  final payouts = _payouts(transactions, moves);
  final out = [
    for (final move in withdrawalsOnTheWayIn(moves))
      ActivityEntry(
        id: move.id,
        type: ActivityEntryType.withdrawal,
        title: move.note.isNotEmpty ? move.note : 'Withdrawal from ${move.accountName}',
        state: moveState(move),
        sats: move.amountSats,
        time: move.time,
        pending: true,
        crossChain: true,
        move: move,
      ),
  ];
  for (final tx in transactions) {
    final deposit = deposits[tx.txid];
    final net = walletNetSats(tx);
    final payout = payouts[tx.txid];
    final noted = tx.note.isNotEmpty;
    out.add(
      ActivityEntry(
        id: 'tx:${tx.txid}',
        type: deposit != null || tx.hasDepositRequest()
            ? ActivityEntryType.deposit
            : payout != null
            ? ActivityEntryType.withdrawal
            : net > 0
            ? ActivityEntryType.received
            : ActivityEntryType.sent,
        title: noted
            ? tx.note
            : deposit != null
            ? deposit.title
            : tx.hasDepositRequest()
            ? 'Deposit to Slot ${tx.depositRequest.slot}'
            : payout != null
            ? 'Withdrawal from ${payout.first.accountName}'
            : tx.hasBmmBid()
            ? 'BMM Bid'
            : timestamps.contains(tx.txid)
            ? 'Timestamped a File'
            : transactionDirection(tx),
        state: deposit != null && deposit.pending ? deposit.status : _txState(tx),
        sats: net,
        time: _txTime(tx),
        pending: !tx.abandoned && (tx.confirmations == 0 || (deposit?.pending ?? false)),
        muted: tx.abandoned,
        crossChain: deposit != null || payout != null || tx.hasDepositRequest(),
        timestamp: timestamps.contains(tx.txid),
        tx: tx,
        move: deposit,
      ),
    );
  }
  return out;
}

/// The state of a deposit or a withdrawal that is on its way, such as "1 506 of 6 048 votes".
String moveState(ActivityItem move) {
  final w = move.withdrawal;
  if (w == null) {
    return move.status;
  }
  if (w.bundleStatus == BundleStatus.failed) {
    return 'Waits for a new bundle';
  }
  final votes = w.votes;
  return w.bundleId == null || votes == null || w.voteThreshold <= 0
      ? move.status
      : '${formatWithThousandSpacers(votes)} of ${formatWithThousandSpacers(w.voteThreshold)} votes';
}

/// The Activity of the sidechain wallet in [slot], from its [transactions] and the [moves] of the slot.
List<ActivityEntry> chainEntries(List<CoreTransaction> transactions, List<ActivityItem> moves, int slot) {
  final own = moves.where((move) => move.slot == slot).toList();
  final covered = {for (final move in own) move.txid};
  final byId = {for (final tx in transactions) tx.txid: tx};
  final l1 = activeTicker.name;
  final firstOf = <String, String>{};
  for (final move in own) {
    firstOf.putIfAbsent(move.txid, () => move.id);
  }
  int payout(ActivityItem move) => move.amountSats + move.mainchainFeeSats;
  int withdrawnSats(ActivityItem move) {
    // The withdrawals of one transaction pay its fee one time.
    if (firstOf[move.txid] != move.id) {
      return -payout(move);
    }
    final others = own.where((other) => other.txid == move.txid && other.id != move.id).map(payout).sum;
    // An index leaves the withdrawal output in the wallet, so its amount counts only the fees.
    return min((byId[move.txid]?.amount.toInt() ?? 0) + others, -(payout(move) + move.feeSats));
  }

  return [
    for (final move in own)
      ActivityEntry(
        id: move.id,
        type: move.kind == ActivityKind.deposit ? ActivityEntryType.deposit : ActivityEntryType.withdrawal,
        title: move.note.isNotEmpty
            ? move.note
            : move.kind == ActivityKind.deposit
            ? 'Deposit from $l1'
            : 'Withdrawal to $l1',
        state: move.time != null && move.tone == SailStatusTone.success ? null : moveState(move),
        sats: move.kind == ActivityKind.deposit ? move.amountSats : withdrawnSats(move),
        time: move.time,
        pending: move.pending,
        muted: !move.pending && move.tone != SailStatusTone.success,
        crossChain: true,
        chainTx: byId[move.txid],
        move: move,
      ),
    for (final tx in transactions)
      if (!covered.contains(tx.txid))
        ActivityEntry(
          id: 'tx:${tx.txid}:${tx.vout}',
          type: tx.category == 'deposit'
              ? ActivityEntryType.deposit
              : tx.category == 'withdrawal'
              ? ActivityEntryType.withdrawal
              : tx.amount < 0
              ? ActivityEntryType.sent
              : ActivityEntryType.received,
          crossChain: const {'deposit', 'withdrawal'}.contains(tx.category),
          title: chainTransactionTitle(tx),
          state: chainTransactionState(tx),
          sats: tx.amount.toInt(),
          time: chainTransactionTime(tx),
          pending: tx.confirmations == 0,
          chainTx: tx,
        ),
  ];
}

/// The entries that pass the filters.
List<ActivityEntry> filterEntries(
  List<ActivityEntry> entries, {
  String query = '',
  ActivityEntryType? type,
  ({DateTime start, DateTime end})? range,
}) => [
  for (final entry in entries)
    if ((type == null || entry.type == type) &&
        (range == null || (entry.time != null && isInDateRange(entry.time!, range))) &&
        entry.matches(query))
      entry,
];

/// What sorts the rows of an Activity page.
enum ActivitySort {
  date('Date'),
  title('Title'),
  status('Status'),
  txid('TXID'),
  address('Address'),
  amount('Amount');

  final String label;

  const ActivitySort(this.label);
}

/// A row with no time counts as the oldest.
int _byTime(ActivityEntry a, ActivityEntry b) => switch ((a.time, b.time)) {
  (final at?, final bt?) => at.compareTo(bt),
  (null, null) => 0,
  (null, _) => -1,
  (_, null) => 1,
};

/// [entries] in the order of [sort]. Equal rows stand newest first.
List<ActivityEntry> sortEntries(List<ActivityEntry> entries, ActivitySort sort, {required bool ascending}) {
  int order(ActivityEntry a, ActivityEntry b) => switch (sort) {
    ActivitySort.date => _byTime(a, b),
    ActivitySort.title => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    ActivitySort.status => a.confirmations.compareTo(b.confirmations),
    ActivitySort.txid => a.txid.compareTo(b.txid),
    ActivitySort.address => a.address.compareTo(b.address),
    ActivitySort.amount => a.sats.abs().compareTo(b.sats.abs()),
  };
  final sorted = [...entries];
  mergeSort(
    sorted,
    compare: (a, b) {
      final compared = ascending ? order(a, b) : order(b, a);
      return compared == 0 ? _byTime(b, a) : compared;
    },
  );
  return sorted;
}

/// [entries] under headings: the pending rows, then the rest by day and month, newest first.
List<(String, List<ActivityEntry>)> groupEntries(List<ActivityEntry> entries, DateTime now) {
  int newest(ActivityEntry a, ActivityEntry b) => _byTime(b, a);

  final pending = entries.where((e) => e.pending).toList();
  mergeSort(pending, compare: newest);
  final done = entries.where((e) => !e.pending).toList();
  mergeSort(done, compare: newest);
  return [
    if (pending.isNotEmpty) ('Pending', pending),
    for (final MapEntry(:key, :value) in groupBy(
      done,
      (ActivityEntry e) => e.time == null ? noTimeGroup : activityGroup(e.time, now),
    ).entries)
      (key, value),
  ];
}

/// The id of the row that took the place of the row [id] after a fee increase. [replaced] holds the new TXID of each
/// old one.
String replacedId(String id, bool Function(String id) known, Map<String, String> replaced) {
  final seen = <String>{};
  var at = id;
  while (!known(at) && seen.add(at)) {
    final cut = at.indexOf(':');
    final next = replaced[at.substring(cut + 1)];
    if (next == null) {
      return id;
    }
    at = '${at.substring(0, cut)}:$next';
  }
  return at;
}

/// Empty for a deposit, whose only fee has its own column.
String _payoutFee(ActivityItem? move) => switch (move?.mainchainFeeSats ?? 0) {
  0 => '',
  final fee => '$fee',
};

/// The sidechain fees of a CSV in sats, one time for the withdrawals of one transaction. A fee of 0 is not known,
/// since a node that lists its own coins tells none.
List<String> _csvFees(Iterable<({String txid, int fee})> rows) {
  final counted = <String>{};
  return [for (final row in rows) row.fee == 0 || !counted.add(row.txid) ? '' : '${row.fee}'];
}

/// The deposits and withdrawals as CSV rows, with a header and both fees.
List<List<String>> movesCsvRows(List<ActivityItem> moves) {
  final fees = _csvFees([for (final move in moves) (txid: move.txid, fee: move.feeSats)]);
  return [
    for (final (i, row) in activityCsvRows(moves).indexed)
      [
        ...row.take(7),
        i == 0 ? row[7] : fees[i - 1],
        i == 0 ? 'Mainchain fee (sats)' : _payoutFee(moves[i - 1]),
        ...row.skip(8),
      ],
  ];
}

/// The entries as CSV rows, with a header.
List<List<String>> entriesCsvRows(List<ActivityEntry> entries) {
  final fees = _csvFees([
    for (final e in entries) (txid: e.txid, fee: e.move?.feeSats ?? (e.chainTx == null ? 0 : ownFeeSats(e.chainTx!))),
  ]);
  return [
    ['Date', 'Activity', 'Status', 'TXID', 'Address', 'Amount (sats)', 'Fee (sats)', 'Mainchain fee (sats)', 'Note'],
    for (final (i, e) in entries.indexed)
      [
        e.time == null ? '' : DateFormat('yyyy-MM-dd HH:mm:ss').format(e.time!),
        e.title,
        e.state ?? 'Confirmed',
        e.txid,
        e.move?.address ?? e.chainTx?.address ?? '',
        e.sats.toString(),
        fees[i],
        _payoutFee(e.move),
        e.move?.note ?? e.chainTx?.comment ?? '',
      ],
  ];
}
