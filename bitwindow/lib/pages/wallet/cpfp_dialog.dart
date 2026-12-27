import 'dart:async';

import 'package:bitwindow/pages/wallet/bump_fee_choices.dart';
import 'package:bitwindow/pages/wallet/fee_bump_model.dart';
import 'package:bitwindow/widgets/send_panel_parts.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

/// Spends an unconfirmed output of [txid] with a child that lifts it to a
/// target fee rate. The fee, the size and what comes back come from the
/// backend preview, so the user reads the numbers the child pays.
class CpfpDialog extends StatelessWidget {
  final String txid;

  const CpfpDialog({super.key, required this.txid});

  Future<void> _accelerate(BuildContext context, CpfpModel model, wmpb.PreviewCpfpResponse preview) async {
    final childTxid = await model.accelerate(preview);
    if (childTxid == null || !context.mounted) {
      return;
    }
    showSailToast(context, 'Accelerated! Child txid: $childTxid', variant: SailToastVariant.success);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<CpfpModel>.reactive(
    viewModelBuilder: () => CpfpModel(txid),
    onViewModelReady: (model) => unawaited(model.loadPreview()),
    builder: (context, model, _) => _dialog(context, model),
  );

  Widget _dialog(BuildContext context, CpfpModel model) {
    final preview = model.preview;
    final ready = model.ready;
    final failed = preview == null && !model.loading && model.failure != null;

    return PopScope(
      canPop: !model.sending,
      child: SignDialog(
        title: 'Accelerate (CPFP)',
        maxWidth: 520,
        busy: model.sending,
        button: SailButton(
          label: model.sending ? 'Accelerating...' : 'Accelerate',
          onPressed: ready != null ? () => _accelerate(context, model, ready) : null,
          disabled: !model.canAccelerate,
        ),
        child: failed
            ? SailInlineError(model.failure!)
            : preview == null
            ? const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: LoadingIndicator()),
              )
            : SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._transactionDetails(model, preview),
                  ..._target(model, preview),
                  if (model.loading && !model.sending)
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

  List<Widget> _transactionDetails(CpfpModel model, wmpb.PreviewCpfpResponse preview) {
    final formatter = GetIt.I<FormatterProvider>();
    final count = preview.paidForCount;
    final vsize = preview.paidForVsizeVbytes.toInt();
    return [
      SailText.primary13('This transaction', bold: true),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [SailStackedDetail(label: 'Transaction ID', value: txid)],
      ),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [
          SailDetailLine(
            label: 'Waits On',
            value: '$count unconfirmed transaction${count == 1 ? '' : 's'} · $vsize vB',
          ),
          SailDetailLine(
            label: 'Fee Now',
            value:
                '${formatter.formatSats(preview.paidForFeeSats.toInt())} · '
                '${model.paidRate.toStringAsFixed(1)} ${activeTicker.feeRate}',
          ),
        ],
      ),
    ];
  }

  List<Widget> _target(CpfpModel model, wmpb.PreviewCpfpResponse preview) {
    final formatter = GetIt.I<FormatterProvider>();
    return [
      SailText.primary13('Target fee rate', bold: true),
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
      if (model.rateError == null && preview.reason.isEmpty)
        SailDetailGroup(
          fill: SailDetailFill.canvas,
          children: [
            SailDetailLine(
              label: 'Child Fee',
              value:
                  '${formatter.formatSats(preview.childFeeSats.toInt())} · '
                  '${preview.childVsizeVbytes} vB',
            ),
            SailDetailLine(label: 'Comes Back', value: formatter.formatSats(preview.amountBackSats.toInt())),
            SailDetailLine(
              label: 'Package Rate',
              value: '${preview.packageFeeRateSatVb.toStringAsFixed(1)} ${activeTicker.feeRate}',
            ),
          ],
        )
      else if (model.rateError == null)
        SailInlineError(reasonSentence(preview.reason)),
    ];
  }
}
