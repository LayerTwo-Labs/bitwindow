import 'package:bitwindow/dialogs/change_password_dialog.dart';
import 'package:bitwindow/dialogs/encrypt_wallet_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Locks the encrypted wallet. The unlock page opens when the backend reports the lock.
Future<void> lockWalletNow(BuildContext context) async {
  try {
    await GetIt.I.get<WalletReaderProvider>().lockWallet();
  } catch (e) {
    if (context.mounted) {
      showSailToast(
        context,
        'Could not lock the wallet: ${extractConnectException(e)}',
        variant: SailToastVariant.destructive,
      );
    }
  }
}

/// Asks for a password, then encrypts the wallet.
Future<void> encryptWallet(BuildContext context) async {
  if (!context.sailTheme.isClassic) {
    return _showPasswordPanel(
      context,
      'encrypt',
      (close) => EncryptWalletDialog(close: close, onDone: _toast('Wallet encrypted')),
    );
  }
  final result = await EncryptWalletDialog.show(context);
  if (result == true && context.mounted) {
    showSailToast(context, 'Wallet encrypted', variant: SailToastVariant.success);
  }
}

/// Asks for the old and the new password of the wallet.
Future<void> changeWalletPassword(BuildContext context) async {
  if (!context.sailTheme.isClassic) {
    return _showPasswordPanel(
      context,
      'change_password',
      (close) => ChangePasswordDialog(close: close, onDone: _toast('Password changed')),
    );
  }
  final result = await ChangePasswordDialog.show(context);
  if (result == true && context.mounted) {
    showSailToast(context, 'Password changed', variant: SailToastVariant.success);
  }
}

void Function(BuildContext) _toast(String message) =>
    (context) => showSailToast(context, message, variant: SailToastVariant.success);

/// Shows [panel] over the panel of [context], or beside its page.
Future<void> _showPasswordPanel(
  BuildContext context,
  String id,
  Widget Function(Future<void> Function() close) panel,
) async {
  final stack = context.findAncestorStateOfType<ModernPanelStackState>();
  if (stack != null) {
    stack.push((context) => panel(stack.pop));
    return;
  }
  await ModernColumns.show(context, id: id, (context, close) => panel(close));
}
