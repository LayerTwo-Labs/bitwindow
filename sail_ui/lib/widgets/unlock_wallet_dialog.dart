import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Asks for the wallet password and unlocks the wallet. Returns true when the wallet unlocked.
Future<bool> showUnlockWalletDialog(
  BuildContext context, {
  String title = 'Unlock Wallet',
  required String message,
  String wrongPasswordText = 'Incorrect password',
}) async {
  final unlocked = await showModernStep<bool>(
    context: context,
    builder: (context) => UnlockWalletDialog(
      title: title,
      message: message,
      wrongPasswordText: wrongPasswordText,
    ),
  );
  return unlocked ?? false;
}

class UnlockWalletDialog extends StatefulWidget {
  final String title;
  final String message;
  final String wrongPasswordText;

  const UnlockWalletDialog({
    super.key,
    required this.title,
    required this.message,
    required this.wrongPasswordText,
  });

  @override
  State<UnlockWalletDialog> createState() => _UnlockWalletDialogState();
}

class _UnlockWalletDialogState extends State<UnlockWalletDialog> {
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _unlocking = false;

  /// Modern shows the error under the field.
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_unlocking) {
      return;
    }
    setState(() {
      _unlocking = true;
      _error = null;
    });
    try {
      final unlocked = await GetIt.I.get<WalletReaderProvider>().unlockWallet(_passwordController.text);
      if (!mounted) {
        return;
      }
      if (unlocked) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _unlocking = false);
      _passwordFocus.requestFocus();
      _showError(widget.wrongPasswordText);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _unlocking = false);
      _passwordFocus.requestFocus();
      _showError('Error unlocking wallet: ${extractConnectException(e)}', variant: SailToastVariant.destructive);
    }
  }

  void _showError(String error, {SailToastVariant variant = SailToastVariant.defaultVariant}) {
    if (context.sailTheme.isClassic) {
      showSailToast(context, error, variant: variant);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return ModernStep(
        title: widget.title,
        text: widget.message,
        onBack: ModernStep.closer(context),
        buttons: [ModernButton('Unlock', loading: _unlocking, onPressed: _unlock)],
        children: [
          ModernPasswordField(
            controller: _passwordController,
            focusNode: _passwordFocus,
            autofocus: true,
            readOnly: _unlocking,
            error: _error,
            onSubmitted: (_) => _unlock(),
          ),
        ],
      );
    }
    return SailDialog(
      title: widget.title,
      withCloseButton: true,
      action: SailDialogAction(
        label: 'Unlock',
        loadingLabel: _unlocking ? 'Unlock' : null,
        onPressed: _unlock,
      ),
      child: SizedBox(
        width: 400,
        child: SailColumn(
          spacing: SailStyleValues.padding12,
          mainAxisSize: MainAxisSize.min,
          children: [
            SailText.secondary13(widget.message),
            SailTextField(
              controller: _passwordController,
              focusNode: _passwordFocus,
              hintText: 'Password',
              obscureText: true,
              readOnly: _unlocking,
              autofocus: true,
              maxLines: 1,
              onSubmitted: (_) => _unlock(),
            ),
          ],
        ),
      ),
    );
  }
}
