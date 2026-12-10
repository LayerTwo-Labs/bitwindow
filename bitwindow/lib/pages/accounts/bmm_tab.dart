import 'package:bitwindow/models/account_bmm.dart';
import 'package:bitwindow/pages/accounts/account_parts.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Blind merged mining of every sidechain: the next block of each chain, the bids on it, and the auto-bidder.
class BmmTab extends StatefulWidget {
  /// The clock that "Won today" counts from.
  final DateTime Function() now;

  const BmmTab({super.key, this.now = DateTime.now});

  @override
  State<BmmTab> createState() => _BmmTabState();
}

class _BmmTabState extends State<BmmTab> {
  String? _chain;
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, GetIt.I<FormatterProvider>()]),
      builder: (context, _) {
        final sidechains = [
          for (final a in accounts.accounts)
            if (!a.isBitcoin) a,
        ];
        final bidders = {for (final a in sidechains) a.key: ?accounts.bmm(a.key)};
        return ListenableBuilder(
          listenable: Listenable.merge(bidders.values.toList()),
          builder: (context, _) => _body(accounts, sidechains, bidders),
        );
      },
    );
  }

  Widget _body(AccountsProvider accounts, List<AccountInfo> sidechains, Map<String, BMMProvider> bidders) {
    final now = widget.now();
    final rows = [
      for (final a in sidechains)
        if (bidders[a.key] case final bmm?)
          bmmRow(
            account: a.key,
            accountName: a.name,
            slot: a.slot!,
            icon: a.icon,
            bmm: bmm,
            height: a.height,
            now: now,
          )
        else
          BmmRow.stopped(account: a.key, accountName: a.name, slot: a.slot!, icon: a.icon),
      for (final a in accounts.stoppedAccounts)
        BmmRow.stopped(account: a.key, accountName: a.name, slot: a.slot!, icon: a.icon),
    ].where((r) => _chain == null || r.account == _chain).toList();
    final selected = rows.firstWhereOrNull((r) => r.account == _selected && bidders.containsKey(r.account));
    return SailPageWithPanel(
      narrowWidth: walletNarrowWidth,
      panel: selected == null
          ? null
          : BmmPanel(
              key: ValueKey(selected.account),
              row: selected,
              bmm: bidders[selected.account]!,
              onClose: () async => setState(() => _selected = null),
            ),
      child: WalletTableCard(
        title: 'BMM',
        toolbar: [
          ChainFilterButton(value: _chain, chains: sidechains, onChanged: (key) => setState(() => _chain = key)),
        ],
        child: BmmTable(
          rows: rows,
          selectedId: selected?.account,
          onTap: (row) {
            if (bidders.containsKey(row.account)) {
              setState(() => _selected = row.account == _selected ? null : row.account);
            }
          },
        ),
      ),
    );
  }
}

/// One row per sidechain, each with its chain icon.
class BmmTable extends StatelessWidget {
  final List<BmmRow> rows;
  final String? selectedId;
  final ValueChanged<BmmRow> onTap;

  const BmmTable({super.key, required this.rows, required this.onTap, this.selectedId});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailTable(
      getRowId: (i) => rows[i].account,
      rowCount: rows.length,
      cellHeight: activityRowHeight,
      selectedRowId: selectedId,
      selectableRows: false,
      resizableColumns: false,
      emptyPlaceholder: 'No sidechain',
      onRowTap: (id) {
        if (rows.firstWhereOrNull((r) => r.account == id) case final row?) {
          onTap(row);
        }
      },
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Sidechain block', padding: chainHeaderPadding, sortable: false),
        SailTableHeaderCell(name: 'State', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(name: 'Last bid', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(
          name: 'Profit if won',
          padding: accountCellPadding,
          alignment: Alignment.centerRight,
          sortable: false,
        ),
      ],
      rowBuilder: (context, index, selected) {
        final row = rows[index];
        final bid = row.ourBidSats;
        final profit = row.profitSats;
        return [
          chainTitleCell(icon: row.icon, name: row.title, detail: row.subtitle),
          statusTableCell(tone: row.tone, status: row.state, detail: row.stateDetail, padding: accountCellPadding),
          SailTableCell(
            value: bid == null ? '—' : satsText(bid),
            secondaryValue: bid == null || row.mainHeight == null
                ? null
                : 'Block ${formatWithThousandSpacers(row.mainHeight!)}',
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: profit == null ? '—' : signedSatsText(profit),
            secondaryValue: profit == null ? null : 'per block',
            alignment: Alignment.centerRight,
            padding: accountCellPadding,
            child: profit == null
                ? null
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SailText.primary13(signedSatsText(profit), bold: true),
                      SailText.primary12('per block', color: theme.colors.textSecondary),
                    ],
                  ),
          ),
        ];
      },
    );
  }
}

/// The auto-bidder of one sidechain: its max bid, the current round, and Start or Stop.
class BmmPanel extends StatefulWidget {
  final BmmRow row;
  final BMMProvider bmm;
  final Future<void> Function() onClose;

  const BmmPanel({super.key, required this.row, required this.bmm, required this.onClose});

  @override
  State<BmmPanel> createState() => _BmmPanelState();
}

class _BmmPanelState extends State<BmmPanel> {
  late final TextEditingController _maxBid = TextEditingController(text: '${widget.bmm.maxBidSats}');
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _maxBid.addListener(_onMaxBid);
  }

  void _onMaxBid() {
    final sats = int.tryParse(_maxBid.text.replaceAll(' ', ''));
    if (sats != null && sats > 0 && sats != widget.bmm.maxBidSats) {
      widget.bmm.setMaxBidAmount(satoshiToBTC(sats));
    }
  }

  @override
  void dispose() {
    _maxBid.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      if (widget.row.bidding) {
        await widget.bmm.stopBidding();
      } else {
        await widget.bmm.startBidding();
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final row = widget.row;
    final bid = row.ourBidSats;
    final worth = row.blockWorthSats;
    return SailSidePanel(
      title: '${row.accountName} mining',
      onClose: widget.onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NumericField(key: const Key('bmm_max_bid'), label: 'Max bid (sats)', controller: _maxBid, hintText: '0'),
          const SizedBox(height: 16),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailDetailLine(label: 'Current slot', value: '${row.slot}'),
              SailDetailLine(label: 'Block worth', value: worth == null ? '—' : '${satsText(worth)} in fees'),
              SailDetailLine(
                label: 'Your bid',
                value: bid == null ? 'No bid' : '${satsText(bid)}, ${row.leads ? 'leads' : 'outbid'}',
              ),
              SailDetailLine(label: 'Bids on the next block', value: '${row.bids}'),
              SailDetailLine(label: 'Won today', value: '${row.wonToday} of ${row.decidedToday} blocks'),
            ],
          ),
          const SizedBox(height: 12),
          SailText.primary12(
            'BitWindow bids for each ${row.accountName} block from your Bitcoin wallet. '
            'The bid goes up to the max bid when another bidder leads.',
            color: theme.colors.textSecondary,
            overflow: TextOverflow.visible,
          ),
          if (row.error case final error?) ...[
            const SizedBox(height: 8),
            SailText.primary13(error, color: theme.colors.error, overflow: TextOverflow.visible),
          ],
          const SizedBox(height: 16),
          SailButton(
            key: const Key('bmm_toggle'),
            label: row.bidding ? 'Stop auto-bidding' : 'Start auto-bidding',
            loading: _busy,
            onPressed: _toggle,
          ),
        ],
      ),
    );
  }
}
