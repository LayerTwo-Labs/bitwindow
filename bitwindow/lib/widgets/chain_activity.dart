import 'package:collection/collection.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

/// One row of Latest Chain Activity: a block or a transaction.
sealed class ChainActivity {
  const ChainActivity();

  Timestamp get time;
  String get hash;

  /// The table row id: the hash with a prefix, so a block and a transaction never share an id.
  String get id;
}

class BlockActivity extends ChainActivity {
  final Block block;

  const BlockActivity(this.block);

  @override
  Timestamp get time => block.blockTime;

  @override
  String get hash => block.hash;

  @override
  String get id => 'block:${block.hash}';
}

class TransactionActivity extends ChainActivity {
  final RecentTransaction transaction;

  const TransactionActivity(this.transaction);

  @override
  Timestamp get time => transaction.time;

  @override
  String get hash => transaction.txid;

  @override
  String get id => 'tx:${transaction.txid}';
}

/// The blocks and transactions together in chain order: mempool transactions first, then each block
/// from the tip down, above the transactions it confirms. Rows of one height keep the order of the server.
List<ChainActivity> chainActivity(List<Block> blocks, List<RecentTransaction> transactions) {
  final rows = <ChainActivity>[
    for (final block in blocks) BlockActivity(block),
    for (final tx in transactions) TransactionActivity(tx),
  ];
  return sortedInChainOrder(rows, (a, b) {
    final height = _height(b).compareTo(_height(a));
    if (height != 0) {
      return height;
    }
    return (a is BlockActivity ? 0 : 1).compareTo(b is BlockActivity ? 0 : 1);
  });
}

/// A mempool transaction is above each block.
int _height(ChainActivity row) => switch (row) {
  BlockActivity(:final block) => block.height,
  TransactionActivity(:final transaction) => transaction.confirmedInBlock == 0 ? 1 << 32 : transaction.confirmedInBlock,
};

/// The gap between the head of a modern Overview card and its list.
const double modernCardHeadGap = SailStyleValues.padding04;

/// The Latest Chain Activity card: the latest blocks and transactions in one table.
class ChainActivityCard extends StatelessWidget {
  const ChainActivityCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<TransactionsViewModel>.reactive(
      viewModelBuilder: () => TransactionsViewModel(),
      builder: (context, model, child) {
        final phone = SailStyleValues.phoneLayout(context);
        final error = model.blocksError ?? model.recentError;
        final table = ListenableBuilder(
          listenable: model.blockchainProvider.recentChanged,
          builder: (context, _) => ChainActivityTable(
            entries: chainActivity(model.recentBlocks, model.recentTransactions),
            readFailed: error != null,
            shrinkWrap: phone,
          ),
        );
        return SailCard(
          child: SailColumn(
            spacing: modernCardHeadGap,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: phone ? MainAxisSize.min : MainAxisSize.max,
            children: [
              SizedBox(
                height: 36,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SailText.primary15('Latest Chain Activity', bold: true),
                ),
              ),
              if (error != null) NewsReadError(error),
              if (phone) table else Expanded(child: table),
            ],
          ),
        );
      },
    );
  }
}

class ChainActivityTable extends StatelessWidget {
  final List<ChainActivity> entries;
  final bool shrinkWrap;

  /// True when the last read failed, so an empty table says nothing about the chain.
  final bool readFailed;

  const ChainActivityTable({super.key, required this.entries, this.readFailed = false, this.shrinkWrap = false});

  /// The narrowest table that shows the Time column next to a full short hash.
  static const double timeColumnMinWidth = 520;

  ChainActivity? _entry(String id) => entries.firstWhereOrNull((e) => e.id == id);

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    final colors = SailTheme.of(context).colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final showTime = constraints.maxWidth >= timeColumnMinWidth;
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, _) => SailTable(
            shrinkWrap: shrinkWrap,
            getRowId: (index) => entries[index].id,
            phoneColumns: showTime ? const [1, 3] : const [0, 2],
            headerBuilder: (context) => [
              if (showTime) const SailTableHeaderCell(name: 'Time'),
              const SailTableHeaderCell(name: 'What'),
              const SailTableHeaderCell(name: 'Hash'),
              const SailTableHeaderCell(name: 'Detail'),
            ],
            rowBuilder: (context, row, selected) {
              final entry = entries[row];
              final (icon, what, detail) = switch (entry) {
                BlockActivity(:final block) => (
                  SailSVGAsset.layers,
                  'Block ${block.height}',
                  '${block.txCount} ${block.txCount == 1 ? 'tx' : 'txs'}',
                ),
                TransactionActivity(:final transaction) => (
                  SailSVGAsset.arrowRightLeft,
                  transaction.confirmedInBlock == 0 ? 'Mempool tx' : 'Transaction',
                  feeText(transaction),
                ),
              };
              return [
                if (showTime) SailTableCell(value: formatTime(entry.time.toDateTime()), hugContent: true),
                SailTableCell(
                  value: what,
                  hugContent: true,
                  leadingWidth: _iconSize + SailStyleValues.padding08,
                  child: Row(
                    spacing: SailStyleValues.padding08,
                    children: [
                      SailSVG.fromAsset(icon, color: colors.textSecondary, width: _iconSize, height: _iconSize),
                      SailText.primary13(what, maxLines: 1),
                    ],
                  ),
                ),
                SailTableCell(
                  value: shortHash(entry.hash),
                  copyValue: entry.hash,
                  fill: true,
                  child: SailText.primary13(shortHash(entry.hash), overflow: TextOverflow.ellipsis),
                ),
                SailTableCell(value: detail, hugContent: true),
              ];
            },
            onDoubleTap: (id) => switch (_entry(id)) {
              BlockActivity(:final block) => openBlockInExplorer(block.hash),
              TransactionActivity(:final transaction) => showRecentTransaction(context, transaction),
              null => null,
            },
            contextMenuItems: (id) => switch (_entry(id)) {
              BlockActivity(:final block) => [viewBlockMenuItem(block.hash)],
              TransactionActivity(:final transaction) => [
                showTransactionMenuItem(() => showRecentTransaction(context, transaction)),
              ],
              null => [],
            },
            rowMenuButton: false,
            rowCount: entries.length,
            emptyPlaceholder: readFailed ? null : 'No blocks or transactions yet',
          ),
        );
      },
    );
  }
}

const double _iconSize = 14;

/// The fee of [transaction] as a rate, or in sats when its size is unknown.
String feeText(RecentTransaction transaction) {
  final sats = transaction.feeSats.toInt();
  if (transaction.virtualSize == 0) {
    return '$sats ${sats == 1 ? 'sat' : 'sats'}';
  }
  final rate = sats / transaction.virtualSize;
  return '${rate.toStringAsFixed(rate < 10 ? 1 : 0)} sat/vB';
}
