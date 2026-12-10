import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// The withdrawal bundles of one sidechain, as the mainchain and the node tell them.
class ChainBundles {
  final String key;
  final String name;
  final int slot;
  final SailSVGAsset icon;

  /// Every bundle the mainchain saw, oldest first.
  final List<BundleRecord> bundles;

  /// The votes of each bundle the mainchain still votes on, by M6ID.
  final Map<String, int> votes;

  /// The votes a bundle needs to pay out, or 0 when the enforcer does not say.
  final int voteThreshold;

  /// The M6ID of the pending bundle with the most votes, or null.
  final String? leading;

  /// The bundle the node assembles, or null while the node did not answer.
  final pb.WithdrawalBundle? next;

  /// The withdrawals of each bundle the node knows, by M6ID.
  final Map<String, pb.WithdrawalBundle> contents;

  /// Why the node could not tell the withdrawals of a bundle, by M6ID.
  final Map<String, String> contentErrors;

  /// The withdrawals of this wallet.
  final List<WithdrawalFacts> mine;

  const ChainBundles({
    required this.key,
    required this.name,
    required this.slot,
    required this.icon,
    this.bundles = const [],
    this.votes = const {},
    this.voteThreshold = 0,
    this.leading,
    this.next,
    this.contents = const {},
    this.contentErrors = const {},
    this.mine = const [],
  });
}

/// The group heading a bundle row shows under.
enum BundleGroup { next, voting, done }

/// One row of the withdrawal explorer: the bundle a node assembles, or a bundle the mainchain saw.
class BundleRow {
  final String account;
  final String accountName;
  final int slot;
  final SailSVGAsset icon;
  final BundleGroup group;

  /// The M6ID in the byte order of the enforcer, or null for the bundle the node assembles.
  final String? m6id;
  final BundleStatus? status;

  /// The mainchain height the bundle went on the mainchain at.
  final int? height;
  final DateTime? time;
  final bool leading;
  final int? votes;
  final int voteThreshold;
  final pb.WithdrawalBundle? contents;
  final String? contentError;

  /// What the M6 transaction paid out, for a paid-out bundle.
  final BundlePayout? payout;

  /// The withdrawals of this wallet in the bundle.
  final int mine;

  const BundleRow({
    required this.account,
    required this.accountName,
    required this.slot,
    required this.icon,
    required this.group,
    this.m6id,
    this.status,
    this.height,
    this.time,
    this.leading = false,
    this.votes,
    this.voteThreshold = 0,
    this.contents,
    this.contentError,
    this.payout,
    this.mine = 0,
  });

  String get id => m6id ?? 'next:$account';

  /// The bundle hash in txid order, as a sidechain node shows it.
  String? get hash => m6id == null ? null : txidOrder(m6id!);

  String get title => hash == null ? 'Next bundle' : walletShortId(hash!);

  String get subtitle =>
      height == null ? 'Not on the mainchain yet' : 'Mainchain block ${formatWithThousandSpacers(height!)}';

  int? get withdrawalCount =>
      payout?.count ?? (contents != null && contents!.present ? contents!.withdrawals.length : null);

  int? get valueSats =>
      payout?.totalSats ?? (contents != null && contents!.present ? contents!.totalValueSats.toInt() : null);

  String get statusLabel => switch (group) {
    BundleGroup.next => 'Assembling',
    _ => switch (status) {
      BundleStatus.paidOut => 'Paid out',
      BundleStatus.failed => 'Failed',
      _ => leading ? 'Leading' : 'Waits for votes',
    },
  };

  /// "1 506 / 6 048 votes", "4 withdrawals" or "Too few votes".
  String get statusDetail {
    if (group == BundleGroup.next) {
      final count = withdrawalCount;
      return count == null ? '' : withdrawalsText(count);
    }
    return switch (status) {
      BundleStatus.failed => 'Too few votes',
      BundleStatus.paidOut => voteThreshold > 0 ? '${votesText(voteThreshold, voteThreshold)} votes' : '',
      _ => votes == null ? '' : '${votesText(votes!, voteThreshold)} votes',
    };
  }

  SailStatusTone get tone => switch (group) {
    BundleGroup.next => SailStatusTone.neutral,
    _ => switch (status) {
      BundleStatus.paidOut => SailStatusTone.success,
      BundleStatus.failed => SailStatusTone.error,
      _ => SailStatusTone.warning,
    },
  };
}

/// "4 withdrawals", in the singular for one.
String withdrawalsText(int count) => '${formatWithThousandSpacers(count)} withdrawal${count == 1 ? '' : 's'}';

/// "1 506 / 6 048", or "1 506 of 6 048" with [of], or the votes alone when the threshold is unknown.
String votesText(int votes, int threshold, {bool of = false}) => threshold > 0
    ? '${formatWithThousandSpacers(votes)} ${of ? 'of' : '/'} ${formatWithThousandSpacers(threshold)}'
    : formatWithThousandSpacers(votes);

/// The rows of the withdrawal explorer: the bundle each node assembles, then the bundles in voting, then the decided
/// bundles, newest first.
List<BundleRow> bundleRows(List<ChainBundles> chains) {
  final next = <BundleRow>[];
  final voting = <BundleRow>[];
  final done = <BundleRow>[];
  for (final chain in chains) {
    final assembling = chain.next;
    if (assembling != null && assembling.present && assembling.withdrawals.isNotEmpty) {
      next.add(
        BundleRow(
          account: chain.key,
          accountName: chain.name,
          slot: chain.slot,
          icon: chain.icon,
          group: BundleGroup.next,
          contents: assembling,
          mine: chain.mine.where((w) => w.bundleId == null || w.bundleId == assembling.m6id).length,
        ),
      );
    }
    for (final bundle in chain.bundles) {
      final hash = txidOrder(bundle.m6id);
      BundlePayout? payout;
      String? error = chain.contentErrors[bundle.m6id];
      if (bundle.transactionHex.isNotEmpty) {
        try {
          payout = bundlePayout(bundle.transactionHex);
        } on FormatException catch (e) {
          error = 'Cannot read the M6 transaction: ${e.message}';
        }
      }
      final row = BundleRow(
        account: chain.key,
        accountName: chain.name,
        slot: chain.slot,
        icon: chain.icon,
        group: bundle.status == BundleStatus.pending ? BundleGroup.voting : BundleGroup.done,
        m6id: bundle.m6id,
        status: bundle.status,
        height: bundle.height,
        time: bundle.time,
        leading: bundle.m6id == chain.leading,
        votes: chain.votes[bundle.m6id],
        voteThreshold: chain.voteThreshold,
        contents: chain.contents[bundle.m6id],
        contentError: error,
        payout: payout,
        mine: chain.mine.where((w) => w.bundleId == hash).length,
      );
      (row.group == BundleGroup.voting ? voting : done).add(row);
    }
  }
  voting.sort((a, b) {
    if (a.leading != b.leading) {
      return a.leading ? -1 : 1;
    }
    final byVotes = (b.votes ?? 0).compareTo(a.votes ?? 0);
    return byVotes != 0 ? byVotes : (b.height ?? 0).compareTo(a.height ?? 0);
  });
  done.sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));
  return [...next, ...voting, ...done];
}

/// The heading of [group].
String bundleGroupLabel(BundleGroup group) => switch (group) {
  BundleGroup.next => 'Next bundles',
  BundleGroup.voting => 'In voting',
  BundleGroup.done => 'Done',
};

/// [rows] with a heading line before each group, as the table shows them.
List<({String? heading, BundleRow? row})> groupBundleRows(List<BundleRow> rows) {
  final out = <({String? heading, BundleRow? row})>[];
  BundleGroup? current;
  for (final row in rows) {
    if (row.group != current) {
      current = row.group;
      out.add((heading: bundleGroupLabel(row.group), row: null));
    }
    out.add((heading: null, row: row));
  }
  return out;
}
