import 'package:sail_ui/sail_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';

/// Dialog for changing the wallet password
class ChangePasswordDialog extends StatefulWidget {
  const ChangePasswordDialog({super.key});

  @override
  State<ChangePasswordDialog> createState() => _ChangePasswordDialogState();

  /// Show the change password dialog
  static Future<bool?> show(BuildContext context) {
    return showThemedDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const ChangePasswordDialog(),
    );
  }
}

class _ChangePasswordDialogState extends State<ChangePasswordDialog> {
  final _oldPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _oldPasswordFocus = FocusNode();
  bool _isChanging = false;
  String? _errorMessage;
  bool _obscureOldPassword = true;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _oldPasswordFocus.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    if (_isChanging) {
      return;
    }
    // Validate inputs
    if (_oldPasswordController.text.isEmpty) {
      setState(() => _errorMessage = 'Please enter your current password');
      return;
    }

    if (_newPasswordController.text.isEmpty) {
      setState(() => _errorMessage = 'Please enter a new password');
      return;
    }

    if (_newPasswordController.text != _confirmPasswordController.text) {
      setState(() => _errorMessage = 'New passwords do not match');
      return;
    }

    if (_oldPasswordController.text == _newPasswordController.text) {
      setState(() => _errorMessage = 'New password must be different from old password');
      return;
    }

    setState(() {
      _isChanging = true;
      _errorMessage = null;
    });

    try {
      final walletReader = GetIt.I.get<WalletReaderProvider>();
      await walletReader.changePassword(
        _oldPasswordController.text,
        _newPasswordController.text,
      );

      if (!mounted) {
        return;
      }

      // Password change successful, close dialog
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = isWrongPassword(e)
            ? 'Incorrect current password'
            : 'Error changing password: ${extractConnectException(e)}';
        _isChanging = false;
      });
      _oldPasswordFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return SailDialog(
      title: 'Change Encryption Password',
      subtitle: 'Enter your current password and choose a new password for your wallet.',
      error: _errorMessage,
      withCloseButton: !_isChanging,
      action: SailDialogAction(
        label: 'Change Password',
        loadingLabel: _isChanging ? 'Change Password' : null,
        onPressed: () async => _changePassword(),
      ),
      child: SailColumn(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailTextField(
            controller: _oldPasswordController,
            label: 'Current Encryption Password',
            hintText: 'Enter your current encryption password',
            obscureText: _obscureOldPassword,
            focusNode: _oldPasswordFocus,
            readOnly: _isChanging,
            autofocus: true,
            maxLines: 1,
            suffixWidget: GestureDetector(
              onTap: () => setState(() => _obscureOldPassword = !_obscureOldPassword),
              child: SailSVG.fromAsset(
                _obscureOldPassword ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
                width: 22,
                height: 22,
                color: theme.colors.text,
              ),
            ),
          ),
          SailTextField(
            controller: _newPasswordController,
            label: 'New Encryption Password',
            hintText: 'Choose a new encryption password',
            obscureText: _obscureNewPassword,
            readOnly: _isChanging,
            maxLines: 1,
            suffixWidget: GestureDetector(
              onTap: () => setState(() => _obscureNewPassword = !_obscureNewPassword),
              child: SailSVG.fromAsset(
                _obscureNewPassword ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
                width: 22,
                height: 22,
                color: theme.colors.text,
              ),
            ),
          ),
          SailTextField(
            controller: _confirmPasswordController,
            label: 'Confirm New Encryption Password',
            hintText: 'Confirm your new encryption password',
            obscureText: _obscureConfirmPassword,
            readOnly: _isChanging,
            maxLines: 1,
            onSubmitted: (_) => _changePassword(),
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
