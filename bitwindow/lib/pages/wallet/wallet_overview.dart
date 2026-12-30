import 'dart:async';
import 'dart:convert';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/bump_fee_dialog.dart';
import 'package:bitwindow/pages/wallet/cpfp_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/csv.dart';
import 'package:bitwindow/utils/second_clock.dart';
import 'package:bitwindow/utils/transaction_search.dart';
import 'package:bitwindow/utils/wallet_amount.dart';
import 'package:bitwindow/widgets/modern_bump_fee.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:logger/logger.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// "3h05m ago", from [when] to [now].
String formatTimeAgo(DateTime when, DateTime now) => '${compactDuration(now.difference(when))} ago';

/// The subtitle of the lifetime fees card: the count of transactions the wallet paid a fee for.
String feesSubtitle(GetStatsResponse? stats) {
  final transactions = stats?.feeTransactionCount.toInt() ?? 0;
  return 'across $transactions transaction${transactions == 1 ? '' : 's'}';
}

/// The subtitle of the last activity card: the block of the newest transaction.
String lastActivitySubtitle(GetStatsResponse? stats) {
  if (stats == null || !stats.hasLastTxAt()) {
    return '';
  }
  if (stats.lastTxBlockHeight == 0) {
    return 'Unconfirmed';
  }
  return 'at block ${formatWithThousandSpacers(stats.lastTxBlockHeight)}';
}

class OverviewTab extends StatelessWidget {
  const OverviewTab({super.key});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    return ViewModelBuilder<OverviewViewModel>.reactive(
      viewModelBuilder: () => OverviewViewModel(),
      builder: (context, model, child) {
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) {
            if (SailStyleValues.phoneLayout(context)) {
              return _PhoneOverview(model: model, formatter: formatter);
            }
            return WalletOverviewDesktop(model: model);
          },
        );
      },
    );
  }
}

class _PhoneOverview extends StatelessWidget {
  final OverviewViewModel model;
  final FormatterProvider formatter;

  const _PhoneOverview({required this.model, required this.formatter});

  @override
  Widget build(BuildContext context) {
    final conf = GetIt.I.get<BitcoinConfProvider>();
    return SingleChildScrollView(
      child: SailColumn(
        spacing: SailStyleValues.padding16,
        children: [
          _StatsGrid(
            phone: true,
            stats: [
              WalletStats(
                title: 'Lifetime Fees Paid',
                value: formatter
                    .formatSats(model.stats?.totalFeesSats.toInt() ?? 0)
                    .replaceAll(' ${formatter.currentUnit.symbol}', ''),
                subtitle: feesSubtitle(model.stats),
                bitcoinAmount: true,
                icon: SailSVGAsset.bitcoin,
              ),
              WalletStats(
                title: 'Number of UTXOs',
                value: model.stats?.utxosCurrent.toString() ?? '0',
                subtitle:
                    '${model.stats?.utxosUniqueAddresses.toString() ?? '0'} unique address${model.stats?.utxosUniqueAddresses.toInt() == 1 ? '' : 'es'}',
                icon: SailSVGAsset.coins,
              ),
              SailTooltip(
                message: conf.networkSupportsSidechains ? '' : 'Sidechains require eCash or Signet network',
                child: Opacity(
                  opacity: conf.networkSupportsSidechains ? 1.0 : 0.4,
                  child: WalletStats(
                    title: 'Sidechain Deposit Volume',
                    phoneTitle: 'Sidechain Deposits',
                    value: conf.networkSupportsSidechains
                        ? formatter
                              .formatSats(model.stats?.sidechainDepositVolume.toInt() ?? 0)
                              .replaceAll(' ${formatter.currentUnit.symbol}', '')
                        : '-',
                    subtitle: conf.networkSupportsSidechains
                        ? '${formatter.formatSats(model.stats?.sidechainDepositVolumeLast30Days.toInt() ?? 0)} last 30 days'
                        : 'Switch networks to unlock',
                    bitcoinAmount: conf.networkSupportsSidechains,
                    icon: SailSVGAsset.wallet,
                  ),
                ),
              ),
              LastActivityStats(stats: model.stats),
            ],
          ),
          TransactionTable(
            model: model,
            searchWidget: SailTextField(
              controller: model.searchController,
              hintText: _searchHint,
            ),
          ),
        ],
      ),
    );
  }
}

const String _searchHint = 'Search with txid, address or amount';

/// The UTXO stat of the strip, such as "6 on 5 addresses".
String utxoStatText(GetStatsResponse? stats) {
  final addresses = stats?.utxosUniqueAddresses.toInt() ?? 0;
  return '${stats?.utxosCurrent.toInt() ?? 0} on $addresses address${addresses == 1 ? '' : 'es'}';
}

/// The desktop Overview: the balance strip over the transactions, and the side panel of the selected one.
class WalletOverviewDesktop extends StatefulWidget {
  final OverviewViewModel model;

  const WalletOverviewDesktop({super.key, required this.model});

  @override
  State<WalletOverviewDesktop> createState() => _WalletOverviewDesktopState();
}

class _WalletOverviewDesktopState extends State<WalletOverviewDesktop> {
  String? _selectedTxid;

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final selected = model.historyLoading ? null : model.entries.firstWhereOrNull((tx) => tx.txid == _selectedTxid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WalletStripScroll(child: WalletBalanceStrip(model: model)),
        const SizedBox(height: walletGap),
        Expanded(
          child: SailPageWithPanel(
            narrowWidth: walletNarrowWidth,
            panel: selected == null
                ? null
                : TransactionSidePanel(
                    tx: selected,
                    model: model,
                    onClose: () async => setState(() => _selectedTxid = null),
                  ),
            child: TransactionTable(
              model: model,
              searchWidget: WalletSearchField(controller: model.searchController, hintText: _searchHint),
              selectedTxid: selected?.txid,
              onRowTap: (txid) => setState(() => _selectedTxid = txid == _selectedTxid ? null : txid),
            ),
          ),
        ),
      ],
    );
  }
}

/// The top strip of the Overview: the balance, the wallet stats, and Send and Receive.
class WalletBalanceStrip extends StatelessWidget {
  final OverviewViewModel model;

  const WalletBalanceStrip({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final conf = GetIt.I<BitcoinConfProvider>();
    final formatter = GetIt.I<FormatterProvider>();
    final stats = model.stats;
    // A failed read must not leave the last numbers up as if they were new.
    final failed = model.statsError != null;
    String value(String text) => failed ? '-' : text;
    final balanceFailed = model.balanceError != null;

    // A number that no read gave yet is not a zero.
    Widget skeleton(bool loading, Widget child) => SailSkeletonizer(
      description: _loadingDescription,
      enabled: loading,
      child: child,
    );
    Widget stat(String label, String text) => skeleton(model.statsLoading, SailStat(label: label, value: text));
    Widget balanceStat(String label, int sats) => skeleton(
      model.balanceLoading,
      SailStat(label: label, value: balanceFailed ? '-' : walletAmountText(sats)),
    );

    return SailStrip(
      lead: skeleton(
        model.balanceLoading,
        WalletAmountBlock(
          label: 'Balance',
          amount: balanceFailed ? '-' : formatter.formatSats(model.balanceSats),
          sats: balanceFailed ? null : '${formatWithThousandSpacers(model.balanceSats)} sats',
        ),
      ),
      stats: [
        balanceStat('Unconfirmed', model.pendingSats),
        if (!balanceFailed && model.maturingSats > 0) balanceStat('Maturing', model.maturingSats),
        stat('Lifetime Fees', value(walletAmountText(stats?.totalFeesSats.toInt() ?? 0))),
        stat('UTXOs', value(utxoStatText(stats))),
        SailTooltip(
          message: conf.networkSupportsSidechains ? '' : 'Sidechains require eCash or Signet network',
          child: Opacity(
            opacity: conf.networkSupportsSidechains ? 1.0 : 0.4,
            child: stat(
              'Sidechain Deposits, 30 Days',
              conf.networkSupportsSidechains
                  ? value(walletAmountText(stats?.sidechainDepositVolumeLast30Days.toInt() ?? 0))
                  : '-',
            ),
          ),
        ),
        LastActivityStats(
          stats: stats,
          builder: (age) => stat('Last Activity', value(age)),
        ),
      ],
      actions: [
        SailButton(label: 'Send', onPressed: () async => WalletPage.openSubtab('Send')),
        SailButton(
          label: 'Receive',
          variant: ButtonVariant.secondary,
          onPressed: () async => WalletPage.openSubtab('Receive'),
        ),
      ],
    );
  }
}

/// Received or Sent, from what [tx] did to the balance of this wallet.
String transactionDirection(WalletTransaction tx) => walletNetSats(tx) > 0 ? 'Received' : 'Sent';

/// The title of a history row: its note, else its direction.
String transactionTitle(WalletTransaction tx) {
  if (tx.note.isNotEmpty) {
    return tx.note;
  }
  return transactionDirection(tx);
}

/// The second line of the status of a history row.
String transactionStatusDetail(WalletTransaction tx) {
  if (tx.abandoned) {
    return '';
  }
  if (tx.notInMempool) {
    return 'Not in balance';
  }
  if (tx.immature) {
    final left = tx.maturityConfirmations - tx.confirmations;
    return '$left block${left == 1 ? '' : 's'} left';
  }
  if (tx.hasDepositRequest()) {
    return tx.confirmations == 0 ? 'Unconfirmed' : 'Confirmed';
  }
  return confirmationsText(tx.confirmations);
}

/// The dot color of a transaction status.
SailStatusTone transactionTone(WalletTransaction tx) {
  if (tx.abandoned || canCancelBid(tx)) {
    return SailStatusTone.neutral;
  }
  if (tx.notInMempool) {
    return SailStatusTone.error;
  }
  if (tx.immature) {
    return SailStatusTone.info;
  }
  return tx.confirmations == 0 ? SailStatusTone.warning : SailStatusTone.success;
}

/// The one main action of a transaction panel, or null.
enum TransactionPrimary { sendAgain, cancelBid, bumpFee, accelerate }

TransactionPrimary? transactionPrimary(WalletTransaction tx, {required bool walletSigns}) {
  if (canSendAgain(tx)) {
    return TransactionPrimary.sendAgain;
  }
  if (canCancelBid(tx)) {
    return TransactionPrimary.cancelBid;
  }
  if (canBumpFee(tx, walletSigns: walletSigns)) {
    return TransactionPrimary.bumpFee;
  }
  if (canAccelerate(tx, walletSigns: walletSigns)) {
    return TransactionPrimary.accelerate;
  }
  return null;
}

/// The row menu of a transaction, without [skip], the action the panel shows as its button.
List<SailMenuEntity> transactionMenuItems(
  BuildContext context,
  OverviewViewModel model,
  WalletTransaction entry, {
  TransactionPrimary? skip,
  bool copyTxid = false,
}) {
  return [
    if (copyTxid)
      SailMenuItem(
        onSelected: () async {
          await Clipboard.setData(ClipboardData(text: entry.txid));
          if (context.mounted) {
            showSailToast(context, 'TXID copied to clipboard');
          }
        },
        child: SailText.primary12('Copy TXID'),
      ),
    SailMenuItem(
      onSelected: () async {
        await showTransactionDetails(context, entry.txid);
      },
      child: SailText.primary12('Show Details'),
    ),
    SailMenuItem(
      onSelected: () async {
        await Future.microtask(() async {
          if (context.mounted) {
            await model.editNote(context, entry);
          }
        });
      },
      child: SailText.primary12(entry.note.isEmpty ? 'Add Note' : 'Update Note'),
    ),
    if (canSendAgain(entry) && skip != TransactionPrimary.sendAgain)
      SailMenuItem(
        onSelected: () async {
          await model.sendAgain(entry);
          final error = model.sendAgainErrors[entry.txid];
          if (error != null && context.mounted) {
            showSailToast(context, error, variant: SailToastVariant.destructive);
          }
        },
        child: SailText.primary12('Send Again'),
      ),
    if (canCancelBid(entry) && skip != TransactionPrimary.cancelBid)
      SailMenuItem(
        onSelected: () async {
          await model.cancelBid(context, entry);
        },
        child: SailText.primary12('Cancel Bid'),
      ),
    if (canBumpFee(entry, walletSigns: model.walletSigns) && skip != TransactionPrimary.bumpFee)
      SailMenuItem(
        onSelected: () async {
          await model.openBumpFee(context, entry);
        },
        child: SailText.primary12('Bump Fee'),
      ),
    // CPFP - accelerate an unconfirmed incoming tx whose
    // output this wallet can spend (RBF can't bump it).
    if (canAccelerate(entry, walletSigns: model.walletSigns) && skip != TransactionPrimary.accelerate)
      SailMenuItem(
        onSelected: () async {
          await model.accelerateCpfp(context, entry);
        },
        child: SailText.primary12('Accelerate (CPFP)'),
      ),
    MempoolMenuItem(txid: entry.txid),
  ];
}

/// The side panel of one transaction: amount, status, the one main action and the details.
class TransactionSidePanel extends StatelessWidget {
  final WalletTransaction tx;
  final OverviewViewModel model;
  final Future<void> Function() onClose;

  const TransactionSidePanel({super.key, required this.tx, required this.model, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final net = walletNetSats(tx);
    final primary = transactionPrimary(tx, walletSigns: model.walletSigns);
    final time = tx.confirmationTime.timestamp.toDateTime().toLocal();
    final detail = transactionStatusDetail(tx);
    final addresses = shownTransactionAddresses(tx);

    return SailSidePanel(
      title: transactionTitle(tx),
      menuItems: () => transactionMenuItems(context, model, tx, skip: primary, copyTxid: true),
      onClose: onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WalletAmountBlock(
            amount: '${net > 0 ? '+' : '-'}${formatter.formatSats(net.abs())}',
            sats: '${formatWithThousandSpacers(net.abs())} sats',
            color: tx.abandoned ? theme.colors.textSecondary : null,
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: SailStatusPill(
              label: detail.isEmpty ? transactionStatus(tx) : '${transactionStatus(tx)} \u00b7 $detail',
              tone: transactionTone(tx),
            ),
          ),
          if (transactionHint(tx) case final hint?) ...[
            const SizedBox(height: 8),
            SailText.secondary13(hint),
          ],
          if (tx.warningMessage.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            SailText.primary13(tx.warningMessage, color: theme.colors.orange, overflow: TextOverflow.visible),
          ],
          if (primary != null) ...[
            const SizedBox(height: 16),
            SailButton(
              label: switch (primary) {
                TransactionPrimary.sendAgain => 'Send Again',
                TransactionPrimary.cancelBid => 'Cancel Bid',
                TransactionPrimary.bumpFee => 'Bump Fee',
                TransactionPrimary.accelerate => 'Accelerate (CPFP)',
              },
              loadingLabel: 'Wait',
              onPressed: () async => switch (primary) {
                TransactionPrimary.sendAgain => model.sendAgain(tx),
                TransactionPrimary.cancelBid => model.cancelBid(context, tx),
                TransactionPrimary.bumpFee => model.openBumpFee(context, tx),
                TransactionPrimary.accelerate => model.accelerateCpfp(context, tx),
              },
            ),
          ],
          if (model.sendAgainErrors[tx.txid] case final error?) ...[
            const SizedBox(height: 8),
            SailText.primary13(error, color: theme.colors.error, overflow: TextOverflow.visible),
          ],
          const SizedBox(height: 16),
          SailDetailGroup(
            title: 'Details',
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            children: [
              SailDetailLine(label: 'Date', value: formatTime(time), wrap: true, gap: 16),
              if (addresses.isNotEmpty)
                SailDetailLine(
                  label: net > 0 ? 'Address' : 'To',
                  value: addresses.map(middleEllipsisAddress).join('\n'),
                  wrap: true,
                  gap: 16,
                ),
              if (tx.opReturnText.isNotEmpty)
                SailDetailLine(label: opReturnLabel, value: tx.opReturnText, wrap: true, gap: 16),
              SailDetailLine(label: 'TXID', value: shortId(tx.txid), wrap: true, gap: 16),
              if (tx.feeSats > 0)
                SailDetailLine(label: 'Fee', value: formatter.formatSats(tx.feeSats.toInt()), wrap: true, gap: 16),
              if (tx.confirmations > 0)
                SailDetailLine(
                  label: 'Block',
                  value: formatWithThousandSpacers(tx.confirmationTime.height),
                  wrap: true,
                  gap: 16,
                ),
            ],
          ),
          if (tx.note.isNotEmpty || tx.addressLabel.isNotEmpty) ...[
            const SizedBox(height: 16),
            SailDetailGroup(
              title: 'Note',
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              children: [
                if (tx.note.isNotEmpty) SailDetailLine(label: 'Note', value: tx.note, wrap: true, gap: 16),
                if (tx.addressLabel.isNotEmpty)
                  SailDetailLine(label: 'Address Label', value: tx.addressLabel, wrap: true, gap: 16),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String middleEllipsisAddress(String address) => middleEllipsis(address, keep: 10);

/// Column keys of the phone transaction table, in the order the table draws them.
const List<String> phoneTransactionColumns = ['date', 'status', 'amount'];

/// Column keys of the desktop transaction table, in the order the table draws them.
const List<String> desktopTransactionColumns = ['title', 'status', 'address', 'date', 'amount'];

/// Below this table width the desktop history leaves out the address, which the side panel shows.
const double _historyAddressMinWidth = 720;

/// Below this table width the title gets only what the other columns leave, so the amount stays in view.
const double _historyTitleWidth = 220;
const double _historyAddressWidth = 240;

const double _statusDotWidth = 13;
const double _statusMarkWidth = 18;

/// The columns of the desktop transaction table in a table of [width].
List<String> visibleTransactionColumns(double width) => [
  for (final column in desktopTransactionColumns)
    if (column != 'address' || width >= _historyAddressMinWidth) column,
];

const _cellPadding = EdgeInsets.symmetric(horizontal: SailStyleValues.padding08);
const _phoneCellPadding = EdgeInsets.symmetric(horizontal: SailStyleValues.padding04);

/// The phone date column fits its header: the name, the sort arrow and the date filter.
const double _phoneDateWidth = 88;

/// The amount of a history row on a phone, with no unit.
String phoneHistoryAmount(int sats, BitcoinUnit unit) =>
    unit == BitcoinUnit.btc ? formatBitcoin(satoshiToBTC(sats), symbol: '') : formatWithThousandSpacers(sats);

const String _loadingDescription = 'Waiting for enforcer to boot and wallet to sync..';

/// The phone form of the loading transaction table: grey bars in a panel, and what the table waits for.
class OverviewLoadingSkeleton extends StatelessWidget {
  final String description;

  const OverviewLoadingSkeleton({super.key, required this.description});

  static const int barCount = 6;
  static const double barHeight = 24;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colors.border),
        borderRadius: theme.chrome.radiusLarge,
        color: theme.chrome.panel(theme.colors).color,
      ),
      child: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding16),
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < barCount; i++)
              Container(
                key: ValueKey('overview_skeleton_bar_$i'),
                height: barHeight,
                decoration: BoxDecoration(color: theme.colors.divider, borderRadius: theme.chrome.radiusSmall),
              ),
            SailText.secondary13(description),
          ],
        ),
      ),
    );
  }
}

/// Only a transaction that waits for a block can carry a replacement, and only
/// a wallet that signs alone can build one. Whether this wallet signs its
/// inputs comes from the backend preview, because a self-send and a
/// consolidation both read as amount zero here.
bool canBumpFee(WalletTransaction tx, {required bool walletSigns}) =>
    walletSigns && tx.confirmations == 0 && !tx.abandoned && !canCancelBid(tx);

/// A transaction the node dropped can go to the node again, with its dropped parents.
bool canSendAgain(WalletTransaction tx) => tx.notInMempool && !tx.abandoned;

/// A lost bid names a mainchain block the chain already built past, so no miner
/// can take it. A replacement is the only way back to the coins.
bool canCancelBid(WalletTransaction tx) => tx.hasBmmBid() && tx.bmmBid.lost && !tx.abandoned;

/// An unconfirmed payment to a wallet that signs alone can pay for its own confirmation with a child.
bool canAccelerate(WalletTransaction tx, {required bool walletSigns}) =>
    walletSigns && tx.confirmations == 0 && !tx.abandoned && !tx.notInMempool && tx.receivedSatoshi > tx.sentSatoshi;

/// What the status cell of an abandoned transaction tells on hover.
const String abandonedHint = 'The chain dropped this transaction. It does not count in your balance.';

/// What the status of a transaction that the node dropped from its mempool tells.
const String notInMempoolHint =
    'Your node dropped this transaction from its mempool. It does not count in your balance until a node takes it again.';

/// The hint of the status of [tx], or null.
String? transactionHint(WalletTransaction tx) {
  if (tx.abandoned) {
    return abandonedHint;
  }
  if (tx.notInMempool) {
    return notInMempoolHint;
  }
  return null;
}

/// What the status column says about one transaction.
String transactionStatus(WalletTransaction tx) {
  if (tx.abandoned) {
    return 'Abandoned';
  }
  if (tx.notInMempool) {
    return 'Not in mempool';
  }
  if (tx.hasBmmBid()) {
    return tx.bmmBid.lost ? 'BMM bid \u00b7 Lost' : 'BMM bid \u00b7 Slot ${tx.bmmBid.slot}';
  }
  if (tx.hasDepositRequest()) {
    return 'Deposit \u00b7 Slot ${tx.depositRequest.slot}';
  }
  if (tx.immature) {
    return 'Maturing (${tx.confirmations}/${tx.maturityConfirmations})';
  }
  return tx.confirmations == 0 ? 'Unconfirmed' : 'Confirmed';
}

/// The status of [tx] on one line, for a CSV or a label and value row.
String transactionStatusLine(WalletTransaction tx) =>
    tx.hasDepositRequest() ? '${transactionStatus(tx)} \u00b7 ${transactionStatusDetail(tx)}' : transactionStatus(tx);

/// What [tx] did to this wallet, as label and value rows.
List<(String, String)> walletTransactionRows(WalletTransaction tx, FormatterProvider formatter) {
  final addresses = shownTransactionAddresses(tx);
  return [
    ('Date', formatTime(tx.confirmationTime.timestamp.toDateTime().toLocal())),
    ('Status', transactionStatusLine(tx)),
    ('Amount', signedAmount(walletNetSats(tx), formatter.formatSats)),
    if (addresses.isNotEmpty) (addresses.length == 1 ? 'Address' : 'Addresses', addresses.join('\n')),
    if (tx.opReturnText.isNotEmpty) (opReturnLabel, tx.opReturnText),
    if (tx.note.isNotEmpty) ('Note', tx.note),
  ];
}

/// The history as CSV, one row per transaction, with the status that the history shows.
String transactionsCsv(List<WalletTransaction> transactions) {
  final headers = [
    'Date',
    'TXID',
    'Type',
    'Status',
    'Address',
    'Label',
    'Amount (${activeTicker.symbol})',
    'Amount (sats)',
    'Fee (sats)',
    'Note',
    'Block Height',
    opReturnLabel,
  ];

  final rows = <List<String>>[headers];

  for (final tx in transactions) {
    final netAmount = walletNetSats(tx);
    final amountBTC = (netAmount / 100000000).toStringAsFixed(8);
    final date = DateFormat('yyyy-MM-dd HH:mm:ss').format(tx.confirmationTime.timestamp.toDateTime().toLocal());

    rows.add([
      date,
      tx.txid,
      transactionDirection(tx),
      transactionStatusLine(tx),
      shownTransactionAddresses(tx).join('; '),
      tx.addressLabel,
      amountBTC,
      netAmount.toString(),
      tx.feeSats.toString(),
      tx.note,
      tx.confirmations == 0 ? '' : tx.confirmationTime.height.toString(),
      csvLiteral(tx.opReturnText),
    ]);
  }

  return encodeCsv(rows);
}

/// What the history says when it shows no row.
String historyEmptyText({required bool filtered}) => filtered ? 'No transactions match' : 'No transactions yet';

/// The name of the data output of a transaction, as the history shows it.
const String opReturnLabel = 'OP_RETURN';

/// The address cell of a history row: a short address, the label where it has
/// one, and the count of the other addresses. A row with no address shows its OP_RETURN text.
String historyAddressText(WalletTransaction tx) {
  if (tx.address.isEmpty && tx.opReturnText.isNotEmpty) {
    return '$opReturnLabel \u00b7 ${tx.opReturnText}';
  }
  final address = middleEllipsis(displayAddress(tx.address), keep: 10);
  final labelled = tx.addressLabel.isEmpty ? address : '$address (${tx.addressLabel})';
  final others = tx.payments.map((payment) => payment.address).toSet().length - 1;
  return others > 0 ? '$labelled +$others' : labelled;
}

/// [rows] with the address book label of each address. A row the book holds no label for keeps its own.
List<WalletTransaction> withBookLabels(List<WalletTransaction> rows, Map<String, String> labels) => [
  for (final tx in rows)
    switch (labels[tx.address]) {
      final label? when label != tx.addressLabel => tx.deepCopy()..addressLabel = label,
      _ => tx,
    },
];

/// The note editor of [tx]. It closes after [save] completes, and shows the error of a failed [save].
Future<void> showTransactionNoteDialog(
  BuildContext context,
  WalletTransaction tx,
  Future<void> Function(String note) save,
) {
  return showThemedDialog(
    context: context,
    builder: (dialogContext) => SailModal(
      constraints: const BoxConstraints(maxWidth: 400),
      child: SailCardEditValues(
        title: tx.note.isEmpty ? 'Add Note' : 'Edit Note',
        subtitle: "${tx.note.isEmpty ? "Set a" : "Update the"} note and click Save when you're done",
        fields: [
          EditField(name: 'Note', currentValue: tx.note),
        ],
        onSave: (updatedFields) async {
          final note = updatedFields.firstWhere((f) => f.name == 'Note').currentValue;
          try {
            await save(note);
          } catch (e) {
            GetIt.I<Logger>().e('failed to save the note of ${tx.txid}: $e');
            if (isExpectedBootError(e)) {
              return 'Could not save the note. Check Daemon Status, then try again.';
            }
            return 'Failed to save the note: $e';
          }
          if (dialogContext.mounted) {
            Navigator.of(dialogContext).pop();
          }
          return null;
        },
      ),
    ),
  );
}

/// [entries] sorted by [column]. Rows with the same value keep the date order, newest first.
List<WalletTransaction> sortTransactions(
  List<WalletTransaction> entries, {
  required String column,
  required bool ascending,
}) {
  int byColumn(WalletTransaction a, WalletTransaction b) => switch (column) {
    'txid' => a.txid.compareTo(b.txid),
    'address' => a.address.compareTo(b.address),
    'note' => a.note.compareTo(b.note),
    'title' => transactionTitle(a).compareTo(transactionTitle(b)),
    'status' => a.confirmations.compareTo(b.confirmations),
    'amount' => walletNetSats(a).abs().compareTo(walletNetSats(b).abs()),
    _ => 0,
  };

  return List<WalletTransaction>.from(entries)..sort((a, b) {
    final order = ascending ? byColumn(a, b) : byColumn(b, a);
    if (order != 0) {
      return order;
    }
    return column == 'date' && ascending ? newestTransactionFirst(b, a) : newestTransactionFirst(a, b);
  });
}

class TransactionTable extends StatefulWidget {
  final Widget searchWidget;
  final OverviewViewModel model;

  /// The row the side panel shows. Desktop only.
  final String? selectedTxid;
  final ValueChanged<String>? onRowTap;

  const TransactionTable({
    super.key,
    required this.model,
    required this.searchWidget,
    this.selectedTxid,
    this.onRowTap,
  });

  @override
  State<TransactionTable> createState() => _TransactionTableState();
}

class _TransactionTableState extends State<TransactionTable> {
  String sortColumn = 'date';
  bool sortAscending = false;

  List<WalletTransaction> get sortedEntries =>
      sortTransactions(widget.model.entries, column: sortColumn, ascending: sortAscending);

  void onSort(String column) {
    setState(() {
      if (sortColumn == column) {
        sortAscending = !sortAscending;
      } else {
        sortColumn = column;
        sortAscending = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!SailStyleValues.phoneLayout(context)) {
      final theme = SailTheme.of(context);
      final model = widget.model;
      final entries = sortedEntries;
      return WalletTableCard(
        title: 'Transactions',
        error: model.historyError,
        toolbar: [
          widget.searchWidget,
          WalletDateRangeButton(range: model.dateRange, onChanged: model.setDateRange),
          SailButton(
            label: 'Export CSV',
            variant: ButtonVariant.ghost,
            small: true,
            disabled: model.historyLoading,
            onPressed: () async {
              await model.exportTransactionsToCSV(context, entries);
            },
          ),
        ],
        child: SailSkeletonizer(
          description: _loadingDescription,
          enabled: model.historyLoading,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = visibleTransactionColumns(constraints.maxWidth);
              return SailTable(
                getRowId: (index) => entries[index].txid,
                selectedRowId: widget.selectedTxid,
                onRowTap: widget.onRowTap,
                cellHeight: 52,
                headerBuilder: (context) => [
                  SailTableHeaderCell(name: 'Transaction', padding: _cellPadding, onSort: () => onSort('title')),
                  SailTableHeaderCell(name: 'Status', padding: _cellPadding, onSort: () => onSort('status')),
                  if (columns.contains('address'))
                    SailTableHeaderCell(name: 'Address', padding: _cellPadding, onSort: () => onSort('address')),
                  SailTableHeaderCell(name: 'Date', padding: _cellPadding, onSort: () => onSort('date')),
                  SailTableHeaderCell(
                    name: 'Amount',
                    padding: _cellPadding,
                    alignment: Alignment.centerRight,
                    onSort: () => onSort('amount'),
                  ),
                ],
                rowBuilder: (context, row, selected) {
                  final entry = entries[row];
                  final muted = entry.abandoned ? theme.colors.textSecondary : null;
                  final net = walletNetSats(entry);
                  final time = entry.confirmationTime.timestamp.toDateTime().toLocal();
                  return [
                    SailTableCell(
                      value: transactionTitle(entry),
                      secondaryValue: shortId(entry.txid),
                      copyValue: entry.txid,
                      textColor: muted,
                      padding: _cellPadding,
                      shrink: true,
                      maxColumnWidth: _historyTitleWidth,
                    ),
                    historyStatusCell(context, entry, padding: _cellPadding),
                    if (columns.contains('address'))
                      SailTableCell(
                        value: historyAddressText(entry),
                        padding: _cellPadding,
                        copyValue: entry.address.isEmpty
                            ? entry.opReturnText
                            : shownTransactionAddresses(entry).join('\n'),
                        maxColumnWidth: _historyAddressWidth,
                        child: SailText.primary13(
                          historyAddressText(entry),
                          color: muted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    SailTableCell(
                      value: formatDay(time),
                      secondaryValue: formatClock(time),
                      padding: _cellPadding,
                      textColor: muted,
                    ),
                    SailTableCell(
                      value: '${net > 0 ? '+' : '-'}${walletAmountText(net.abs())}',
                      secondaryValue: walletUnitText(),
                      alignment: Alignment.centerRight,
                      textColor: muted ?? (net > 0 ? theme.colors.success : null),
                      padding: _cellPadding,
                    ),
                  ];
                },
                contextMenuItems: (rowId) {
                  final entry = entries.firstWhere((e) => e.txid == rowId);
                  return transactionMenuItems(context, model, entry);
                },
                rowCount: entries.length,
                emptyPlaceholder: model.historyRead ? historyEmptyText(filtered: model.filtered) : null,
                sortColumnIndex: columns.indexOf(sortColumn),
                sortAscending: sortAscending,
                onSort: (columnIndex, ascending) => onSort(columns[columnIndex]),
              );
            },
          ),
        ),
      );
    }
    final formatter = GetIt.I<FormatterProvider>();
    final entries = sortedEntries;
    final model = widget.model;
    return SailCard(
      title: 'Wallet Transaction History',
      error: model.historyError,
      titleTooltip: 'This transaction list contains all your wallet transactions. Sends, receives, and sidechain-interaction transactions.',
      bottomPadding: false,
      widgetHeaderEnd: SailButton(
        label: 'Export CSV',
        variant: ButtonVariant.secondary,
        small: true,
        icon: SailSVGAsset.iconDownload,
        disabled: model.historyLoading,
        onPressed: () async {
          await model.exportTransactionsToCSV(context, entries);
        },
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding16),
            child: widget.searchWidget,
          ),
          SizedBox(
            height: 300,
            child: model.historyLoading
                ? const Align(
                    alignment: Alignment.topCenter,
                    child: OverviewLoadingSkeleton(description: _loadingDescription),
                  )
                : ListenableBuilder(
                    listenable: formatter,
                    builder: (context, child) => SailTable(
                      getRowId: (index) => entries[index].txid,
                      cellHeight: 52,
                      headerBuilder: (context) => [
                        SailTableHeaderCell(
                          name: 'Date',
                          padding: _phoneCellPadding,
                          onSort: () => onSort('date'),
                          filterWidget: SailTooltip(
                            message: 'Filter by date range',
                            child: DateFilter(range: model.dateRange, onChanged: model.setDateRange),
                          ),
                        ),
                        SailTableHeaderCell(name: 'Status', padding: _phoneCellPadding, onSort: () => onSort('status')),
                        SailTableHeaderCell(name: 'Amount', padding: _phoneCellPadding, onSort: () => onSort('amount')),
                      ],
                      rowBuilder: (context, row, selected) {
                        final entry = entries[row];
                        final muted = entry.abandoned ? context.sailTheme.colors.textSecondary : null;
                        final time = entry.confirmationTime.timestamp.toDateTime().toLocal();
                        return [
                          SailTableCell(
                            value: formatDay(time),
                            secondaryValue: formatClock(time),
                            textColor: muted,
                            width: _phoneDateWidth,
                            padding: _phoneCellPadding,
                          ),
                          historyStatusCell(context, entry, padding: _phoneCellPadding, fill: true),
                          SailTableCell(
                            value: signedAmount(
                              walletNetSats(entry),
                              (sats) => phoneHistoryAmount(sats, formatter.currentUnit),
                            ),
                            textColor: muted,
                            hugContent: true,
                            padding: _phoneCellPadding,
                          ),
                        ];
                      },
                      contextMenuItems: (rowId) {
                        final entry = entries.firstWhere((e) => e.txid == rowId);
                        return transactionMenuItems(context, model, entry);
                      },
                      rowCount: entries.length,
                      emptyPlaceholder: model.historyRead ? historyEmptyText(filtered: model.filtered) : null,
                      resizableColumns: false,
                      sortColumnIndex: phoneTransactionColumns.indexOf(sortColumn),
                      sortAscending: sortAscending,
                      onSort: (columnIndex, ascending) => onSort(phoneTransactionColumns[columnIndex]),
                      onDoubleTap: (rowId) => showTransactionDetails(context, rowId),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The status cell of a history row: the status dot, the status, its detail, and the warning and maturing marks.
/// A [fill] cell takes only the width the other columns leave.
SailTableCell historyStatusCell(
  BuildContext context,
  WalletTransaction entry, {
  required EdgeInsets padding,
  bool fill = false,
}) {
  final theme = SailTheme.of(context);
  final status = transactionStatus(entry);
  final cell = WalletStatusCell(
    tone: transactionTone(entry),
    status: status,
    detail: transactionStatusDetail(entry),
    color: entry.abandoned ? theme.colors.textSecondary : null,
    marks: [
      if (entry.warningMessage.trim().isNotEmpty)
        SailTooltip(
          message: entry.warningMessage,
          maxWidth: 320,
          child: Semantics(
            label: entry.warningMessage,
            child: SailSVG.icon(SailSVGAsset.triangleAlert, width: 14, color: theme.colors.orange),
          ),
        ),
      if (entry.immature) SailSVG.icon(SailSVGAsset.hourglass, width: 14, color: theme.colors.orange),
    ],
  );
  final hint = transactionHint(entry);
  return SailTableCell(
    value: status,
    leadingWidth: _statusDotWidth + cell.marks.length * _statusMarkWidth,
    padding: padding,
    fill: fill,
    child: hint == null ? cell : SailTooltip(message: hint, maxWidth: 320, child: cell),
  );
}

/// Orchestrator migration status:
/// - Balance: routed via BalanceProvider (now on orchestrator)
/// - Transactions: routed via TransactionProvider (already on orchestrator)
/// - getStats: STAYS on bitwindowd — BW-only aggregate stats from SQLite
/// - bumpFee: routed via orchestrator
/// - editNote: STAYS on bitwindowd — transaction notes live in BW SQLite
class OverviewViewModel extends BaseViewModel with ChangeTrackingMixin {
  final TransactionProvider _txProvider = GetIt.I<TransactionProvider>();
  final BitwindowRPC _bitwindowRPC = GetIt.I<BitwindowRPC>();
  final OrchestratorWalletRPC _orchestratorWallet = GetIt.I<OrchestratorRPC>().wallet;
  final OrchestratorBmmRPC _orchestratorBmm = GetIt.I<OrchestratorRPC>().bmm;
  final EnforcerRPC _enforcerRPC = GetIt.I<EnforcerRPC>();
  final BalanceProvider _balanceProvider = GetIt.I<BalanceProvider>();
  final AddressBookProvider _addressBook = GetIt.I<AddressBookProvider>();
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  ({DateTime start, DateTime end})? dateRange;

  List<WalletTransaction> get entries {
    if (historyLoading) {
      return [
        WalletTransaction(
          txid: 'dummy_tx_1',
          feeSats: Int64(1000),
          receivedSatoshi: Int64(50000000), // 0.5 BTC
          sentSatoshi: Int64(0),
          address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
          addressLabel: 'Main Wallet',
          note: 'Received payment',
          confirmations: 1,
          confirmationTime: Confirmation(
            height: 800000,
            timestamp: Timestamp.fromDateTime(DateTime(2024)),
          ),
        ),
        WalletTransaction(
          txid: 'dummy_tx_2',
          feeSats: Int64(2000),
          receivedSatoshi: Int64(0),
          sentSatoshi: Int64(100000000), // 1 BTC
          address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
          addressLabel: 'Exchange',
          note: 'Sent to exchange',
          confirmations: 1,
          confirmationTime: Confirmation(
            height: 800001,
            timestamp: Timestamp.fromDateTime(DateTime(2024)),
          ),
        ),
        WalletTransaction(
          txid: 'dummy_tx_3',
          feeSats: Int64(1500),
          receivedSatoshi: Int64(25000000), // 0.25 BTC
          sentSatoshi: Int64(0),
          address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
          addressLabel: 'Mining Pool',
          note: 'Mining reward',
          confirmations: 1,
          confirmationTime: Confirmation(
            height: 800002,
            timestamp: Timestamp.fromDateTime(DateTime(2024)),
          ),
        ),
      ];
    }

    final labels = labelsByAddress([..._addressBook.receiveEntries, ..._addressBook.sendEntries]);
    return withBookLabels(_txProvider.walletTransactions, labels).where((tx) {
      if (!transactionMatchesSearch(tx, searchController.text)) {
        return false;
      }

      if (dateRange != null && !isInDateRange(tx.confirmationTime.timestamp.toDateTime(), dateRange!)) {
        return false;
      }

      return true;
    }).toList();
  }

  /// A search or a date range hides rows.
  bool get filtered => normalizeSearchText(searchController.text).isNotEmpty || dateRange != null;

  String sortColumn = 'date';
  bool sortAscending = true;
  GetStatsResponse? stats;

  String? transactionsError;

  /// The last stats read failed, so the tiles show no numbers.
  String? statsError;

  /// Why the overview could not read the wallet, or null.
  String? get readError {
    final error = _txProvider.error ?? statsError ?? balanceError;
    return error == null ? null : 'Could not read the wallet: $error';
  }

  /// The error line of the history card.
  String? get historyError => transactionsError ?? readError;

  final TextEditingController searchController = TextEditingController();

  bool get loading => _enforcerRPC.initializingBinary;

  /// True once the history of the active wallet was read.
  bool get historyRead => _txProvider.historyRead;

  bool get historyLoading => loading || (!historyRead && _txProvider.error == null);

  bool get statsLoading => loading || (stats == null && statsError == null);

  bool get balanceLoading => loading || (!_balanceProvider.initialized && balanceError == null);

  /// Why the balance could not be read, or null.
  String? get balanceError => _balanceProvider.error;

  int get balanceSats => btcToSatoshi(_balanceProvider.balance);
  int get pendingSats => btcToSatoshi(_balanceProvider.pendingBalance);

  /// Coinbase coins that cannot be spent yet.
  int get maturingSats => btcToSatoshi(_balanceProvider.maturingBalance);

  /// The active wallet signs a replacement or a child alone. True until the wallet list loads.
  bool get walletSigns => _walletReader.activeWallet?.signsAlone ?? true;

  Timer? _refreshTimer;
  String? _statsWalletId;
  int _statsRead = 0;

  OverviewViewModel() {
    initChangeTracker();
    searchController.addListener(_onChange);
    _txProvider.addListener(_onChange);
    _txProvider.addListener(_debouncedGetStats);
    _balanceProvider.addListener(_onChange);
    _balanceProvider.addListener(_debouncedGetStats);
    _enforcerRPC.addListener(_onChange);
    _addressBook.addListener(_onChange);
    _statsWalletId = _walletReader.activeWalletId;
    _walletReader.addListener(_onWalletChanged);
    getStats();
    _refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) => getStats());
  }

  void _onChange() {
    track('entries', entries);
    track('searchText', searchController.text);
    track('dateRange', dateRange);
    track('loading', loading);
    track('stats', stats);
    track('readError', readError);
    track('historyLoading', historyLoading);
    track('balanceLoading', balanceLoading);
    track('balanceError', balanceError);
    track('balanceSats', balanceSats);
    track('pendingSats', pendingSats);
    track('maturingSats', maturingSats);
    track('walletSigns', walletSigns);
    notifyIfChanged();
  }

  void setDateRange(({DateTime start, DateTime end})? range) {
    dateRange = range;
    notifyListeners();
  }

  // Debounce stats fetching
  Timer? _statsTimer;
  void _debouncedGetStats() {
    _statsTimer?.cancel();
    _statsTimer = Timer(const Duration(milliseconds: 100), () {
      getStats();
    });
  }

  void _onWalletChanged() {
    final walletId = _walletReader.activeWalletId;
    if (_statsWalletId == walletId) {
      _onChange();
      return;
    }
    _statsWalletId = walletId;
    stats = null;
    statsError = null;
    track('stats', stats);
    notifyListeners();
    unawaited(getStats());
  }

  Future<void> getStats() async {
    final read = ++_statsRead;
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      return;
    }

    try {
      final newStats = await _bitwindowRPC.wallet.getStats(walletId);
      if (read != _statsRead) {
        return;
      }
      final errorChanged = statsError != null;
      statsError = null;
      if (track('stats', newStats) || errorChanged) {
        stats = newStats;
        notifyListeners();
      }
    } catch (e) {
      if (read != _statsRead) {
        return;
      }
      if (statsError != e.toString()) {
        statsError = e.toString();
        notifyListeners();
      }
    }
  }

  /// Opens the note editor of [tx].
  Future<void> editNote(BuildContext context, WalletTransaction tx) =>
      showTransactionNoteDialog(context, tx, (note) => _txProvider.saveNote(tx.txid, note));

  Future<void> exportTransactionsToCSV(BuildContext context, List<WalletTransaction> transactions) async {
    transactionsError = null;
    try {
      setBusy(true);

      if (transactions.isEmpty) {
        if (context.mounted) {
          showSailToast(context, 'No transactions to export');
        }
        return;
      }

      final defaultFileName = 'bitwindow-transactions-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';

      final csvData = transactionsCsv(transactions);

      final result = await FilePicker.saveFile(
        dialogTitle: 'Export Transactions to CSV',
        fileName: defaultFileName,
        bytes: Uint8List.fromList(utf8.encode(csvData)),
      );

      if (result == null) {
        return;
      }

      if (context.mounted) {
        showSailToast(context, 'Transactions exported successfully to ${result.toFilePath()}');
      }
    } catch (error) {
      transactionsError = 'Export failed: $error';
      notifyListeners();
    } finally {
      setBusy(false);
    }
  }

  /// Opens the fee bump. A transaction with no change output has no
  /// replacement to build, so the dialog offers CPFP and hands it back here.
  Future<void> openBumpFee(BuildContext context, WalletTransaction tx) async {
    if (!context.sailTheme.isClassic) {
      return showBumpFee(context, tx.txid);
    }
    final outcome = await showThemedDialog<BumpFeeOutcome>(
      context: context,
      builder: (context) => BumpFeeDialog(txid: tx.txid),
    );
    if (outcome == BumpFeeOutcome.accelerate && context.mounted) {
      await accelerateCpfp(context, tx);
    }
  }

  /// Replaces a lost bid with a payment back to this wallet.
  Future<void> cancelBid(BuildContext context, WalletTransaction tx) async {
    final log = GetIt.I<Logger>();
    transactionsError = null;
    notifyListeners();
    try {
      final result = await _orchestratorBmm.cancelBid(
        txid: tx.txid,
        walletId: _walletReader.activeWalletId,
      );
      log.i('cancelled bid ${tx.txid} with ${result.replacementTxid}');
      if (context.mounted) {
        showSailToast(
          context,
          'Cancelled. ${result.recoveredSats} sats come back in ${result.replacementTxid}',
          variant: SailToastVariant.success,
        );
      }
      // The network holds the replacement already. A refresh that fails changes
      // nothing about that.
      unawaited(_txProvider.fetch());
    } catch (e) {
      log.e('failed to cancel bid ${tx.txid}: $e');
      transactionsError = 'Failed to cancel the bid: $e';
      notifyListeners();
    }
  }

  /// Why the last Send again of each txid failed.
  final Map<String, String> sendAgainErrors = {};

  /// Gives [tx], which the node dropped from its mempool, to the node again.
  Future<void> sendAgain(WalletTransaction tx) async {
    if (sendAgainErrors.remove(tx.txid) != null) {
      notifyListeners();
    }
    try {
      await _orchestratorWallet.sendAgain(walletId: _walletReader.activeWalletId ?? '', txid: tx.txid);
    } catch (e) {
      sendAgainErrors[tx.txid] = extractConnectException(e);
      notifyListeners();
      return;
    }
    await _txProvider.fetch();
  }

  Future<void> accelerateCpfp(BuildContext context, WalletTransaction tx) async {
    if (!context.sailTheme.isClassic) {
      return showCpfp(context, tx.txid);
    }
    await showThemedDialog(
      context: context,
      builder: (context) => CpfpDialog(txid: tx.txid),
    );
  }

  @override
  void dispose() {
    _statsRead++;
    _statsTimer?.cancel();
    _refreshTimer?.cancel();
    searchController.removeListener(_onChange);
    _txProvider.removeListener(_onChange);
    _txProvider.removeListener(_debouncedGetStats);
    _balanceProvider.removeListener(_onChange);
    _balanceProvider.removeListener(_debouncedGetStats);
    _enforcerRPC.removeListener(_onChange);
    _addressBook.removeListener(_onChange);
    _walletReader.removeListener(_onWalletChanged);
    super.dispose();
  }
}

class WalletStats extends ViewModelWidget<OverviewViewModel> {
  final String title;
  final String subtitle;
  final String value;
  final SailSVGAsset icon;
  final bool bitcoinAmount;

  /// A shorter title for the phone row, where the title shares its line with the value.
  final String? phoneTitle;

  const WalletStats({
    super.key,
    required this.title,
    this.phoneTitle,
    required this.subtitle,
    required this.value,
    required this.icon,
    this.bitcoinAmount = false,
  });

  @override
  Widget build(BuildContext context, OverviewViewModel viewModel) {
    final loading = LoadingDetails(
      enabled: viewModel.statsLoading,
      description: 'Waiting for enforcer to boot and wallet to sync..',
    );
    // A failed read must not leave the last numbers up as if they were new.
    final failed = viewModel.statsError != null;
    final value = failed ? '-' : this.value;
    final subtitle = failed ? '' : this.subtitle;
    if (SailStyleValues.phoneLayout(context)) {
      return SailStatRow(title: phoneTitle ?? title, subtitle: subtitle, value: value, loading: loading);
    }
    return SailCardStats(
      title: title,
      subtitle: subtitle,
      value: value,
      icon: icon,
      loading: loading,
    );
  }
}

/// The last activity card. Its age ticks each second, also while the stats stay the same.
class LastActivityStats extends StatefulWidget {
  final GetStatsResponse? stats;
  final DateTime Function() now;

  /// Builds the card from the age text. Null builds the wallet stats card.
  final Widget Function(String age)? builder;

  const LastActivityStats({super.key, required this.stats, this.now = DateTime.now, this.builder});

  @override
  State<LastActivityStats> createState() => _LastActivityStatsState();
}

class _LastActivityStatsState extends State<LastActivityStats> {
  bool _ticking = false;

  @override
  void initState() {
    super.initState();
    _syncClock();
  }

  @override
  void didUpdateWidget(LastActivityStats oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncClock();
  }

  void _syncClock() {
    final ticking = widget.stats?.hasLastTxAt() ?? false;
    if (ticking == _ticking) {
      return;
    }
    _ticking = ticking;
    if (ticking) {
      SecondClock.shared.addListener(_tick);
    } else {
      SecondClock.shared.removeListener(_tick);
    }
  }

  void _tick() => setState(() {});

  @override
  void dispose() {
    if (_ticking) {
      SecondClock.shared.removeListener(_tick);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final age = stats != null && stats.hasLastTxAt()
        ? formatTimeAgo(stats.lastTxAt.toDateTime().toLocal(), widget.now())
        : 'No Activity';
    final builder = widget.builder;
    if (builder != null) {
      return builder(age);
    }
    return WalletStats(
      title: 'Last Activity',
      value: age,
      subtitle: lastActivitySubtitle(stats),
      icon: SailSVGAsset.activity,
    );
  }
}

/// The wallet stats: one row of cards on the desktop, one list panel on a phone.
class _StatsGrid extends StatelessWidget {
  final bool phone;
  final List<Widget> stats;

  const _StatsGrid({required this.phone, required this.stats});

  @override
  Widget build(BuildContext context) {
    if (phone) {
      return SailStatList(children: stats);
    }
    return SailRow(
      mainAxisSize: MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.start,
      spacing: 16,
      children: [for (final stat in stats) Expanded(child: stat)],
    );
  }
}
