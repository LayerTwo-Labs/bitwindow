import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

/// The figure for a value not read yet.
const unknownFigure = '—';

/// Mainchain confirmations before a sidechain reads a deposit.
const depositReadDepth = 2;

/// The deposits a sidechain has yet to read, as "count · blocks left", or null when none waits.
String? depositsOnTheWay(Iterable<ListSidechainDepositsResponse_SidechainDeposit> deposits) {
  final waiting = deposits.where((d) => !d.dropped && d.confirmations < depositReadDepth).toList();
  if (waiting.isEmpty) {
    return null;
  }
  final left = depositReadDepth - waiting.map((d) => d.confirmations).reduce((a, b) => a > b ? a : b);
  return '${waiting.length} · $left ${left == 1 ? 'block' : 'blocks'} left';
}

/// The withdrawals the mainchain has yet to pay, as "total · status of the next one", or null when none waits.
String? withdrawalsOnTheWay(List<YourWithdrawalRow> rows, String Function(int sats) format) {
  final waiting = rows.where((r) => r.withdrawal.paidIn == null).toList();
  if (waiting.isEmpty) {
    return null;
  }
  final total = waiting.map((r) => r.withdrawal.valueSats).sum;
  return '${format(total)} · ${waiting.first.status}';
}

/// The head of a chain page: the balance on the sidechain, the coins that move between the chains, and the buttons
/// that move them.
class ParentChainHeader extends StatelessWidget {
  final Sidechain chain;
  final String balance;

  /// The pending balance, or null to hide it.
  final String? pending;

  /// The deposits figure, already worded.
  final String deposits;
  final Future<void> Function() onWithdraw;

  const ParentChainHeader({
    super.key,
    required this.chain,
    required this.balance,
    this.pending,
    required this.deposits,
    required this.onWithdraw,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final ticker = activeTicker;
    return ViewModelBuilder<YourWithdrawalsModel>.reactive(
      viewModelBuilder: YourWithdrawalsModel.new,
      builder: (context, withdrawals, _) {
        final formatter = GetIt.I.get<FormatterProvider>();
        return SailCard(
          key: const ValueKey('parent_chain_header'),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: SailStyleValues.padding32,
            runSpacing: SailStyleValues.padding16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      SailSVG.fromAsset(
                        ticker == Ticker.bitcoin ? SailSVGAsset.bitcoin : SailSVGAsset.ecashLogo,
                        width: 14,
                        height: 14,
                      ),
                      SailText.secondary13(ticker.name),
                      SailSVG.fromAsset(
                        SailSVGAsset.arrowRightLeft,
                        width: 12,
                        height: 12,
                        color: theme.colors.textSecondary,
                      ),
                      SailText.secondary13(chain.name),
                    ],
                  ),
                  SailText.primary22(balance, bold: true),
                  SailText.secondary12('Your ${chain.name} balance'),
                ],
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: SailStyleValues.padding32,
                runSpacing: SailStyleValues.padding16,
                children: [
                  if (pending case final pending?) _Figure(label: 'Pending', value: pending),
                  _Figure(label: 'Deposits on the way', value: deposits),
                  _Figure(
                    label: 'Your withdrawals',
                    value: withdrawals.loaded
                        ? withdrawalsOnTheWay(withdrawals.rows, formatter.formatSats) ?? 'None'
                        : unknownFigure,
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: SailStyleValues.padding08,
                    children: [
                      SailButton(
                        label: 'Deposit',
                        onPressed: () => showDepositModal(context, chain.slot, chain.name),
                      ),
                      SailButton(label: 'Withdraw', variant: ButtonVariant.outline, onPressed: onWithdraw),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Figure extends StatelessWidget {
  final String label;
  final String value;

  const _Figure({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        SailText.secondary12(label),
        SailText.primary13(value),
      ],
    );
  }
}
