import 'package:bitwindow/providers/solana_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  const site = 'https://seed.ecash.eu.com/dex/';

  bool shown({
    BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_ECASH,
    bool slotActive = true,
    WalletData? wallet,
    bool noWallet = false,
    String siteUrl = site,
  }) => solanaShown(
    network: network,
    slotActive: slotActive,
    wallet: noWallet ? null : wallet ?? testWalletData('w1', 'wallet1'),
    siteUrl: siteUrl,
  );

  test('the Solana row shows for a wallet with a seed on eCash with slot 8 active', () {
    expect(shown(), isTrue);
  });

  test('the Solana row does not show on another network, with slot 8 off, or with no site', () {
    expect(shown(network: BitcoinNetwork.BITCOIN_NETWORK_SIGNET), isFalse);
    expect(shown(slotActive: false), isFalse);
    expect(shown(siteUrl: ''), isFalse);
    expect(shown(noWallet: true), isFalse);
  });

  test('the Solana row does not show for a wallet with no seed of its own', () {
    expect(shown(wallet: testWalletData('w', 'w', watchOnly: true)), isFalse);
    expect(shown(wallet: testWalletData('w', 'w', seedless: true)), isFalse);
    expect(shown(wallet: testWalletData('w', 'w', device: 'ledger')), isFalse);
  });
}
