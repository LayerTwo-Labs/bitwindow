import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// What sorts the transactions of a sidechain wallet.
enum _HistorySort {
  date('date'),
  confirmations('confirmations'),
  txid('TxID'),
  amount('amount');

  final String label;

  const _HistorySort(this.label);

  int compare(CoreTransaction a, CoreTransaction b) => switch (this) {
    date => a.time.compareTo(b.time),
    confirmations => a.confirmations.compareTo(b.confirmations),
    txid => a.txid.compareTo(b.txid),
    amount => a.amount.compareTo(b.amount),
  };
}

/// [entries] with equal ones in the order of the node.
List<CoreTransaction> _sorted(Iterable<CoreTransaction> entries, Comparator<CoreTransaction> compare) {
  final sorted = entries.toList();
  mergeSort(sorted, compare: compare);
  return sorted;
}

/// The unconfirmed entries, then the rest, newest first.
List<CoreTransaction> _newestFirst(Iterable<CoreTransaction> entries) {
  final sorted = _sorted(entries, (a, b) => b.time.compareTo(a.time));
  return [...sorted.where((tx) => tx.confirmations == 0), ...sorted.where((tx) => tx.confirmations > 0)];
}

/// [entries], from [_newestFirst], under headings by day and month.
List<Object> _grouped(Iterable<CoreTransaction> entries, DateTime now) {
  final groups = groupBy(
    entries,
    (CoreTransaction tx) => tx.confirmations == 0
        ? 'Pending'
        : switch (chainTransactionTime(tx)) {
            final time? => activityGroup(time, now),
            null => noTimeGroup,
          },
  );
  return [
    for (final MapEntry(:key, :value) in groups.entries) ...[key, ...value],
  ];
}

/// One transaction of a sidechain wallet.
class ChainTransactionRow extends StatelessWidget {
  final CoreTransaction tx;
  final SidechainTransactionsProvider transactions;
  final Future<void> Function(ExplorerRequest request) openTransaction;

  const ChainTransactionRow({
    super.key,
    required this.tx,
    required this.transactions,
    required this.openTransaction,
  });

  SailSVGAsset get _icon => const {'deposit', 'withdrawal'}.contains(tx.category)
      ? SailSVGAsset.arrowRightLeft
      : tx.amount >= 0
      ? SailSVGAsset.arrowDown
      : SailSVGAsset.arrowUp;

  @override
  Widget build(BuildContext context) => ModernRow(
    icon: _icon,
    accent: tx.confirmations == 0,
    title: chainTransactionTitle(tx),
    subtitle: switch (chainTransactionTime(tx)) {
      final time? when tx.confirmations > 0 => activityTime(time, DateTime.now()),
      _ => chainTransactionState(tx),
    },
    trailing: ModernAmount(signedAmount(tx.amount.toInt(), walletAmountText), walletUnitText()),
    onTap: () => ModernColumns.show(
      context,
      id: 'tx:${tx.txid}:${tx.vout}',
      ofWallet: true,
      (context, close) => _LiveReceipt(
        tx: tx,
        transactions: transactions,
        openTransaction: openTransaction,
        close: close,
      ),
    ),
  );
}

/// A heading or a transaction of [_grouped].
Widget _line(
  Object line,
  SidechainTransactionsProvider transactions,
  Future<void> Function(ExplorerRequest request) openTransaction,
) => switch (line) {
  final CoreTransaction tx => ChainTransactionRow(
    key: ValueKey('${tx.txid}:${tx.vout}'),
    tx: tx,
    transactions: transactions,
    openTransaction: openTransaction,
  ),
  _ => ModernGroupTitle(line as String),
};

/// The receipt of a transaction, which follows its changes.
class _LiveReceipt extends StatefulWidget {
  final CoreTransaction tx;
  final SidechainTransactionsProvider transactions;
  final Future<void> Function(ExplorerRequest request) openTransaction;
  final Future<void> Function() close;

  const _LiveReceipt({
    required this.tx,
    required this.transactions,
    required this.openTransaction,
    required this.close,
  });

  @override
  State<_LiveReceipt> createState() => _LiveReceiptState();
}

class _LiveReceiptState extends State<_LiveReceipt> {
  late CoreTransaction _last = widget.tx;

  Future<void> _openInExplorer(ExplorerRequest request) async {
    await ModernPage.leave(context, widget.close);
    await widget.openTransaction(request);
  }

  @override
  Widget build(BuildContext context) {
    final transactions = widget.transactions;
    return ListenableBuilder(
      listenable: Listenable.merge([transactions, transactions.rpc, GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) {
        final current = transactions.sidechainTransactions.firstWhereOrNull(
          (tx) => tx.txid == _last.txid && tx.vout == _last.vout,
        );
        _last = current ?? _last;
        final connected = transactions.rpc.connected;
        return ChainTransactionReceipt(
          tx: _last,
          slot: transactions.rpc.chain.slot,
          gone:
              current == null &&
              _last.confirmations == 0 &&
              connected &&
              transactions.ofActiveWallet &&
              transactions.historyError == null,
          close: widget.close,
          openTransaction: connected ? _openInExplorer : null,
          readWithdrawals: connected ? transactions.rpc.myWithdrawals : null,
        );
      },
    );
  }
}

/// The last transactions of a sidechain wallet.
class ChainHistoryCard extends StatelessWidget {
  static const int maxRows = 6;

  final SidechainTransactionsProvider transactions;
  final Future<void> Function(ExplorerRequest request) openTransaction;

  /// What the history leaves out.
  final String? note;

  const ChainHistoryCard({super.key, required this.transactions, required this.openTransaction, this.note});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([transactions, transactions.rpc, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final entries = transactions.ofActiveWallet
          ? _newestFirst(transactions.sidechainTransactions).take(maxRows)
          : const <CoreTransaction>[];
      final error = transactions.rpc.connected ? transactions.historyError : null;
      return ModernCard(
        key: const ValueKey('home_history'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernSectionHead(
              'Activity',
              size: 18,
              actions: [
                if (entries.isNotEmpty)
                  ModernLink.seeAll(
                    onTap: () => ModernColumns.show(
                      context,
                      id: 'history',
                      ofWallet: true,
                      (context, close) => ChainHistoryPanel(
                        transactions: transactions,
                        openTransaction: openTransaction,
                        note: note,
                        close: close,
                      ),
                    ),
                  ),
              ],
            ),
            if (error != null) ModernCardError(error),
            if (entries.isNotEmpty)
              for (final line in _grouped(entries, DateTime.now())) _line(line, transactions, openTransaction)
            else if (transactions.rpc.connected && !transactions.ofActiveWallet && error == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: LoadingIndicator()),
              )
            else if (error == null)
              const ModernEmpty('No activity yet'),
            if (note case final note?) ModernNote(note),
          ],
        ),
      );
    },
  );
}

/// Every transaction of a sidechain wallet, with a search and a sort order.
class ChainHistoryPanel extends StatefulWidget {
  final SidechainTransactionsProvider transactions;
  final Future<void> Function(ExplorerRequest request) openTransaction;

  /// What the history leaves out.
  final String? note;
  final Future<void> Function() close;

  const ChainHistoryPanel({
    super.key,
    required this.transactions,
    required this.openTransaction,
    this.note,
    required this.close,
  });

  @override
  State<ChainHistoryPanel> createState() => _ChainHistoryPanelState();
}

class _ChainHistoryPanelState extends State<ChainHistoryPanel> {
  final TextEditingController _query = TextEditingController();
  _HistorySort _sort = _HistorySort.date;
  bool _ascending = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _sortBy(_HistorySort sort) => setState(() {
    _ascending = sort != _sort || !_ascending;
    _sort = sort;
  });

  bool _matches(CoreTransaction tx) {
    final query = _query.text.trim().toLowerCase();
    final sats = tx.amount.toInt().abs();
    return [
      tx.txid,
      tx.address,
      chainTransactionTitle(tx),
      '$sats',
      satoshiToBTC(sats).toStringAsFixed(8),
    ].any((text) => text.toLowerCase().contains(query));
  }

  List<Object> get _shown {
    final found = widget.transactions.sidechainTransactions.where(_matches);
    if (_sort == _HistorySort.date && !_ascending) {
      return _grouped(_newestFirst(found), DateTime.now());
    }
    return _sorted(found, (a, b) => _ascending ? _sort.compare(a, b) : _sort.compare(b, a));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.transactions,
      widget.transactions.rpc,
      _query,
      GetIt.I.get<FormatterProvider>(),
    ]),
    builder: (context, _) {
      final shown = _shown;
      final error = widget.transactions.rpc.connected ? widget.transactions.historyError : null;
      return ModernPanel(
        title: 'Activity',
        close: widget.close,
        menuItems: () => sortMenuItems(
          {for (final sort in _HistorySort.values) sort: sort.label},
          selected: _sort,
          ascending: _ascending,
          onSelected: _sortBy,
        ),
        itemCount: shown.length,
        itemBuilder: (context, i) => _line(shown[i], widget.transactions, widget.openTransaction),
        children: [
          ModernField(controller: _query, hint: 'Search with txid, address or amount'),
          const SizedBox(height: 8),
          if (error != null) ModernCardError(error),
          if (shown.isEmpty && error == null) const ModernEmpty('No activity matches'),
          if (widget.note case final note?) ModernNote(note),
        ],
      );
    },
  );
}
