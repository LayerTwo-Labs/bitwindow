import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bitwindow/signing/psbt_text.dart';
import 'package:bitwindow/widgets/animated_ur_qr.dart';
import 'package:bitwindow/widgets/send_panel_parts.dart';
import 'package:bitwindow/widgets/ur_qr_scanner.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Exports an unsigned PSBT, and reads the signed PSBT back.
class AirgapSignModel extends BaseViewModel {
  final String unsignedPsbtBase64;
  final TextEditingController signed = TextEditingController();
  bool scanning = false;
  String? failure;

  AirgapSignModel(this.unsignedPsbtBase64);

  late final Uint8List unsignedBytes = base64.decode(unsignedPsbtBase64);

  @override
  void dispose() {
    signed.dispose();
    super.dispose();
  }

  void setScanning(bool value) {
    if (scanning != value) {
      scanning = value;
      notifyListeners();
    }
  }

  /// Saves the unsigned PSBT to a file. False when the user picks no file.
  Future<bool> saveUnsigned() async {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save Unsigned PSBT',
      fileName: 'unsigned_${DateTime.now().millisecondsSinceEpoch}.psbt',
      bytes: unsignedBytes,
    );
    return path != null;
  }

  Future<void> loadSignedFile() async {
    failure = null;
    notifyListeners();
    try {
      final result = await FilePicker.pickFile(
        dialogTitle: 'Select Signed PSBT',
        type: FileType.any,
      );
      if (result?.path == null) {
        return;
      }
      final file = File(result!.path!);
      final bytes = await file.readAsBytes();
      // A .psbt is raw binary (magic 0x70736274ff); text exports are base64.
      final isBinary =
          bytes.length >= 5 &&
          bytes[0] == 0x70 &&
          bytes[1] == 0x73 &&
          bytes[2] == 0x62 &&
          bytes[3] == 0x74 &&
          bytes[4] == 0xff;
      final text = isBinary ? base64.encode(bytes) : utf8.decode(bytes).trim();
      if (disposed) {
        return;
      }
      signed.text = text;
      scanning = false;
    } catch (e) {
      failure = 'Could not read file: $e';
    }
    notifyListeners();
  }

  void scanned(String psbtBase64) {
    signed.text = psbtBase64;
    scanning = false;
    failure = null;
    notifyListeners();
  }

  /// The signed PSBT, or null with [failure] when it is not one.
  String? confirm() {
    final text = signed.text.replaceAll(RegExp(r'\s'), '');
    failure = text.isEmpty
        ? 'Provide the signed PSBT first'
        : isBase64Psbt(text)
        ? null
        : 'Not a valid base64 PSBT';
    notifyListeners();
    return failure == null ? text : null;
  }
}

enum _Stage { export, import }

/// Airgap round-trip: export an unsigned PSBT, then ingest the signed PSBT and
/// hand it back via [onSigned].
class AirgapSignStep extends StatefulWidget {
  final String unsignedPsbtBase64;
  final void Function(String signedPsbtBase64) onSigned;
  final void Function() onCancel;

  /// Why the owner refused the last signed PSBT.
  final String? error;

  /// The owner works on the signed PSBT.
  final bool busy;

  const AirgapSignStep({
    super.key,
    required this.unsignedPsbtBase64,
    required this.onSigned,
    required this.onCancel,
    this.error,
    this.busy = false,
  });

  @override
  State<AirgapSignStep> createState() => _AirgapSignStepState();
}

class _AirgapSignStepState extends State<AirgapSignStep> {
  _Stage _stage = _Stage.export;

  Future<void> _copyUnsigned() async {
    await Clipboard.setData(ClipboardData(text: widget.unsignedPsbtBase64));
    if (mounted) {
      showSailToast(context, 'Unsigned PSBT copied', variant: SailToastVariant.success);
    }
  }

  Future<void> _saveUnsigned(AirgapSignModel model) async {
    if (await model.saveUnsigned() && mounted) {
      showSailToast(context, 'Saved unsigned PSBT', variant: SailToastVariant.success);
    }
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<AirgapSignModel>.reactive(
    viewModelBuilder: () => AirgapSignModel(widget.unsignedPsbtBase64),
    builder: (context, model, _) => _dialog(context, model),
  );

  Widget _dialog(BuildContext context, AirgapSignModel model) {
    final export = _stage == _Stage.export;
    return SignDialog(
      title: 'External Signer (Airgap)',
      subtitle: export ? 'Show this unsigned PSBT to your signer' : 'Import the signed PSBT',
      error: model.failure ?? (export ? null : widget.error),
      maxWidth: 560,
      onClose: () async => widget.onCancel(),
      onBack: export
          ? null
          : () async {
              model.setScanning(false);
              setState(() => _stage = _Stage.export);
            },
      busy: widget.busy,
      menuItems: () => export
          ? [
              sendMenuItem(context, 'Copy Base64', () => unawaited(_copyUnsigned())),
              sendMenuItem(context, 'Save .psbt', () => unawaited(_saveUnsigned(model))),
            ]
          : [
              if (urCameraScanSupported) sendMenuItem(context, 'Scan Signed QR', () => model.setScanning(true)),
              sendMenuItem(context, 'Load from File', () => unawaited(model.loadSignedFile())),
            ],
      button: export
          ? SailButton(
              label: 'Next: Import Signed',
              onPressed: () async => setState(() => _stage = _Stage.import),
            )
          : SailButton(
              label: 'Confirm Signed',
              loading: widget.busy,
              disabled: model.scanning,
              onPressed: () async {
                if (model.confirm() case final signed?) {
                  widget.onSigned(signed);
                }
              },
            ),
      child: export
          ? Center(child: AnimatedURQR(psbt: model.unsignedBytes))
          : SailColumn(
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (model.scanning)
                  Center(
                    child: URQrScanner(
                      onComplete: (psbt) {
                        model.scanned(psbt);
                        widget.onSigned(psbt);
                      },
                    ),
                  ),
                SailTextField(
                  controller: model.signed,
                  label: 'Or Paste Signed PSBT (Base64)',
                  hintText: 'cHNidP8B...',
                  minLines: 3,
                  maxLines: 6,
                  monospace: true,
                  onChanged: (_) => model.setScanning(false),
                ),
              ],
            ),
    );
  }
}
