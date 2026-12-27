import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/psbt_signer_tab.dart';
import 'package:bitwindow/utils/transaction_facts.dart';
import 'package:bitwindow/widgets/airgap_psbt_dialog.dart';
import 'package:bitwindow/widgets/airgap_sign_step.dart';
import 'package:bitwindow/widgets/modern_airgap_sign.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show TransactionOutput;
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// Opens the PSBT signer panel.
Future<void> showPsbtSigner(BuildContext context) => ModernColumns.show(
  context,
  id: 'psbt_signer',
  phonePage: true,
  (context, close) => PsbtSignerPanel(close: close),
);

/// Shows what a pasted PSBT pays, signs it with an external signer, and broadcasts it.
class PsbtSignerPanel extends StatefulWidget {
  final Future<void> Function() close;

  const PsbtSignerPanel({super.key, required this.close});

  @override
  State<PsbtSignerPanel> createState() => _PsbtSignerPanelState();
}

class _PsbtSignerPanelState extends State<PsbtSignerPanel> {
  AirgapSignModel? _sign;

  @override
  void dispose() {
    _sign?.dispose();
    super.dispose();
  }

  Future<void> _start(BuildContext context, PsbtSignerModel model) async {
    final request = await model.check();
    if (request == null || !context.mounted) {
      return;
    }
    final previous = _sign;
    final sign = AirgapSignModel(request.psbt);
    setState(() => _sign = sign);
    previous?.dispose();
    ModernPanelStack.of(context).push(
      (context) => PsbtExportPanel(
        sign: sign,
        close: widget.close,
        next: () => ModernPanelStack.of(context).push(
          (context) => _ImportPsbt(
            sign: sign,
            walletId: request.walletId,
            close: widget.close,
            onBroadcast: (txid) async {
              final stack = ModernPanelStack.of(context);
              showSailToast(context, 'Transaction broadcast', variant: SailToastVariant.success);
              model.broadcasted(txid);
              await stack.pop();
              await stack.pop();
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<PsbtSignerModel>.reactive(
    viewModelBuilder: PsbtSignerModel.new,
    builder: (context, model, _) => ModernPanelStack(home: (context) => _home(context, model)),
  );

  Widget _home(BuildContext context, PsbtSignerModel model) {
    final decoded = model.decoded;
    final txid = model.broadcastTxid;
    return ModernPanel(
      key: const ValueKey('psbt_signer_panel'),
      title: 'PSBT Signer',
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.failure case final failure?) ModernFormError(failure),
          ModernTaskButton('Sign with External Signer', onPressed: () => _start(context, model)),
        ],
      ),
      children: [
        if (decoded != null) ..._review(context, decoded),
        if (txid != null) ...[
          const ModernFactRow(icon: SailSVGAsset.check, title: 'Broadcast'),
          ModernValueRow('TXID', shortId(txid), onTap: () => copyValue(context, 'TXID', txid)),
        ],
        ModernField(
          key: const ValueKey('psbt_signer_text'),
          controller: model.text,
          label: 'PSBT',
          hint: 'base64 PSBT',
          lines: 5,
        ),
      ],
    );
  }

  List<Widget> _review(BuildContext context, DecodedTransaction decoded) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final details = decoded.details;
    bool isChange(TransactionOutput output) => decoded.changeOutputIndexes.contains(output.index);
    final pays = details.outputs.where((output) => !isChange(output)).toList();
    String amount(TransactionOutput output) => formatter.formatSats(output.valueSats.toInt());
    String address(TransactionOutput output) =>
        output.address.isEmpty ? 'An unknown script' : displayAddress(output.address);

    return [
      ModernBigValue(
        formatter.formatSats(pays.fold(0, (sum, output) => sum + output.valueSats.toInt())),
        detail: '${decoded.signedInputs} of ${details.inputs.length} inputs signed',
      ),
      if (details.warningMessage.trim().isNotEmpty) ModernFormError(details.warningMessage),
      for (final output in pays)
        ModernValueRow(
          'Pays',
          pays.length == 1 ? address(output) : '${amount(output)}\n${address(output)}',
          onTap: output.address.isEmpty ? null : () => copyValue(context, 'Address', address(output)),
        ),
      for (final output in details.outputs.where(isChange))
        ModernValueRow(
          'Change',
          '${amount(output)}\n${middleEllipsis(address(output), keep: 6)}',
          onTap: output.address.isEmpty ? null : () => copyValue(context, 'Address', address(output)),
        ),
      ModernValueRow('Fee', decoded.hasFee ? formatter.formatSats(details.feeSats.toInt()) : 'Unknown'),
      ModernValueRow('Fee Rate', feeRateText(decoded)),
    ];
  }
}

/// Takes the signed PSBT back, and broadcasts it.
class _ImportPsbt extends StatelessWidget {
  final AirgapSignModel sign;
  final String walletId;
  final Future<void> Function() close;
  final Future<void> Function(String txid) onBroadcast;

  const _ImportPsbt({required this.sign, required this.walletId, required this.close, required this.onBroadcast});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<AirgapBroadcastModel>.reactive(
    viewModelBuilder: () => AirgapBroadcastModel(walletId: walletId, unsignedPsbtBase64: sign.unsignedPsbtBase64),
    builder: (context, model, _) => PsbtImportPanel(
      sign: sign,
      close: close,
      busy: model.broadcasting,
      error: model.failure,
      onSigned: (signed) async {
        final txid = await model.broadcast(signed);
        if (txid != null) {
          await onBroadcast(txid);
        }
      },
    ),
  );
}
