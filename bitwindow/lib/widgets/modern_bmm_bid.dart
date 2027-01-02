import 'dart:async';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_home.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;

enum BidStatus { waiting, won, lost }

/// A BMM bid (a BIP 301 M8 transaction) for one L1 block.
class ShownBid {
  final String txid;
  final int slot;

  /// The sidechain block hash (h*) that the bid holds.
  final String criticalHash;
  final int feeSats;

  /// Zero when the size is unknown.
  final int vsize;
  final DateTime? firstSeen;
  final BidStatus status;

  /// The height of the L1 block that the bid is for.
  final int targetHeight;

  const ShownBid({
    required this.txid,
    required this.slot,
    required this.criticalHash,
    required this.feeSats,
    required this.vsize,
    required this.firstSeen,
    required this.status,
    required this.targetHeight,
  });
}

/// The bids among the latest transactions, by txid, and every bid of their blocks, by slot and block height.
class BlockBids {
  final Map<String, ShownBid> byTxid;
  final Map<(int, int), List<ShownBid>> byBlock;

  const BlockBids(this.byTxid, this.byBlock);

  static const empty = BlockBids({}, {});

  /// Every bid for the block of [bid], in the order of the server.
  List<ShownBid> blockOf(ShownBid bid) => byBlock[(bid.slot, bid.targetHeight)] ?? [bid];
}

/// One L1 block that bids can be for: its parent, and the block itself once it is on the chain.
typedef BidRound = ({String prevHash, int height, String? blockHash});

/// Reads the bids for the next block and for the blocks of [txs]. A bid in a block won, a bid for the next block
/// waits, and every other bid for a block lost.
Future<BlockBids> readBlockBids({
  required List<RecentTransaction> txs,
  required List<Block> blocks,
  required List<(int, BinaryType)> chains,
  required Future<List<bmmpb.Bid>> Function(BinaryType chain, String prevHash) listBids,
  required Future<List<bmmpb.BlockBid>> Function(String blockHash) listBlockBids,
}) async {
  final tip = blocks.isEmpty ? null : blocks.reduce((a, b) => a.height >= b.height ? a : b);
  if (tip == null || chains.isEmpty) {
    return BlockBids.empty;
  }
  final byHash = {for (final b in blocks) b.hash: b};
  final rounds = <BidRound>[
    (prevHash: tip.hash, height: tip.height + 1, blockHash: null),
    for (final hash in {for (final tx in txs) tx.blockHash}.where(byHash.containsKey))
      (prevHash: byHash[hash]!.previousBlockHash, height: byHash[hash]!.height, blockHash: hash),
  ];
  final txById = {for (final tx in txs) tx.txid: tx};
  ShownBid shown(String txid, int slot, String criticalHash, int feeSats, BidStatus status, int height) {
    final tx = txById[txid];
    return ShownBid(
      txid: txid,
      slot: slot,
      criticalHash: criticalHash,
      feeSats: tx?.feeSats.toInt() ?? feeSats,
      vsize: tx?.virtualSize ?? 0,
      firstSeen: tx?.time.toDateTime(),
      status: status,
      targetHeight: height,
    );
  }

  final byBlock = <(int, int), List<ShownBid>>{};
  await Future.wait([
    for (final round in rounds)
      () async {
        final won = switch (round.blockHash) {
          final hash? => await listBlockBids(hash),
          null => const <bmmpb.BlockBid>[],
        };
        final seen = await Future.wait([for (final (_, chain) in chains) listBids(chain, round.prevHash)]);
        for (final (i, (slot, _)) in chains.indexed) {
          final bids = seen[i];
          final winners = {
            for (final bid in won)
              if (bid.slot == slot) bid.txid: bid,
          };
          final list = [
            for (final bid in winners.values)
              shown(bid.txid, slot, bid.criticalHash, bid.bidSats.toInt(), BidStatus.won, round.height),
            for (final bid in bids)
              if (!winners.containsKey(bid.txid))
                shown(
                  bid.txid,
                  slot,
                  bid.criticalHash,
                  bid.bidSats.toInt(),
                  round.blockHash == null ? BidStatus.waiting : BidStatus.lost,
                  round.height,
                ),
          ];
          if (list.isNotEmpty) {
            byBlock[(slot, round.height)] = list;
          }
        }
      }(),
  ]);
  return BlockBids({
    for (final list in byBlock.values)
      for (final bid in list)
        if (txById.containsKey(bid.txid)) bid.txid: bid,
  }, byBlock);
}

/// The sidechains that bids can be for, by slot.
List<(int, BinaryType)> bidChains() => [
  for (final (slot, chain) in GetIt.I.get<SidechainProvider>().sidechains.indexed)
    if (chain != null)
      if (Sidechain.fromSlot(slot)?.type case final type?) (slot, type),
];

/// The block bids among the latest transactions, read again on each change of the list and every 10 seconds.
class BlockBidsViewModel extends BaseViewModel {
  static const refreshInterval = Duration(seconds: 10);

  BlockchainProvider get _blockchain => GetIt.I.get<BlockchainProvider>();
  OrchestratorBmmRPC get _bmm => GetIt.I.get<OrchestratorRPC>().bmm;

  BlockBids bids = BlockBids.empty;
  String? readError;
  Timer? _timer;
  bool _reading = false;
  bool _readAgain = false;

  BlockBidsViewModel() {
    _blockchain.recentChanged.addListener(_changed);
    unawaited(fetch());
    _timer = Timer.periodic(refreshInterval, (_) => unawaited(fetch()));
  }

  void _changed() => unawaited(fetch());

  /// Reads the bids. A call during a read starts one more read after it, so an older answer never replaces a
  /// newer one.
  Future<void> fetch() async {
    if (_reading) {
      _readAgain = true;
      return;
    }
    _reading = true;
    try {
      do {
        _readAgain = false;
        await _read();
      } while (_readAgain && !disposed);
    } finally {
      _reading = false;
    }
  }

  Future<void> _read() async {
    try {
      final next = await readBlockBids(
        txs: _blockchain.recentTransactions,
        blocks: _blockchain.blocks,
        chains: bidChains(),
        listBids: (chain, prevHash) => _bmm.listBids(sidechain: chain, prevMainHash: prevHash),
        listBlockBids: _bmm.listBlockBids,
      );
      if (disposed) {
        return;
      }
      bids = next;
      readError = null;
    } catch (e) {
      if (disposed) {
        return;
      }
      readError = errorText(e);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _blockchain.recentChanged.removeListener(_changed);
    super.dispose();
  }
}

const bmmCopy = (
  rowLabel: 'Block bid',
  rowStatusNext: 'For next block',
  sheetTitle: 'Block bid',
  explainerHeading: 'How sidechain bids work',
  bodyWaiting: 'This bid pays main-chain miners to include a sidechain block in the next block. Only one bid per sidechain wins, usually the highest fee. Losing bids never confirm and pay no fee.',
  bodyWon: 'Main-chain miners picked this bid and included its sidechain block in the main chain. Its fee paid the miner, and rival bids for this block can never confirm.',
  labelWinner: 'Winning bid',
  labelThis: 'This bid',
  labelOther: 'Other bid',
  statusInBlock: 'In block',
  statusLost: 'Did not win',
  statusWaiting: 'Waiting',
  detailSidechain: 'Sidechain',
  detailSidechainBlock: 'Sidechain block',
  detailFeeRate: 'Fee rate',
  detailFirstSeen: 'First seen',
  detailTxid: 'Transaction ID',
);

/// The fee of [bid] as a rate, or as an amount when its size is unknown.
String bidFeeRate(ShownBid bid) {
  if (bid.vsize == 0) {
    return '${bid.feeSats} ${bid.feeSats == 1 ? activeTicker.subunitSingular : activeTicker.subunit}';
  }
  final rate = bid.feeSats / bid.vsize;
  return '${rate.toStringAsFixed(rate < 10 ? 1 : 0)} ${activeTicker.feeRate}';
}

String bidRowTitle(String sidechain) => '${bmmCopy.rowLabel} · $sidechain';

/// The status under the fee rate of a bid row. Null for a won bid, which shows its block as other rows do.
String? bidRowStatus(ShownBid bid) => switch (bid.status) {
  BidStatus.waiting => bmmCopy.rowStatusNext,
  BidStatus.lost => 'Lost block ${formatWithThousandSpacers(bid.targetHeight)}',
  BidStatus.won => null,
};

String bidHeroTitle(ShownBid bid, String sidechain) =>
    '$sidechain · ${switch (bid.status) {
      BidStatus.waiting => 'Waiting',
      BidStatus.won => 'Won',
      BidStatus.lost => 'Lost',
    }}';

String bidHeroSubtitle(ShownBid bid) => 'Bid for block ${formatWithThousandSpacers(bid.targetHeight)}';

String bidsHeading(ShownBid bid, String sidechain) =>
    '$sidechain bids for block ${formatWithThousandSpacers(bid.targetHeight)}';

/// The body of the explainer. Null for a lost bid with no winning bid: the copy has no text for a block that took
/// no bid of the sidechain.
String? bidExplainer(ShownBid bid, String sidechain, ShownBid? winner) => switch (bid.status) {
  BidStatus.waiting => bmmCopy.bodyWaiting,
  BidStatus.won => bmmCopy.bodyWon,
  BidStatus.lost when winner != null =>
    'Each main-chain block includes at most one $sidechain block. This bid offered ${formatSatoshis(bid.feeSats)} '
        'for block ${formatWithThousandSpacers(bid.targetHeight).replaceAll(' ', '\u00a0')}, but another won with '
        '${formatSatoshis(winner.feeSats)}.\n\nLosing bids never confirm, so no fee is paid and the coins stay with '
        'the miner. The network drops them after about two weeks.',
  BidStatus.lost => null,
};

typedef BidEntry = ({ShownBid bid, String label, String status, bool faded, bool current});

/// The winning bid, then the opened bid, then the other bids in the order of the server.
List<BidEntry> bidEntries(List<ShownBid> bids, ShownBid opened) {
  final current = bids.firstWhereOrNull((b) => b.txid == opened.txid) ?? opened;
  final others = [
    for (final b in bids)
      if (b.txid != current.txid) b,
  ];
  final winner = others.firstWhereOrNull((b) => b.status == BidStatus.won);
  BidEntry entry(ShownBid bid, String label, bool faded) => (
    bid: bid,
    label: label,
    status: switch (bid.status) {
      BidStatus.waiting => bmmCopy.statusWaiting,
      BidStatus.won => bmmCopy.statusInBlock,
      BidStatus.lost => bmmCopy.statusLost,
    },
    faded: faded,
    current: bid.txid == current.txid,
  );
  return [
    if (current.status == BidStatus.won) entry(current, bmmCopy.labelWinner, false),
    if (winner != null) entry(winner, bmmCopy.labelWinner, false),
    if (current.status != BidStatus.won) entry(current, bmmCopy.labelThis, false),
    for (final b in others)
      if (b != winner) entry(b, bmmCopy.labelOther, true),
  ];
}

/// "5 minutes ago", or "just now" under a minute.
String timeAgo(DateTime date, DateTime now) {
  final seconds = now.difference(date).inSeconds.clamp(0, 1 << 62);
  for (final (size, name) in const [
    (86400 * 365, 'year'),
    (86400 * 30, 'month'),
    (86400, 'day'),
    (3600, 'hour'),
    (60, 'minute'),
  ]) {
    if (seconds >= size) {
      final n = seconds ~/ size;
      return '$n $name${n == 1 ? '' : 's'} ago';
    }
  }
  return 'just now';
}

BinaryType _chainOf(int slot) => Sidechain.fromSlot(slot)?.type ?? BinaryType.BINARY_TYPE_UNSPECIFIED;

/// A block bid in the latest transactions. [blockText] shows under the fee rate of a won bid.
class BidRow extends StatelessWidget {
  final ShownBid bid;
  final DateTime time;
  final String blockText;
  final Future<void> Function() onTap;

  const BidRow({super.key, required this.bid, required this.time, required this.blockText, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final chain = _chainOf(bid.slot);
    return Opacity(
      opacity: bid.status == BidStatus.lost ? 0.55 : 1,
      child: ModernRow(
        leading: ModernIconCircle(icon: chainRailIcon(chain), color: chainColor(chain)),
        title: bidRowTitle(chainName(bid.slot)),
        subtitle: eventTime(time),
        trailing: ModernAmount(bidFeeRate(bid), bidRowStatus(bid) ?? blockText),
        onTap: onTap,
      ),
    );
  }
}

/// One block bid: its state, how bids work, the bids for its block and its details.
class BidPanel extends StatefulWidget {
  final ShownBid bid;
  final BlockBidsViewModel model;
  final Future<void> Function() close;

  const BidPanel({super.key, required this.bid, required this.model, required this.close});

  @override
  State<BidPanel> createState() => _BidPanelState();
}

class _BidPanelState extends State<BidPanel> {
  late ShownBid _opened = widget.bid;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final colors = SailTheme.of(context).colors;
      final block = widget.model.bids.blockOf(_opened);
      final entries = bidEntries(block, _opened);
      final bid = entries.firstWhereOrNull((e) => e.current)?.bid ?? _opened;
      final sidechain = chainName(bid.slot);
      final chain = _chainOf(bid.slot);
      final explainer = bidExplainer(bid, sidechain, block.firstWhereOrNull((b) => b.status == BidStatus.won));
      return ModernPanel(
        title: bmmCopy.sheetTitle,
        close: widget.close,
        children: [
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: ModernIconCircle(icon: chainRailIcon(chain), color: chainColor(chain), size: 56),
          ),
          const SizedBox(height: 20),
          ModernText(bidHeroTitle(bid, sidechain), size: 28, maxLines: 2),
          const SizedBox(height: 4),
          ModernText(bidHeroSubtitle(bid), color: colors.textSecondary),
          if (explainer != null) ...[
            const SizedBox(height: 20),
            Container(
              key: const ValueKey('bid_explainer'),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  ModernText(bmmCopy.explainerHeading, bold: true),
                  ModernText(explainer, size: 14, maxLines: 20),
                ],
              ),
            ),
          ],
          ModernGroupTitle(bidsHeading(bid, sidechain)),
          if (widget.model.readError case final error?) ModernCardError(error),
          for (final e in entries)
            Opacity(
              opacity: e.faded ? 0.55 : 1,
              child: ModernRow(
                key: ValueKey('bid_${e.bid.txid}'),
                title: e.label,
                subtitle: shortId(e.bid.txid),
                trailing: ModernAmount(bidFeeRate(e.bid), e.status),
                onTap: e.current ? null : () async => setState(() => _opened = e.bid),
                dim: false,
              ),
            ),
          const SizedBox(height: 16),
          ModernValueRow(bmmCopy.detailSidechain, '$sidechain · slot ${bid.slot}'),
          ModernValueRow(bmmCopy.detailSidechainBlock, shortId(bid.criticalHash)),
          ModernValueRow(bmmCopy.detailFeeRate, bidFeeRate(bid)),
          if (bid.firstSeen case final seen?) ModernValueRow(bmmCopy.detailFirstSeen, timeAgo(seen, DateTime.now())),
          ModernValueRow(
            bmmCopy.detailTxid,
            shortId(bid.txid),
            onTap: () async => openUrl(Uri.parse(mempoolTxUrl(bid.txid, GetIt.I.get<BitcoinConfProvider>().network))),
          ),
        ],
      );
    },
  );
}

/// The latest L1 transactions of the mempool sheet. A block bid shows as a bid row that opens its bid panel.
class LatestTransactions extends StatelessWidget {
  final List<RecentTransaction> transactions;
  final String? error;

  const LatestTransactions({super.key, required this.transactions, required this.error});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BlockBidsViewModel>.reactive(
    viewModelBuilder: () => BlockBidsViewModel(),
    builder: (context, model, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ModernGroupTitle('Latest Transactions'),
        if (error ?? model.readError case final error?) ModernCardError(error),
        if (transactions.isEmpty && error == null) const ModernEmpty('No transactions yet'),
        for (final tx in transactions) _row(context, model, tx),
      ],
    ),
  );

  Widget _row(BuildContext context, BlockBidsViewModel model, RecentTransaction tx) {
    final blockText = tx.confirmedInBlock == 0 ? 'Waits' : 'Block ${formatWithThousandSpacers(tx.confirmedInBlock)}';
    if (model.bids.byTxid[tx.txid] case final bid?) {
      return BidRow(
        key: ValueKey('bid_row_${tx.txid}'),
        bid: bid,
        time: tx.time.toDateTime(),
        blockText: blockText,
        onTap: () => ModernColumns.step(context, (context, close) => BidPanel(bid: bid, model: model, close: close)),
      );
    }
    return ModernRow(
      icon: SailSVGAsset.arrowRightLeft,
      accent: tx.confirmedInBlock == 0,
      title: shortHash(tx.txid),
      subtitle: eventTime(tx.time.toDateTime()),
      trailing: ModernAmount(feeText(tx), blockText),
      onTap: () async => showRecentTransaction(context, tx),
    );
  }
}
