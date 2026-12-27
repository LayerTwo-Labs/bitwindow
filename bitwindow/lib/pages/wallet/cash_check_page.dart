import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/providers/check_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const _checkDebounce = Duration(milliseconds: 400);

/// Reads what a private key holds, then sweeps it to the active wallet.
class CashCheckModel extends BaseViewModel {
  final CheckProvider _checkProvider = GetIt.I.get<CheckProvider>();
  final WalletReaderProvider _walletReader = GetIt.I.get<WalletReaderProvider>();
  final TextEditingController wif = TextEditingController();
  bool cashing = false;

  /// The read of the key in [wif] waits or runs.
  bool checking = false;

  /// What the key holds and what its sweep costs. Null until the read.
  SweepQuote? quote;
  String? failure;
  String _text = '';
  Timer? _debounce;

  CashCheckModel() {
    wif.addListener(_onKeyChanged);
  }

  String get _key => wif.text.trim();

  bool get canCash => quote?.canSweep ?? false;

  @override
  void dispose() {
    _debounce?.cancel();
    wif.dispose();
    super.dispose();
  }

  void _onKeyChanged() {
    if (wif.text == _text) {
      return;
    }
    _text = wif.text;
    _debounce?.cancel();
    failure = null;
    quote = null;
    checking = _key.isNotEmpty;
    notifyListeners();
    if (checking) {
      _debounce = Timer(_checkDebounce, _check);
    }
  }

  Future<void> _check() async {
    final key = _key;
    SweepQuote? read;
    String? problem;
    try {
      read = await _checkProvider.quoteSweep(key);
    } catch (e) {
      problem = 'Failed to cash check: ${errorReason(e)}';
    }
    if (disposed || _key != key) {
      return;
    }
    checking = false;
    quote = read;
    failure = problem ?? read?.problem;
    notifyListeners();
  }

  /// Sweeps the key as [quote] shows it. Returns null after [failure] or a cancelled password.
  Future<SweepChequeResult?> cash(BuildContext context) async {
    final quote = this.quote;
    if (quote == null || !quote.canSweep) {
      return null;
    }

    cashing = true;
    failure = null;
    notifyListeners();
    try {
      return await _checkProvider.sweepCheck(quote);
    } catch (e) {
      if (!e.toString().toLowerCase().contains('wallet is locked')) {
        failure = 'Failed to cash check: ${errorReason(e)}';
        return null;
      }
      if (!await _walletReader.isWalletEncrypted()) {
        failure = 'Backend wallet not initialized. Please restart the app.';
        return null;
      }
      if (!context.mounted) {
        return null;
      }
      await showUnlockWalletDialog(context, message: 'Enter your wallet password to cash checks');
      return context.mounted && _walletReader.isWalletUnlocked ? await cash(context) : null;
    } finally {
      cashing = false;
      notifyListeners();
    }
  }
}

@RoutePage()
class CashCheckPage extends StatelessWidget {
  const CashCheckPage({super.key});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    return SailScaffold(
      backgroundColor: SailTheme.of(context).colors.background,
      appBar: SailAppBar.build(context, title: SailText.primary20('Cash Check')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 600),
              padding: EdgeInsets.all(phone ? SailStyleValues.padding16 : SailStyleValues.padding20),
              child: _PhonePanel(phone: phone, child: const _CashCheckForm()),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens Cash Check as a dialog, then "Your Check was Cashed" after the sweep.
Future<void> showCashCheckDialog(BuildContext context) async {
  final cashed = await showThemedDialog<(String, int)>(
    context: context,
    builder: (context) => SailDialog(
      title: 'Cash Check',
      withCloseButton: true,
      maxWidth: 480,
      child: _CashCheckForm(onCashed: (txid, amountSats) => Navigator.of(context).pop((txid, amountSats))),
    ),
  );
  if (cashed == null || !context.mounted) {
    return;
  }
  final (txid, amountSats) = cashed;
  await showThemedDialog<void>(
    context: context,
    builder: (context) => SailDialog(
      title: 'Your Check Was Cashed',
      maxWidth: 480,
      action: SailDialogAction(label: 'Done', onPressed: () async => Navigator.of(context).pop()),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailText.secondary13('Funds are on their way to your wallet'),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailDetailLine(wrap: true, label: 'Amount:', value: _formatSats(amountSats)),
              SailDetailLine(
                wrap: true,
                label: 'Transaction:',
                value: '${txid.substring(0, 10)}...${txid.substring(txid.length - 10)}',
                trailing: CopyButton(text: txid),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _CashCheckForm extends StatefulWidget {
  /// Gets the sweep txid and the amount. Null opens the success page in place of this page.
  final void Function(String txid, int amountSats)? onCashed;

  const _CashCheckForm({this.onCashed});

  @override
  State<_CashCheckForm> createState() => _CashCheckFormState();
}

class _CashCheckFormState extends State<_CashCheckForm> {
  final CashCheckModel _model = CashCheckModel();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: _model, builder: (context, _) => _form(context));

  Widget _form(BuildContext context) {
    final error = _model.failure;
    final phone = SailStyleValues.phoneLayout(context);
    final field = SailTextField(
      controller: _model.wif,
      hintText: 'Private key (WIF format)',
      textFieldType: TextFieldType.text,
      maxLines: 3,
    );
    if (widget.onCashed != null) {
      return SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailText.primary13('Enter the Private Key (WIF)', bold: true),
          SailText.secondary13(
            'Paste the private key from the check you received. The funds will be swept to your wallet.',
          ),
          field,
          if (_model.quote case final quote? when quote.preview.hasFunds)
            _SweepPreviewRows(preview: quote.preview, phone: false),
          if (error != null) SailInlineError(error),
          SailButton(
            label: 'Cash Check',
            loading: _model.cashing || _model.checking,
            disabled: !_model.canCash,
            onPressed: () async => _cashCheck(),
          ),
        ],
      );
    }
    return SailColumn(
      spacing: phone ? SailStyleValues.padding16 : SailStyleValues.padding32,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        phone
            ? SailText.primary15('Enter the Private Key (WIF)', bold: true)
            : SailText.primary24('Enter the Private Key (WIF)'),
        SailText.secondary13(
          'Paste the private key from the check you received. The funds will be swept to your wallet.',
          textAlign: phone ? TextAlign.start : TextAlign.center,
        ),
        field,
        if (_model.quote case final quote? when quote.preview.hasFunds)
          _SweepPreviewRows(preview: quote.preview, phone: phone),
        SailRow(
          spacing: SailStyleValues.padding08,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            SailButton(
              label: 'Cancel',
              variant: ButtonVariant.ghost,
              onPressed: () async => context.router.maybePop(),
            ),
            SailButton(
              label: 'Cash Check',
              loading: _model.cashing || _model.checking,
              disabled: !_model.canCash,
              onPressed: () async => _cashCheck(),
            ),
          ],
        ),
        if (error != null) SailInlineError(error),
      ],
    );
  }

  Future<void> _cashCheck() async {
    final result = await _model.cash(context);
    if (result == null || !mounted) {
      return;
    }
    final onCashed = widget.onCashed;
    if (onCashed != null) {
      onCashed(result.txid, result.receiveSats);
      return;
    }
    await context.router.replace(CashCheckSuccessRoute(txid: result.txid, amountSats: result.receiveSats));
  }
}

String _formatSats(int sats) => '${(sats / 100000000).toStringAsFixed(8)} ${activeTicker.symbol}';

/// What the key holds, the fee of the sweep, and what the wallet receives.
class _SweepPreviewRows extends StatelessWidget {
  final SweepPreview preview;
  final bool phone;

  const _SweepPreviewRows({required this.preview, required this.phone});

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('Check Amount', _formatSats(preview.amountSats)),
      ('Network Fee', _formatSats(preview.feeSats)),
      ('You Receive', _formatSats(preview.receiveSats)),
    ];
    if (phone) {
      final divider = Container(height: 1, color: SailTheme.of(context).colors.divider);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, value) in rows) ...[divider, SailValueRow(label: label, value: value)],
          divider,
        ],
      );
    }
    return SailCard(
      padding: true,
      secondary: true,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, value) in rows)
            SailRow(
              spacing: SailStyleValues.padding08,
              children: [
                SailText.primary13('$label:', bold: true),
                SailText.primary13(value),
              ],
            ),
        ],
      ),
    );
  }
}

/// The phone form puts the page content in one panel.
class _PhonePanel extends StatelessWidget {
  final bool phone;
  final Widget child;

  const _PhonePanel({required this.phone, required this.child});

  @override
  Widget build(BuildContext context) => phone ? SailCard(child: child) : child;
}
