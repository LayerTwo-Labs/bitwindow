import 'package:bitwindow/models/modern_activity.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:bitwindow/widgets/new_block_button.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/providers/price_provider.dart';

/// The total of the active wallet on every chain. Empty without a wallet.
class AllChainsCard extends StatelessWidget {
  const AllChainsCard({super.key});

  @override
  Widget build(BuildContext context) {
    if (!GetIt.I.isRegistered<AccountsProvider>()) {
      return const SizedBox.shrink();
    }
    final accounts = GetIt.I.get<AccountsProvider>();
    final conf = GetIt.I.get<BitcoinConfProvider>();
    final wallet = GetIt.I.get<WalletReaderProvider>();
    final formatter = GetIt.I.get<FormatterProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, conf, wallet, formatter]),
      builder: (context, _) {
        final colors = SailTheme.of(context).colors;
        if (accounts.accounts.isEmpty || wallet.hasNoWallet) {
          return const SizedBox.shrink();
        }
        return ModernCard(
          padding: EdgeInsets.zero,
          child: SailTappable(
            key: const ValueKey('home_all_chains'),
            onTap: conf.drivechainFeaturesAvailable ? showDrivechain : null,
            borderRadius: BorderRadius.circular(modernCardRadius),
            child: Padding(
              padding: const EdgeInsets.all(modernCardPadding),
              child: Row(
                children: [
                  SailSVG.fromAsset(SailSVGAsset.layers, width: 20, height: 20, color: colors.text),
                  const SizedBox(width: 12),
                  const Expanded(child: ModernText('All Chains', maxLines: 2)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: ModernText(
                        switch (accounts.allChains.totalSats) {
                          final sats? => formatter.formatSats(sats),
                          null => '-',
                        },
                      ),
                    ),
                  ),
                  if (conf.drivechainFeaturesAvailable) ...[
                    const SizedBox(width: 12),
                    SailSVG.fromAsset(SailSVGAsset.chevronRight, width: 14, height: 14, color: colors.textSecondary),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The top of the L1 Home page.
class ModernHomeHero extends StatelessWidget {
  const ModernHomeHero({super.key});

  @override
  Widget build(BuildContext context) {
    final balance = GetIt.I.get<BalanceProvider>();
    final prices = GetIt.I.get<PriceProvider>();
    final formatter = GetIt.I.get<FormatterProvider>();
    final conf = GetIt.I.get<BitcoinConfProvider>();
    final wallet = GetIt.I.get<WalletReaderProvider>();
    final accounts = GetIt.I.get<AccountsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([
        balance,
        prices,
        formatter,
        conf,
        wallet,
        accounts,
        GetIt.I.get<TransactionProvider>(),
      ]),
      builder: (context, _) {
        final noWallet = wallet.hasNoWallet;
        final error = balance.error;
        final shown = !noWallet && error == null;
        final price = prices.usdPrice;
        final pending = balance.pendingBalance;
        final maturing = balance.maturingBalance;
        final arriving = withdrawalsOnTheWayIn(
          followReturns(accounts.history),
        ).fold(0, (sum, move) => sum + move.amountSats);
        return ModernHero(
          balance: shown && balance.initialized ? balance.balance : null,
          placeholder: noWallet ? 'No wallet' : '-',
          loading: !noWallet && !balance.initialized && error == null,
          error: error,
          price: price == null ? null : '${activeTicker.symbol} ${formatUsd(price)}',
          notes: [
            if (shown && pending > 0) '${formatter.formatBTC(pending)} unconfirmed',
            if (shown && maturing > 0) '${formatter.formatBTC(maturing)} maturing',
            if (shown && arriving > 0) '${formatter.formatSats(arriving)} on the way in',
          ],
          footer: const AllChainsCard(),
          actions: _Actions(
            sidechains: conf.drivechainFeaturesAvailable,
            ecash: conf.network == BitcoinNetwork.BITCOIN_NETWORK_ECASH,
          ),
        );
      },
    );
  }
}

/// Opens a swap from BTC to ECX that pays to the L1 address of the wallet.
class _BuyAction extends StatelessWidget {
  const _BuyAction();

  @override
  Widget build(BuildContext context) {
    final transactions = GetIt.I.get<TransactionProvider>();
    return ListenableBuilder(
      listenable: transactions,
      builder: (context, _) {
        final address = transactions.address;
        return ModernAction(
          icon: SailSVGAsset.plus,
          label: 'Buy',
          loading: address.isEmpty && transactions.addressError == null,
          onTap: address.isEmpty ? () async => openWalletSubtab('Receive') : () => openUrl(buyUrl(address)),
        );
      },
    );
  }
}

/// The SideShift page that swaps BTC to ECX and pays to [address].
Uri buyUrl(String address) =>
    Uri.parse('https://sideshift.ai/btc/ecx').replace(queryParameters: {'settleAddress': address});

class _Actions extends StatelessWidget {
  final bool sidechains;
  final bool ecash;

  const _Actions({required this.sidechains, required this.ecash});

  @override
  Widget build(BuildContext context) {
    final miner = NewBlockButton.visible ? GetIt.I.get<RegtestMiningProvider>() : null;
    return ModernActionRow(
      children: [
        ModernAction(icon: SailSVGAsset.arrowUp, label: 'Send', onTap: () async => openWalletSubtab('Send')),
        ModernAction(icon: SailSVGAsset.arrowDown, label: 'Receive', onTap: () async => openWalletSubtab('Receive')),
        if (ecash) const _BuyAction(),
        if (sidechains)
          ModernAction(icon: SailSVGAsset.arrowRightLeft, label: 'Peg', onTap: () => showMove(context, deposit: true)),
        if (GetCoinsButton.visible)
          GetCoinsButton(
            builder: (context, onTap, error) => SailTooltip(
              message: error ?? '',
              child: ModernAction(
                icon: SailSVGAsset.coins,
                label: error == null ? 'Get Coins' : 'Failed',
                loading: onTap == null,
                onTap: onTap,
              ),
            ),
          ),
        if (miner != null)
          ListenableBuilder(
            listenable: miner,
            builder: (context, _) => SailTooltip(
              message: miner.error ?? (miner.ready ? 'Mine one block to your wallet' : 'Waiting for the enforcer'),
              child: ModernAction(
                icon: SailSVGAsset.pickaxe,
                label: miner.error == null ? 'New Block' : 'Failed',
                loading: miner.mining,
                onTap: miner.mining || !miner.ready ? null : miner.mineOne,
              ),
            ),
          ),
      ],
    );
  }
}
