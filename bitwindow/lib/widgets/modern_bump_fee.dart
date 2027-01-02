import 'dart:async';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/bump_fee_choices.dart';
import 'package:bitwindow/pages/wallet/fee_bump_model.dart';
import 'package:bitwindow/widgets/modern_txid_row.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

String _sats(num sats) => GetIt.I.get<FormatterProvider>().formatSats(sats.toInt());

String _rateText(double rate) => '${rate.toStringAsFixed(1)} ${activeTicker.feeRate}';

Widget _txidRow(BuildContext context, String txid) => ModernTxidRow(txid, label: 'Transaction ID');

/// Opens the panel that replaces [txid] with a transaction that pays a higher fee, or cancels it.
Future<void> showBumpFee(BuildContext context, String txid) => ModernColumns.show(
  context,
  id: 'bump_fee:$txid',
  ofWallet: true,
  phonePage: true,
  (context, close) => BumpFeePanel(txid: txid, close: close),
);

/// Opens the panel that accelerates [txid] with a child transaction.
Future<void> showCpfp(BuildContext context, String txid) => ModernColumns.show(
  context,
  id: 'cpfp:$txid',
  ofWallet: true,
  phonePage: true,
  (context, close) => CpfpPanel(txid: txid, close: close),
);

/// Bumps the fee of a transaction. Its steps cancel the transaction, or accelerate it.
class BumpFeePanel extends StatelessWidget {
  final String txid;
  final Future<void> Function() close;

  const BumpFeePanel({super.key, required this.txid, required this.close});

  Future<void> _finish(BuildContext context, String verb, Future<Replacement?> sending) async {
    final result = await sending;
    if (result == null || !context.mounted) {
      return;
    }
    showReplacement(context, verb, result);
    await close();
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BumpFeeModel>.reactive(
    viewModelBuilder: () => BumpFeeModel(txid),
    onViewModelReady: (model) {
      unawaited(model.loadPreview());
      unawaited(model.loadEstimates());
    },
    builder: (context, model, _) => ModernPanelStack(home: (context) => _home(context, model)),
  );

  Widget _home(BuildContext context, BumpFeeModel model) {
    final preview = model.preview;
    final choices = model.choices;
    final stack = ModernPanelStack.of(context);
    void accelerate() => stack.push((context) => CpfpPanel(txid: txid, close: close));
    // A failed first preview still shows the action it blocks.
    final showReplace = choices?.showReplace ?? true;
    final showAccelerate = choices?.showAccelerate ?? false;

    return ModernPanel(
      key: const ValueKey('bump_fee_panel'),
      title: 'Bump the Fee',
      close: close,
      busy: model.sending,
      menuItems: choices != null && (choices.showOverride || (showAccelerate && showReplace))
          ? () => [
              if (choices.showOverride)
                SailMenuItem(onSelected: model.startPickOutput, child: SailText.primary12('I Want to RBF It')),
              if (showAccelerate && showReplace)
                SailMenuItem(onSelected: accelerate, child: SailText.primary12('Accelerate (CPFP)')),
            ]
          : null,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (model.failure case final failure?) ModernFormError(failure),
          if (showReplace)
            ModernButton(
              'Replace Transaction',
              loading: model.sending,
              onPressed: model.canReplace ? () => _finish(context, 'Replaced', model.replace()) : null,
            )
          else if (showAccelerate)
            ModernButton('Accelerate (CPFP)', onPressed: () async => accelerate()),
          if (choices?.showCancel ?? false)
            ModernButton(
              'Cancel the Transaction',
              secondary: true,
              onPressed: model.canCancel ? () async => stack.push((context) => _cancelStep(context, model)) : null,
            ),
        ],
      ),
      children: preview == null
          ? [if (model.failure == null) const ModernSkeletonRows(description: 'Loading the fee')]
          : [
              _RateFields(model: model, suggested: '${preview.suggestedFeeRate}'),
              ..._fees(context, model, preview),
              _txidRow(context, txid),
              ModernValueRow('Inputs', '${preview.inputCount} coins · ${preview.vsizeVbytes} vB'),
              if (model.pickOutput) ..._outputs(model, preview),
            ],
    );
  }

  List<Widget> _fees(BuildContext context, BumpFeeModel model, wmpb.PreviewBumpFeeResponse preview) {
    final rateFails = model.rateError != null || model.stale;
    final plan = rateFails ? null : model.plan;
    final reason = rateFails ? '' : model.choices!.reason;
    return [
      ModernValueRow('Fee Now', '${_sats(preview.oldFeeSats.toInt())} · ${_rateText(preview.oldFeeRateSatVb)}'),
      if (plan != null) ...[
        ModernValueRow('New Fee', '${_sats(plan.newFeeSats.toInt())} · ${_rateText(plan.newFeeRateSatVb)}'),
        ModernValueRow('You Pay More', _sats(plan.extraFeeSats.toInt())),
        ModernValueRow(
          'Take the Fee From',
          '${plan.reducesPayment ? 'Payment' : 'Change'} · output ${plan.feeFromVout}\n'
              '${_sats(plan.amountBeforeSats.toInt())} →\n'
              '${plan.outputRemoved ? 'goes away' : _sats(plan.amountAfterSats.toInt())}',
        ),
        if (plan.reducesPayment)
          ModernFormError(
            'The recipient of output ${plan.feeFromVout} gets ${_sats(plan.extraFeeSats.toInt())} less.',
          ),
      ],
      if (reason.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: ModernFormError(reason)),
    ];
  }

  List<Widget> _outputs(BumpFeeModel model, wmpb.PreviewBumpFeeResponse preview) => [
    const ModernGroupTitle('Outputs'),
    for (final output in preview.outputs.where((output) => output.address.isNotEmpty))
      ModernChoiceRow(
        key: ValueKey('bump_output_${output.vout}'),
        icon: output.isChange ? SailSVGAsset.arrowDown : SailSVGAsset.arrowUp,
        title: 'Output ${output.vout} · ${output.isChange ? 'Change' : 'Payment'}',
        subtitle: '${_sats(output.amountSats.toInt())} · ${middleEllipsis(output.address, keep: 6)}',
        selected: output.vout == model.feeFromVout,
        onTap: () => model.selectOutput(output.vout),
      ),
  ];

  /// The cancel step. With no cancel plan, it shows the reason and no cancel can start.
  Widget _cancelStep(BuildContext context, BumpFeeModel model) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final preview = model.preview!;
      final cancel = preview.hasCancel() ? preview.cancel : null;
      return ModernPanel(
        key: const ValueKey('bump_cancel_panel'),
        title: 'Cancel the Transaction',
        close: close,
        busy: model.sending,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (cancel == null) ModernFormError(model.choices!.cancelReason),
            if (model.failure case final failure?) ModernFormError(failure),
            ModernButton(
              'Cancel Transaction',
              destructive: true,
              loading: model.sending,
              onPressed: cancel == null || model.sending
                  ? null
                  : () => _finish(context, 'Cancelled', model.cancel(cancel)),
            ),
          ],
        ),
        children: [
          if (cancel != null) ...[
            ModernBigValue(_sats(cancel.recoveredSats.toInt()), detail: 'Returns to this wallet'),
            ModernValueRow('Fee', _sats(cancel.feeSats.toInt())),
          ],
          _txidRow(context, txid),
          if (cancel != null && cancel.alsoCancels.isNotEmpty) ..._alsoCancels(context, cancel.alsoCancels),
        ],
      );
    },
  );

  List<Widget> _alsoCancels(BuildContext context, List<wmpb.CancelledTransaction> txs) => [
    const ModernGroupTitle('Also Cancels'),
    for (final tx in txs)
      ModernValueRow(
        shortId(tx.txid),
        tx.inWallet ? _sats(tx.netSats.toInt()) : 'Not in this wallet',
        onTap: () => copyValue(context, 'TXID', tx.txid),
      ),
    ModernNote(
      txs.length == 1
          ? 'This also cancels 1 later transaction that spends this one.'
          : 'This also cancels ${txs.length} later transactions that spend this one.',
    ),
  ];
}

/// Spends an output of a transaction with a child that pays for both.
class CpfpPanel extends StatelessWidget {
  final String txid;
  final Future<void> Function() close;

  const CpfpPanel({super.key, required this.txid, required this.close});

  Future<void> _accelerate(BuildContext context, CpfpModel model, wmpb.PreviewCpfpResponse preview) async {
    final childTxid = await model.accelerate(preview);
    if (childTxid == null || !context.mounted) {
      return;
    }
    showSailToast(context, 'Accelerated! Child txid: $childTxid', variant: SailToastVariant.success);
    await close();
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<CpfpModel>.reactive(
    viewModelBuilder: () => CpfpModel(txid),
    onViewModelReady: (model) {
      unawaited(model.loadPreview());
      unawaited(model.loadEstimates());
    },
    builder: (context, model, _) {
      final preview = model.preview;
      final ready = model.ready;
      return ModernPanel(
        key: const ValueKey('cpfp_panel'),
        title: 'Accelerate (CPFP)',
        close: close,
        busy: model.sending,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (model.failure case final failure?) ModernFormError(failure),
            ModernButton(
              'Accelerate',
              loading: model.sending,
              onPressed: ready != null && model.canAccelerate ? () => _accelerate(context, model, ready) : null,
            ),
          ],
        ),
        children: preview == null
            ? [if (model.failure == null) const ModernSkeletonRows(description: 'Loading the fee')]
            : [
                _RateFields(model: model, suggested: '${preview.suggestedFeeRate}'),
                ModernValueRow('Fee Now', '${_sats(preview.paidForFeeSats.toInt())} · ${_rateText(model.paidRate)}'),
                if (model.rateError == null && !model.stale && preview.reason.isEmpty) ...[
                  ModernValueRow(
                    'Child Fee',
                    '${_sats(preview.childFeeSats.toInt())} · ${preview.childVsizeVbytes} vB',
                  ),
                  ModernValueRow('Comes Back', _sats(preview.amountBackSats.toInt())),
                  ModernValueRow('Package Rate', _rateText(preview.packageFeeRateSatVb)),
                ],
                ModernValueRow(
                  'Waits On',
                  '${preview.paidForCount} unconfirmed transaction${preview.paidForCount == 1 ? '' : 's'}'
                      ' · ${preview.paidForVsizeVbytes} vB',
                ),
                _txidRow(context, txid),
                if (model.rateError == null && !model.stale && preview.reason.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ModernFormError(reasonSentence(preview.reason)),
                  ),
              ],
      );
    },
  );
}

/// The estimated fee rates, and a field for another rate.
class _RateFields extends StatelessWidget {
  static const _speeds = {
    1: ('Fast', '1 block', SailSVGAsset.zap),
    3: ('Medium', '3 blocks', SailSVGAsset.clock),
    6: ('Slow', '6 blocks', SailSVGAsset.hourglass),
  };

  final FeeBumpModel model;
  final String suggested;

  const _RateFields({required this.model, required this.suggested});

  String _estimate(int target) => switch (model.estimates[target]) {
    null => '',
    (rate: final rate?, error: _) => '${rate.ceil()} ${activeTicker.feeRate}',
    _ => '-',
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final MapEntry(key: target, value: (title, blocks, icon)) in _speeds.entries)
        ModernChoiceRow(
          key: ValueKey('fee_target_$target'),
          icon: icon,
          title: title,
          subtitle: blocks,
          value: _estimate(target),
          selected: model.target == target,
          onTap: () => model.applyEstimate(target),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: ModernField(
          key: const ValueKey('fee_rate'),
          controller: model.rateController,
          label: 'Fee Rate',
          hint: suggested,
          error: model.rateError,
          keyboardType: TextInputType.number,
          onChanged: (_) => model.rateChanged(),
          trailing: SizedBox(
            height: 22,
            child: model.loading
                ? const SizedBox.square(dimension: 16, child: LoadingIndicator())
                : ModernText(activeTicker.feeRate, color: SailTheme.of(context).colors.textSecondary),
          ),
        ),
      ),
    ],
  );
}
