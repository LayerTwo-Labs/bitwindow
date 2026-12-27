import 'dart:async';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/sidechains/account_parts.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const _cellPadding = accountCellPadding;

/// The row height of an activity table.
const double activityRowHeight = 55;

/// The deposits and withdrawals under group headings, with a "…" menu on each row.
class ActivityTable extends StatelessWidget {
  final List<ActivityItem> items;
  final String? selectedId;
  final ValueChanged<ActivityItem>? onTap;
  final String? emptyText;

  /// The clock the Today heading reads.
  final DateTime? now;

  const ActivityTable({
    super.key,
    required this.items,
    this.selectedId,
    this.onTap,
    this.emptyText,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final clock = now ?? DateTime.now();
    final lines = groupActivity(items, clock);
    ActivityItem? itemOf(String id) => lines.where((l) => l.item?.id == id).firstOrNull?.item;
    return SailTable(
      getRowId: (i) => lines[i].id,
      rowCount: lines.length,
      cellHeight: activityRowHeight,
      selectedRowId: selectedId,
      selectableRows: false,
      resizableColumns: false,
      emptyPlaceholder: emptyText,
      sectionLabel: (i) => lines[i].heading,
      rowHasMenu: (id) => !id.startsWith('heading:'),
      onRowTap: (id) {
        final item = itemOf(id);
        if (item != null) {
          onTap?.call(item);
        }
      },
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Activity', padding: chainHeaderPadding, sortable: false),
        SailTableHeaderCell(name: 'Status', padding: _cellPadding, sortable: false),
        SailTableHeaderCell(name: 'Date', padding: _cellPadding, sortable: false),
        SailTableHeaderCell(
          name: 'Amount',
          padding: _cellPadding,
          alignment: Alignment.centerRight,
          sortable: false,
        ),
      ],
      rowBuilder: (context, row, selected) {
        final item = lines[row].item;
        if (item == null) {
          return [for (var i = 0; i < 4; i++) const SailTableCell(value: '')];
        }
        final time = item.time;
        return [
          chainTitleCell(
            icon: accountIconByKey(item.account),
            name: item.title,
            detail: shortId(item.txid),
            copyValue: item.txid,
          ),
          statusTableCell(
            tone: item.tone,
            status: item.status,
            detail: item.statusDetail,
            padding: _cellPadding,
          ),
          SailTableCell(
            value: time == null ? '—' : formatDay(time, now: clock),
            secondaryValue: time == null ? null : formatClock(time),
            padding: _cellPadding,
          ),
          SailTableCell(
            value: activityAmountText(item),
            secondaryValue: walletUnitText(),
            alignment: Alignment.centerRight,
            padding: _cellPadding,
          ),
        ];
      },
      contextMenuItems: (id) {
        final item = itemOf(id);
        return item == null ? const [] : activityMenuItems(context, item);
      },
    );
  }
}

/// A status dot, the status and its detail. A cell with a child measures only its value, so the value is the
/// longer line.
SailTableCell statusTableCell({
  required SailStatusTone tone,
  required String status,
  String? detail,
  required EdgeInsets padding,
}) => SailTableCell(
  value: detail != null && detail.length > status.length ? detail : status,
  leadingWidth: 13,
  padding: padding,
  child: WalletStatusCell(tone: tone, status: status, detail: detail),
);

/// "-0.2500,0000" for coins that leave the wallet, else the amount with no sign.
String activityAmountText(ActivityItem item) {
  final text = walletAmountText(item.amountSats);
  return item.leavesWallet ? '-$text' : text;
}

/// A value cut in the middle, such as "ecash:qp3w…k8v2".
String shortAddress(String value, {int keep = 10}) =>
    value.length <= keep * 2 + 1 ? value : '${value.substring(0, keep)}…${value.substring(value.length - 4)}';

/// The actions of the "…" menu of an activity row.
/// [address] replaces the address of [item] in the copy item.
List<SailMenuEntity> activityMenuItems(BuildContext context, ActivityItem item, {String? address}) {
  Future<void> copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      showSailToast(context, '$what copied to clipboard');
    }
  }

  final copied = address ?? item.address;
  return [
    SailMenuItem(
      onSelected: () => unawaited(copy(item.txid, 'TXID')),
      child: SailText.primary12('Copy TXID'),
    ),
    if (copied != null)
      SailMenuItem(
        onSelected: () => unawaited(copy(copied, 'Address')),
        child: SailText.primary12('Copy Address'),
      ),
    if (item.account == bitcoinAccountKey) ...[
      SailMenuItem(
        onSelected: () => unawaited(showTransactionDetails(context, item.txid)),
        child: SailText.primary12('Show Details'),
      ),
      MempoolMenuItem(txid: item.txid),
    ],
  ];
}

/// One step of the progress of a move.
class MoveStep {
  final String title;
  final String detail;
  final MoveStepState state;

  const MoveStep(this.title, this.detail, this.state);
}

enum MoveStepState { done, current, next }

/// The steps of a deposit or a withdrawal, from what the chains tell.
List<MoveStep> moveSteps(ActivityItem item) {
  final time = item.time;
  if (item.kind == ActivityKind.withdrawal) {
    final w = item.withdrawal!;
    final bundle = w.bundleId;
    final paid = w.paidOut;
    final votes = w.votes;
    final threshold = w.voteThreshold;
    return [
      MoveStep(
        'Requested on ${item.accountName}',
        time == null ? '' : formatTime(time),
        item.confirmations > 0 ? MoveStepState.done : MoveStepState.current,
      ),
      if (bundle == null)
        MoveStep('In a Bundle', 'Waits for the next bundle', MoveStepState.current)
      else
        MoveStep(
          'In Bundle ${shortId(bundle)}',
          w.bundleHeight == null ? '' : 'At mainchain block ${formatWithThousandSpacers(w.bundleHeight!)}',
          MoveStepState.done,
        ),
      MoveStep(
        votes == null || threshold <= 0
            ? 'Votes'
            : 'Votes: ${formatWithThousandSpacers(votes)} of ${formatWithThousandSpacers(threshold)}',
        votes == null || threshold <= 0 || paid
            ? ''
            : '${formatWithThousandSpacers(threshold - votes < 0 ? 0 : threshold - votes)} more votes',
        paid ? MoveStepState.done : (bundle == null ? MoveStepState.next : MoveStepState.current),
      ),
      MoveStep(
        item.leavesWallet ? 'Paid Out to ${shortAddress(item.address ?? '')}' : 'Paid Out to Your Bitcoin Wallet',
        paid || threshold <= 0 ? '' : 'After the bundle gets ${formatWithThousandSpacers(threshold)} votes',
        paid ? MoveStepState.done : MoveStepState.next,
      ),
    ];
  }
  final confirmed = item.confirmations > 0;
  final credit = item.creditConfirmations;
  return [
    MoveStep(
      'Sent from ${item.accountName}',
      time == null ? '' : formatTime(time),
      MoveStepState.done,
    ),
    MoveStep(
      'Confirmed on ${item.accountName}',
      confirmed ? confirmationsText(item.confirmations) : '',
      confirmed ? MoveStepState.done : MoveStepState.current,
    ),
    MoveStep(
      item.toAccount == bitcoinAccountKey ? 'In Your Bitcoin Wallet' : 'On ${item.toAccountName}',
      credit != null && credit > 0 ? blocksText(credit) : 'After the next ${item.toAccountName} block',
      credit != null && credit > 0 ? MoveStepState.done : (confirmed ? MoveStepState.current : MoveStepState.next),
    ),
  ];
}

/// The receipt of one activity row: amount, status, progress and the details.
class ActivityReceiptPanel extends StatelessWidget {
  final ActivityItem item;
  final Future<void> Function() onClose;

  const ActivityReceiptPanel({super.key, required this.item, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final accounts = GetIt.I<AccountsProvider>();
    final sign = item.leavesWallet ? '-' : '';
    final fromSlot = accounts.account(item.account)?.slot;
    final w = item.withdrawal;
    String fee(int sats) => formatter.formatSats(sats);

    return SailSidePanel(
      title: item.title,
      menuItems: () => activityMenuItems(context, item),
      onClose: onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WalletAmountBlock(
            amount: '$sign${formatter.formatSats(item.amountSats)}',
            sats: '${formatWithThousandSpacers(item.amountSats)} sats',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: SailStatusPill(
              label: item.statusDetail.isEmpty ? item.status : '${item.status} · ${item.statusDetail}',
              tone: item.tone,
            ),
          ),
          const SizedBox(height: 16),
          const SailDetailHeading('Progress'),
          const SizedBox(height: 8),
          SailDetailGroup(
            spacing: 14,
            children: [for (final step in moveSteps(item)) MoveStepLine(step: step)],
          ),
          const SizedBox(height: 16),
          SailDetailGroup(
            title: 'Details',
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            children: [
              SailDetailLine(
                label: 'From',
                value: fromSlot == null ? item.accountName : '${item.accountName} · Slot $fromSlot',
              ),
              SailDetailLine(
                label: 'To',
                value: item.kind == ActivityKind.withdrawal
                    ? shortAddress(item.address ?? '')
                    : chainPlaceName(item.toAccount, item.toAccountName),
              ),
              if (item.time != null) SailDetailLine(label: 'Date', value: formatTime(item.time!)),
              if (item.feeSats > 0)
                SailDetailLine(
                  label: item.kind == ActivityKind.withdrawal ? 'Sidechain Fee' : 'Deposit Fee',
                  value: fee(item.feeSats),
                ),
              if (item.mainchainFeeSats > 0) SailDetailLine(label: 'Mainchain Fee', value: fee(item.mainchainFeeSats)),
              SailDetailLine(
                label: 'TXID',
                value: shortId(item.txid),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: item.txid));
                  if (context.mounted) {
                    showSnackBar(context, 'Copied ${item.txid}');
                  }
                },
              ),
              if ((w?.bundleId, item.slot) case (final bundle?, final slot?))
                SailDetailLine(
                  label: 'Bundle',
                  value: shortId(bundle),
                  onTap: () => showSidechainWithdrawals(slot, bundle),
                ),
              if (item.note.isNotEmpty) SailDetailLine(label: 'Note', value: item.note, wrap: true),
            ],
          ),
          const SizedBox(height: 12),
          SailText.primary12(
            item.kind == ActivityKind.withdrawal
                ? 'You cannot cancel a withdrawal. A click on the bundle opens it in See Withdrawals.'
                : 'You cannot cancel a deposit.',
            color: theme.colors.textSecondary,
            overflow: TextOverflow.visible,
          ),
        ],
      ),
    );
  }
}

/// One step of a progress list: a state icon, a bold title and a grey detail.
class MoveStepLine extends StatelessWidget {
  final MoveStep step;

  const MoveStepLine({super.key, required this.step});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final next = step.state == MoveStepState.next;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: SailSVG.fromAsset(
            switch (step.state) {
              MoveStepState.done => SailSVGAsset.circleCheck,
              MoveStepState.current => SailSVGAsset.clockClockwise,
              MoveStepState.next => SailSVGAsset.circle,
            },
            width: 16,
            height: 16,
            color: next ? theme.colors.textSecondary : theme.colors.text,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary13(
                step.title,
                bold: true,
                color: next ? theme.colors.textSecondary : null,
                overflow: TextOverflow.visible,
              ),
              if (step.detail.isNotEmpty)
                SailText.primary12(step.detail, color: theme.colors.textSecondary, overflow: TextOverflow.visible),
            ],
          ),
        ),
      ],
    );
  }
}
