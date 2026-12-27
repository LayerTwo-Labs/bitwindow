import 'dart:async';

import 'package:bitwindow/signing/psbt_text.dart';
import 'package:bitwindow/utils/transaction_facts.dart';
import 'package:bitwindow/widgets/airgap_psbt_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// Reads a pasted PSBT for the active wallet, and holds what it pays.
class PsbtSignerModel extends BaseViewModel {
  final TextEditingController text = TextEditingController();
  OrchestratorWalletRPC get _wallet => GetIt.I.get<OrchestratorRPC>().wallet;
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();

  String psbt = '';
  String? walletId;
  DecodedTransaction? decoded;
  String? broadcastTxid;
  String? failure;

  PsbtSignerModel() {
    walletId = _walletReader.activeWalletId;
    text.addListener(_onChanged);
    _walletReader.addListener(_onWalletChanged);
  }

  @override
  void dispose() {
    _walletReader.removeListener(_onWalletChanged);
    text.dispose();
    super.dispose();
  }

  void _onChanged() {
    final next = text.text.replaceAll(RegExp(r'\s'), '');
    if (next == psbt) {
      return;
    }
    psbt = next;
    decoded = null;
    failure = null;
    if (next.isNotEmpty) {
      broadcastTxid = null;
    }
    notifyListeners();
    if (isBase64Psbt(next)) {
      unawaited(_decode(next));
    }
  }

  // The change rows of a review belong to one wallet.
  void _onWalletChanged() {
    final next = _walletReader.activeWalletId;
    if (next == walletId) {
      return;
    }
    walletId = next;
    decoded = null;
    failure = null;
    notifyListeners();
    if (isBase64Psbt(psbt)) {
      unawaited(_decode(psbt));
    }
  }

  Future<DecodedTransaction?> _decode(String input) async {
    final walletId = this.walletId;
    bool current() => !disposed && input == psbt && walletId == this.walletId;
    try {
      final result = await _wallet.decodeTransaction(
        input: input,
        walletId: walletId ?? '',
        checkOwnership: true,
      );
      if (!current()) {
        return null;
      }
      decoded = result;
      notifyListeners();
      return result;
    } catch (e) {
      if (current()) {
        _fail('Could not read the PSBT: ${extractConnectException(e)}');
      }
      return null;
    }
  }

  void _fail(String message) {
    failure = message;
    notifyListeners();
  }

  /// The PSBT and the wallet to sign for, or null with [failure] when no signer can start.
  Future<({String walletId, String psbt})?> check() async {
    final psbt = this.psbt;
    if (psbt.isEmpty) {
      _fail('Paste an unsigned PSBT first');
      return null;
    }
    if (!isBase64Psbt(psbt)) {
      _fail('Not a valid base64 PSBT');
      return null;
    }
    final walletId = this.walletId;
    if (walletId == null) {
      _fail('No active wallet');
      return null;
    }
    // Never start the signer flow for a PSBT that the review does not show.
    if (decoded == null && await _decode(psbt) == null) {
      return null;
    }
    if (disposed || psbt != this.psbt || walletId != this.walletId) {
      return null;
    }
    failure = null;
    notifyListeners();
    return (walletId: walletId, psbt: psbt);
  }

  /// Clears the PSBT and shows the id of its transaction.
  void broadcasted(String txid) {
    if (disposed) {
      return;
    }
    text.clear();
    broadcastTxid = txid;
    notifyListeners();
  }
}

/// Standalone PSBT signing tool: paste an unsigned PSBT, review what it pays,
/// and run it through the airgap (external signer) flow — export it, collect
/// the signed PSBT back, and broadcast — without going through the send screen
/// first.
class PsbtSignerTab extends StatelessWidget {
  const PsbtSignerTab({super.key});

  Future<void> _start(BuildContext context, PsbtSignerModel model) async {
    final request = await model.check();
    if (request == null || !context.mounted) {
      return;
    }
    String? txid;
    await showThemedDialog<bool>(
      context: context,
      builder: (context) => AirgapPsbtDialog(
        walletId: request.walletId,
        unsignedPsbtBase64: request.psbt,
        onBroadcast: (id) => txid = id,
      ),
    );
    if (txid case final txid?) {
      model.broadcasted(txid);
    }
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<PsbtSignerModel>.reactive(
    viewModelBuilder: PsbtSignerModel.new,
    builder: (context, model, _) => _card(context, model),
  );

  Widget _card(BuildContext context, PsbtSignerModel model) {
    final decoded = model.decoded;
    final txid = model.broadcastTxid;
    return SailCard(
      title: 'PSBT Signer',
      subtitle: 'Paste an unsigned PSBT to sign it with an external (airgap) signer',
      error: model.failure,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailTextField(
              controller: model.text,
              hintText: 'base64 PSBT',
              minLines: 6,
              maxLines: 6,
            ),
            if (decoded != null) ...[
              const SailSpacing(SailStyleValues.padding16),
              PsbtReview(decoded: decoded),
            ],
            if (txid != null) ...[
              const SailSpacing(SailStyleValues.padding16),
              SailText.primary13('Broadcast'),
              const SailSpacing(SailStyleValues.padding04),
              _ReviewRow(label: 'TXID', value: txid),
            ],
            const SailSpacing(SailStyleValues.padding12),
            Row(
              children: [
                SailButton(
                  onPressed: () => _start(context, model),
                  label: 'Sign with External Signer',
                  variant: ButtonVariant.primary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What a PSBT pays, where its change goes, and what it costs.
class PsbtReview extends StatelessWidget {
  final DecodedTransaction decoded;

  const PsbtReview({super.key, required this.decoded});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    final details = decoded.details;
    String output(int sats, String address) =>
        '${formatter.formatSats(sats)} to ${address.isEmpty ? 'an unknown script' : address}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary13('Transaction'),
        const SailSpacing(SailStyleValues.padding04),
        if (details.warningMessage.trim().isNotEmpty) ...[
          SailAlert(variant: SailAlertVariant.warning, description: details.warningMessage),
          const SailSpacing(SailStyleValues.padding04),
        ],
        for (final o in details.outputs.where((o) => !decoded.changeOutputIndexes.contains(o.index)))
          _ReviewRow(label: 'Pays', value: output(o.valueSats.toInt(), displayAddress(o.address))),
        for (final o in details.outputs.where((o) => decoded.changeOutputIndexes.contains(o.index)))
          _ReviewRow(label: 'Change', value: output(o.valueSats.toInt(), displayAddress(o.address))),
        _ReviewRow(
          label: 'Fee',
          value: decoded.hasFee ? formatter.formatSats(details.feeSats.toInt()) : 'Unknown',
        ),
        _ReviewRow(label: 'Fee Rate', value: feeRateText(decoded)),
        _ReviewRow(label: 'Signed Inputs', value: '${decoded.signedInputs} of ${details.inputs.length}'),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  final String label;
  final String value;

  const _ReviewRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding04),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 160, child: SailText.secondary13(label)),
          Expanded(child: SailText.secondary13(value)),
        ],
      ),
    );
  }
}
