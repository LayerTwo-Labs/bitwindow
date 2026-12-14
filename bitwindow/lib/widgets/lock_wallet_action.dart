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
