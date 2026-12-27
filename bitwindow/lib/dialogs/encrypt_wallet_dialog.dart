import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const encryptWalletHint = 'You will need to enter this password every time you start BitWindow.';
const encryptWalletWarning =
    'WARNING: If you lose your password, you will need to restore your wallet '
    'using your seed phrase. Make sure to keep your seed phrase safe!';

/// Dialog for encrypting an unencrypted wallet
class EncryptWalletDialog extends StatefulWidget {
  /// Closes the panel of the modern look. Null in a dialog.
  final Future<void> Function()? close;

  /// Runs with the context of the panel after the change, before the panel closes.
  final void Function(BuildContext context)? onDone;

  const EncryptWalletDialog({super.key, this.close, this.onDone});

  @override
  State<EncryptWalletDialog> createState() => _EncryptWalletDialogState();

  /// Show the encrypt wallet dialog
  static Future<bool?> show(BuildContext context) {
    return showThemedDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const EncryptWalletDialog(),
    );
  }
}

class _EncryptWalletDialogState extends State<EncryptWalletDialog> {
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _isEncrypting = false;
  String? _errorMessage;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _encrypt() async {
    if (_isEncrypting) {
      return;
    }
    // Validate passwords
    if (_passwordController.text.isEmpty) {
      setState(() => _errorMessage = 'Please enter a password');
      return;
    }

    if (_passwordController.text != _confirmPasswordController.text) {
      setState(() => _errorMessage = 'Passwords do not match');
      return;
    }

    setState(() {
      _isEncrypting = true;
      _errorMessage = null;
    });

    try {
      final walletReader = GetIt.I.get<WalletReaderProvider>();
      await walletReader.encryptWallet(_passwordController.text);

      if (!mounted) {
        return;
      }

      if (widget.close case final close?) {
        widget.onDone?.call(context);
        await close();
        return;
      }
      // Encryption successful, close dialog
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Error encrypting wallet: ${extractConnectException(e)}';
        _isEncrypting = false;
      });
      // The panel takes no focus until it builds again.
      WidgetsBinding.instance.addPostFrameCallback((_) => _passwordFocus.requestFocus());
    }
  }

  Widget _panel(Future<void> Function() close) => ModernPanel(
    busy: _isEncrypting,
    title: 'Encrypt Wallet',
    close: close,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (_errorMessage case final error?) ModernCardError(error),
        ModernButton('Encrypt Wallet', loading: _isEncrypting, onPressed: _encrypt),
      ],
    ),
    children: [
      ModernFields(
        children: [
          const ModernText(encryptWalletHint, maxLines: 4),
          ModernText(
            encryptWalletWarning,
            size: 14,
            maxLines: 8,
            color: SailTheme.of(context).colors.textSecondary,
          ),
          ModernPasswordField(
            label: 'Password',
            hint: 'Enter a password',
            controller: _passwordController,
            focusNode: _passwordFocus,
            autofocus: true,
            readOnly: _isEncrypting,
          ),
          ModernPasswordField(
            label: 'Confirm Password',
            hint: 'Confirm password',
            controller: _confirmPasswordController,
            readOnly: _isEncrypting,
            onSubmitted: (_) => _encrypt(),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (widget.close case final close?) {
      return _panel(close);
    }

    return SailDialog(
      title: 'Encrypt Wallet',
      subtitle: 'Protect your wallet with a password',
      error: _errorMessage,
      withCloseButton: !_isEncrypting,
      action: SailDialogAction(
        label: 'Encrypt Wallet',
        loadingLabel: _isEncrypting ? 'Encrypt Wallet' : null,
        onPressed: () async => _encrypt(),
      ),
      child: SailColumn(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Info section
          Container(
            padding: const EdgeInsets.all(SailStyleValues.padding12),
            decoration: BoxDecoration(
              color: theme.colors.backgroundSecondary,
              borderRadius: context.sailTheme.chrome.radiusSmall,
              border: Border.all(color: theme.colors.border),
            ),
            child: SailColumn(
              spacing: SailStyleValues.padding08,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary13(
                  encryptWalletHint,
                ),
                SailText.secondary12(
                  encryptWalletWarning,
                ),
              ],
            ),
          ),

          // Password fields
          SailTextField(
            controller: _passwordController,
            label: 'Password',
            hintText: 'Enter a password',
            obscureText: _obscurePassword,
            focusNode: _passwordFocus,
            readOnly: _isEncrypting,
            autofocus: true,
            maxLines: 1,
            suffixWidget: GestureDetector(
              onTap: () => setState(() => _obscurePassword = !_obscurePassword),
              child: SailSVG.fromAsset(
                _obscurePassword ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
                width: 22,
                height: 22,
                color: theme.colors.text,
              ),
            ),
          ),

          SailTextField(
            controller: _confirmPasswordController,
            label: 'Confirm Password',
            hintText: 'Confirm password',
            obscureText: _obscureConfirmPassword,
            readOnly: _isEncrypting,
            maxLines: 1,
            onSubmitted: (_) => _encrypt(),
            suffixWidget: GestureDetector(
              onTap: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
              child: SailSVG.fromAsset(
                _obscureConfirmPassword ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
                width: 22,
                height: 22,
                color: theme.colors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
