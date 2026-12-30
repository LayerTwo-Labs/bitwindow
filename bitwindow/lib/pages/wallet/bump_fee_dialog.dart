import 'dart:async';

import 'package:bitwindow/pages/wallet/fee_bump_model.dart';
import 'package:bitwindow/widgets/send_panel_parts.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

/// Replaces an unconfirmed transaction with one that pays a higher fee. The
/// preview comes from the backend, so the fee, the size and the output that
/// pays are the wallet's own numbers.
class BumpFeeDialog extends StatefulWidget {
  final String txid;

  const BumpFeeDialog({super.key, required this.txid});

  @override
  State<BumpFeeDialog> createState() => _BumpFeeDialogState();
}

class _BumpFeeDialogState extends State<BumpFeeDialog> {
  bool _confirmCancel = false;

  Future<void> _replace(BumpFeeModel model) async => _finish('Replaced', await model.replace());

  Future<void> _cancel(BumpFeeModel model, wmpb.CancelPlan cancel) async =>
      _finish('Cancelled', await model.cancel(cancel));

  void _finish(String verb, Replacement? result) {
    if (result == null || !mounted) {
      return;
    }
    showReplacement(context, verb, result);
    Navigator.of(context).pop();
  }

  Future<void> _accelerate() async {
    Navigator.of(context).pop(BumpFeeOutcome.accelerate);
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BumpFeeModel>.reactive(
    viewModelBuilder: () => BumpFeeModel(widget.txid),
    onViewModelReady: (model) => unawaited(model.loadPreview()),
    builder: (context, model, _) => _dialog(context, model),
  );

  Widget _dialog(BuildContext context, BumpFeeModel model) {
    final preview = model.preview;
    final choices = model.choices;

    if (_confirmCancel && preview != null && choices != null && choices.showCancel) {
      return _cancelConfirmation(model, preview.hasCancel() ? preview.cancel : null, choices.cancelReason);
    }

    final replace = choices != null && choices.showReplace
        ? SailButton(
            label: model.sending ? 'Replacing...' : 'Replace Transaction',
            onPressed: () => _replace(model),
            disabled: !model.canReplace,
          )
        : null;
    final accelerate = choices != null && choices.showAccelerate && replace == null
        ? SailButton(label: 'Accelerate (CPFP)', onPressed: _accelerate, disabled: model.sending)
        : null;

    List<SailMenuEntity> menu() => [
      if (choices != null && choices.showCancel)
        sendMenuItem(
          context,
          'Cancel Transaction',
          !model.canCancel ? null : () => setState(() => _confirmCancel = true),
        ),
      if (choices != null && choices.showOverride)
        sendMenuItem(context, 'I want to RBF it', model.sending ? null : model.startPickOutput),
      if (choices != null && choices.showAccelerate && replace != null)
        sendMenuItem(context, 'Accelerate (CPFP)', model.sending ? null : () => unawaited(_accelerate())),
    ];
    final hasMenu =
        choices != null && (choices.showCancel || choices.showOverride || (choices.showAccelerate && replace != null));
    final failed = preview == null && !model.loading && model.failure != null;

    return PopScope(
      canPop: !model.sending,
      child: SignDialog(
        title: 'Bump the Fee',
        maxWidth: 520,
        busy: model.sending,
        menuItems: hasMenu ? menu : null,
        // A failed first preview still shows the action it blocks.
        button: failed
            ? const SailButton(label: 'Replace Transaction', onPressed: null, disabled: true)
            : replace ?? accelerate,
        child: failed
            ? SailInlineError(model.failure!)
            : model.loading && preview == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: LoadingIndicator()),
                  ),
                  if (model.failure != null) SailInlineError(model.failure!),
                ],
              )
            : SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (preview != null) ..._transactionDetails(preview),
                  if (preview != null) ..._newFee(model, preview),
                  if (model.loading && preview != null && !model.sending)
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox.square(dimension: 16, child: LoadingIndicator()),
                    ),
                  if (model.failure != null) SailInlineError(model.failure!),
                ],
              ),
      ),
    );
  }

  /// The cancel step. With no [cancel], it shows [reason] and no cancel can start.
  Widget _cancelConfirmation(BumpFeeModel model, wmpb.CancelPlan? cancel, String reason) {
    final formatter = GetIt.I<FormatterProvider>();
    return PopScope(
      canPop: !model.sending,
      child: SignDialog(
        title: 'Cancel the Transaction',
        maxWidth: 520,
        busy: model.sending,
        onBack: () async => setState(() => _confirmCancel = false),
        button: SailButton(
          label: model.sending ? 'Cancelling...' : 'Cancel Transaction',
          onPressed: cancel == null ? null : () => _cancel(model, cancel),
          variant: ButtonVariant.destructive,
          disabled: model.sending || cancel == null,
        ),
        child: SailColumn(
          spacing: SailStyleValues.padding12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailDetailGroup(
              fill: SailDetailFill.canvas,
              children: [SailStackedDetail(label: 'Transaction ID', value: widget.txid)],
            ),
            if (cancel != null)
              SailDetailGroup(
                fill: SailDetailFill.canvas,
                children: [
                  SailDetailLine(
                    label: 'Returns to this wallet',
                    value: formatter.formatSats(cancel.recoveredSats.toInt()),
                  ),
                  SailDetailLine(label: 'Fee', value: formatter.formatSats(cancel.feeSats.toInt())),
                ],
              ),
            if (cancel != null && cancel.alsoCancels.isNotEmpty) ..._alsoCancels(cancel.alsoCancels),
            if (cancel == null) SailInlineError(reason),
            if (model.failure != null) SailInlineError(model.failure!),
          ],
        ),
      ),
    );
  }

  List<Widget> _alsoCancels(List<wmpb.CancelledTransaction> txs) {
    final formatter = GetIt.I<FormatterProvider>();
    final count = txs.length == 1
        ? '1 later transaction that spends this one'
        : '${txs.length} later transactions that spend this one';
    return [
      SailText.primary13('Also cancels', bold: true),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [
          for (final tx in txs)
            SailDetailLine(
              label: '${tx.txid.substring(0, 4)}…${tx.txid.substring(tx.txid.length - 4)}',
              value: tx.inWallet ? formatter.formatSats(tx.netSats.toInt()) : 'Not in this wallet',
            ),
        ],
      ),
      SailText.primary13(
        'This also cancels $count.',
        color: SailTheme.of(context).colors.orange,
        overflow: TextOverflow.visible,
      ),
    ];
  }

  List<Widget> _transactionDetails(wmpb.PreviewBumpFeeResponse preview) {
    final formatter = GetIt.I<FormatterProvider>();
    return [
      SailText.primary13('This transaction', bold: true),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [SailStackedDetail(label: 'Transaction ID', value: widget.txid)],
      ),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [
          SailDetailLine(label: 'Inputs', value: '${preview.inputCount} coins · ${preview.vsizeVbytes} vB'),
          SailDetailLine(
            label: 'Fee Now',
            value:
                '${formatter.formatSats(preview.oldFeeSats.toInt())} · '
                '${preview.oldFeeRateSatVb.toStringAsFixed(1)} ${activeTicker.feeRate}',
          ),
        ],
      ),
    ];
  }

  List<Widget> _newFee(BumpFeeModel model, wmpb.PreviewBumpFeeResponse preview) {
    final formatter = GetIt.I<FormatterProvider>();
    final plan = preview.hasPlan() && model.rateError == null ? preview.plan : null;
    final theme = SailTheme.of(context);

    return [
      SailText.primary13('New Fee', bold: true),
      SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          Expanded(
            child: SailTextField(
              controller: model.rateController,
              textFieldType: TextFieldType.number,
              hintText: preview.suggestedFeeRate.toString(),
              enabled: !model.sending,
              onChanged: (_) => model.rateChanged(),
              errorText: model.rateError,
              suffixWidget: SailText.secondary13(activeTicker.feeRate),
            ),
          ),
          SailDropdownButton<int>(
            value: null,
            hint: 'Estimate',
            items: [
              SailDropdownItem(value: 1, label: 'Fast · 1 Block'),
              SailDropdownItem(value: 3, label: 'Medium · 3 Blocks'),
              SailDropdownItem(value: 6, label: 'Slow · 6 Blocks'),
            ],
            onChanged: (confTarget) => unawaited(model.applyEstimate(confTarget)),
          ),
        ],
      ),
      if (plan != null)
        SailDetailGroup(
          fill: SailDetailFill.canvas,
          children: [
            SailDetailLine(
              label: 'New Fee',
              value:
                  '${formatter.formatSats(plan.newFeeSats.toInt())} · '
                  '${plan.newFeeRateSatVb.toStringAsFixed(1)} ${activeTicker.feeRate}',
            ),
            SailDetailLine(label: 'You Pay More', value: formatter.formatSats(plan.extraFeeSats.toInt())),
            SailDetailLine(
              label: 'Output ${plan.feeFromVout} · ${plan.reducesPayment ? 'Payment' : 'Change'}',
              value: plan.outputRemoved
                  ? '${formatter.formatSats(plan.amountBeforeSats.toInt())} → goes away'
                  : '${formatter.formatSats(plan.amountBeforeSats.toInt())} → '
                        '${formatter.formatSats(plan.amountAfterSats.toInt())}',
            ),
          ],
        ),
      if (plan != null && plan.reducesPayment)
        SailText.primary13(
          'The recipient of output ${plan.feeFromVout} gets '
          '${formatter.formatSats(plan.extraFeeSats.toInt())} less.',
          color: theme.colors.orange,
          overflow: TextOverflow.visible,
        ),
      if (preview.reason.isNotEmpty && model.rateError == null) SailInlineError(model.choices!.reason),
      if (model.pickOutput) ..._outputPicker(model, preview),
    ];
  }

  List<Widget> _outputPicker(BumpFeeModel model, wmpb.PreviewBumpFeeResponse preview) {
    final formatter = GetIt.I<FormatterProvider>();
    final theme = SailTheme.of(context);
    return [
      SailText.primary13('Take the fee from', bold: true),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [
          for (final output in preview.outputs.where((o) => o.address.isNotEmpty))
            SailRow(
              spacing: SailStyleValues.padding08,
              children: [
                SailRadioButton<int>(
                  value: output.vout,
                  groupValue: model.feeFromVout ?? -1,
                  onChanged: model.sending ? null : (vout) => unawaited(model.selectOutput(vout)),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailText.primary13(
                        'Output ${output.vout} · ${output.isChange ? 'change' : 'payment'}',
                        bold: true,
                      ),
                      SailText.primary12(output.address, color: theme.colors.textSecondary, monospace: true),
                    ],
                  ),
                ),
                SailText.primary13(formatter.formatSats(output.amountSats.toInt())),
              ],
            ),
        ],
      ),
    ];
  }
}

/// What the user chose when the dialog cannot build a replacement.
enum BumpFeeOutcome { accelerate }
