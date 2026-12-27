import 'dart:async';

import 'package:bitwindow/dialogs/merkle_tree_dialog.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The age of [time] in words, or its day and clock after a day.
String ageText(DateTime time, DateTime now) {
  final age = now.difference(time);
  String ago(int count, String unit) => '$count $unit${count == 1 ? '' : 's'} ago';
  if (age.inMinutes < 1) {
    return 'Now';
  }
  if (age.inHours < 1) {
    return ago(age.inMinutes, 'minute');
  }
  return age.inDays < 1 ? ago(age.inHours, 'hour') : formatTime(time, now: now);
}

/// The Block Explorer page.
class ExplorerView extends StatefulWidget {
  /// The block to open once the explorer loads.
  final String? initialBlockHash;

  const ExplorerView({super.key, this.initialBlockHash});

  @override
  State<ExplorerView> createState() => _ExplorerViewState();
}

class _ExplorerViewState extends State<ExplorerView> {
  /// Stands inside the page, so that a panel opens beside it.
  final GlobalKey _list = GlobalKey();
  bool _ready = false;

  Future<void> _start(BlockExplorerViewModel model) async {
    await model.init(initialBlockHash: widget.initialBlockHash);
    if (!mounted) {
      return;
    }
    setState(() => _ready = true);
    await _showSelected(model);
  }

  Future<void> _search(BlockExplorerViewModel model, String query) async {
    await model.searchBlock(query);
    if (model.searchError == null) {
      await _showSelected(model);
    }
  }

  Future<void> _open(BlockExplorerViewModel model, Block block) async {
    model.selectBlock(block);
    await _showSelected(model);
  }

  Future<void> _showSelected(BlockExplorerViewModel model) async {
    final block = model.selectedBlock;
    final context = _list.currentContext;
    if (block == null || context == null || !context.mounted) {
      return;
    }
    await ModernColumns.show(
      context,
      id: 'block_${block.hash}',
      toggle: false,
      phonePage: true,
      (context, close) => ModernPanelStack(
        home: (context) => BlockPanel(model: model, close: close),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BlockExplorerViewModel>.reactive(
    viewModelBuilder: () => BlockExplorerViewModel(blockViewBuilder: (_) async {})..usePanel = true,
    onViewModelReady: _start,
    builder: (context, model, _) {
      final blocks = model.blocks;
      final errors = [
        ?model.searchError,
        if (model.blockchainProvider.blocksError case final error?) 'Could not read the blocks: $error',
      ];
      return EachMinute(
        builder: (_) => ModernToolPage(
          title: 'Block Explorer',
          search: ModernSearch(
            model.searchController,
            'Enter a block height or hash',
            onSubmitted: (query) => _search(model, query),
          ),
          menuItems: (context) => [
            SailMenuItem(
              onSelected: () => showLoadTransactionDialog(_list.currentContext!),
              child: SailText.primary12('Load Transaction'),
            ),
          ],
          onNearEnd: model.loadMoreBlocks,
          children: (context) => [
            ModernListSliver(
              key: _list,
              title: 'Blocks',
              error: errors.isEmpty ? null : errors.join('\n'),
              loadingText: blocks.isEmpty && !_ready ? 'Waiting for the blocks' : null,
              emptyText: 'No blocks',
              itemCount: blocks.length + (model.isLoadingMoreBlocks ? 1 : 0),
              itemBuilder: (context, i) => i == blocks.length
                  ? const Padding(padding: EdgeInsets.all(modernGap), child: LoadingIndicator())
                  : _BlockRow(block: blocks[i], now: DateTime.now(), onTap: () => _open(model, blocks[i])),
            ),
          ],
        ),
      );
    },
  );
}

class _BlockRow extends StatelessWidget {
  final Block block;
  final DateTime now;
  final Future<void> Function() onTap;

  const _BlockRow({required this.block, required this.now, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onSecondaryTapUp: (_) => openRowMenu(context, [
      SailMenuItem(onSelected: onTap, child: SailText.primary12('Show Details')),
      SailMenuItem(
        onSelected: () => showMerkleTree(context, txids: block.txids, expectedRoot: block.merkleRoot),
        child: SailText.primary12('View Merkle Tree'),
      ),
    ]),
    child: ModernRow(
      key: ValueKey('block_${block.height}'),
      icon: SailSVGAsset.layers,
      title: formatWithThousandSpacers(block.height),
      subtitle: ageText(block.blockTime.toDateTime(), now),
      trailing: ModernAmount(
        formatWithThousandSpacers(block.txCount),
        block.txCount == 1 ? 'transaction' : 'transactions',
        chevron: true,
      ),
      onTap: onTap,
    ),
  );
}

/// The selected block: its header, its first transactions and the way to the next block.
class BlockPanel extends StatelessWidget {
  static const int shownTransactions = 5;

  final BlockExplorerViewModel model;
  final Future<void> Function() close;

  const BlockPanel({super.key, required this.model, required this.close});

  Future<void> _openNext(BuildContext context, Block block) async {
    await model.openHash(block.nextBlockHash);
    if (model.searchError case final error? when context.mounted) {
      showSailToast(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final block = model.selectedBlock;
      if (block == null) {
        return ModernPanel(
          title: 'Block',
          close: close,
          children: [ModernEmpty(model.searchError ?? 'No block with this hash.')],
        );
      }
      Widget copied(String label, String value, [String? shown]) =>
          ModernValueRow(label, shown ?? shortId(value), onTap: () => copyValue(context, label, value));
      final stack = ModernPanelStack.of(context);
      return ModernPanel(
        key: const ValueKey('block_panel'),
        title: 'Block ${formatWithThousandSpacers(block.height)}',
        close: close,
        footer: ModernButton(
          'Next Block',
          secondary: true,
          onPressed: block.nextBlockHash.isEmpty ? null : () => _openNext(context, block),
        ),
        children: [
          copied('Hash', block.hash),
          copied('Previous Block', block.previousBlockHash),
          if (block.nextBlockHash.isEmpty)
            ModernValueRow('Next Block', nextBlockHashText(block))
          else
            copied('Next Block', block.nextBlockHash),
          copied('Merkle Root', block.merkleRoot),
          copied('Time', '${block.blockTime.seconds}', formatTime(block.blockTime.toDateTime())),
          ModernValueRow('Confirmations', formatWithThousandSpacers(block.confirmations)),
          copied('Difficulty', '${block.difficulty}', formatDifficulty(block.difficulty)),
          ModernValueRow('Bits', '0x${block.bits}'),
          ModernValueRow('Nonce', formatWithThousandSpacers(block.nonce)),
          copied('Version', '${block.version}', '0x${block.version.toRadixString(16).padLeft(8, '0')}'),
          const ModernGroupTitle('Transactions'),
          if (block.txids.isEmpty)
            ModernEmpty(txidTableEmptyText(block.txCount))
          else ...[
            for (final txid in block.txids.take(shownTransactions))
              _TransactionRow(key: ValueKey('tx_$txid'), txid: txid, blockHash: block.hash),
            if (block.txids.length > shownTransactions)
              Align(
                alignment: Alignment.centerRight,
                child: ModernLink.seeAll(
                  onTap: () async => stack.push((context) => BlockTransactions(block: block, close: stack.pop)),
                ),
              ),
          ],
          const ModernGroupTitle('Other Actions'),
          ModernRow(
            key: const ValueKey('block_merkle'),
            icon: SailSVGAsset.split,
            title: 'View Merkle Tree',
            onTap: () => showMerkleTree(context, txids: block.txids, expectedRoot: block.merkleRoot),
          ),
        ],
      );
    },
  );
}

/// A transaction of a block, with its counts and its value once the node gives them.
class _TransactionRow extends StatefulWidget {
  final String txid;
  final String blockHash;

  const _TransactionRow({super.key, required this.txid, required this.blockHash});

  @override
  State<_TransactionRow> createState() => _TransactionRowState();
}

class _TransactionRowState extends State<_TransactionRow> {
  late final TransactionDecoder _decoder = TransactionDecoder(txid: widget.txid, blockHash: widget.blockHash);

  @override
  void initState() {
    super.initState();
    unawaited(_decoder.read());
  }

  @override
  void dispose() {
    _decoder.dispose();
    super.dispose();
  }

  String _counts(DecodedTransaction transaction) {
    String count(int count, String unit) => '$count $unit${count == 1 ? '' : 's'}';
    final details = transaction.details;
    return '${count(details.inputs.length, 'input')} · ${count(details.outputs.length, 'output')}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_decoder, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final transaction = _decoder.transaction;
      return ModernRow(
        icon: SailSVGAsset.arrowRightLeft,
        title: shortId(widget.txid),
        subtitle: transaction == null ? _decoder.error ?? ' ' : _counts(transaction),
        trailing: transaction == null
            ? null
            : ModernAmount(
                walletAmountText(transaction.details.totalOutputSats.toInt()),
                walletUnitText(),
                chevron: true,
              ),
        onTap: () => showLoadTransactionDialog(context, txid: widget.txid, blockHash: widget.blockHash),
      );
    },
  );
}

/// Every transaction of [block], in the order of the block or of the ids.
class BlockTransactions extends StatefulWidget {
  final Block block;
  final Future<void> Function() close;

  const BlockTransactions({super.key, required this.block, required this.close});

  @override
  State<BlockTransactions> createState() => _BlockTransactionsState();
}

class _BlockTransactionsState extends State<BlockTransactions> {
  static const _sortLabels = {false: 'Position', true: 'TXID'};

  bool _byId = false;
  bool _ascending = true;

  @override
  Widget build(BuildContext context) {
    final txids = widget.block.txids;
    final order = blockTransactionOrder(txids, byId: _byId, ascending: _ascending);
    return ModernPanel(
      title: 'Transactions',
      close: widget.close,
      menuItems: () => sortMenuItems(
        _sortLabels,
        selected: _byId,
        ascending: _ascending,
        onSelected: (byId) => setState(() {
          _ascending = byId != _byId || !_ascending;
          _byId = byId;
        }),
      ),
      itemCount: order.length,
      itemBuilder: (context, i) => ModernRow(
        icon: SailSVGAsset.arrowRightLeft,
        title: shortId(txids[order[i]], keep: 8),
        subtitle: '${order[i]}',
        onTap: () => showLoadTransactionDialog(context, txid: txids[order[i]], blockHash: widget.block.hash),
      ),
    );
  }
}
