import 'dart:async';

import 'package:bitwindow/widgets/airgap_sign_step.dart';
import 'package:bitwindow/widgets/animated_ur_qr.dart';
import 'package:bitwindow/widgets/ur_qr_scanner.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Shows [unsignedPsbtBase64] to an external signer and takes the signed PSBT back. Null when the user stops.
Future<String?> signOutsideInPanel(BuildContext context, String unsignedPsbtBase64) => askInPanel<String>(
  context,
  (context, done) => _SignOutside(unsignedPsbtBase64: unsignedPsbtBase64, done: done),
);

class _SignOutside extends StatefulWidget {
  final String unsignedPsbtBase64;
  final ModernAnswer<String> done;

  const _SignOutside({required this.unsignedPsbtBase64, required this.done});

  @override
  State<_SignOutside> createState() => _SignOutsideState();
}

class _SignOutsideState extends State<_SignOutside> {
  late final AirgapSignModel _sign = AirgapSignModel(widget.unsignedPsbtBase64);

  @override
  void dispose() {
    _sign.dispose();
    super.dispose();
  }

  void _import() => ModernPanelStack.of(context).pushPanel((context, close) {
    Future<void> leave([String? signed]) async {
      await close();
      await widget.done(signed);
    }

    return PsbtImportPanel(sign: _sign, close: leave, onSigned: leave);
  });

  @override
  Widget build(BuildContext context) => PsbtExportPanel(sign: _sign, close: widget.done, next: _import);
}

/// Shows the unsigned PSBT to the external signer.
class PsbtExportPanel extends StatelessWidget {
  final AirgapSignModel sign;
  final Future<void> Function() close;
  final VoidCallback next;

  const PsbtExportPanel({super.key, required this.sign, required this.close, required this.next});

  Future<void> _save(BuildContext context) => tryOrToast(context, 'Could not save the PSBT', () async {
    if (await sign.saveUnsigned() && context.mounted) {
      showSailToast(context, 'Saved unsigned PSBT', variant: SailToastVariant.success);
    }
  });

  @override
  Widget build(BuildContext context) => ModernPanel(
    key: const ValueKey('psbt_export_panel'),
    title: 'External Signer (Airgap)',
    close: close,
    footer: ModernButton('Next: Import Signed', onPressed: () async => next()),
    children: [
      const ModernNote('Show this unsigned PSBT to your signer'),
      const SizedBox(height: 8),
      Center(child: AnimatedURQR(psbt: sign.unsignedBytes)),
      const SizedBox(height: 16),
      ModernRow(
        icon: SailSVGAsset.copy,
        title: 'Copy Base64',
        onTap: () => copyValue(context, 'Unsigned PSBT', sign.unsignedPsbtBase64),
      ),
      ModernRow(icon: SailSVGAsset.download, title: 'Save .psbt', onTap: () => _save(context)),
    ],
  );
}

/// Takes the signed PSBT back.
class PsbtImportPanel extends StatelessWidget {
  final AirgapSignModel sign;
  final Future<void> Function() close;
  final Future<void> Function(String signed) onSigned;

  /// The owner works on the signed PSBT.
  final bool busy;

  /// Why the owner refused the last signed PSBT.
  final String? error;

  const PsbtImportPanel({
    super.key,
    required this.sign,
    required this.close,
    required this.onSigned,
    this.busy = false,
    this.error,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: sign, builder: (context, _) => _panel(context));

  Widget _panel(BuildContext context) => ModernPanel(
    key: const ValueKey('psbt_import_panel'),
    title: 'Import the Signed PSBT',
    close: close,
    busy: busy,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sign.failure ?? error case final failure?) ModernFormError(failure),
        ModernButton(
          'Confirm Signed',
          loading: busy,
          onPressed: sign.scanning || busy
              ? null
              : () async {
                  if (sign.confirm() case final signed?) {
                    await onSigned(signed);
                  }
                },
        ),
      ],
    ),
    children: [
      if (sign.scanning) ...[
        Center(
          child: URQrScanner(
            onComplete: (psbt) {
              sign.scanned(psbt);
              unawaited(onSigned(psbt));
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
      if (urCameraScanSupported)
        ModernRow(
          icon: SailSVGAsset.qrCode,
          title: 'Scan Signed QR',
          onTap: () async => sign.setScanning(true),
        ),
      ModernRow(icon: SailSVGAsset.folderOpen, title: 'Load from File', onTap: sign.loadSignedFile),
      const SizedBox(height: 8),
      ModernField(
        key: const ValueKey('psbt_signed_text'),
        controller: sign.signed,
        label: 'Or Paste Signed PSBT (Base64)',
        hint: 'cHNidP8B...',
        lines: 5,
        onChanged: (_) => sign.setScanning(false),
      ),
    ],
  );
}
