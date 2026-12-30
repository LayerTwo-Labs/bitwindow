import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The name drivechaind gives the wallet it makes from the public regtest seed.
const regtestWalletName = 'Regtest Wallet';

/// The public regtest seed from `RegtestMnemonic` in the orchestrator wallet package.
const regtestWalletMnemonic = 'garment guard super zebra manage organ grab excuse hockey hero force vessel';

/// Warns against real coins when the active wallet is the public regtest one on a real network.
class RegtestWalletWarning extends StatelessWidget {
  const RegtestWalletWarning({super.key});

  @override
  Widget build(BuildContext context) {
    final conf = GetIt.I.get<BitcoinConfProvider>();
    final wallets = GetIt.I.get<WalletReaderProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([conf, wallets]),
      builder: (context, _) {
        final realNetwork =
            conf.network == BitcoinNetwork.BITCOIN_NETWORK_MAINNET ||
            conf.network == BitcoinNetwork.BITCOIN_NETWORK_ECASH;
        if (!realNetwork || wallets.activeWallet?.master.mnemonic != regtestWalletMnemonic) {
          return const SizedBox.shrink();
        }
        const text =
            "Do not send real money to '$regtestWalletName' as its keys are known! Generate your own wallet instead!";
        final theme = SailTheme.of(context);
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: theme.isClassic
              ? const SailInfoBox(type: InfoType.warn, text: text)
              : ModernText(text, size: 14, maxLines: 6, color: theme.colors.orange),
        );
      },
    );
  }
}
