import 'dart:async';
import 'dart:math';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/modern_activity.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/sidechains/activity_table.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/timestamp_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/wallet_amount.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/csv_export.dart';
import 'package:bitwindow/widgets/modern_moves.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// Where the rows of an Activity page or card come from.
class ActivitySource {
  /// Tells when [read] gives other rows.
  final Listenable changes;
  final List<ActivityEntry> Function() read;
  final bool Function() loading;
  final String? Function() error;

  /// Saves the given rows as a CSV file.
  final Future<void> Function(BuildContext context, List<ActivityEntry> entries) export;

  /// The receipt of a row.
  final Widget Function(BuildContext context, ActivityEntry entry, Future<void> Function() close) receipt;

  /// The transaction that took the place of each replaced one, by txid.
  final Map<String, String> Function()? replacements;

  /// True while [read] gives the whole history of the kind of a row, so that row is gone when it is not in it.
  final bool Function(ActivityEntry entry)? complete;

  /// What the history leaves out.
  final String? note;

  const ActivitySource({
    required this.changes,
    required this.read,
    required this.loading,
    required this.error,
    required this.export,
    required this.receipt,
    this.replacements,
    this.complete,
    this.note,
  });

  /// The L1 wallet.
  factory ActivitySource.l1(OverviewViewModel model) {
    final accounts = GetIt.I.get<AccountsProvider>();
    final timestamps = GetIt.I.get<TimestampProvider>();
    return ActivitySource(
      changes: Listenable.merge([model, accounts, timestamps, GetIt.I.get<FormatterProvider>()]),
      read: () => l1Entries(
        model.entries,
        followReturns(accounts.history),
        timestamps: {
          for (final t in timestamps.timestamps)
            if (t.hasTxid()) t.txid,
        },
      ),
      loading: () => model.historyLoading,
      error: () => model.historyError,
      export: (context, entries) => model.exportTransactionsToCSV(context, [for (final e in entries) ?e.tx]),
      receipt: (context, entry, close) => switch ((entry.move, entry.tx)) {
        (null, final tx) => TransactionReceipt(tx: tx!, title: entry.title, model: model, close: close),
        (final move?, null) => LiveMoveReceipt(move: move, close: close),
        (final move?, final tx?) => MoveReceipt(
          item: move,
          sats: entry.sats,
          tx: tx,
          model: model,
          gone: entry.gone,
          close: close,
        ),
      },
      replacements: () => GetIt.I.get<TransactionProvider>().replacements,
      complete: (_) => model.historyRead && model.historyError == null,
    );
  }

  /// The wallet of the sidechain in [slot]. [openTransaction] opens a transaction in the explorer of the chain.
  factory ActivitySource.chain({
    required int slot,
    required SidechainTransactionsProvider transactions,
    required Future<void> Function(ExplorerRequest request) openTransaction,
    String? note,
  }) {
    final accounts = GetIt.I.get<AccountsProvider>();
    return ActivitySource(
      note: note,
      changes: Listenable.merge([transactions, transactions.rpc, accounts, GetIt.I.get<FormatterProvider>()]),
      read: () => chainEntries(
        transactions.ofActiveWallet
            ? transactions.sidechainTransactions
            : accounts.stoppedTransactions[slot] ?? const [],
        followReturns(accounts.history),
        slot,
      ),
      loading: () => transactions.rpc.connected && transactions.historyError == null && !transactions.ofActiveWallet,
      error: () => (transactions.rpc.connected ? transactions.historyError : null) ?? accounts.readError,
      export: (context, entries) => saveActivityCsv(context, name: 'bitwindow-activity', rows: entriesCsvRows(entries)),
      receipt: (context, entry, close) {
        // The explorer reads from the node. On a phone it is under the receipt.
        final open = transactions.rpc.connected
            ? (ExplorerRequest request) async {
                await ModernPage.leave(context, close);
                await openTransaction(request);
              }
            : null;
        return entry.move == null
            ? ChainTransactionReceipt(
                tx: entry.chainTx!,
                slot: slot,
                gone: entry.gone,
                close: close,
                openTransaction: open,
                openL1Transaction: (txid) => _openL1Transaction(context, txid),
                readWithdrawals: transactions.rpc.connected ? transactions.rpc.myWithdrawals : null,
              )
            : MoveReceipt(
                item: entry.move!,
                sats: entry.sats,
                chainTx: entry.chainTx,
                gone: entry.gone,
                close: close,
                openTransaction: open,
              );
      },
      replacements: () => GetIt.I.get<TransactionProvider>().replacements,
      complete: (entry) => entry.chainTx == null
          ? accounts.activityLoaded
          : transactions.rpc.connected && transactions.ofActiveWallet && transactions.historyError == null,
    );
  }

  /// [entry] as the source has it at this time, or the entry that took its place. An unconfirmed row can be gone.
  ActivityEntry _current(ActivityEntry entry) {
    final entries = read();
    final byId = {for (final e in entries) e.id: e};
    return byId[replacedId(entry.id, byId.containsKey, replacements?.call() ?? const {})] ??
        entries.firstWhereOrNull((e) => e.txid == entry.txid) ??
        (entry.unconfirmed && (complete?.call(entry) ?? false) ? entry.asGone() : entry);
  }

  /// Opens the receipt of [entry] beside the page. It follows the changes of the row.
  Future<void> open(BuildContext context, ActivityEntry entry) {
    // A node can drop a row, so the receipt keeps what the list had last.
    var last = entry;
    return ModernColumns.show(
      context,
      id: entry.id,
      ofWallet: true,
      (context, close) => ListenableBuilder(
        listenable: changes,
        builder: (context, _) => receipt(context, last = _current(last), close),
      ),
    );
  }
}

/// Asks for the first and the last day of a list. Null when the user picks none.
Future<({DateTime start, DateTime end})?> pickActivityRange(BuildContext context) => showSailDateRangePicker(
  context: context,
  firstDate: DateTime(2009, 1, 3),
  lastDate: DateTime.now().add(const Duration(days: 365)),
);

/// One row of an Activity list.
class ActivityRow extends StatelessWidget {
  final ActivityEntry entry;
  final DateTime now;
  final Future<void> Function() onTap;

  const ActivityRow({super.key, required this.entry, required this.now, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final muted = entry.muted ? SailTheme.of(context).colors.textSecondary : null;
    return ModernRow(
      icon: entry.icon,
      iconColor: muted,
      accent: entry.pending,
      title: entry.title,
      titleColor: muted,
      titleLines: 2,
      subtitle: entry.detail(now),
      trailing: ModernAmount(signedAmount(entry.sats, walletAmountText), walletUnitText(), color: muted),
      onTap: onTap,
    );
  }
}

/// The last rows of a chain, for its Home page.
class ActivityCard extends StatelessWidget {
  static const int maxRows = 6;

  final ActivitySource source;
  final Future<void> Function() onSeeAll;

  const ActivityCard({super.key, required this.source, required this.onSeeAll});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source.changes,
    builder: (context, _) {
      final now = DateTime.now();
      final error = source.error();
      var left = maxRows;
      final rows = <Widget>[];
      for (final (heading, entries) in groupEntries(source.read(), now)) {
        if (left == 0) {
          break;
        }
        rows.add(ModernGroupTitle(heading));
        for (final entry in entries.take(left)) {
          rows.add(
            ActivityRow(key: ValueKey(entry.id), entry: entry, now: now, onTap: () => source.open(context, entry)),
          );
          left--;
        }
      }
      return ModernCard(
        key: const ValueKey('home_activity'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernSectionHead('Activity', actions: [ModernLink.seeAll(onTap: onSeeAll)]),
            if (error != null) ModernCardError(error),
            SailSkeletonizer(
              enabled: source.loading(),
              description: 'Waiting for the wallet history',
              child: rows.isEmpty
                  ? const ModernEmpty('No activity yet')
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
            ),
            if (source.note case final note?) ModernNote(note),
          ],
        ),
      );
    },
  );
}

/// The pending rows of [source], for Home on a phone. Empty while nothing waits.
class PendingCard extends StatelessWidget {
  final ActivitySource source;

  const PendingCard({super.key, required this.source});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source.changes,
    builder: (context, _) {
      final pending = source.read().where((e) => e.pending).toList();
      if (pending.isEmpty) {
        return const SizedBox.shrink();
      }
      final now = DateTime.now();
      return Padding(
        key: const ValueKey('home_pending'),
        padding: const EdgeInsets.only(top: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: modernGap,
          children: [
            const ModernSectionHead('Pending', size: 18),
            ModernCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in pending)
                    ActivityRow(
                      key: ValueKey(entry.id),
                      entry: entry,
                      now: now,
                      onTap: () => source.open(context, entry),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The Activity page of a chain: every row under day headings, with a search, filters and a CSV export.
class ActivityView extends StatefulWidget {
  final ActivitySource source;

  /// Shows beside the list, and in a panel from the filter menu where there is one column.
  final Widget? summary;
  final String? summaryTitle;

  const ActivityView({super.key, required this.source, this.summary, this.summaryTitle});

  @override
  State<ActivityView> createState() => _ActivityViewState();
}

class _ActivityViewState extends State<ActivityView> {
  final TextEditingController _query = TextEditingController();
  ActivityEntryType? _type;
  ({DateTime start, DateTime end})? _range;
  ActivitySort _sort = ActivitySort.date;
  bool _ascending = false;

  void _sortBy(ActivitySort sort) => setState(() {
    _ascending = sort != _sort || !_ascending;
    _sort = sort;
  });

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final picked = await pickActivityRange(context);
    if (picked != null && mounted) {
      setState(() => _range = picked);
    }
  }

  List<SailMenuEntity> _filterItems(BuildContext context) {
    final summary = widget.summary;
    final title = widget.summaryTitle;
    final oneColumn = context.findAncestorStateOfType<ModernColumnsState>()?.oneColumn ?? true;
    return [
      for (final type in <ActivityEntryType?>[null, ...ActivityEntryType.values])
        SailMenuItem(
          onSelected: () => setState(() => _type = type),
          child: SailText.primary12(type?.label ?? 'All Types', bold: type == _type),
        ),
      const SailMenuItemDivider(),
      SailMenuItem(
        onSelected: () => unawaited(Future.microtask(_pickRange)),
        child: SailText.primary12('Date Range', bold: _range != null),
      ),
      const SailMenuItemDivider(),
      ...sortMenuItems(
        {for (final sort in ActivitySort.values) sort: sort.label},
        selected: _sort,
        ascending: _ascending,
        onSelected: _sortBy,
      ),
      if (summary != null && title != null && oneColumn)
        SailMenuItem(
          onSelected: () => unawaited(
            Future.microtask(() async {
              if (context.mounted) {
                await ModernColumns.show(
                  context,
                  (context, close) => ModernPanel(title: title, close: close, children: [summary]),
                );
              }
            }),
          ),
          child: SailText.primary12(title),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => ModernColumns(
    side: widget.summary == null ? null : ModernCard(title: widget.summaryTitle, child: widget.summary!),
    child: Builder(
      builder: (context) => ListenableBuilder(
        listenable: widget.source.changes,
        builder: (context, _) {
          final now = DateTime.now();
          final source = widget.source;
          final all = source.read();
          final shown = sortEntries(
            filterEntries(all, query: _query.text, type: _type, range: _range),
            _sort,
            ascending: _ascending,
          );
          final lines = _sort == ActivitySort.date && !_ascending
              ? [
                  for (final (heading, entries) in groupEntries(shown, now)) ...[heading, ...entries],
                ]
              : shown;
          return ModernListCard(
            title: 'Activity',
            query: _query,
            searchHint: 'Search txid, address, amount, note or name',
            actions: [
              ModernRoundButton(
                key: const ValueKey('list_export'),
                icon: SailSVGAsset.externalLink,
                tooltip: 'Export CSV',
                onCard: true,
                onTap: () => tryOrToast(context, 'Could not export the activity', () => source.export(context, shown)),
              ),
            ],
            menuItems: _filterItems,
            pills: [
              if (_type case final type?) ModernFilterPill(type.label, onClear: () => setState(() => _type = null)),
              if (_range case final range?)
                ModernFilterPill(WalletDateRangeButton.label(range), onClear: () => setState(() => _range = null)),
            ],
            loading: source.loading(),
            loadingText: 'Waiting for the wallet history',
            error: source.error(),
            emptyText: all.isEmpty ? 'No activity yet' : 'No activity matches',
            note: source.note,
            itemCount: lines.length,
            itemBuilder: (context, i) => switch (lines[i]) {
              final ActivityEntry entry => ActivityRow(
                key: ValueKey(entry.id),
                entry: entry,
                now: now,
                onTap: () => source.open(context, entry),
              ),
              final heading => ModernGroupTitle(heading as String),
            },
          );
        },
      ),
    ),
  );
}

/// The stats of the L1 wallet.
class WalletSummary extends StatelessWidget {
  final OverviewViewModel model;

  const WalletSummary({super.key, required this.model});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>(), GetIt.I.get<BitcoinConfProvider>()]),
    builder: (context, _) {
      final formatter = GetIt.I.get<FormatterProvider>();
      final sidechains = GetIt.I.get<BitcoinConfProvider>().networkSupportsSidechains;
      final stats = model.stats;
      final failed = model.statsError != null;
      final balanceFailed = model.balanceError != null;
      String stat(String text) => failed ? '-' : text;
      String balance(int sats) => balanceFailed ? '-' : formatter.formatSats(sats);
      return SailSkeletonizer(
        enabled: model.statsLoading || model.balanceLoading,
        description: 'Waiting for enforcer to boot and wallet to sync..',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernValueRow('Balance', balance(model.balanceSats)),
            ModernValueRow('Unconfirmed', balance(model.pendingSats)),
            if (!balanceFailed && model.maturingSats > 0) ModernValueRow('Maturing', balance(model.maturingSats)),
            ModernValueRow('Lifetime Fees', stat(formatter.formatSats(stats?.totalFeesSats.toInt() ?? 0))),
            ModernValueRow('UTXOs', stat(utxoStatText(stats))),
            if (sidechains) ...[
              ModernValueRow(
                'Sidechain Deposits',
                stat(formatter.formatSats(stats?.sidechainDepositVolume.toInt() ?? 0)),
              ),
              ModernValueRow(
                'Last 30 Days',
                stat(formatter.formatSats(stats?.sidechainDepositVolumeLast30Days.toInt() ?? 0)),
              ),
            ],
            LastActivityStats(stats: stats, builder: (age) => ModernValueRow('Last Activity', stat(age))),
          ],
        ),
      );
    },
  );
}

/// The Activity page of the L1 wallet.
class L1ActivityView extends StatelessWidget {
  const L1ActivityView({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<OverviewViewModel>.nonReactive(
    viewModelBuilder: () => OverviewViewModel(),
    builder: (context, model, _) => ActivityView(
      source: ActivitySource.l1(model),
      summaryTitle: 'Your Wallet',
      summary: WalletSummary(model: model),
    ),
  );
}

/// The main action of an L1 transaction, then "View in Explorer".
List<Widget> _transactionButtons(BuildContext context, WalletTransaction tx, OverviewViewModel model) {
  final primary = transactionPrimary(tx, walletSigns: model.walletSigns);
  return [
    if (primary != null)
      _WaitButton(
        switch (primary) {
          TransactionPrimary.sendAgain => 'Send Again',
          TransactionPrimary.cancelBid => 'Cancel Bid',
          TransactionPrimary.bumpFee => 'Bump Fee',
          TransactionPrimary.accelerate => 'Accelerate (CPFP)',
        },
        () => switch (primary) {
          TransactionPrimary.sendAgain => model.sendAgain(tx),
          TransactionPrimary.cancelBid => model.cancelBid(context, tx),
          TransactionPrimary.bumpFee => model.openBumpFee(context, tx),
          TransactionPrimary.accelerate => model.accelerateCpfp(context, tx),
        },
      ),
    ModernButton(
      'View in Explorer',
      secondary: primary != null,
      onPressed: () => showTransactionDetails(context, tx.txid),
    ),
  ];
}

/// A button that shows a spinner while its action runs.
class _WaitButton extends StatefulWidget {
  final String label;
  final Future<void> Function() action;

  const _WaitButton(this.label, this.action);

  @override
  State<_WaitButton> createState() => _WaitButtonState();
}

class _WaitButtonState extends State<_WaitButton> {
  bool _running = false;

  Future<void> _run() async {
    setState(() => _running = true);
    try {
      await widget.action();
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ModernButton(widget.label, loading: _running, onPressed: _run);
}

/// The rows of an L1 transaction that a receipt shows under its address.
List<Widget> _transactionRows(BuildContext context, WalletTransaction tx, {required bool titled}) {
  final formatter = GetIt.I.get<FormatterProvider>();
  final addresses = shownTransactionAddresses(tx);
  return [
    if (addresses.length > 1)
      for (final payment in tx.payments)
        ModernValueRow(
          middleEllipsisAddress(displayAddress(payment.address)),
          formatter.formatSats(payment.amountSats.toInt()),
          onTap: () => copyValue(context, 'Address', displayAddress(payment.address)),
        )
    else if (!titled && addresses.isNotEmpty)
      ModernValueRow('To', addresses.first, onTap: () => copyValue(context, 'Address', addresses.first)),
    if (tx.addressLabel.isNotEmpty) ModernValueRow('Address Label', tx.addressLabel),
    if (tx.note.isNotEmpty) ModernValueRow('Note', tx.note),
    if (tx.opReturnText.isNotEmpty) ModernValueRow(opReturnLabel, tx.opReturnText),
    if (tx.feeSats > 0) ModernValueRow('Fee', formatter.formatSats(tx.feeSats.toInt())),
    if (tx.confirmations > 0) ModernValueRow('Block', formatWithThousandSpacers(tx.confirmationTime.height)),
    txidRow(context, tx.txid),
  ];
}

/// The receipt of an L1 transaction.
class TransactionReceipt extends StatelessWidget {
  final WalletTransaction tx;

  /// The title of its row.
  final String title;
  final OverviewViewModel model;
  final Future<void> Function() close;

  const TransactionReceipt({
    super.key,
    required this.tx,
    required this.title,
    required this.model,
    required this.close,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final net = walletNetSats(tx);
    final incoming = net > 0;
    final fee = tx.feeSats.toInt();
    final amount = formatter.formatSats(paidSats(net, fee));
    final feeOnly = net < 0 && -net <= fee;
    final addresses = shownTransactionAddresses(tx);
    final several = addresses.length > 1;
    final address = feeOnly || several ? null : addresses.firstOrNull;
    final time = tx.confirmationTime.hasTimestamp() && tx.confirmationTime.timestamp.seconds != 0
        ? receiptTime(tx.confirmationTime.timestamp.toDateTime())
        : '';
    final plain = title == 'Sent' || title == 'Received' || title == tx.note;
    final notes = [?transactionHint(tx), if (tx.warningMessage.trim().isNotEmpty) tx.warningMessage.trim()];
    return ModernReceipt(
      close: close,
      menuItems: () => [
        copyAmountItem(context, net),
        if (several)
          SailMenuItem(
            onSelected: () => unawaited(copyValue(context, 'Addresses', addresses.join('\n'))),
            child: SailText.primary12('Copy Addresses'),
          ),
        ...transactionMenuItems(
          context,
          model,
          tx,
          skip: transactionPrimary(tx, walletSigns: model.walletSigns),
          copyTxid: true,
        ),
      ],
      amountSats: paidSats(net, fee),
      icon: incoming ? SailSVGAsset.arrowDown : SailSVGAsset.arrowUp,
      color: SailTheme.of(context).colors.orange,
      title: !plain
          ? '$title, $amount'
          : feeOnly
          ? 'Paid $amount in fees'
          : several && !incoming
          ? 'Sent $amount to ${addresses.length} recipients'
          : address == null
          ? '${incoming ? 'Received' : 'Sent'} $amount'
          : incoming
          ? 'Received $amount on'
          : 'Sent $amount to',
      address: address,
      rows: _transactionRows(context, tx, titled: !feeOnly),
      steps: transactionSteps(tx, time: time),
      note: notes.isEmpty ? null : notes.join('\n\n'),
      error: model.sendAgainErrors[tx.txid] ?? model.transactionsError,
      buttons: _transactionButtons(context, tx, model),
    );
  }
}

/// The history of an L1 transaction.
List<ReceiptStep> transactionSteps(WalletTransaction tx, {required String time}) {
  final first = ReceiptStep(walletNetSats(tx) > 0 ? 'Seen by Your Node' : 'Sent', time, ReceiptStepState.done);
  if (tx.abandoned || tx.notInMempool) {
    return [first, ReceiptStep(transactionStatus(tx), transactionStatusDetail(tx), ReceiptStepState.failed)];
  }
  if (tx.immature) {
    return [
      ReceiptStep('Mined', time, ReceiptStepState.done),
      ReceiptStep(
        'Matures',
        transactionStatusDetail(tx),
        ReceiptStepState.current,
        progress: tx.maturityConfirmations == 0
            ? null
            : (tx.confirmations / tx.maturityConfirmations).clamp(0, 1).toDouble(),
      ),
    ];
  }
  final confirmed = tx.confirmations > 0;
  if (!confirmed && canCancelBid(tx)) {
    return [
      first,
      ReceiptStep(transactionStatus(tx), 'The mainchain already passed its block', ReceiptStepState.failed),
    ];
  }
  return [
    first,
    if (tx.hasBmmBid()) ReceiptStep(transactionStatus(tx), '', ReceiptStepState.done),
    ReceiptStep(
      'Confirmed',
      confirmed ? confirmationsText(tx.confirmations) : 'Waits for the next block',
      confirmed ? ReceiptStepState.done : ReceiptStepState.current,
    ),
  ];
}

/// Opens a transaction of L1. The node reads only the transactions of the wallet, so another one opens on the web.
Future<void> _openL1Transaction(BuildContext context, String txid) {
  final own = GetIt.I.get<TransactionProvider>().walletTransactions.any((tx) => tx.txid == txid);
  return own
      ? showTransactionDetails(context, txid)
      : openUrl(Uri.parse(mempoolTxUrl(txid, GetIt.I.get<BitcoinConfProvider>().network)));
}

/// [move] with the end of its bundle, also once the node of its sidechain lists it no more.
ActivityItem _withBundleEnd(ActivityItem move) {
  final (withdrawal, slot) = (move.withdrawal, move.slot);
  final bundle = withdrawal?.bundleId;
  if (withdrawal == null || slot == null || bundle == null || withdrawal.bundleStatus != BundleStatus.pending) {
    return move;
  }
  final record = withdrawalHistoryFor(slot).find(bundle);
  if (record == null || record.status == BundleStatus.pending) {
    return move;
  }
  final ended = mergeActivity(
    bitcoin: const [],
    sidechains: [
      SidechainHistory(
        key: move.account,
        name: move.accountName,
        slot: slot,
        withdrawals: [
          WithdrawalFacts(
            outpoint: withdrawal.outpoint,
            mainAddress: withdrawal.mainAddress,
            valueSats: withdrawal.valueSats,
            mainFeeSats: withdrawal.mainFeeSats,
            bundleId: bundle,
            bundleStatus: record.status,
            bundleHeight: record.height,
            paidHeight: record.paidHeight,
            votes: withdrawal.votes,
            voteThreshold: withdrawal.voteThreshold,
          ),
        ],
      ),
    ],
  );
  return move.withBundleOf(ended.single);
}

/// The receipt of a deposit or a withdrawal.
class MoveReceipt extends StatelessWidget {
  final ActivityItem item;

  /// The change of the balance that the row of this receipt shows, or null for the amount of [item].
  final int? sats;

  /// The L1 transaction of a deposit, with its [model], which adds the actions of the transaction.
  final WalletTransaction? tx;
  final OverviewViewModel? model;

  /// The transaction of the sidechain wallet, or null.
  final CoreTransaction? chainTx;
  final bool gone;

  /// Opens a transaction in the explorer of the open sidechain.
  final Future<void> Function(ExplorerRequest request)? openTransaction;
  final Future<void> Function() close;

  const MoveReceipt({
    super.key,
    required this.item,
    this.sats,
    this.tx,
    this.model,
    this.chainTx,
    this.gone = false,
    this.openTransaction,
    required this.close,
  });

  /// The fee on the sidechain. A node that lists its own coins tells none, so the debit of the wallet gives it.
  int get _feeSats {
    final sats = this.sats;
    return item.feeSats > 0 || chainTx == null || sats == null || sats >= 0
        ? item.feeSats
        : max(0, -sats - item.amountSats - item.mainchainFeeSats);
  }

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final (tx, model) = (this.tx, this.model);
    final item = _withBundleEnd(this.item);
    final deposit = item.kind == ActivityKind.deposit;
    final amount = formatter.formatSats(item.amountSats);
    final address = switch (item.address) {
      final address? when !deposit => displayAddress(address),
      final address => address,
    };
    final slot = item.slot;
    final bundle = item.withdrawal?.bundleId;
    final chain = slot == null ? null : Sidechain.fromSlot(slot);
    final openTransaction = this.openTransaction;
    final to = address == null ? '' : ' to';
    Future<void> openBundle(int slot, String bundle) async {
      await ModernPage.leave(context, close);
      await showSidechainWithdrawals(slot, bundle);
    }

    return ModernReceipt(
      close: close,
      menuItems: () => [
        copyAmountItem(context, sats ?? item.signedAmount),
        if (tx != null && model != null)
          ...transactionMenuItems(
            context,
            model,
            tx,
            skip: transactionPrimary(tx, walletSigns: model.walletSigns),
            copyTxid: true,
          )
        else ...[
          ...activityMenuItems(context, item, address: address),
          if (item.withdrawal case final withdrawal?)
            copyOutpointItem(context, withdrawal.outpoint)
          else if (chainTx case final tx?)
            copyOutpointItem(context, '${tx.txid}:${tx.vout}'),
        ],
      ],
      amountSats: item.amountSats,
      icon: chain == null ? SailSVGAsset.arrowRightLeft : chainRailIcon(chain.type),
      color: slotColor(context, slot),
      title: '${deposit ? 'Deposit' : 'Withdrawal'} of $amount$to',
      address: address,
      rows: [
        if (deposit) ModernValueRow('To', item.toAccountName ?? 'Slot $slot'),
        if (!deposit) ModernValueRow('From', item.accountName),
        if (_feeSats case final fee when fee > 0)
          ModernValueRow(deposit ? 'Deposit Fee' : 'Sidechain Fee', formatter.formatSats(fee)),
        if (item.mainchainFeeSats > 0) ModernValueRow('Mainchain Fee', formatter.formatSats(item.mainchainFeeSats)),
        if (item.note.isNotEmpty) ModernValueRow('Note', item.note),
        if ((bundle, slot) case (final bundle?, final slot?))
          ModernValueRow('Bundle', shortId(bundle), onTap: () => openBundle(slot, bundle)),
        txidRow(context, item.txid),
      ],
      steps: gone ? [moveReceiptSteps(item).first, goneReceiptStep] : moveReceiptSteps(item),
      note: gone ? null : moveReceiptNote(item),
      error: model?.sendAgainErrors[item.txid] ?? model?.transactionsError,
      buttons: [
        if (tx != null && model != null)
          ..._transactionButtons(context, tx, model)
        else if (deposit)
          ModernButton('View in Explorer', onPressed: () => _openL1Transaction(context, item.txid))
        else if (openTransaction != null)
          ModernButton(
            'View in Explorer',
            onPressed: () => openTransaction((txid: item.txid, sats: item.amountSats, address: item.address ?? '')),
          )
        else if ((bundle, slot) case (final bundle?, final slot?))
          ModernButton('View the Bundle', onPressed: () => openBundle(slot, bundle)),
      ],
    );
  }
}
