import 'dart:async';

import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The bundle that See Withdrawals selects, by withdrawal hash.
final ValueNotifier<String?> highlightedWithdrawal = ValueNotifier<String?>(null);

final Map<int, WithdrawalHistoryProvider> _histories = {};

/// The bundle reader of a slot: the one of its running chain node, else one of the mainchain alone.
WithdrawalHistoryProvider Function(int slot) withdrawalHistoryFor = (slot) {
  final hosted = GetIt.I.isRegistered<HostedChains>() ? GetIt.I.get<HostedChains>() : null;
  final module = hosted?.modules.where((m) => m.chain.slot == slot).firstOrNull;
  final session = module == null ? null : hosted!.session(module);
  return session?.withdrawals ??
      _histories.putIfAbsent(slot, () => WithdrawalHistoryProvider(slot: () => slot, node: BundleNode.none));
};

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
  WithdrawalHistoryProvider get history => withdrawalHistoryFor(widget.slot);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        GetIt.I<SidechainProvider>(),
        if (GetIt.I.isRegistered<HostedChains>()) GetIt.I<HostedChains>(),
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
            withdrawalRow(bundle, votes: knownVotes(history, bundle.m6id), threshold: history.voteThreshold),
        ];
        final highlight = highlightedWithdrawal.value;
        final selected = highlight == null
            ? null
            : rows.where((r) => sameM6id(r.bundle.m6id, highlight)).firstOrNull?.bundle.m6id;
        WithdrawalRow? rowOf(String id) => rows.where((r) => r.bundle.m6id == id).firstOrNull;

        final red = SailTheme.of(context).colors.error;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (history.hasWarning) ...[
              BundleAttackCard(
                history: history,
                onSelect: (id) => highlightedWithdrawal.value =
                    rows.where((r) => sameM6id(r.bundle.m6id, id)).firstOrNull?.bundle.m6id ?? id,
              ),
              const SailSpacing(SailStyleValues.padding08),
            ],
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
                  SailTableHeaderCell(name: 'Withdrawal Hash', sortable: false),
                  SailTableHeaderCell(name: 'Status', sortable: false),
                  SailTableHeaderCell(name: 'Age', sortable: false),
                  SailTableHeaderCell(name: 'Max Age', sortable: false),
                  SailTableHeaderCell(name: 'ACKs', sortable: false),
                  SailTableHeaderCell(name: 'Approved', sortable: false),
                  SailTableHeaderCell(name: 'Paid Out', sortable: false),
                  SailTableHeaderCell(name: 'Block', sortable: false),
                ],
                rowBuilder: (context, index, selected) {
                  final row = rows[index];
                  final hash = txidOrder(row.bundle.m6id);
                  final pending = row.bundle.status == 'pending';
                  final warning = pending && history.isAttack(row.bundle.m6id)
                      ? 'ATTACK: not built by ${widget.name}'
                      : pending && history.isAbandoned(row.bundle.m6id)
                      ? 'DROPPED by ${widget.name}'
                      : null;
                  final color = warning == null ? null : red;
                  return [
                    SailTableCell(
                      value: '${hash.substring(0, hash.length < 16 ? hash.length : 16)}…',
                      copyValue: hash,
                      textColor: color,
                    ),
                    SailTableCell(value: warning ?? row.status, textColor: color),
                    SailTableCell(value: row.age, textColor: color),
                    SailTableCell(value: row.maxAge, textColor: color),
                    SailTableCell(value: row.acks, textColor: color),
                    SailTableCell(value: row.approved, textColor: color),
                    SailTableCell(value: row.paidOut, textColor: color),
                    SailTableCell(value: '${row.bundle.blockHeight}', textColor: color),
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
                    child: SailText.primary12('Copy Withdrawal Hash'),
                  ),
                  SailMenuItem(
                    onSelected: () => unawaited(widget.onAck()),
                    child: SailText.primary12('ACK Withdrawals…'),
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

/// The votes of the bundle [m6id], or null when [history] does not know them.
int? knownVotes(WithdrawalHistoryProvider history, String m6id) =>
    history.error != null ? null : history.votesOf(m6id) ?? history.votesOf(txidOrder(m6id.toLowerCase()));

const String withdrawalsHelp =
    'Without a node of the sidechain, the mainchain cannot see the amounts, destinations or validity of a '
    'withdrawal. Until a bundle gathers enough ACKs, it is not even known to be valid on the mainchain.';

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
  final payout = bundle.transactionHex.isEmpty ? null : payoutOf(bundle.transactionHex);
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

/// The payouts of a bundle transaction. Null when the node did not give a transaction that parses.
BundlePayout? payoutOf(String transactionHex) {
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
  child: SailText.secondary13(withdrawalsHelp),
);

Future<void> _showWithdrawalDetails(BuildContext context, String name, WithdrawalRow row) {
  final hash = txidOrder(row.bundle.m6id);
  return widgetDialog(
    context: context,
    title: 'Withdrawal Bundle',
    subtitle: name,
    maxWidth: 640,
    child: SailDetailGroup(
      children: [
        SailDetailLine.child(
          label: 'Withdrawal Hash',
          trailing: CopyButton(text: hash),
          child: SelectionArea(
            child: SailText.primary13(hash, monospace: true, textAlign: TextAlign.end, maxLines: 1),
          ),
        ),
        SailDetailLine(label: 'Status', value: row.status),
        SailDetailLine(label: 'Block', value: '${row.bundle.blockHeight}'),
        SailDetailLine(label: 'Age', value: row.age),
        SailDetailLine(label: 'Max Age', value: row.maxAge),
        SailDetailLine(label: 'ACKs', value: row.acks),
        SailDetailLine(label: 'Approved', value: row.approved),
        SailDetailLine(label: 'Paid Out', value: row.paidOut),
      ],
    ),
  );
}
