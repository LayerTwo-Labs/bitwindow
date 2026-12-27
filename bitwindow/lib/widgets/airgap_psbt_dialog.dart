import 'package:bitwindow/signing/sign_and_broadcast.dart';
import 'package:bitwindow/widgets/airgap_sign_step.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Combines, finalizes and broadcasts a signed PSBT.
class AirgapBroadcastModel extends BaseViewModel {
  /// The wallet whose chain broadcasts the transaction.
  final String walletId;
  final String unsignedPsbtBase64;

  bool broadcasting = false;
  String? failure;

  AirgapBroadcastModel({required this.walletId, required this.unsignedPsbtBase64});

  /// Gives the id of the transaction, or null with [failure] when it fails.
  Future<String?> broadcast(String signedPsbtBase64) async {
    if (broadcasting) {
      return null;
    }
    broadcasting = true;
    failure = null;
    notifyListeners();
    try {
      return await broadcastSignedPsbt(
        walletId: walletId,
        unsignedPsbtBase64: unsignedPsbtBase64,
        signedPsbtBase64: signedPsbtBase64,
      );
    } on SignedPsbtException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail('Failed to broadcast: ${extractConnectException(e)}');
    }
    return null;
  }

  void _fail(String message) {
    broadcasting = false;
    failure = message;
    notifyListeners();
  }
}

/// Single-sig external-signer (airgap) flow: produce the signed PSBT via
/// [AirgapSignStep], then combine, finalize and broadcast it.
class AirgapPsbtDialog extends StatelessWidget {
  /// The wallet whose chain broadcasts the transaction.
  final String walletId;
  final String unsignedPsbtBase64;

  /// Called with the broadcast txid on success.
  final void Function(String txid)? onBroadcast;

  const AirgapPsbtDialog({
    super.key,
    required this.walletId,
    required this.unsignedPsbtBase64,
    this.onBroadcast,
  });

  Future<void> _finalizeAndBroadcast(BuildContext context, AirgapBroadcastModel model, String signed) async {
    final txid = await model.broadcast(signed);
    if (txid == null) {
      return;
    }
    onBroadcast?.call(txid);
    if (context.mounted) {
      showSailToast(context, 'Transaction broadcast', variant: SailToastVariant.success);
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<AirgapBroadcastModel>.reactive(
    viewModelBuilder: () => AirgapBroadcastModel(walletId: walletId, unsignedPsbtBase64: unsignedPsbtBase64),
    builder: (context, model, _) => AirgapSignStep(
      unsignedPsbtBase64: unsignedPsbtBase64,
      onSigned: (signed) => _finalizeAndBroadcast(context, model, signed),
      onCancel: () => Navigator.of(context).pop(false),
      error: model.failure,
      busy: model.broadcasting,
    ),
  );
}
