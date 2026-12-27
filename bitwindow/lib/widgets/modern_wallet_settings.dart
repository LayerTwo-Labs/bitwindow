import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/edit_wallet_flow.dart';
import 'package:bitwindow/widgets/import_descriptor_dialog.dart';
import 'package:bitwindow/widgets/lock_wallet_action.dart';
import 'package:bitwindow/widgets/modern_wallet_menu.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart' as sail_routes;
import 'package:sail_ui/sail_ui.dart';

/// The wallets, the encryption and the backup.
class ModernWalletSettings extends StatelessWidget {
  const ModernWalletSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final reader = GetIt.I.get<WalletReaderProvider>();
    final router = GetIt.I.get<AppRouter>();
    return ListenableBuilder(
      listenable: walletMenuSources(),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ModernGroupTitle('Wallets'),
          for (final wallet in reader.availableWallets)
            ModernWalletRow(
              key: ValueKey('settings_wallet_${wallet.id}'),
              wallet: wallet,
              active: wallet.id == reader.activeWalletId,
              onTap: () => editWallet(context, wallet),
            ),
          ModernRow(
            icon: SailSVGAsset.plus,
            title: 'New Wallet',
            onTap: () async => router.push(CreateAnotherWalletRoute()),
          ),
          ModernRow(
            icon: SailSVGAsset.key,
            title: 'Generate Wallet',
            onTap: () => openGenerateWallet(context),
          ),
          ModernRow(
            icon: SailSVGAsset.fileText,
            title: 'Import Descriptor',
            onTap: () => showImportDescriptorDialog(context),
          ),
          const ModernGroupTitle('Encryption'),
          if (!reader.walletStateKnown)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: LoadingIndicator()),
            )
          else if (!reader.encrypted)
            ModernRow(
              icon: SailSVGAsset.lock,
              title: 'Encrypt Wallet',
              subtitle: 'Protect your wallet with a password',
              onTap: () => encryptWallet(context),
            )
          else ...[
            ModernRow(
              icon: SailSVGAsset.iconPen,
              title: 'Change Password',
              onTap: () => changeWalletPassword(context),
            ),
            ModernRow(icon: SailSVGAsset.shield, title: 'Lock Wallet', onTap: () => lockWalletNow(context)),
            ModernRow(
              icon: SailSVGAsset.x,
              title: 'Remove Encryption',
              onTap: () async => router.push(RemoveEncryptionRoute()),
            ),
          ],
          const ModernGroupTitle('Backup'),
          ModernRow(
            icon: SailSVGAsset.arrowDown,
            title: 'Create Backup',
            onTap: () async => router.push(sail_routes.BackupWalletRoute(appName: 'bitwindow')),
          ),
          ModernRow(
            icon: SailSVGAsset.clockClockwise,
            title: 'Restore from Backup',
            onTap: () async => router.push(const sail_routes.RestoreWalletRoute()),
          ),
        ],
      ),
    );
  }
}
