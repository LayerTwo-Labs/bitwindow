import 'dart:async';

import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The bundle that See Withdrawals selects, by withdrawal hash.
final ValueNotifier<String?> highlightedWithdrawal = ValueNotifier<String?>(null);

final Map<int, WithdrawalHistoryProvider> _histories = {};

/// The vote reader of a slot, kept so a later visit reads only the new blocks.
@visibleForTesting
WithdrawalHistoryProvider Function(int slot) withdrawalHistoryFor = (slot) =>
    _histories.putIfAbsent(slot, () => WithdrawalHistoryProvider(slot: () => slot));

/// True when [a] and [b] name the same bundle, in either byte order.
bool sameWithdrawalHash(String a, String b) {
  final x = a.toLowerCase();
  final y = b.toLowerCase();
  return x == y || (x.length == 64 && txidOrder(x) == y);
}

/// The withdrawal bundles of one sidechain slot, with their ACKs.
class SidechainWithdrawalsTab extends StatefulWidget {
  final int slot;
  final String name;

  /// Opens the withdrawal vote page at the slot.
  final Future<void> Function() onAck;

  const SidechainWithdrawalsTab({super.key, required this.slot, required this.name, required this.onAck});

  @override
  State<SidechainWithdrawalsTab> createState() => _SidechainWithdrawalsTabState();
}

class _SidechainWithdrawalsTabState extends State<SidechainWithdrawalsTab> {
  late final WithdrawalHistoryProvider history = withdrawalHistoryFor(widget.slot);

  int? _votes(String m6id) =>
      history.error != null ? null : history.votesOf(m6id) ?? history.votesOf(txidOrder(m6id.toLowerCase()));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        GetIt.I<SidechainProvider>(),
        GetIt.I<FormatterProvider>(),
        history,
        highlightedWithdrawal,
      ]),
      builder: (context, _) {
        final bundles = sortWithdrawals(
          GetIt.I<SidechainProvider>().sidechains.elementAtOrNull(widget.slot)?.withdrawals ?? const [],
        );
        final rows = [
          for (final bundle in bundles)
            withdrawalRow(bundle, votes: _votes(bundle.m6id), threshold: history.voteThreshold),
        ];
        final highlight = highlightedWithdrawal.value;
        final selected = highlight == null
            ? null
            : rows.where((r) => sameWithdrawalHash(r.bundle.m6id, highlight)).firstOrNull?.bundle.m6id;
        WithdrawalRow? rowOf(String id) => rows.where((r) => r.bundle.m6id == id).firstOrNull;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SailText.secondary12('Double-click for details'),
                SailButton(
                  key: const ValueKey('withdrawals_help'),
                  variant: ButtonVariant.icon,
                  icon: SailSVGAsset.iconQuestion,
                  skipLoading: true,
                  onPressed: () => _showWithdrawalsHelp(context),
                ),
                const Spacer(),
                SailButton(
                  label: 'ACK Withdrawals',
                  variant: ButtonVariant.secondary,
                  small: true,
                  onPressed: widget.onAck,
                ),
              ],
            ),
            const SailSpacing(SailStyleValues.padding08),
            Expanded(
              child: SailTable(
                key: const ValueKey('sidechain_withdrawals'),
                getRowId: (index) => rows[index].bundle.m6id,
                rowCount: rows.length,
                selectedRowId: selected,
                onSelectedRow: (id) => highlightedWithdrawal.value = id,
                emptyPlaceholder: 'No withdrawal bundles for ${widget.name} yet.',
                resizableColumns: false,
                headerBuilder: (context) => const [
                  SailTableHeaderCell(name: 'Withdrawal hash', sortable: false),
                  SailTableHeaderCell(name: 'Status', sortable: false),
                  SailTableHeaderCell(name: 'Age', sortable: false),
                  SailTableHeaderCell(name: 'Max age', sortable: false),
                  SailTableHeaderCell(name: 'ACKs', sortable: false),
                  SailTableHeaderCell(name: 'Approved', sortable: false),
                  SailTableHeaderCell(name: 'Paid out', sortable: false),
                  SailTableHeaderCell(name: 'Block', sortable: false),
                ],
                rowBuilder: (context, index, selected) {
                  final row = rows[index];
                  final hash = txidOrder(row.bundle.m6id);
                  return [
                    SailTableCell(value: '${hash.substring(0, hash.length < 16 ? hash.length : 16)}…', copyValue: hash),
                    SailTableCell(value: row.status),
                    SailTableCell(value: row.age),
                    SailTableCell(value: row.maxAge),
                    SailTableCell(value: row.acks),
                    SailTableCell(value: row.approved),
                    SailTableCell(value: row.paidOut),
                    SailTableCell(value: '${row.bundle.blockHeight}'),
                  ];
                },
                onDoubleTap: (id) {
                  final row = rowOf(id);
                  if (row != null) {
                    unawaited(_showWithdrawalDetails(context, widget.name, row));
                  }
                },
                contextMenuItems: (id) => [
                  SailMenuItem(
                    onSelected: () => unawaited(Clipboard.setData(ClipboardData(text: txidOrder(id)))),
                    child: SailText.primary12('Copy withdrawal hash'),
                  ),
                  SailMenuItem(
                    onSelected: () => unawaited(widget.onAck()),
                    child: SailText.primary12('ACK withdrawals…'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Pending bundles first, then the newest.
List<WithdrawalBundle> sortWithdrawals(List<WithdrawalBundle> bundles) {
  int pending(WithdrawalBundle b) => b.status == 'pending' ? 0 : 1;
  return [...bundles]..sort((a, b) {
    final byStatus = pending(a) - pending(b);
    return byStatus != 0 ? byStatus : b.blockHeight.compareTo(a.blockHeight);
  });
}

/// The cells of one bundle in See Withdrawals.
class WithdrawalRow {
  final WithdrawalBundle bundle;
  final String status;
  final String age;
  final String maxAge;
  final String acks;
  final String approved;
  final String paidOut;

  const WithdrawalRow({
    required this.bundle,
    required this.status,
    required this.age,
    required this.maxAge,
    required this.acks,
    required this.approved,
    required this.paidOut,
  });
}

/// The row of [bundle] with [votes] of [threshold] ACKs; null [votes] is unknown.
WithdrawalRow withdrawalRow(WithdrawalBundle bundle, {required int? votes, required int threshold}) {
  final pending = bundle.status == 'pending';
  final known = votes != null && threshold > 0;
  final payout = bundle.transactionHex.isEmpty ? null : _payout(bundle.transactionHex);
  return WithdrawalRow(
    bundle: bundle,
    status: switch (bundle.status) {
      'pending' => 'Pending',
      'failed' => 'Failed',
      _ => 'Paid out',
    },
    age: pending ? '${bundle.age}' : '-',
    maxAge: pending ? '${bundle.maxAge}' : '-',
    acks: pending && known ? '$votes / $threshold' : '-',
    approved: switch (bundle.status) {
      'pending' => known ? (votes >= threshold ? 'Yes' : 'No') : '-',
      'failed' => 'No',
      _ => 'Yes',
    },
    paidOut: payout == null ? '-' : '${payout.count} × ${GetIt.I<FormatterProvider>().formatSats(payout.totalSats)}',
  );
}

BundlePayout? _payout(String transactionHex) {
  try {
    return bundlePayout(transactionHex);
  } catch (_) {
    return null;
  }
}

Future<void> _showWithdrawalsHelp(BuildContext context) => widgetDialog(
  context: context,
  title: 'Withdrawals',
  maxWidth: 480,
  child: SailText.secondary13(
    'Without a node of the sidechain, the mainchain cannot see the amounts, destinations or validity of a '
    'withdrawal. Until a bundle gathers enough ACKs, it is not even known to be valid on the mainchain.',
  ),
);

Future<void> _showWithdrawalDetails(BuildContext context, String name, WithdrawalRow row) {
  final hash = txidOrder(row.bundle.m6id);
  return widgetDialog(
    context: context,
    title: 'Withdrawal bundle',
    subtitle: name,
    maxWidth: 640,
    child: SailDetailGroup(
      children: [
        SailDetailLine.child(
          label: 'Withdrawal hash',
          trailing: CopyButton(text: hash),
          child: SelectionArea(
            child: SailText.primary13(hash, monospace: true, textAlign: TextAlign.end, maxLines: 1),
          ),
        ),
        SailDetailLine(label: 'Status', value: row.status),
        SailDetailLine(label: 'Block', value: '${row.bundle.blockHeight}'),
        SailDetailLine(label: 'Age', value: row.age),
        SailDetailLine(label: 'Max age', value: row.maxAge),
        SailDetailLine(label: 'ACKs', value: row.acks),
        SailDetailLine(label: 'Approved', value: row.approved),
        SailDetailLine(label: 'Paid out', value: row.paidOut),
      ],
    ),
  );
}
