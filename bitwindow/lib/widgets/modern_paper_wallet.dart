import 'package:bitwindow/dialogs/paper_wallet_dialog.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/widgets/modern_private_key.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the paper wallet: a panel in Modern, a page on a phone, a dialog in Classic.
Future<void> showPaperWallet(BuildContext context) async {
  if (!context.sailTheme.isClassic) {
    await ModernColumns.show(
      context,
      id: 'paper_wallet',
      phonePage: true,
      (context, close) => PaperWalletPanel(close: close),
    );
    return;
  }
  if (SailStyleValues.phoneLayout(context)) {
    await Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const SailPhonePage(title: 'Paper Wallet', child: PaperWalletDialog()),
      ),
    );
    return;
  }
  await showThemedDialog(context: context, builder: (context) => const PaperWalletDialog());
}

/// New keys for a paper wallet: the address, the private key and the PDF to print.
class PaperWalletPanel extends StatefulWidget {
  final Future<void> Function() close;

  const PaperWalletPanel({super.key, required this.close});

  @override
  State<PaperWalletPanel> createState() => _PaperWalletPanelState();
}

class _PaperWalletPanelState extends State<PaperWalletPanel> {
  final PaperWalletModel _model = PaperWalletModel();
  String? _generateFailure;
  String? _saveFailure;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _generate();
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    _generateFailure = null;
    _saveFailure = null;
    final failure = await _model.generate();
    if (mounted) {
      setState(() => _generateFailure = failure);
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveFailure = null;
    });
    final failure = await _model.savePdf();
    if (mounted) {
      setState(() {
        _saving = false;
        _saveFailure = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) => ListenableBuilder(listenable: _model, builder: (context, _) => _home(context)),
  );

  Widget _home(BuildContext context) {
    final keypair = _model.keypair;
    final address = keypair?.publicAddress;
    final wif = keypair?.privateKeyWif;
    return ModernPanel(
      key: const ValueKey('paper_wallet_panel'),
      title: 'Paper Wallet',
      close: widget.close,
      locked: _saving,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_saveFailure case final failure?) ModernFormError(failure),
          ModernButton('Save PDF', loading: _saving, onPressed: keypair == null ? null : _save),
        ],
      ),
      children: [
        ModernQr(data: address, address: null, error: _generateFailure),
        ModernValueRow(
          'Address',
          address != null
              ? middleEllipsis(address, keep: 10)
              : _model.generating
              ? 'Generating secure keypair...'
              : '-',
          onTap: address == null ? null : () => copyValue(context, 'Address', address),
        ),
        ModernValueRow(
          'Private Key',
          wif == null ? '-' : hiddenKey,
          onTap: wif == null ? null : () => copyValue(context, 'Private key', wif, secret: true),
        ),
        const ModernGroupTitle('Other Actions'),
        ModernRow(
          key: const ValueKey('paper_wallet_show'),
          icon: SailSVGAsset.eye,
          title: 'Show Private Key',
          onTap: wif == null
              ? null
              : () async => ModernPanelStack.of(context).push(
                  (context) => PrivateKeyPanel(wif: wif, note: paperWalletKeyWarning, close: widget.close),
                ),
        ),
        ModernRow(
          key: const ValueKey('paper_wallet_new'),
          icon: SailSVGAsset.refreshCw,
          title: 'Generate New',
          onTap: _model.generating ? null : _generate,
        ),
        const ModernNote(paperWalletWarning),
      ],
    );
  }
}
