import 'dart:async';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/deposit_fee.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The mainchain fee a withdrawal pays when the user does not change it, in BTC.
const String defaultMainchainFee = '0.0001';

/// A move from Bitcoin to a sidechain is a deposit. A move from a sidechain to Bitcoin is a withdrawal.
ActivityKind moveKind(String from) => from == bitcoinAccountKey ? ActivityKind.deposit : ActivityKind.withdrawal;

/// The accounts a move from [from] can go to.
List<AccountInfo> moveTargets(List<AccountInfo> accounts, String from) => [
  for (final account in accounts)
    if (account.key != from && (from == bitcoinAccountKey) != (account.key == bitcoinAccountKey)) account,
];

/// What a move of [amountSats] does to each account, before it runs.
class MovePlan {
  final ActivityKind kind;
  final AccountInfo from;
  final AccountInfo to;
  final int amountSats;

  /// The deposit fee, or the mainchain fee of a withdrawal.
  final int feeSats;

  /// The sidechain fee of a withdrawal, or null while unknown.
  final int? sidechainFeeSats;

  const MovePlan({
    required this.kind,
    required this.from,
    required this.to,
    required this.amountSats,
    required this.feeSats,
    this.sidechainFeeSats,
  });

  int get fromAfter => from.balanceSats - amountSats - feeSats - (sidechainFeeSats ?? 0);

  int get toAfter => to.balanceSats + amountSats;

  bool get canRun =>
      amountSats > 0 && feeSats > 0 && fromAfter >= 0 && (kind == ActivityKind.deposit || sidechainFeeSats != null);
}

/// The Move panel: moves coins between the Bitcoin account and a sidechain account.
class MovePanel extends StatefulWidget {
  /// The account the move starts from.
  final String from;

  /// The account the move goes to, or null for the first account a move from [from] can go to.
  final String? to;
  final Future<void> Function() onClose;

  const MovePanel({super.key, required this.from, this.to, required this.onClose});

  @override
  State<MovePanel> createState() => _MovePanelState();
}

class _MovePanelState extends State<MovePanel> {
  final AccountsProvider _accounts = GetIt.I<AccountsProvider>();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _depositFeeField = TextEditingController();
  final TextEditingController _mainchainFee = TextEditingController(text: defaultMainchainFee);
  late final DepositFeeEstimate _depositFee = DepositFeeEstimate(_depositFeeField);

  late String _from;
  String? _to;
  int? _sidechainFee;
  String? _error;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _from = widget.from;
    _to = widget.to;
    _pickTo();
    _amount.addListener(_onChange);
    _depositFeeField.addListener(_onChange);
    _mainchainFee.addListener(_onChange);
    _accounts.addListener(_onAccounts);
    unawaited(_readFees());
  }

  void _onChange() => setState(() => _error = null);

  void _onAccounts() {
    if (!mounted) {
      return;
    }
    setState(() {
      if (_accounts.account(_from) == null) {
        _from = bitcoinAccountKey;
      }
      if (_to == null || _accounts.account(_to!) == null) {
        _pickTo();
      }
    });
  }

  void _pickTo() {
    final targets = moveTargets(_accounts.accounts, _from);
    _to = targets.any((a) => a.key == _to) ? _to : targets.firstOrNull?.key;
  }

  Future<void> _readFees() async {
    final kind = moveKind(_from);
    _sidechainFee = null;
    if (kind == ActivityKind.deposit) {
      await _depositFee.refresh(1, walletId: GetIt.I<WalletReaderProvider>().activeWalletId);
    } else {
      final from = _from;
      final session = _accounts.session(from);
      if (session != null) {
        try {
          final fee = btcToSatoshi(await session.rpc.sideEstimateFee());
          if (_from == from) {
            _sidechainFee = fee;
          }
        } catch (e) {
          if (_from == from) {
            _error = 'Could not read the sidechain fee: $e';
          }
        }
      }
    }
    if (mounted) {
      setState(() {});
    }
  }

  void _setFrom(String from) {
    setState(() {
      _from = from;
      _pickTo();
      _error = null;
    });
    unawaited(_readFees());
  }

  void _swap() {
    final to = _to;
    if (to == null) {
      return;
    }
    final from = _from;
    _setFrom(to);
    setState(() => _to = from);
  }

  TextEditingController get _feeField => moveKind(_from) == ActivityKind.deposit ? _depositFeeField : _mainchainFee;

  MovePlan? get _plan {
    final from = _accounts.account(_from);
    final to = _to == null ? null : _accounts.account(_to!);
    if (from == null || to == null) {
      return null;
    }
    final amount = double.tryParse(_amount.text.trim());
    final fee = double.tryParse(_feeField.text.trim());
    return MovePlan(
      kind: moveKind(_from),
      from: from,
      to: to,
      amountSats: amount == null ? 0 : btcToSatoshi(amount),
      feeSats: fee == null ? 0 : btcToSatoshi(fee),
      sidechainFeeSats: _sidechainFee,
    );
  }

  Future<void> _run(MovePlan plan) async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final walletId = GetIt.I<WalletReaderProvider>().activeWalletId;
      if (walletId == null) {
        throw StateError('no active wallet');
      }
      final String txid;
      if (plan.kind == ActivityKind.deposit) {
        final session = _accounts.session(plan.to.key);
        if (session == null) {
          throw StateError('${plan.to.name} does not run');
        }
        final destination = await session.rpc.getDepositAddress();
        txid = await GetIt.I<BitwindowRPC>().wallet.createSidechainDeposit(
          walletId,
          plan.to.slot!,
          destination,
          satoshiToBTC(plan.amountSats),
          satoshiToBTC(plan.feeSats),
        );
        unawaited(GetIt.I<TransactionProvider>().fetch());
      } else {
        final session = _accounts.session(plan.from.key);
        if (session == null) {
          throw StateError('${plan.from.name} does not run');
        }
        final address = (await GetIt.I<OrchestratorRPC>().wallet.getNewAddress(walletId)).address;
        txid = await session.rpc.withdraw(address, plan.amountSats, plan.sidechainFeeSats!, plan.feeSats);
        unawaited(session.transactions.fetch());
      }
      unawaited(GetIt.I<BalanceProvider>().fetch());
      unawaited(_accounts.refresh());
      if (!mounted) {
        return;
      }
      showSailToast(context, 'Moved ${GetIt.I<FormatterProvider>().formatSats(plan.amountSats)}. TXID: $txid');
      await widget.onClose();
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not move the coins: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  @override
  void dispose() {
    _accounts.removeListener(_onAccounts);
    _amount.dispose();
    _depositFeeField.dispose();
    _mainchainFee.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: GetIt.I<FormatterProvider>(),
      builder: (context, _) => _panel(context),
    );
  }

  Widget _panel(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final plan = _plan;
    final kind = moveKind(_from);
    final from = _accounts.account(_from);
    final to = _to == null ? null : _accounts.account(_to!);
    String option(AccountInfo a) => '${a.name} · ${formatter.formatSats(a.balanceSats)}';
    String sats(int value) => formatter.formatSats(value);

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SailText.primary13(text, bold: true),
    );

    Widget picker(String? value, List<AccountInfo> options, ValueChanged<String> onChanged, String key) => SizedBox(
      width: double.infinity,
      child: SailDropdownButton<String>(
        key: Key(key),
        value: value,
        hint: 'No chain',
        neutralHint: true,
        items: [for (final a in options) SailDropdownItem<String>(value: a.key, label: option(a))],
        onChanged: (v) {
          if (v != null) {
            onChanged(v);
          }
        },
      ),
    );

    final rows = <Widget>[
      SailDetailLine(label: 'Type', value: kind == ActivityKind.deposit ? 'Deposit' : 'Withdrawal'),
      if (kind == ActivityKind.withdrawal)
        SailDetailLine(
          label: 'Sidechain fee',
          value: _sidechainFee == null ? '—' : sats(_sidechainFee!),
        ),
      if (plan != null) ...[
        SailDetailLine(label: '${plan.from.name} after', value: sats(plan.fromAfter)),
        if (kind == ActivityKind.deposit) SailDetailLine(label: '${plan.to.name} after', value: sats(plan.toAfter)),
      ],
      SailDetailLine(
        label: 'Arrives',
        value: kind == ActivityKind.deposit
            ? 'After the next ${to?.name ?? 'sidechain'} block'
            : 'When the bundle pays out',
      ),
      const SailDetailLine(label: 'Can you cancel?', value: 'No'),
    ];

    final explain = kind == ActivityKind.deposit
        ? '${from?.name ?? 'Bitcoin'} to ${to?.name ?? 'a sidechain'} is a deposit. '
              'It shows in ${to?.name ?? 'the sidechain'} after the next ${to?.name ?? 'sidechain'} block.'
        : '${from?.name ?? 'A sidechain'} to Bitcoin is a withdrawal. It waits for a bundle and its votes.';

    return SailSidePanel(
      title: 'Move',
      onClose: widget.onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          label('From'),
          picker(_from, _accounts.accounts, _setFrom, 'move_from'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SailTappable(
              key: const Key('move_swap'),
              onTap: () async => _swap(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SailSVG.fromAsset(SailSVGAsset.arrowDownUp, width: 14, height: 14, color: theme.colors.text),
                    const SizedBox(width: 6),
                    SailText.primary12('Swap', bold: true),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          label('To'),
          picker(
            _to,
            moveTargets(_accounts.accounts, _from),
            (v) => setState(() => _to = v),
            'move_to',
          ),
          const SizedBox(height: 16),
          NumericField(label: 'Amount', controller: _amount, hintText: '0.00'),
          const SizedBox(height: 16),
          NumericField(
            key: ValueKey(kind),
            label: kind == ActivityKind.deposit ? 'Deposit fee' : 'Mainchain fee',
            controller: _feeField,
            hintText: '0.00',
          ),
          const SizedBox(height: 16),
          SailDetailGroup(fill: SailDetailFill.canvas, children: rows),
          const SizedBox(height: 12),
          SailText.primary12(explain, color: theme.colors.textSecondary, overflow: TextOverflow.visible),
          if (_error != null) ...[
            const SizedBox(height: 8),
            SailText.primary13(_error!, color: theme.colors.error, overflow: TextOverflow.visible),
          ],
          const SizedBox(height: 16),
          SailButton(
            key: const Key('move_button'),
            label: plan == null || plan.amountSats <= 0 ? 'Move' : 'Move ${sats(plan.amountSats)}',
            loading: _running,
            disabled: plan == null || !plan.canRun,
            onPressed: () async => _run(plan!),
          ),
        ],
      ),
    );
  }
}
