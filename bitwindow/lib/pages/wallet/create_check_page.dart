import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/providers/check_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

// The smallest amount the wallet sends to one address.
const _minSats = 546;
const _maxSats = 21000000 * 100000000;

/// Creates a check of the active wallet, and asks for the password of a locked wallet.
class CreateCheckModel extends BaseViewModel {
  final CheckProvider _checkProvider = GetIt.I.get<CheckProvider>();
  final WalletReaderProvider _walletReader = GetIt.I.get<WalletReaderProvider>();
  bool creating = false;
  String? failure;

  void clearFailure() => _fail(null);

  void _fail(String? text) {
    if (failure != text) {
      failure = text;
      notifyListeners();
    }
  }

  /// Returns the id of a new check for [amountText] in [unit], or null after [failure] or a cancelled password.
  Future<int?> create(BuildContext context, String amountText, BitcoinUnit unit) async {
    final text = amountText.trim();
    if (text.isEmpty) {
      _fail('Please enter an amount');
      return null;
    }
    final sats = parseAmount(text, unit);
    if (sats == null || sats < _minSats || sats > _maxSats) {
      _fail('Please enter a valid amount');
      return null;
    }

    creating = true;
    failure = null;
    notifyListeners();
    try {
      return (await _checkProvider.createCheck(sats)).id.toInt();
    } catch (e) {
      if (!e.toString().toLowerCase().contains('wallet is locked')) {
        _fail(errorText(e));
        return null;
      }
      if (!await _walletReader.isWalletEncrypted()) {
        _fail('Backend wallet not initialized. Please restart the app.');
        return null;
      }
      if (!context.mounted) {
        return null;
      }
      await showUnlockWalletDialog(context, message: 'Enter your wallet password to create checks');
      return context.mounted && _walletReader.isWalletUnlocked ? await create(context, amountText, unit) : null;
    } finally {
      creating = false;
      notifyListeners();
    }
  }
}

@RoutePage()
class CreateCheckPage extends StatelessWidget {
  const CreateCheckPage({super.key});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    return SailScaffold(
      backgroundColor: SailTheme.of(context).colors.background,
      appBar: SailAppBar.build(context, title: SailText.primary20('Create Check')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 600),
              padding: EdgeInsets.all(phone ? SailStyleValues.padding16 : SailStyleValues.padding20),
              child: _PhonePanel(phone: phone, child: const _CreateCheckForm()),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens Create Check as a dialog. Returns the id of the new check, or null.
Future<int?> showCreateCheckDialog(BuildContext context) => showThemedDialog<int>(
  context: context,
  builder: (context) => SailDialog(
    title: 'Create Check',
    withCloseButton: true,
    maxWidth: 480,
    child: _CreateCheckForm(onCreated: (id) => Navigator.of(context).pop(id)),
  ),
);

class _CreateCheckForm extends StatefulWidget {
  /// Gets the id of the new check. Null opens the check page in place of the create page.
  final void Function(int checkId)? onCreated;

  const _CreateCheckForm({this.onCreated});

  @override
  State<_CreateCheckForm> createState() => _CreateCheckFormState();
}

class _CreateCheckFormState extends State<_CreateCheckForm> {
  final CreateCheckModel _model = CreateCheckModel();
  final TextEditingController _amountController = TextEditingController();

  @override
  void dispose() {
    _model.dispose();
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: _model, builder: (context, _) => _form(context));

  Widget _form(BuildContext context) {
    final error = _model.failure;
    final phone = SailStyleValues.phoneLayout(context);
    final field = SailTextField(
      controller: _amountController,
      hintText: '0.00000000',
      suffix: activeTicker.symbol,
      textFieldType: TextFieldType.bitcoin,
      onChanged: (_) => _model.clearFailure(),
    );
    if (widget.onCreated != null) {
      return SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailText.secondary13('How Much Should the Check Be For?'),
          field,
          if (error != null) SailInlineError(error),
          SailButton(label: 'Create', loading: _model.creating, onPressed: () async => _createCheck()),
        ],
      );
    }
    return SailColumn(
      spacing: phone ? SailStyleValues.padding16 : SailStyleValues.padding32,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        phone
            ? SailText.primary15('How Much Should the Check Be For?', bold: true)
            : SailText.primary24('How Much Should the Check Be For?'),
        field,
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
              label: 'Create',
              loading: _model.creating,
              onPressed: () async => _createCheck(),
            ),
          ],
        ),
        if (error != null) SailInlineError(error),
      ],
    );
  }

  Future<void> _createCheck() async {
    final id = await _model.create(context, _amountController.text, BitcoinUnit.btc);
    if (id == null || !mounted) {
      return;
    }
    final onCreated = widget.onCreated;
    if (onCreated != null) {
      onCreated(id);
      return;
    }
    await context.router.replace(CheckDetailRoute(checkId: id));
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
