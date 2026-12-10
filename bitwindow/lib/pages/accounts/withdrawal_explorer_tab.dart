import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/account_bundles.dart';
import 'package:bitwindow/pages/accounts/account_parts.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The hash of the bundle the withdrawal explorer opens, until it takes it.
final ValueNotifier<String?> revealedBundle = ValueNotifier<String?>(null);

/// The withdrawal bundles of every sidechain, as the mainchain sees them: the next bundles, the bundles in voting,
/// and the decided bundles.
class WithdrawalExplorerTab extends StatefulWidget {
  /// The clock of the date lines.
  final DateTime Function() now;

  const WithdrawalExplorerTab({super.key, this.now = DateTime.now});

  @override
  State<WithdrawalExplorerTab> createState() => _WithdrawalExplorerTabState();
}

class _WithdrawalExplorerTabState extends State<WithdrawalExplorerTab> {
  String? _chain;
  String? _selected;

  @override
  void initState() {
    super.initState();
    revealedBundle.addListener(_takeRevealed);
    _takeRevealed();
  }

  @override
  void dispose() {
    revealedBundle.removeListener(_takeRevealed);
    super.dispose();
  }

  void _takeRevealed() {
    final hash = revealedBundle.value;
    if (hash == null) {
      return;
    }
    revealedBundle.value = null;
    final row = bundleRows(GetIt.I<AccountsProvider>().bundles).firstWhereOrNull((r) => r.hash == hash);
    setState(() {
      _chain = null;
      _selected = row?.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, GetIt.I<FormatterProvider>()]),
      builder: (context, _) {
        final rows = bundleRows([
          for (final chain in accounts.bundles)
            if (_chain == null || chain.key == _chain) chain,
        ]);
        final selected = rows.firstWhereOrNull((r) => r.id == _selected);
        return SailPageWithPanel(
          narrowWidth: walletNarrowWidth,
          panel: selected == null
              ? null
              : BundlePanel(row: selected, onClose: () async => setState(() => _selected = null)),
          child: WalletTableCard(
            title: 'Withdrawal explorer',
            error: accounts.readError,
            toolbar: [
              ChainFilterButton(
                value: _chain,
                chains: [
                  for (final a in accounts.accounts)
                    if (!a.isBitcoin) a,
                ],
                onChanged: (key) => setState(() => _chain = key),
              ),
            ],
            child: BundleTable(
              rows: rows,
              now: widget.now(),
              selectedId: selected?.id,
              emptyText: accounts.bundles.isEmpty ? 'No sidechain runs' : 'No withdrawal bundles yet',
              onTap: (row) => setState(() => _selected = row.id == _selected ? null : row.id),
            ),
          ),
        );
      },
    );
  }
}

/// The bundles under their group headings, each row with its chain icon.
class BundleTable extends StatelessWidget {
  final List<BundleRow> rows;
  final DateTime now;
  final String? selectedId;
  final String emptyText;
  final ValueChanged<BundleRow> onTap;

  const BundleTable({
    super.key,
    required this.rows,
    required this.now,
    required this.emptyText,
    required this.onTap,
    this.selectedId,
  });

  @override
  Widget build(BuildContext context) {
    final lines = groupBundleRows(rows);
    BundleRow? rowOf(String id) => rows.firstWhereOrNull((r) => r.id == id);
    return SailTable(
      getRowId: (i) => lines[i].row?.id ?? 'heading:${lines[i].heading}',
      rowCount: lines.length,
      cellHeight: activityRowHeight,
      selectedRowId: selectedId,
      selectableRows: false,
      resizableColumns: false,
      emptyPlaceholder: emptyText,
      sectionLabel: (i) => lines[i].heading,
      rowHasMenu: (id) => rowOf(id)?.hash != null,
      onRowTap: (id) {
        if (rowOf(id) case final row?) {
          onTap(row);
        }
      },
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Bundle', padding: chainHeaderPadding, sortable: false),
        SailTableHeaderCell(name: 'Status', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(name: 'Created', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(
          name: 'Amount',
          padding: accountCellPadding,
          alignment: Alignment.centerRight,
          sortable: false,
        ),
      ],
      rowBuilder: (context, index, selected) {
        final row = lines[index].row;
        if (row == null) {
          return [for (var i = 0; i < 4; i++) const SailTableCell(value: '')];
        }
        final time = row.time;
        final value = row.valueSats;
        return [
          chainTitleCell(icon: row.icon, name: row.title, detail: row.subtitle, copyValue: row.hash),
          statusTableCell(
            tone: row.tone,
            status: row.statusLabel,
            detail: row.statusDetail.isEmpty ? null : row.statusDetail,
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: time == null ? '—' : activityRowDate(time, now),
            secondaryValue: time == null ? null : walletRowTime(time),
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: value == null ? '—' : walletAmountText(value),
            secondaryValue: value == null ? null : walletUnitText(),
            alignment: Alignment.centerRight,
            padding: accountCellPadding,
          ),
        ];
      },
      contextMenuItems: (id) {
        final hash = rowOf(id)?.hash;
        return hash == null ? const [] : [_copyHashItem(context, hash)];
      },
    );
  }
}

SailMenuItem _copyHashItem(BuildContext context, String hash) => SailMenuItem(
  onSelected: () async {
    await Clipboard.setData(ClipboardData(text: hash));
    if (context.mounted) {
      showSailToast(context, 'Bundle hash copied to clipboard');
    }
  },
  child: SailText.primary12('Copy bundle hash'),
);

/// The steps of a bundle, from the node to the payout on the mainchain.
List<MoveStep> bundleSteps(BundleRow row) {
  final threshold = row.voteThreshold;
  final payout = MoveStep(
    'Paid out on the mainchain',
    row.status == BundleStatus.paidOut || threshold <= 0 ? '' : 'After ${formatWithThousandSpacers(threshold)} votes',
    row.status == BundleStatus.paidOut ? MoveStepState.done : MoveStepState.next,
  );
  if (row.group == BundleGroup.next) {
    return [
      MoveStep(
        'Made on ${row.accountName}',
        row.withdrawalCount == null ? '' : withdrawalsText(row.withdrawalCount!),
        MoveStepState.current,
      ),
      const MoveStep('On the mainchain', '', MoveStepState.next),
      const MoveStep('Votes', 'Miners vote one time per block', MoveStepState.next),
      payout,
    ];
  }
  final votes = switch (row.status) {
    BundleStatus.paidOut => MoveStep(
      threshold > 0 ? 'Votes: ${votesText(threshold, threshold, of: true)}' : 'Votes',
      '',
      MoveStepState.done,
    ),
    BundleStatus.failed => const MoveStep('Too few votes', '', MoveStepState.done),
    _ => MoveStep(
      row.votes == null ? 'Votes' : 'Votes: ${votesText(row.votes!, threshold, of: true)}',
      'Miners vote one time per block',
      MoveStepState.current,
    ),
  };
  return [
    MoveStep('Made on ${row.accountName}', '', MoveStepState.done),
    MoveStep('On the mainchain', 'Block ${formatWithThousandSpacers(row.height!)}', MoveStepState.done),
    votes,
    payout,
  ];
}

/// The detail panel of one bundle: amount, status, progress and facts.
class BundlePanel extends StatelessWidget {
  final BundleRow row;
  final Future<void> Function() onClose;

  const BundlePanel({super.key, required this.row, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final value = row.valueSats;
    final contents = row.contents;
    final known = contents != null && contents.present;
    final count = row.withdrawalCount;
    final hash = row.hash;
    final pill = switch (row.group) {
      BundleGroup.voting when row.votes != null =>
        '${row.statusLabel} · ${votesText(row.votes!, row.voteThreshold, of: true)} votes',
      BundleGroup.next when count != null => '${row.statusLabel} · ${withdrawalsText(count)}',
      _ => row.statusLabel,
    };
    final mine = row.mine;
    return SailSidePanel(
      title: hash == null ? 'Next bundle' : 'Bundle ${walletShortId(hash)}',
      menuItems: hash == null ? null : () => [_copyHashItem(context, hash)],
      onClose: onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WalletAmountBlock(
            amount: value == null ? '—' : formatter.formatSats(value),
            sats: value == null ? null : '${formatWithThousandSpacers(value)} sats',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: SailStatusPill(label: pill, tone: row.tone),
          ),
          const SizedBox(height: 16),
          const SailDetailHeading('Progress'),
          const SizedBox(height: 8),
          SailDetailGroup(
            spacing: 14,
            children: [for (final step in bundleSteps(row)) MoveStepLine(step: step)],
          ),
          const SizedBox(height: 16),
          SailDetailGroup(
            title: 'Details',
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            children: [
              SailDetailLine(label: 'Sidechain', value: '${row.accountName} · slot ${row.slot}'),
              SailDetailLine(
                label: 'Withdrawals',
                value: count == null
                    ? '—'
                    : mine > 0
                    ? '$count ($mine ${mine == 1 ? 'is' : 'are'} yours)'
                    : '$count',
              ),
              SailDetailLine(
                label: 'Mainchain fees',
                value: known ? formatter.formatSats(contents.totalMainFeesSats.toInt()) : '—',
              ),
              SailDetailLine(
                label: 'Size',
                value: known ? '${formatWithThousandSpacers((contents.totalWeight / 4).ceil())} vB' : '—',
              ),
            ],
          ),
          if (row.contentError case final error?) ...[
            const SizedBox(height: 8),
            SailText.primary12(
              'Could not read the withdrawals: $error',
              color: theme.colors.error,
              overflow: TextOverflow.visible,
            ),
          ],
          if (row.leading) ...[
            const SizedBox(height: 12),
            SailText.primary12(
              mine > 0
                  ? 'The leading bundle is the one miners vote for. Your $mine withdrawal${mine == 1 ? '' : 's'} in it '
                        'pay${mine == 1 ? 's' : ''} out when it gets ${formatWithThousandSpacers(row.voteThreshold)} votes.'
                  : 'The leading bundle is the one miners vote for.',
              color: theme.colors.textSecondary,
              overflow: TextOverflow.visible,
            ),
          ],
        ],
      ),
    );
  }
}
