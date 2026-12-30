import 'dart:io';

import 'package:bitwindow/pages/welcome/wallet_creation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the import descriptor dialog. It closes with true when the wallet exists.
Future<bool> showImportDescriptorDialog(BuildContext context) async {
  final imported = await showModernStep<bool>(
    context: context,
    builder: (context) => const ImportDescriptorDialog(),
  );
  return imported ?? false;
}

class ImportDescriptorDialog extends StatefulWidget {
  const ImportDescriptorDialog({super.key});

  @override
  State<ImportDescriptorDialog> createState() => _ImportDescriptorDialogState();
}

class _ImportDescriptorDialogState extends State<ImportDescriptorDialog> {
  final TextEditingController _descriptor = TextEditingController();
  bool _importing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _descriptor.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _descriptor.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() create) async {
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      await create();
    } catch (e) {
      if (mounted) {
        setState(() {
          _importing = false;
          _error = extractConnectException(e);
        });
      }
      return;
    }
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _import() => _run(() => importDescriptorWallet(_descriptor.text));

  Future<void> _importFile() async {
    final result = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['txt', 'json', 'conf'],
      dialogTitle: 'Import Multisig Config',
    );
    if (result == null) {
      return;
    }
    final path = result.path;
    if (path == null) {
      setState(() => _error = 'Could not read the selected file');
      return;
    }
    await _run(() async => importMultisigConfigWallet(await File(path).readAsString()));
  }

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return ModernStep(
        title: 'Import Descriptor',
        text: 'A descriptor with private keys can spend. One with public keys only watches.',
        onBack: ModernStep.closer(context),
        locked: _importing,
        error: _error,
        buttons: [
          ModernButton('Import', loading: _importing, onPressed: _descriptor.text.trim().isEmpty ? null : _import),
        ],
        children: [
          ModernField(
            controller: _descriptor,
            label: 'Descriptor',
            hint: "wpkh([d34db33f/84'/0'/0']xpub6CUGRUo.../0/*)",
            lines: 4,
          ),
          const SizedBox(height: 8),
          ModernRow(
            icon: SailSVGAsset.fileText,
            title: 'Import File',
            subtitle: 'A .txt, .json or .conf file',
            onTap: _importFile,
          ),
        ],
      );
    }
    return SailModal(
      constraints: const BoxConstraints(maxWidth: 560),
      child: SailCard(
        title: 'Import Descriptor',
        withCloseButton: !_importing,
        subtitle:
            'Paste an output descriptor. A descriptor with private keys can spend. One with public keys only watches.',
        error: _error,
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailTextField(
              controller: _descriptor,
              label: 'Descriptor',
              hintText: "wpkh([d34db33f/84'/0'/0']xpub6CUGRUo.../0/*)",
              monospace: true,
              minLines: 3,
              maxLines: 6,
              suffixWidget: SailButton(
                label: 'Import File',
                variant: ButtonVariant.ghost,
                small: true,
                disabled: _importing,
                onPressed: _importFile,
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: SailButton(
                label: 'Import',
                loading: _importing,
                disabled: _descriptor.text.trim().isEmpty,
                onPressed: _import,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
