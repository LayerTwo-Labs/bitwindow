import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/utils/wallet_amount.dart';
import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

/// The key of the Bitcoin account. A sidechain account uses the registry key of its chain.
const String bitcoinAccountKey = 'bitcoin';

/// The name of the Bitcoin account.
const String bitcoinAccountName = 'Bitcoin';

/// The place that holds the coins of the chain [key]: "Bitcoin wallet" for Bitcoin, else the sidechain [name].
String chainPlaceName(String? key, String? name) => key == bitcoinAccountKey ? 'Bitcoin wallet' : name ?? '';

/// What one activity row did.
enum ActivityKind { received, sent, miningReward, deposit, withdrawal }

extension ActivityKindLabel on ActivityKind {
  /// The name of the kind in the type filter.
  String get filterLabel => switch (this) {
    ActivityKind.received => 'Received',
    ActivityKind.sent => 'Sent',
    ActivityKind.miningReward => 'Mining rewards',
    ActivityKind.deposit => 'Deposits',
    ActivityKind.withdrawal => 'Withdrawals',
  };
}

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

  /// The votes of the bundle, or null when the mainchain does not vote on it.
  final int? votes;

  /// The votes a bundle needs, or 0 when the enforcer does not say.
  final int voteThreshold;

  const WithdrawalFacts({
    required this.outpoint,
    required this.mainAddress,
    required this.valueSats,
    required this.mainFeeSats,
    this.bundleId,
    this.bundleStatus,
    this.bundleHeight,
    this.votes,
    this.voteThreshold = 0,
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
      other.votes == votes &&
      other.voteThreshold == voteThreshold;

  @override
  int get hashCode => Object.hash(
    outpoint,
    mainAddress,
    valueSats,
    mainFeeSats,
    bundleId,
    bundleStatus,
    bundleHeight,
    votes,
    voteThreshold,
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

/// One row of the merged activity of all accounts.
class ActivityItem {
  final String id;
  final ActivityKind kind;
  final String txid;

  /// The account the row belongs to. For a move, the account the coins leave.
  final String account;
  final String accountName;

  /// For a move, the account the coins go to.
  final String? toAccount;
  final String? toAccountName;

  /// What the row did to [account]. A move holds the amount it moves, with no sign.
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

  /// The Bitcoin transaction of the row, when it has one.
  final WalletTransaction? bitcoinTransaction;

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
    this.bitcoinTransaction,
  });

  bool get isMove => kind == ActivityKind.deposit || kind == ActivityKind.withdrawal;

  /// A withdrawal to an address that is not in this wallet.
  bool get leavesWallet => kind == ActivityKind.withdrawal && toAccount == null;

  /// True when the amount has no sign in the view of [accountKey]: a move inside the wallet, seen by all accounts.
  bool unsigned(String? accountKey) => accountKey == null && isMove && !leavesWallet;

  bool touches(String accountKey) => account == accountKey || toAccount == accountKey;

  /// The amount as [accountKey] sees it: what it gained, or lost when negative. Null [accountKey] gives the
  /// view of all accounts, where a move has no sign.
  int signedAmount([String? accountKey]) {
    if (leavesWallet) {
      return -amountSats;
    }
    if (!isMove || accountKey == null) {
      return amountSats;
    }
    return accountKey == account ? -amountSats : amountSats;
  }

  /// The title of the row in the view of [accountKey], or of all accounts when null.
  String title([String? accountKey]) {
    if (note.isNotEmpty) {
      return note;
    }
    return switch (kind) {
      ActivityKind.received => 'Received',
      ActivityKind.sent => 'Sent',
      ActivityKind.miningReward => 'Mining reward',
      ActivityKind.deposit when accountKey != null && accountKey == toAccount => 'Deposit from $accountName',
      ActivityKind.deposit => 'Deposit to $toAccountName',
      ActivityKind.withdrawal when leavesWallet => 'Withdrawal',
      ActivityKind.withdrawal when accountKey != null && accountKey == toAccount => 'Withdrawal from $accountName',
      ActivityKind.withdrawal => 'Withdrawal to $toAccountName',
    };
  }

  /// The account cell: one name, or "from → to" for a move.
  String get accountLabel => isMove && !leavesWallet ? '$accountName → $toAccountName' : accountName;

  /// The address cell in the view of [accountKey].
  String addressLabel(String accountKey) {
    if (kind == ActivityKind.deposit) {
      return accountKey == account ? chainPlaceName(toAccount, toAccountName) : chainPlaceName(account, accountName);
    }
    return address ?? '';
  }
}

/// [tx] counts as unknown time when the chain recorded none.
DateTime? _sidechainTime(CoreTransaction tx) =>
    tx.blocktime > 0 ? DateTime.fromMillisecondsSinceEpoch(tx.blocktime * 1000) : null;

String blocksText(int blocks) => '${formatWithThousandSpacers(blocks)} block${blocks == 1 ? '' : 's'}';

/// Merges the history of the Bitcoin account and of each sidechain account into one list, newest first. A
/// deposit and its credit, and a withdrawal and its payout, become one move row. A withdrawal to an address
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
      continue;
    }
    out.add(_bitcoinItem(tx));
  }

  final depositTxids = {
    for (final tx in bitcoin)
      if (tx.hasDepositRequest()) '${tx.depositRequest.slot}:${tx.txid}',
  };
  final paidToWallet = {
    for (final bundle in usedPayouts)
      for (final w in bundle) w.outpoint,
  };
  bool own(WithdrawalFacts w) =>
      ownAddresses == null || ownAddresses.contains(w.mainAddress) || paidToWallet.contains(w.outpoint);
  for (final chain in sidechains) {
    final byTxid = groupBy(chain.withdrawals, (WithdrawalFacts w) => w.txid);
    final seenWithdrawals = <String>{};
    for (final tx in chain.transactions) {
      if (depositTxids.contains('${chain.slot}:${tx.txid}')) {
        continue;
      }
      final withdrawals = byTxid[tx.txid];
      if (withdrawals != null) {
        for (final w in withdrawals) {
          seenWithdrawals.add(w.outpoint);
          out.add(_withdrawal(chain, w, tx, own: own(w)));
        }
        continue;
      }
      out.add(_sidechainItem(chain, tx));
    }
    for (final w in chain.withdrawals) {
      if (!seenWithdrawals.contains(w.outpoint)) {
        out.add(_withdrawal(chain, w, null, own: own(w)));
      }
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

DateTime? _bitcoinTime(WalletTransaction tx) {
  if (!tx.confirmationTime.hasTimestamp() || tx.confirmationTime.timestamp.seconds == 0) {
    return null;
  }
  return tx.confirmationTime.timestamp.toDateTime().toLocal();
}

ActivityItem _bitcoinItem(WalletTransaction tx) {
  final net = walletNetSats(tx);
  final immature = tx.immature;
  return ActivityItem(
    id: '$bitcoinAccountKey:${tx.txid}',
    kind: tx.coinbase ? ActivityKind.miningReward : (net > 0 ? ActivityKind.received : ActivityKind.sent),
    txid: tx.txid,
    account: bitcoinAccountKey,
    accountName: bitcoinAccountName,
    amountSats: net,
    time: _bitcoinTime(tx),
    pending: tx.confirmations == 0 && !tx.abandoned,
    status: immature ? 'Maturing ${tx.confirmations}/${tx.maturityConfirmations}' : transactionStatus(tx),
    statusDetail: transactionStatusDetail(tx),
    tone: transactionTone(tx),
    note: tx.note,
    address: tx.address.isEmpty ? null : tx.address,
    feeSats: net < 0 ? tx.feeSats.toInt() : 0,
    confirmations: tx.confirmations,
    bitcoinTransaction: tx,
  );
}

ActivityItem _deposit(WalletTransaction tx, SidechainHistory? chain, int slot) {
  final name = chain?.name ?? 'slot $slot';
  final credit = chain?.transactions.firstWhereOrNull((t) => t.txid == tx.txid);
  final fee = tx.feeSats.toInt();
  final amount = credit != null && credit.amount > 0 ? credit.amount.toInt() : -walletNetSats(tx) - fee;
  final String status;
  final String detail;
  final SailStatusTone tone;
  final bool pending;
  if (tx.abandoned || tx.notInMempool || tx.confirmations == 0) {
    status = transactionStatus(tx).startsWith('Deposit') ? 'Unconfirmed' : transactionStatus(tx);
    detail = transactionStatusDetail(tx);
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
    bitcoinTransaction: tx,
  );
}

ActivityItem _withdrawal(SidechainHistory chain, WithdrawalFacts w, CoreTransaction? tx, {required bool own}) {
  final bundle = w.bundleId;
  final String status;
  final String detail;
  final SailStatusTone tone;
  final bool pending;
  if (tx != null && tx.confirmations == 0) {
    status = 'Unconfirmed';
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
    detail = 'bundle ${walletShortId(bundle)}';
    tone = SailStatusTone.success;
    pending = false;
  } else if (w.bundleStatus == BundleStatus.failed) {
    status = 'Bundle failed';
    detail = 'bundle ${walletShortId(bundle)}';
    tone = SailStatusTone.error;
    pending = true;
  } else {
    status = 'In bundle';
    final votes = w.votes;
    detail = votes == null
        ? 'bundle ${walletShortId(bundle)}'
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
  );
}

ActivityItem _sidechainItem(SidechainHistory chain, CoreTransaction tx) {
  final sats = tx.amount.toInt();
  final pending = tx.confirmations == 0;
  return ActivityItem(
    id: '${chain.key}:${tx.txid}:${tx.vout}',
    kind: sats > 0 ? ActivityKind.received : ActivityKind.sent,
    txid: tx.txid,
    account: chain.key,
    accountName: chain.name,
    amountSats: sats,
    time: _sidechainTime(tx),
    pending: pending,
    status: pending ? 'Unconfirmed' : 'Confirmed',
    statusDetail: blocksText(tx.confirmations),
    tone: pending ? SailStatusTone.warning : SailStatusTone.success,
    address: tx.address.isEmpty ? null : tx.address,
    feeSats: sats < 0 ? btcToSatoshi(tx.fee) : 0,
    confirmations: tx.confirmations,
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

/// The group heading of a row from [time]: Today, Yesterday, or the month.
String activityGroup(DateTime? time, DateTime now) {
  if (time == null) {
    return 'Today';
  }
  final day = DateTime(time.year, time.month, time.day);
  final today = DateTime(now.year, now.month, now.day);
  final days = today.difference(day).inDays;
  if (days <= 0) {
    return 'Today';
  }
  if (days == 1) {
    return 'Yesterday';
  }
  return DateFormat(time.year == now.year ? 'MMMM' : 'MMMM yyyy').format(time);
}

/// [items] under group headings: the pending rows first, then the rest by day and month, newest first.
List<ActivityLine> groupActivity(List<ActivityItem> items, DateTime now) {
  final pending = items.where((i) => i.pending).toList()..sort(newestActivityFirst);
  final done = items.where((i) => !i.pending).toList()..sort(newestActivityFirst);
  final out = <ActivityLine>[];
  if (pending.isNotEmpty) {
    out.add(const ActivityLine.heading('Pending'));
    out.addAll(pending.map(ActivityLine.item));
  }
  String? group;
  for (final item in done) {
    final next = activityGroup(item.time, now);
    if (next != group) {
      group = next;
      out.add(ActivityLine.heading(next));
    }
    out.add(ActivityLine.item(item));
  }
  return out;
}

/// The date line of an activity row: Today, or the day and month.
String activityRowDate(DateTime time, DateTime now) {
  if (time.year == now.year && time.month == now.month && time.day == now.day) {
    return 'Today';
  }
  return walletRowDate(time);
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
    item.title(),
    item.accountLabel,
  ].any((field) => field.toLowerCase().contains(q));
}

/// The activity as CSV, one row per item, with amounts as [accountKey] sees them, or all accounts when null.
List<List<String>> activityCsvRows(List<ActivityItem> items, {String? accountKey}) => [
  ['Date', 'Activity', 'Chain', 'Status', 'TXID', 'Address', 'Amount (sats)', 'Fee (sats)', 'Note'],
  for (final item in items)
    [
      item.time == null ? '' : DateFormat('yyyy-MM-dd HH:mm:ss').format(item.time!),
      item.title(accountKey),
      item.accountLabel,
      item.statusDetail.isEmpty ? item.status : '${item.status} (${item.statusDetail})',
      item.txid,
      item.address ?? '',
      item.signedAmount(accountKey).toString(),
      item.feeSats.toString(),
      item.note,
    ],
];
