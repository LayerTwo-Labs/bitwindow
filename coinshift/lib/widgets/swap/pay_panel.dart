import 'package:coinshift/pages/tabs/buy_ecx_page.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// Where and how to pay one reservation, what happens next, and the payment actions.
class PayPanel extends StatelessWidget {
  final BuyEcxViewModel model;
  final SwapRowView row;

  const PayPanel({super.key, required this.model, required this.row});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final i = model.instructions?.id == row.id ? model.instructions : null;
    final address = i != null && i.safeToPay ? i.address : null;
    final action = swapNextAction(row, i, regtest: model.isRegtest, manualTip: model.realBtcTip != null);
    final open = row.awaitsProof;
    final unpaidReserved = row.status == SwapHistoryStatus.reserved && (i?.paid ?? row.paid) == null;
    return SailSidePanel(
      key: ValueKey('pay_${row.id}'),
      title: 'Pay',
      onClose: () => model.select(null),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailText.secondary13('Reservation ${row.shortId}: ${row.displayState}'),
          if (action.isNotEmpty) SailText.primary13(action, bold: true, overflow: TextOverflow.visible),
          if (address != null)
            SailDetailGroup(
              children: [
                SailStackedDetail(label: 'Pay Exactly This Address', value: address, copyValue: address),
                SailStackedDetail(
                  label: 'Amount',
                  value: '${swapAmount(i!.btcSats)} BTC (${i.btcSats} sats)',
                  copyValue: '${i.btcSats}',
                ),
              ],
            )
          else if (i?.reason != null && !i!.reason!.startsWith(swapAlreadyPaidReason))
            SailText.secondary13(i.reason!, color: theme.colors.orange),
          if ((i?.reason?.startsWith(swapUnknownTipReason) ?? false) || model.realBtcTip != null)
            SailRow(
              spacing: SailStyleValues.padding08,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: SailTextField(
                    label: 'Real BTC Tip',
                    hintText: 'BTC block height',
                    controller: model.realBtcTipController,
                    textFieldType: TextFieldType.number,
                    onSubmitted: (_) => model.setRealBtcTip(),
                  ),
                ),
                SailButton(label: 'Use Tip', variant: ButtonVariant.outline, onPressed: () => model.setRealBtcTip()),
              ],
            ),
          if (model.instructionsError != null)
            SailText.secondary13(model.instructionsError!, color: theme.colors.error),
          if (open) SailText.secondary13(swapPayByLine(row.payDeadline)),
          if (!row.closed)
            Wrap(
              spacing: SailStyleValues.padding08,
              runSpacing: SailStyleValues.padding08,
              children: [
                if (model.isRegtest && address != null)
                  SailButton(label: 'Pay from BTC Guest Wallet', onPressed: () => model.payFromGuest()),
                SailButton(label: 'Relay BTC Headers', variant: ButtonVariant.outline, onPressed: () => model.relay()),
                if (model.isRegtest)
                  SailButton(
                    label: 'Mine 1 BTC Block and Relay',
                    variant: ButtonVariant.outline,
                    onPressed: () => model.mineAndRelay(),
                  ),
              ],
            ),
          if (open) ...[
            SailTextField(
              label: 'Paste Your BTC TXID',
              hintText: '<txid>[:vout]',
              controller: model.txidController,
              monospace: true,
            ),
            Wrap(
              spacing: SailStyleValues.padding08,
              children: [
                SailButton(label: 'Save TxID', variant: ButtonVariant.outline, onPressed: () => model.markPaid()),
                SailButton(label: 'Prove', onPressed: () => model.prove()),
              ],
            ),
          ],
          if (model.actionError != null) SailText.secondary13(model.actionError!, color: theme.colors.error),
          if (model.actionMessage != null) SailText.secondary13(model.actionMessage!),
          if (unpaidReserved) SailCheckbox(label: 'Rush', value: model.rush, onChanged: (v) => model.setRush(v)),
          if (i?.warning != null) SailText.secondary13(i!.warning!, color: theme.colors.error),
          if (i != null)
            SailDetailGroup(
              children: [
                SailDetailLine(label: 'Pay Deadline', value: 'BTC block ${i.payDeadline}'),
                SailDetailLine(label: 'BTC Tip in CoinShift', value: '${i.btcTipL2}'),
                SailDetailLine(label: 'BTC Tip of the Guest', value: '${i.btcTipGuest ?? '—'}'),
                SailDetailLine(label: 'Blocks Left', value: '${i.blocksLeft}'),
                SailDetailLine(label: 'L2 Burials', value: '${i.l2Burials} of ${i.l2BurialsNeeded}'),
              ],
            ),
          if (open) ...[
            SailText.secondary13('One output for this reservation: $swapOneOutputText'),
            SailText.secondary13(swapLatePayText),
            SailText.secondary13(swapPayEarlyText),
          ],
        ],
      ),
    );
  }
}
