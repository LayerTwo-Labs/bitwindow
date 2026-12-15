import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

final _keyPattern = RegExp(r'^[0-9a-fA-F]{64}$');

/// Why [text] is no private key, or null when it is one.
String? privateKeyProblem(String text) {
  final key = text.trim();
  if (key.isEmpty) return null;
  if (!RegExp(r'^[0-9a-fA-F]*$').hasMatch(key)) return 'A key holds only the characters 0-9 and a-f.';
  if (key.length != 64) return 'A key is 64 characters long. This one is ${key.length}.';
  return null;
}

/// Opens the import form. Answers the imported address, or null on cancel.
Future<String?> showImportKeyDialog(BuildContext context) {
  return showThemedDialog<String>(context: context, builder: (context) => const ImportKeyDialog());
}

/// Imports one raw private key into the wallet, and shows its address.
class ImportKeyDialog extends StatefulWidget {
  const ImportKeyDialog({super.key});

  @override
  State<ImportKeyDialog> createState() => _ImportKeyDialogState();
}

class _ImportKeyDialogState extends State<ImportKeyDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _importing = false;
  String? _error;
  String? _address;

  bool get _valid => _keyPattern.hasMatch(_controller.text.trim());

  Future<void> _import() async {
    setState(() {
      _importing = true;
      _error = null;
    });
    final rpc = GetIt.I.get<TruthcoinRPC>();
    try {
      final address = await rpc.importPrivateKey(_controller.text);
      // The node finds the coins of the key on its next wallet update.
      String? refreshError;
      try {
        await rpc.refreshWallet();
      } catch (e) {
        refreshError = 'Failed to refresh the wallet: ${extractConnectException(e)}';
      }
      if (!mounted) return;
      _controller.clear();
      setState(() {
        _address = address;
        _error = refreshError;
        _importing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'The node refused the key: ${extractConnectException(e)}';
        _importing = false;
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final address = _address;

    if (address != null) {
      return SailDialog(
        title: 'Key imported',
        subtitle: 'The wallet now signs for this address. Its coins and Votecoin show after the next block.',
        maxWidth: 480,
        error: _error,
        actions: [
          SailButton(plainLabel: true, label: 'Done', onPressed: () async => Navigator.of(context).pop(address)),
        ],
        child: SailStackedDetail(label: 'Address', value: address, copyValue: address),
      );
    }

    return SailDialog(
      title: 'Import private key',
      subtitle: 'Add one raw key to this wallet, such as the key of a genesis Votecoin holder.',
      maxWidth: 480,
      error: _error,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Cancel',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(context).pop(),
        ),
        SailButton(
          plainLabel: true,
          label: 'Import key',
          loading: _importing,
          disabled: !_valid,
          onPressed: _import,
        ),
      ],
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailTextField(
            controller: _controller,
            label: 'Private key',
            hintText: '64 hex characters',
            monospace: true,
            obscureText: true,
            suffixWidget: PasteButton(
              onPaste: (text) {
                _controller.text = text.trim();
                setState(() {});
              },
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          if (privateKeyProblem(_controller.text) case final problem?) SailInlineError(problem),
          const SailAlert(
            variant: SailAlertVariant.warning,
            title: 'Your seed phrase does not back up this key',
            description: 'Keep the key itself safe. A wallet restored from the seed alone loses this address.',
          ),
        ],
      ),
    );
  }
}
