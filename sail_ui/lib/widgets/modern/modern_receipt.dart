import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/explorer_url.dart';

/// "22 December 18:42", with the year when it is not the year of [now].
String receiptTime(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final year = (now ?? DateTime.now()).year;
  return DateFormat(local.year == year ? 'd MMMM HH:mm' : 'd MMMM yyyy HH:mm').format(local);
}

enum ReceiptStepState { done, current, next, failed }

/// One step of the history of a receipt.
class ReceiptStep {
  final String title;
  final String detail;
  final ReceiptStepState state;

  /// The done part of the step, from 0 to 1, or null for no bar.
  final double? progress;

  const ReceiptStep(this.title, this.detail, this.state, {this.progress});
}

/// The steps of a receipt, as circles that a line joins.
class ReceiptHistory extends StatelessWidget {
  final List<ReceiptStep> steps;

  const ReceiptHistory({super.key, required this.steps});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, step) in steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                Column(
                  children: [
                    _StepCircle(state: step.state),
                    if (i < steps.length - 1)
                      Expanded(
                        child: Container(
                          width: 2,
                          constraints: const BoxConstraints(minHeight: 16),
                          color: colors.divider,
                        ),
                      ),
                  ],
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: 4, bottom: i < steps.length - 1 ? 20 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ModernText(
                          step.title,
                          maxLines: 2,
                          color: step.state == ReceiptStepState.next ? colors.textSecondary : null,
                        ),
                        if (step.detail.isNotEmpty)
                          ModernText(step.detail, size: 14, maxLines: 3, color: colors.textSecondary),
                        if (step.progress case final progress?)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 6,
                                color: colors.formField,
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: progress,
                                  heightFactor: 1,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: colors.orange,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _StepCircle extends StatelessWidget {
  final ReceiptStepState state;

  const _StepCircle({required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final icon = switch (state) {
      ReceiptStepState.done => SailSVGAsset.check,
      ReceiptStepState.current => SailSVGAsset.clock,
      ReceiptStepState.failed => SailSVGAsset.x,
      ReceiptStepState.next => null,
    };
    final current = state == ReceiptStepState.current;
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: current ? colors.orange : colors.background),
      child: icon == null
          ? null
          : SailSVG.fromAsset(icon, width: 14, height: 14, color: current ? SailColorScheme.white : colors.text),
    );
  }
}

/// The receipt of one row: what it did in a large title, its details, its history and one main button.
class ModernReceipt extends StatelessWidget {
  final Future<void> Function() close;
  final List<SailMenuEntity> Function()? menuItems;
  final SailSVGAsset icon;
  final Color color;
  final String title;

  /// The address under the title, in the form shown.
  final String? address;

  /// The amount of the title, which a row shows in the other unit.
  final int? amountSats;
  final List<Widget> rows;
  final List<ReceiptStep> steps;

  /// Shows under the history.
  final String? note;
  final String? error;
  final List<Widget> buttons;

  /// Shows under the history.
  final List<Widget> more;

  const ModernReceipt({
    super.key,
    required this.close,
    this.menuItems,
    required this.icon,
    required this.color,
    required this.title,
    this.address,
    this.amountSats,
    this.rows = const [],
    this.steps = const [],
    this.note,
    this.error,
    this.buttons = const [],
    this.more = const [],
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final otherUnit = GetIt.I.get<FormatterProvider>().currentUnit == BitcoinUnit.btc
        ? BitcoinUnit.sats
        : BitcoinUnit.btc;
    final rows = [
      if (amountSats case final sats?) ModernValueRow('Amount', formatBitcoinWithUnit(satoshiToBTC(sats), otherUnit)),
      ...this.rows,
    ];
    return ModernPanel(
      close: close,
      menuItems: menuItems,
      footer: buttons.isEmpty
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: buttons),
      children: [
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            child: SailSVG.fromAsset(icon, width: 24, height: 24, color: SailColorScheme.white),
          ),
        ),
        const SizedBox(height: 20),
        SelectionArea(child: ModernText(title, size: 28, maxLines: 4)),
        if (address case final address? when address.isNotEmpty) ...[
          const SizedBox(height: 8),
          SailTappable(
            key: const ValueKey('receipt_address'),
            onTap: () => copyValue(context, 'Address', address),
            child: ModernAddress(address),
          ),
        ],
        if (rows.isNotEmpty) const SizedBox(height: 16),
        ...rows,
        if (steps.isNotEmpty) ...[
          const ModernGroupTitle('History'),
          const SizedBox(height: 8),
          ReceiptHistory(steps: steps),
        ],
        if (note case final note?) ...[
          const SizedBox(height: 20),
          ModernText(note, size: 14, maxLines: 6, align: TextAlign.center),
        ],
        if (error case final error?) ...[
          const SizedBox(height: 12),
          ModernText(plainError(error), size: 14, maxLines: 8, color: colors.error),
        ],
        ...more,
      ],
    );
  }
}

/// The last step of a transaction that left the wallet before a block took it.
const goneReceiptStep = ReceiptStep('No Longer in This Wallet', 'No block took it', ReceiptStepState.failed);

/// The receipt of a transaction of a sidechain wallet.
class ChainTransactionReceipt extends StatefulWidget {
  final CoreTransaction tx;
  final int slot;
  final bool gone;
  final Future<void> Function() close;

  /// Null while the node does not run.
  final Future<void> Function(ExplorerRequest request)? openTransaction;

  /// Opens the L1 transaction of a deposit. Null opens it on the web.
  final Future<void> Function(String txid)? openL1Transaction;

  const ChainTransactionReceipt({
    super.key,
    required this.tx,
    required this.slot,
    this.gone = false,
    required this.close,
    required this.openTransaction,
    this.openL1Transaction,
    this.readWithdrawals,
  });

  /// Reads the withdrawals of the wallet, to split the payout of a withdrawal from its mainchain fee.
  final Future<List<MyWithdrawal>> Function()? readWithdrawals;

  @override
  State<ChainTransactionReceipt> createState() => _ChainTransactionReceiptState();
}

class _ChainTransactionReceiptState extends State<ChainTransactionReceipt> {
  Future<List<MyWithdrawal>>? _withdrawals;

  CoreTransaction get tx => widget.tx;

  static Future<void> _openOnWeb(String txid) =>
      openUrl(Uri.parse(mempoolTxUrl(txid, GetIt.I.get<BitcoinConfProvider>().network)));

  @override
  void initState() {
    super.initState();
    if (tx.category == 'withdrawal') {
      _withdrawals = widget.readWithdrawals?.call().then(
        (all) => [
          for (final w in all)
            if (w.outpoint.startsWith('${tx.txid}:')) w,
        ],
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final withdrawals = _withdrawals;
    if (withdrawals == null) {
      return _build(context, null);
    }
    return FutureBuilder(future: withdrawals, builder: (context, read) => _build(context, read));
  }

  Widget _build(BuildContext context, AsyncSnapshot<List<MyWithdrawal>>? read) {
    final slot = widget.slot;
    final gone = widget.gone;
    final close = widget.close;
    final openTransaction = widget.openTransaction;
    final openL1Transaction = widget.openL1Transaction;
    final formatter = GetIt.I.get<FormatterProvider>();
    final incoming = tx.amount >= 0;
    final fee = ownFeeSats(tx);
    final payouts = read?.data ?? const <MyWithdrawal>[];
    final mainFee = payouts.fold(0, (sum, w) => sum + w.mainFeeSats);
    final paid = payouts.isEmpty ? paidSats(tx.amount.toInt(), fee) : payouts.fold(0, (sum, w) => sum + w.valueSats);
    final amount = formatter.formatSats(paid);
    final feeOnly = !incoming && -tx.amount <= fee;
    final confirmed = tx.confirmations > 0;
    final time = tx.blocktime == 0 ? '' : receiptTime(DateTime.fromMillisecondsSinceEpoch(tx.blocktime * 1000));
    return ModernReceipt(
      close: close,
      menuItems: () => [
        SailMenuItem(
          onSelected: () => unawaited(copyValue(context, 'TXID', tx.txid)),
          child: SailText.primary12('Copy TXID'),
        ),
        copyAmountItem(context, tx.amount.toInt()),
        // The transaction of a withdrawal names only its change.
        if (tx.category != 'withdrawal') copyOutpointItem(context, '${tx.txid}:${tx.vout}'),
      ],
      amountSats: paid,
      icon: incoming ? SailSVGAsset.arrowDown : SailSVGAsset.arrowUp,
      color: slotColor(context, slot),
      title: feeOnly
          ? 'Paid $amount in fees'
          : tx.category == 'withdrawal'
          ? 'Withdrawal of $amount'
          : tx.address.isEmpty
          ? '${incoming ? 'Received' : 'Sent'} $amount'
          : incoming
          ? 'Received $amount on'
          : 'Sent $amount to',
      address: tx.address,
      rows: [
        if (fee > 0 && !feeOnly)
          ModernValueRow('Fee', formatter.formatSats(fee))
        else if (!incoming && !feeOnly)
          const ModernValueRow('Fee', 'Part of the amount'),
        if (read != null)
          ModernValueRow('Mainchain Fee', switch (read) {
            AsyncSnapshot(:final error?) => 'Could not read: $error',
            AsyncSnapshot(connectionState: ConnectionState.waiting) => '…',
            _ when payouts.isEmpty => 'Part of the amount',
            _ => formatter.formatSats(mainFee),
          }),
        if (tx.comment.isNotEmpty) ModernValueRow('Note', tx.comment),
        txidRow(context, tx.txid),
      ],
      steps: [
        ReceiptStep(incoming ? 'Seen by Your Node' : 'Sent', time, ReceiptStepState.done),
        if (gone)
          goneReceiptStep
        else
          ReceiptStep(
            'Confirmed',
            confirmed ? blocksText(tx.confirmations) : 'Waits for the next block',
            confirmed ? ReceiptStepState.done : ReceiptStepState.current,
          ),
      ],
      buttons: [
        ModernButton(
          'View in Explorer',
          // The TXID of a deposit is its transaction on L1.
          onPressed: switch (openTransaction) {
            _ when tx.category == 'deposit' => () => (openL1Transaction ?? _openOnWeb)(tx.txid),
            final open? => () => open((txid: tx.txid, sats: tx.amount.toInt(), address: tx.address)),
            null => null,
          },
        ),
      ],
    );
  }
}

/// The TXID of a receipt. A tap copies it.
Widget txidRow(BuildContext context, String txid) =>
    ModernValueRow('TXID', shortId(txid), onTap: () => copyValue(context, 'TXID', txid));

SailMenuItem copyOutpointItem(BuildContext context, String outpoint) => SailMenuItem(
  onSelected: () => unawaited(copyValue(context, 'Outpoint', outpoint)),
  child: SailText.primary12('Copy Outpoint'),
);

/// Copies the change of the balance, with the fee, as the row of the list shows it.
SailMenuItem copyAmountItem(BuildContext context, int sats) => SailMenuItem(
  onSelected: () => unawaited(copyValue(context, 'Amount', signedAmount(sats, walletAmountText))),
  child: SailText.primary12('Copy Amount'),
);
