import 'dart:async';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/modern_activity.dart';
import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/sidechains/activity_tab.dart';
import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/widgets/csv_export.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

/// A deposit or a withdrawal of the user as a row. [named] adds the sidechain: to the title, or to the
/// second line on a phone.
class MoveRow extends StatelessWidget {
  final ActivityItem move;
  final bool named;
  final Future<void> Function() onTap;

  const MoveRow({super.key, required this.move, required this.named, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final deposit = move.kind == ActivityKind.deposit;
    final phone = SailStyleValues.phoneLayout(context);
    final chain = deposit ? move.toAccountName : move.accountName;
    final link = deposit ? 'to' : 'from';
    return ModernRow(
      icon: SailSVGAsset.arrowRightLeft,
      accent: move.pending,
      title: '${deposit ? 'Deposit' : 'Withdrawal'}${named && !phone ? ' $link $chain' : ''}',
      subtitle: [if (named && phone) chain, moveState(move)].join(' · '),
      trailing: ModernAmount(walletAmountText(move.signedAmount), walletUnitText(), chevron: true),
      onTap: onTap,
    );
  }
}

/// The deposits and withdrawals of the wallet. A replaced deposit is not in the wallet history, so the record of the
/// daemon names it.
List<ActivityItem> _allMoves() {
  final moves = followReturns(GetIt.I.get<AccountsProvider>().history);
  final known = {for (final move in moves) move.id};
  final replaced = GetIt.I.get<TransactionProvider>().replacements;
  final provider = GetIt.I.get<SidechainProvider>();
  // The deposits of the last wallet stay in the provider until it reads the new one.
  if (provider.depositsWalletId != GetIt.I.get<WalletReaderProvider>().activeWalletId) {
    return moves;
  }
  return [
    ...moves,
    for (final (slot, chain) in provider.sidechains.indexed)
      for (final deposit in chain?.deposits ?? const <ListSidechainDepositsResponse_SidechainDeposit>[])
        if (deposit.dropped && !known.contains(replacedId('deposit:${deposit.txid}', known.contains, replaced)))
          ActivityItem(
            id: 'deposit:${deposit.txid}',
            kind: ActivityKind.deposit,
            txid: deposit.txid,
            account: bitcoinAccountKey,
            accountName: bitcoinAccountName,
            toAccountName: chain!.info.title,
            amountSats: deposit.amount.toInt(),
            time: null,
            pending: false,
            status: depositVisibleText(deposit),
            tone: SailStatusTone.error,
            feeSats: deposit.fee.toInt(),
            slot: slot,
            dropped: true,
          ),
  ];
}

/// The receipt of [move], which follows its changes.
class LiveMoveReceipt extends StatefulWidget {
  final ActivityItem move;
  final Future<void> Function() close;

  const LiveMoveReceipt({super.key, required this.move, required this.close});

  @override
  State<LiveMoveReceipt> createState() => _LiveMoveReceiptState();
}

class _LiveMoveReceiptState extends State<LiveMoveReceipt> {
  /// The move as the history had it last.
  late ActivityItem _move = widget.move;

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I.get<AccountsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, GetIt.I.get<SidechainProvider>(), GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) {
        final byId = {for (final m in _allMoves()) m.id: m};
        final id = replacedId(_move.id, byId.containsKey, GetIt.I.get<TransactionProvider>().replacements);
        final current = byId[id];
        _move = current ?? _move;
        return MoveReceipt(
          item: _move,
          // The history of L1 lists each deposit from the start.
          gone: current == null && _move.withdrawal == null && _move.confirmations == 0 && accounts.activityLoaded,
          close: widget.close,
        );
      },
    );
  }
}

/// Opens every deposit and withdrawal of the wallet. [slot] selects one sidechain.
Future<void> showMoves(BuildContext context, {int? slot}) => ModernColumns.show(
  context,
  id: 'moves',
  ofWallet: true,
  (context, close) => ModernPanelStack(
    home: (context) => MovesPanel(slot: slot, close: close),
  ),
);

/// The deposits and withdrawals of every sidechain, with a search, filters and a CSV export.
class MovesPanel extends StatefulWidget {
  final int? slot;
  final Future<void> Function() close;

  const MovesPanel({super.key, this.slot, required this.close});

  @override
  State<MovesPanel> createState() => _MovesPanelState();
}

class _MovesPanelState extends State<MovesPanel> {
  final TextEditingController _query = TextEditingController();
  late int? _slot = widget.slot;
  ActivityKind? _kind;
  ({DateTime start, DateTime end})? _range;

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

  List<SailMenuEntity> _menu(List<ActivityItem> shown) {
    SailMenuItem item(String label, VoidCallback run, {bool selected = false}) => SailMenuItem(
      onSelected: run,
      child: SailText.primary12(label, bold: selected),
    );
    return [
      for (final (kind, label) in [
        (null, 'All Types'),
        (ActivityKind.deposit, 'Deposits'),
        (ActivityKind.withdrawal, 'Withdrawals'),
      ])
        item(label, () => setState(() => _kind = kind), selected: kind == _kind),
      const SailMenuItemDivider(),
      item('All Sidechains', () => setState(() => _slot = null), selected: _slot == null),
      for (final chain in moveChains())
        item(moveChainLabel(chain), () => setState(() => _slot = chain.slot), selected: chain.slot == _slot),
      const SailMenuItemDivider(),
      item('Date Range', () => unawaited(Future.microtask(_pickRange)), selected: _range != null),
      item(
        'Export CSV',
        () => unawaited(
          tryOrToast(
            context,
            'Could not export the activity',
            () => saveActivityCsv(context, name: 'bitwindow-deposits-and-withdrawals', rows: movesCsvRows(shown)),
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I.get<AccountsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, GetIt.I.get<SidechainProvider>(), GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) {
        final moves = _allMoves();
        final shown = filterActivity(
          moves,
          slot: _slot,
          kind: _kind,
          range: _range,
        ).where((move) => moveMatches(move, _query.text)).toList();
        return ModernPanel(
          title: 'Your History',
          close: widget.close,
          menuItems: () => _menu(shown),
          children: [
            ModernField(
              key: const ValueKey('moves_query'),
              controller: _query,
              hint: 'Search txid, address, note or name',
            ),
            if (_slot != null || _kind != null || _range != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_slot case final slot?)
                      ModernFilterPill(slotLabel(slot), onClear: () => setState(() => _slot = null)),
                    if (_kind case final kind?)
                      ModernFilterPill(
                        kind == ActivityKind.deposit ? 'Deposits' : 'Withdrawals',
                        onClear: () => setState(() => _kind = null),
                      ),
                    if (_range case final range?)
                      ModernFilterPill(
                        WalletDateRangeButton.label(range),
                        onClear: () => setState(() => _range = null),
                      ),
                  ],
                ),
              ),
            if (accounts.readError case final error?) ModernCardError(error),
            if (shown.isEmpty) ModernEmpty(moves.isEmpty ? 'No deposits or withdrawals yet' : 'No activity matches'),
            for (final line in groupActivity(shown, DateTime.now(), noTime: noTimeGroup))
              if (line.item case final move?)
                MoveRow(
                  key: ValueKey('move_${move.id}'),
                  move: move,
                  named: _slot == null,
                  onTap: () async => ModernPanelStack.of(
                    context,
                  ).push((context) => LiveMoveReceipt(move: move, close: widget.close)),
                )
              else
                ModernGroupTitle(line.heading!),
          ],
        );
      },
    );
  }
}
