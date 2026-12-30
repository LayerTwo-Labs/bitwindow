import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/utils/wallet_amount.dart';
import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

/// The status of a deposit or a withdrawal that no block holds.
const String unconfirmedStatus = 'Unconfirmed';

/// The key of the Bitcoin account. A sidechain account uses the registry key of its chain.
const String bitcoinAccountKey = 'bitcoin';

/// The name of the Bitcoin account.
const String bitcoinAccountName = 'Bitcoin';

/// The place that holds the coins of the chain [key]: "Bitcoin wallet" for Bitcoin, else the sidechain [name].
String chainPlaceName(String? key, String? name) => key == bitcoinAccountKey ? 'Bitcoin wallet' : name ?? '';

/// What one activity row did.
enum ActivityKind { deposit, withdrawal }

/// A withdrawal of a sidechain wallet, and what the mainchain knows about its bundle.
class WithdrawalFacts {
  /// The outpoint of the withdrawal output.
  final String outpoint;
  final String mainAddress;
  final int valueSats;
  final int mainFeeSats;

  /// The bundle hash in txid order, or null while the withdrawal waits for a bundle.
  final String? bundleId;
  final BundleStatus? bundleStatus;

  /// The mainchain height of the bundle.
  final int? bundleHeight;

  /// The mainchain height that paid the bundle, or null.
  final int? paidHeight;

  /// The votes of the bundle, or null when the mainchain does not vote on it.
  final int? votes;

  /// The votes a bundle needs, or 0 when the enforcer does not say.
  final int voteThreshold;

  /// False while no sidechain block holds the withdrawal.
  final bool confirmed;

  const WithdrawalFacts({
    required this.outpoint,
    required this.mainAddress,
    required this.valueSats,
    required this.mainFeeSats,
    this.bundleId,
    this.bundleStatus,
    this.bundleHeight,
    this.paidHeight,
    this.votes,
    this.voteThreshold = 0,
    this.confirmed = true,
  });

  /// The sidechain transaction that made the withdrawal.
  String get txid => outpoint.split(':').first;

  bool get paidOut => bundleStatus == BundleStatus.paidOut;

  @override
  bool operator ==(Object other) =>
      other is WithdrawalFacts &&
      other.outpoint == outpoint &&
      other.mainAddress == mainAddress &&
      other.valueSats == valueSats &&
      other.mainFeeSats == mainFeeSats &&
      other.bundleId == bundleId &&
      other.bundleStatus == bundleStatus &&
      other.bundleHeight == bundleHeight &&
      other.paidHeight == paidHeight &&
      other.votes == votes &&
      other.voteThreshold == voteThreshold &&
      other.confirmed == confirmed;

  @override
  int get hashCode => Object.hash(
    outpoint,
    mainAddress,
    valueSats,
    mainFeeSats,
    bundleId,
    bundleStatus,
    bundleHeight,
    paidHeight,
    votes,
    voteThreshold,
    confirmed,
  );
}

/// The history of one sidechain account.
class SidechainHistory {
  final String key;
  final String name;
  final int slot;

  /// The wallet transactions. The amount of each holds satoshis.
  final List<CoreTransaction> transactions;
  final List<WithdrawalFacts> withdrawals;

  /// True when the node answers, so a deposit it did not credit yet waits for it.
  final bool live;

  const SidechainHistory({
    required this.key,
    required this.name,
    required this.slot,
    this.transactions = const [],
    this.withdrawals = const [],
    this.live = true,
  });
}

/// One deposit or withdrawal of the wallet.
class ActivityItem {
  final String id;
  final ActivityKind kind;
  final String txid;

  /// The account the coins leave.
  final String account;
  final String accountName;

  /// The account the coins go to.
  final String? toAccount;
  final String? toAccountName;

  /// The amount the row moves, with no sign.
  final int amountSats;

  /// Null when the chain records no time.
  final DateTime? time;
  final bool pending;
  final String status;
  final String statusDetail;
  final SailStatusTone tone;
  final String note;

  /// The address the coins went to or came in on, when the chain names one.
  final String? address;

  /// The fee of the transaction on the chain of [account].
  final int feeSats;

  /// The fee a withdrawal pays on the mainchain.
  final int mainchainFeeSats;
  final WithdrawalFacts? withdrawal;

  /// The confirmations on the chain of [account].
  final int confirmations;

  /// The confirmations of the credit on the sidechain, for a credited deposit.
  final int? creditConfirmations;

  /// The sidechain slot of a deposit or a withdrawal.
  final int? slot;

  /// True for a deposit that L1 dropped.
  final bool dropped;

  const ActivityItem({
    required this.id,
    required this.kind,
    required this.txid,
    required this.account,
    required this.accountName,
    this.toAccount,
    this.toAccountName,
    required this.amountSats,
    required this.time,
    required this.pending,
    required this.status,
    this.statusDetail = '',
    required this.tone,
    this.note = '',
    this.address,
    this.feeSats = 0,
    this.mainchainFeeSats = 0,
    this.withdrawal,
    this.confirmations = 0,
    this.creditConfirmations,
    this.slot,
    this.dropped = false,
  });

  /// This withdrawal with the bundle and the state of [next], the same coins after a failed bundle.
  ActivityItem withBundleOf(ActivityItem next) => ActivityItem(
    id: id,
    kind: kind,
    txid: txid,
    account: account,
    accountName: accountName,
    toAccount: toAccount,
    toAccountName: toAccountName,
    amountSats: amountSats,
    time: time,
    pending: next.pending,
    status: next.status,
    statusDetail: next.statusDetail,
    tone: next.tone,
    note: note,
    address: address,
    feeSats: feeSats,
    mainchainFeeSats: mainchainFeeSats,
    withdrawal: next.withdrawal,
    confirmations: confirmations,
    slot: slot,
  );

  /// A withdrawal to an address that is not in this wallet.
  bool get leavesWallet => kind == ActivityKind.withdrawal && toAccount == null;

  /// The amount the wallet lost, negative, when the coins leave it; else the amount moved inside it.
  int get signedAmount => leavesWallet ? -amountSats : amountSats;

  String get title {
    if (note.isNotEmpty) {
      return note;
    }
    return switch (kind) {
      ActivityKind.deposit => 'Deposit to $toAccountName',
      ActivityKind.withdrawal when leavesWallet => 'Withdrawal',
      ActivityKind.withdrawal => 'Withdrawal to $toAccountName',
    };
  }

  /// The account cell: one name, or "from → to" when the coins stay in the wallet.
  String get accountLabel => leavesWallet ? accountName : '$accountName → $toAccountName';
}

/// [tx] counts as unknown time when the chain recorded none.
DateTime? _sidechainTime(CoreTransaction tx) =>
    tx.blocktime > 0 ? DateTime.fromMillisecondsSinceEpoch(tx.blocktime * 1000) : null;

/// The deposits and withdrawals in the history of the Bitcoin account and of each sidechain account, newest
/// first. A deposit and its credit, and a withdrawal and its payout, become one row. A withdrawal to an address
/// outside [ownAddresses] leaves the wallet. Null [ownAddresses] counts every address as own.
List<ActivityItem> mergeActivity({
  required List<WalletTransaction> bitcoin,
  required List<SidechainHistory> sidechains,
  Set<String>? ownAddresses,
}) {
  final out = <ActivityItem>[];
  final bySlot = {for (final chain in sidechains) chain.slot: chain};
  final payouts = groupBy(
    [
      for (final chain in sidechains)
        for (final w in chain.withdrawals)
          if (w.paidOut && (ownAddresses == null || ownAddresses.contains(w.mainAddress))) w,
    ],
    (WithdrawalFacts w) => w.bundleId ?? w.outpoint,
  ).values.toList();
  final usedPayouts = <List<WithdrawalFacts>>{};

  for (final tx in bitcoin) {
    if (tx.hasDepositRequest()) {
      out.add(_deposit(tx, bySlot[tx.depositRequest.slot], tx.depositRequest.slot));
      continue;
    }
    // One bundle pays every withdrawal in it with one transaction, and the wallet sums its own outputs.
    final payout = payouts.firstWhereOrNull(
      (bundle) =>
          !usedPayouts.contains(bundle) &&
          tx.sentSatoshi == 0 &&
          bundle.any((w) => w.mainAddress == tx.address) &&
          tx.receivedSatoshi.toInt() == bundle.fold(0, (sum, w) => sum + w.valueSats),
    );
    if (payout != null) {
      usedPayouts.add(payout);
    }
  }

  final paidToWallet = {
    for (final bundle in usedPayouts)
      for (final w in bundle) w.outpoint,
  };
  bool own(WithdrawalFacts w) =>
      ownAddresses == null || ownAddresses.contains(w.mainAddress) || paidToWallet.contains(w.outpoint);
  for (final chain in sidechains) {
    for (final w in chain.withdrawals) {
      final tx = chain.transactions.firstWhereOrNull((t) => t.txid == w.txid);
      out.add(_withdrawal(chain, w, tx, own: own(w)));
    }
  }

  out.sort(newestActivityFirst);
  return out;
}

/// Pending rows first, then newest first. A row with no time sorts as the newest.
int newestActivityFirst(ActivityItem a, ActivityItem b) {
  final at = a.time;
  final bt = b.time;
  if (at == null || bt == null) {
    return (at == null ? 0 : 1) - (bt == null ? 0 : 1);
  }
  return bt.compareTo(at);
}

/// The order of [newestActivityFirst], and then the newest bundle first. A move in no bundle sorts as the newest. The
/// node lists its withdrawals in a random order.
int newestMoveFirst(ActivityItem a, ActivityItem b) {
  final byTime = newestActivityFirst(a, b);
  if (byTime != 0) {
    return byTime;
  }
  final ah = a.withdrawal?.bundleHeight;
  final bh = b.withdrawal?.bundleHeight;
  if (ah != bh) {
    return ah == null
        ? -1
        : bh == null
        ? 1
        : bh.compareTo(ah);
  }
  return a.id.compareTo(b.id);
}

DateTime? _bitcoinTime(WalletTransaction tx) {
  if (!tx.confirmationTime.hasTimestamp() || tx.confirmationTime.timestamp.seconds == 0) {
    return null;
  }
  return tx.confirmationTime.timestamp.toDateTime().toLocal();
}

ActivityItem _deposit(WalletTransaction tx, SidechainHistory? chain, int slot) {
  final name = chain?.name ?? Sidechain.fromSlot(slot)?.name ?? 'Slot $slot';
  final credit = chain?.transactions.firstWhereOrNull((t) => t.txid == tx.txid);
  final fee = tx.feeSats.toInt();
  final amount = credit != null && credit.amount > 0 ? credit.amount.toInt() : -walletNetSats(tx) - fee;
  final String status;
  final String detail;
  final SailStatusTone tone;
  final bool pending;
  if (tx.abandoned || tx.notInMempool || tx.confirmations == 0) {
    status = transactionStatus(tx).startsWith('Deposit') ? unconfirmedStatus : transactionStatus(tx);
    detail = tx.abandoned || tx.notInMempool ? transactionStatusDetail(tx) : confirmationsText(tx.confirmations);
    tone = transactionTone(tx);
    pending = !tx.abandoned;
  } else if (credit != null) {
    pending = credit.confirmations == 0;
    status = pending ? 'Waits for $name' : 'Confirmed';
    detail = pending ? confirmationsText(tx.confirmations) : blocksText(credit.confirmations);
    tone = pending ? SailStatusTone.warning : SailStatusTone.success;
  } else if (chain != null && chain.live) {
    pending = true;
    status = 'Waits for $name';
    detail = confirmationsText(tx.confirmations);
    tone = SailStatusTone.warning;
  } else {
    pending = false;
    status = 'Confirmed';
    detail = confirmationsText(tx.confirmations);
    tone = SailStatusTone.success;
  }
  return ActivityItem(
    id: 'deposit:${tx.txid}',
    kind: ActivityKind.deposit,
    txid: tx.txid,
    account: bitcoinAccountKey,
    accountName: bitcoinAccountName,
    toAccount: chain?.key,
    toAccountName: name,
    amountSats: amount,
    time: _bitcoinTime(tx),
    pending: pending,
    status: status,
    statusDetail: detail,
    tone: tone,
    note: tx.note,
    address: tx.depositRequest.destination.isEmpty ? null : tx.depositRequest.destination,
    feeSats: fee,
    confirmations: tx.confirmations,
    creditConfirmations: credit?.confirmations,
    slot: slot,
    dropped: tx.abandoned || tx.notInMempool,
  );
}

ActivityItem _withdrawal(SidechainHistory chain, WithdrawalFacts w, CoreTransaction? tx, {required bool own}) {
  final bundle = w.bundleId;
  final String status;
  final String detail;
  final SailStatusTone tone;
  final bool pending;
  if (!w.confirmed || (tx != null && tx.confirmations == 0)) {
    status = unconfirmedStatus;
    detail = blocksText(0);
    tone = SailStatusTone.warning;
    pending = true;
  } else if (bundle == null) {
    status = 'Waits for a bundle';
    detail = tx == null ? '' : blocksText(tx.confirmations);
    tone = SailStatusTone.warning;
    pending = true;
  } else if (w.bundleStatus == BundleStatus.paidOut) {
    status = 'Paid out';
    detail = 'bundle ${shortId(bundle)}';
    tone = SailStatusTone.success;
    pending = false;
  } else if (w.bundleStatus == BundleStatus.failed) {
    status = 'Bundle failed';
    detail = 'bundle ${shortId(bundle)}';
    tone = SailStatusTone.error;
    pending = true;
  } else {
    status = 'In bundle';
    final votes = w.votes;
    detail = votes == null
        ? 'bundle ${shortId(bundle)}'
        : w.voteThreshold > 0
        ? '${formatWithThousandSpacers(votes)} / ${formatWithThousandSpacers(w.voteThreshold)} votes'
        : '${formatWithThousandSpacers(votes)} votes';
    tone = SailStatusTone.warning;
    pending = true;
  }
  return ActivityItem(
    id: 'withdrawal:${chain.key}:${w.outpoint}',
    kind: ActivityKind.withdrawal,
    txid: w.txid,
    account: chain.key,
    accountName: chain.name,
    toAccount: own ? bitcoinAccountKey : null,
    toAccountName: own ? bitcoinAccountName : null,
    amountSats: w.valueSats,
    time: tx == null ? null : _sidechainTime(tx),
    pending: pending,
    status: status,
    statusDetail: detail,
    tone: tone,
    address: w.mainAddress,
    feeSats: tx == null ? 0 : btcToSatoshi(tx.fee),
    mainchainFeeSats: w.mainFeeSats,
    withdrawal: w,
    confirmations: tx?.confirmations ?? 0,
    slot: chain.slot,
  );
}

/// One line of a grouped activity table: a group heading or an item.
class ActivityLine {
  final String? heading;
  final ActivityItem? item;

  const ActivityLine.heading(String this.heading) : item = null;

  const ActivityLine.item(ActivityItem this.item) : heading = null;

  String get id => heading == null ? item!.id : 'heading:$heading';
}

/// [items] under group headings: the pending rows first, then the rest by day and month, newest first. The rows with
/// no time count as today, or come last under [noTime].
List<ActivityLine> groupActivity(List<ActivityItem> items, DateTime now, {String? noTime}) {
  final order = noTime == null ? newestActivityFirst : newestMoveFirst;
  final pending = items.where((i) => i.pending).toList()..sort(order);
  final done = items.where((i) => !i.pending).toList()..sort(order);
  if (noTime != null) {
    mergeSort(done, compare: (a, b) => (a.time == null ? 1 : 0) - (b.time == null ? 1 : 0));
  }
  final out = <ActivityLine>[];
  if (pending.isNotEmpty) {
    out.add(const ActivityLine.heading('Pending'));
    out.addAll(pending.map(ActivityLine.item));
  }
  String? group;
  for (final item in done) {
    final next = item.time == null && noTime != null ? noTime : activityGroup(item.time, now);
    if (next != group) {
      group = next;
      out.add(ActivityLine.heading(next));
    }
    out.add(ActivityLine.item(item));
  }
  return out;
}

/// True when [item] matches [query] on its txid, address, note or title.
bool activityMatches(ActivityItem item, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) {
    return true;
  }
  return [
    item.txid,
    item.address ?? '',
    item.note,
    item.title,
    item.accountLabel,
  ].any((field) => field.toLowerCase().contains(q));
}

/// The activity as CSV, one row per item.
List<List<String>> activityCsvRows(List<ActivityItem> items) => [
  ['Date', 'Activity', 'Chain', 'Status', 'TXID', 'Address', 'Amount (sats)', 'Fee (sats)', 'Note'],
  for (final item in items)
    [
      item.time == null ? '' : DateFormat('yyyy-MM-dd HH:mm:ss').format(item.time!),
      item.title,
      item.accountLabel,
      item.statusDetail.isEmpty ? item.status : '${item.status} (${item.statusDetail})',
      item.txid,
      item.address ?? '',
      item.signedAmount.toString(),
      item.feeSats.toString(),
      item.note,
    ],
];
