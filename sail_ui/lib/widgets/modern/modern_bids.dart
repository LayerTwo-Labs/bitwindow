import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/pages/sidechains/bmm_tab.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;

/// [sats] in the smallest unit of the network, such as "20 000 szats".
String bidSatsText(int sats) => '${groupDigits(sats)} ${activeTicker.subunit}';

/// A bid as a row, with [status] under it.
class _BidRow extends StatelessWidget {
  final bmmpb.Bid bid;
  final String status;
  final Color? color;
  final Future<void> Function() onTap;

  const _BidRow({required this.bid, required this.status, this.color, required this.onTap});

  @override
  Widget build(BuildContext context) => ModernRow(
    icon: bid.isOurs ? SailSVGAsset.wallet : SailSVGAsset.layers,
    title: bidSatsText(bid.bidSats.toInt()),
    subtitle: bid.isOurs ? 'You' : null,
    trailing: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 150),
      child: ModernText(status, size: 14, color: color, align: TextAlign.end, maxLines: 2),
    ),
    onTap: onTap,
  );
}

/// Every bid for the next block, the highest first.
class ModernNextBids extends StatelessWidget {
  final BMMViewModel model;
  final Future<void> Function() close;

  const ModernNextBids({super.key, required this.model, required this.close});

  /// [bid] at the end of its round and what it came to, or null while the round has no result.
  ({bmmpb.Bid bid, String status})? _endOf(bmmpb.Bid bid) {
    final round = model.bmmProvider.history.firstWhereOrNull((r) => r.prevMainHash == bid.prevMainHash);
    if (bid.txid.isEmpty || round == null || !const {'won', 'lost', 'skipped'}.contains(round.result)) {
      return null;
    }
    return (bid: round.ourBids.firstWhereOrNull((b) => b.txid == bid.txid) ?? bid, status: _statusAtEnd(bid, round));
  }

  String _statusAtEnd(bmmpb.Bid bid, bmmpb.Round round) {
    if (round.ourBids.any((b) => b.txid == bid.txid && (b.state == 'failed' || lostWin(round, b)))) {
      return bidStateFailed;
    }
    if (round.winnerTxid == bid.txid) {
      return bidStateConnected;
    }
    if (round.ourBids.any((b) => b.txid == bid.txid && b.replacedByTxid.isNotEmpty)) {
      return 'Replaced';
    }
    return round.winnerTxid.isEmpty && bid.isOurs && round.result == 'won' ? bidStateConnected : bidStateNotIncluded;
  }

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final bids = model.bmmProvider.currentBids;
    // A bid that no miner can take does not outbid the others.
    List<bmmpb.Bid> live(List<bmmpb.Bid> bids) => [
      for (final bid in bids)
        if (bid.replacedByTxid.isEmpty && bid.state != 'failed') bid,
    ];
    String status(bmmpb.Bid bid, List<bmmpb.Bid> bids) =>
        bid.replacedByTxid.isEmpty ? model.bidStatus(bid, live(bids)) : 'Replaced';
    return ModernPanel(
      title: 'Bids on Next Block',
      close: close,
      children: [
        ModernText(
          'Every bid for slot ${model.slot} in the mainchain mempool, highest first.',
          size: 14,
          maxLines: 3,
          color: colors.textSecondary,
        ),
        const SizedBox(height: 8),
        if (bids.isEmpty) const ModernEmpty('No bids yet'),
        for (final bid in bids)
          _BidRow(
            bid: bid,
            status: status(bid, bids),
            color: model.bidStatusColor(bid, live(bids), colors),
            onTap: () async {
              // The round of the bid can end while its panel is open.
              var last = (bid: bid, status: status(bid, bids));
              final opened = model.bmmProvider.current?.prevMainHash;
              ModernPanelStack.of(context).push(
                (context) => ListenableBuilder(
                  listenable: model.bmmProvider,
                  builder: (context, _) {
                    final now = model.bmmProvider.currentBids;
                    // A bid that failed has no TXID and does not change.
                    if (bid.txid.isNotEmpty) {
                      if (now.firstWhereOrNull((b) => b.txid == bid.txid) case final current?) {
                        last = (bid: current, status: status(current, now));
                      } else if (_endOf(bid) case final end?) {
                        last = end;
                      } else if (model.bmmProvider.current case final round? when round.prevMainHash != opened) {
                        last = (bid: last.bid, status: 'Round over');
                      }
                    }
                    return _BidPanel(model: model, bid: last.bid, status: last.status, close: close);
                  },
                ),
              );
            },
          ),
      ],
    );
  }
}

/// One bid, with every field of it.
class _BidPanel extends StatelessWidget {
  final BMMViewModel model;
  final bmmpb.Bid bid;
  final String status;
  final Future<void> Function() close;

  const _BidPanel({required this.model, required this.bid, required this.status, required this.close});

  @override
  Widget build(BuildContext context) {
    Widget hash(String label, String value) => ModernValueRow(
      label,
      value.isEmpty ? '—' : shortId(value),
      onTap: value.isEmpty ? null : () => copyValue(context, label, value),
    );
    return ModernPanel(
      title: 'Bid',
      close: close,
      footer: bid.txid.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                ModernButton('View in Explorer', onPressed: () => openUrl(Uri.parse(model.txUrl(bid.txid)))),
                if (bid.replacedByTxid.isNotEmpty)
                  ModernButton(
                    'View the Replacement',
                    secondary: true,
                    onPressed: () => openUrl(Uri.parse(model.txUrl(bid.replacedByTxid))),
                  ),
              ],
            ),
      children: [
        ModernValueRow('Bid', bidSatsText(bid.bidSats.toInt())),
        if (bid.isOurs) const ModernValueRow('Bidder', 'You'),
        ModernValueRow('Status', status),
        hash('Sidechain Block (h*)', bid.criticalHash),
        hash('Previous Mainchain Block', bid.prevMainHash),
        hash('TXID', bid.txid),
        if (bid.error.isNotEmpty) ModernCardError(bid.error),
      ],
    );
  }
}

/// The past bids of the user, newest first.
List<HistoricBid> modernBidHistory(BMMViewModel model) =>
    historicBids(model.bmmProvider.current, model.bmmProvider.history, taken: true);

/// What the bids of the user came to.
class ModernBidHistory extends StatelessWidget {
  final BMMViewModel model;
  final Future<void> Function() close;

  const ModernBidHistory({super.key, required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final rows = modernBidHistory(model);
    return ModernPanel(
      title: 'Bid History',
      close: close,
      menuItems: rows.isEmpty
          ? null
          : () => [
              SailMenuItem(
                onSelected: () => model.bmmProvider.clearHistory(),
                child: SailText.primary13('Clear History'),
              ),
            ],
      children: [
        if (model.bmmError case final error?) ModernCardError(error),
        if (rows.isEmpty) const ModernEmpty('No bids yet'),
        for (final row in rows)
          ModernRow(
            icon: switch (row.state) {
              bidStateConnected => SailSVGAsset.check,
              bidStateWaiting => SailSVGAsset.clock,
              _ => SailSVGAsset.x,
            },
            accent: row.state == bidStateWaiting,
            title: row.state,
            subtitle: 'Bid ${bidSatsText(row.bidSats)}',
            trailing: row.profitSats == null
                ? null
                : ModernAmount(
                    profitLabel(row.profitSats),
                    '${activeTicker.subunit} profit',
                    color: profitColor(row.profitSats, colors),
                  ),
            onTap: () async =>
                ModernPanelStack.of(context).push((context) => _HistoricBidPanel(model: model, bid: row, close: close)),
          ),
      ],
    );
  }
}

/// One bid of the past, which follows the changes of its round.
class _HistoricBidPanel extends StatelessWidget {
  final BMMViewModel model;
  final HistoricBid bid;
  final Future<void> Function() close;

  const _HistoricBidPanel({required this.model, required this.bid, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model.bmmProvider,
    builder: (context, _) =>
        _panel(context, modernBidHistory(model).firstWhereOrNull((row) => row.prevMainHash == bid.prevMainHash) ?? bid),
  );

  Widget _panel(BuildContext context, HistoricBid bid) {
    Widget link(String label, String value, String Function(String) url) => ModernValueRow(
      label,
      value.isEmpty ? '—' : '${shortId(value)} ›',
      onTap: value.isEmpty ? null : () => openUrl(Uri.parse(url(value))),
    );
    return ModernPanel(
      title: 'Bid',
      close: close,
      footer: ModernButton(
        'All Bids for This Block',
        onPressed: () async =>
            ModernPanelStack.of(context)
                .push((context) => _RoundBids(model: model, prevMainHash: bid.prevMainHash, close: close)),
      ),
      children: [
        ModernValueRow('State', bid.state),
        ModernValueRow('Bid', bidSatsText(bid.bidSats)),
        ModernValueRow('Block Fees', bidSatsText(bid.blockFeesSats)),
        ModernValueRow(
          'Profit',
          bid.profitSats == null ? '—' : '${profitLabel(bid.profitSats)} ${activeTicker.subunit}',
        ),
        link('Mainchain TXID', bid.txid, model.txUrl),
        link('Mainchain Block', bid.mainchainBlock, model.blockUrl),
      ],
    );
  }
}

/// What [bid] came to in [round].
String _outcomeOf(bmmpb.Bid bid, bmmpb.Round round) {
  if (bid.isOurs && (bid.state == 'failed' || lostWin(round, bid))) {
    return bidStateFailed;
  }
  if (bid.txid.isNotEmpty && bid.txid == round.winnerTxid) {
    return 'Won';
  }
  if (bid.replacedByTxid.isNotEmpty) {
    return 'Replaced';
  }
  final winnerHash = round.winnerTxid.isEmpty && bid.criticalHash.isNotEmpty;
  return winnerHash && bid.criticalHash == round.winnerCriticalHash ? 'Won' : 'Lost';
}

/// Every bid for one block of the past.
class _RoundBids extends StatefulWidget {
  final BMMViewModel model;
  final String prevMainHash;
  final Future<void> Function() close;

  const _RoundBids({required this.model, required this.prevMainHash, required this.close});

  @override
  State<_RoundBids> createState() => _RoundBidsState();
}

class _RoundBidsState extends State<_RoundBids> {
  late final Future<bmmpb.Round> _round = widget.model.bmmProvider.roundBids(widget.prevMainHash);

  @override
  Widget build(BuildContext context) => FutureBuilder<bmmpb.Round>(
    future: _round,
    builder: (context, snapshot) {
      final model = widget.model;
      final colors = SailTheme.of(context).colors;
      final round = snapshot.data;
      final bids = [...?round?.ourBids, ...?round?.otherBids]..sort((a, b) => b.bidSats.compareTo(a.bidSats));
      return ModernPanel(
        title: round == null ? 'Bids' : 'Bids for Block ${model.blockLabel(round)}',
        close: widget.close,
        children: [
          if (snapshot.hasError)
            ModernCardError('${snapshot.error}')
          else if (round == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: LoadingIndicator()),
            )
          else ...[
            ModernText(bidListNote(light: model.isLight), size: 14, maxLines: 6, color: colors.textSecondary),
            const SizedBox(height: 8),
            if (bids.isEmpty) const ModernEmpty('No bids yet'),
            for (final bid in bids)
              _BidRow(
                bid: bid,
                status: _outcomeOf(bid, round),
                color: _outcomeOf(bid, round) == 'Won' ? colors.success : colors.textSecondary,
                onTap: () async => ModernPanelStack.of(context).push(
                  (context) => _BidPanel(model: model, bid: bid, status: _outcomeOf(bid, round), close: widget.close),
                ),
              ),
          ],
        ],
      );
    },
  );
}
