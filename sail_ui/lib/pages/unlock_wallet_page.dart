import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class UnlockWalletPage extends StatefulWidget {
  const UnlockWalletPage({super.key});

  @override
  State<UnlockWalletPage> createState() => _UnlockWalletPageState();
}

class _UnlockWalletPageState extends State<UnlockWalletPage> {
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();
  final Logger _logger = GetIt.I.get<Logger>();
  final WalletReaderProvider _walletReader = GetIt.I.get<WalletReaderProvider>();
  String? _errorMessage;
  bool _isUnlocking = false;
  String? _pendingPassword;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(_onPasswordChanged);
    _walletReader.addListener(_closeWhenUnlocked);
    WidgetsBinding.instance.addPostFrameCallback((_) => _closeWhenUnlocked());
  }

  @override
  void dispose() {
    _walletReader.removeListener(_closeWhenUnlocked);
    _passwordController.removeListener(_onPasswordChanged);
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Closes the page one time when the wallet unlocks, also when another frontend unlocks it.
  void _closeWhenUnlocked() {
    if (_closed || !mounted || _walletReader.needsPassword || !_walletReader.isWalletUnlocked) {
      return;
    }
    _closed = true;
    context.router.pop();
  }

  /// Automatically attempt decryption on each keystroke
  void _onPasswordChanged() {
    final password = _passwordController.text;
    if (password.isEmpty || _isUnlocking) {
      return;
    }

    // Store the password we're attempting to decrypt with
    _pendingPassword = password;

    // Try decryption in background without blocking UI
    _tryAutoDecrypt(password);
  }

  /// Attempt automatic decryption in background
  Future<void> _tryAutoDecrypt(String password) async {
    try {
      final success = await _walletReader.unlockWallet(password);

      if (!mounted || _pendingPassword != password) {
        return;
      }

      if (!success) {
        _logger.d(
          '_tryAutoDecrypt: Wrong password (length ${password.length})',
        );
      }
    } catch (e, stack) {
      // Silently fail - user can still manually submit
      _logger.e('Auto-decrypt error: $e\n$stack');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SailTheme.of(context).colors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: SailTheme.of(context).colors.background,
        foregroundColor: SailTheme.of(context).colors.text,
      ),
      body: SafeArea(
        child: _UnlockScreen(
          passwordController: _passwordController,
          passwordFocus: _passwordFocus,
          isUnlocking: _isUnlocking,
          errorMessage: _errorMessage,
          onUnlock: _handleUnlock,
        ),
      ),
    );
  }

  Future<void> _handleUnlock() async {
    if (_passwordController.text.isEmpty) {
      setState(() {
        _errorMessage = 'Please enter your password';
      });
      return;
    }

    setState(() {
      _isUnlocking = true;
      _errorMessage = null;
    });

    try {
      final success = await _walletReader.unlockWallet(_passwordController.text);

      if (!mounted || success) {
        return;
      }

      setState(() {
        _errorMessage = 'Incorrect password. Please try again.';
        _isUnlocking = false;
        _passwordController.clear();
      });
      _passwordFocus.requestFocus();
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Error unlocking wallet: ${extractConnectException(e)}';
        _isUnlocking = false;
      });
      _passwordFocus.requestFocus();
    }
  }
}

class _UnlockScreen extends StatelessWidget {
  final TextEditingController passwordController;
  final FocusNode passwordFocus;
  final bool isUnlocking;
  final String? errorMessage;
  final VoidCallback onUnlock;

  const _UnlockScreen({
    required this.passwordController,
    required this.passwordFocus,
    required this.isUnlocking,
    required this.errorMessage,
    required this.onUnlock,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32.0),
        child: SizedBox(
          width: 800,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: [
              const BootTitle(
                title: 'Decrypt Your Wallet',
                subtitle: 'Your wallet is encrypted. Please enter your password to unlock it.',
              ),
              const Spacer(),
              // Password input
              SizedBox(
                width: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SailTextField(
                      controller: passwordController,
                      focusNode: passwordFocus,
                      hintText: 'Enter your password',
                      obscureText: true,
                      textFieldType: TextFieldType.text,
                      size: TextFieldSize.regular,
                      readOnly: isUnlocking,
                      onSubmitted: (_) => onUnlock(),
                      autofocus: true,
                      maxLines: 1,
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 8),
                      SailText.secondary12(
                        errorMessage!,
                        color: theme.colors.error,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 32),
              const Spacer(),
              const Spacer(),
              // Unlock button
              if (theme.isBitwindowV2)
                SizedBox(
                  width: 400,
                  child: SailButton(
                    label: 'Decrypt Wallet',
                    variant: ButtonVariant.primary,
                    loading: isUnlocking,
                    onPressed: () async => onUnlock(),
                  ),
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SailButton(
                      label: 'Decrypt Wallet',
                      variant: ButtonVariant.primary,
                      loading: isUnlocking,
                      onPressed: () async => onUnlock(),
                    ),
                  ],
                ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

class BootTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const BootTitle({super.key, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    if (SailTheme.of(context).isBitwindowV2) {
      return Column(
        children: [
          const SizedBox(height: 40),
          SailText.primary24(title, bold: true, textAlign: TextAlign.center),
          const SizedBox(height: SailStyleValues.padding08),
          SailText.secondary13(subtitle, textAlign: TextAlign.center),
          const SizedBox(height: 40),
        ],
      );
    }
    return Column(
      children: [
        const SizedBox(height: 30),
        if (SailStyleValues.phoneLayout(context))
          SailText.primary24(title, bold: true, textAlign: TextAlign.center)
        else
          SailText.primary40(title, bold: true, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        SailText.primary15(subtitle, textAlign: TextAlign.center),
        const SizedBox(height: 30),
      ],
    );
  }
}
