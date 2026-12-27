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

const String importKeyHelp = 'Add one raw key to this wallet, such as the key of a genesis Votecoin holder.';
const String keyImportedText =
    'The wallet now signs for this address. Its coins and Votecoin show after the next block.';
const String keyBackupTitle = 'Your Seed Phrase Does Not Back Up This Key';
const String keyBackupText = 'Keep the key itself safe. A wallet restored from the seed alone loses this address.';

/// The import of one raw private key.
class ImportKeyModel extends ChangeNotifier {
  late final TextEditingController key = TextEditingController()..addListener(notifyListeners);
  bool importing = false;
  String? error;

  /// The address of the imported key.
  String? address;
  bool _disposed = false;

  bool get valid => _keyPattern.hasMatch(key.text.trim());
  String? get problem => privateKeyProblem(key.text);

  void clearError() {
    error = null;
    notifyListeners();
  }

  Future<void> import() async {
    importing = true;
    error = null;
    notifyListeners();
    final rpc = GetIt.I.get<TruthcoinRPC>();
    String? imported;
    String? failure;
    try {
      imported = await rpc.importPrivateKey(key.text);
      // The node finds the coins of the key on its next wallet update.
      try {
        await rpc.refreshWallet();
      } catch (e) {
        failure = 'Failed to refresh the wallet: ${extractConnectException(e)}';
      }
    } catch (e) {
      failure = 'The node refused the key: ${extractConnectException(e)}';
    }
    if (_disposed) return;
    if (imported != null) key.clear();
    address = imported;
    error = failure;
    importing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    key.dispose();
    super.dispose();
  }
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
  final ImportKeyModel _model = ImportKeyModel();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: _model, builder: (context, _) => _form(context));

  Widget _form(BuildContext context) {
    final address = _model.address;

    if (address != null) {
      return SailDialog(
        title: 'Key Imported',
        subtitle: keyImportedText,
        maxWidth: 480,
        error: _model.error,
        actions: [
          SailButton(plainLabel: true, label: 'Done', onPressed: () async => Navigator.of(context).pop(address)),
        ],
        child: SailStackedDetail(label: 'Address', value: address, copyValue: address),
      );
    }

    return SailDialog(
      title: 'Import Private Key',
      subtitle: importKeyHelp,
      maxWidth: 480,
      error: _model.error,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Cancel',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(context).pop(),
        ),
        SailButton(
          plainLabel: true,
          label: 'Import Key',
          loading: _model.importing,
          disabled: !_model.valid,
          onPressed: () async => _model.import(),
        ),
      ],
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailTextField(
            controller: _model.key,
            label: 'Private Key',
            hintText: '64 hex characters',
            monospace: true,
            obscureText: true,
            suffixWidget: PasteButton(
              onPaste: (text) => _model.key.text = text.trim(),
            ),
            onChanged: (_) => _model.clearError(),
          ),
          if (_model.problem case final problem?) SailInlineError(problem),
          const SailAlert(
            variant: SailAlertVariant.warning,
            title: keyBackupTitle,
            description: keyBackupText,
          ),
        ],
      ),
    );
  }
}
