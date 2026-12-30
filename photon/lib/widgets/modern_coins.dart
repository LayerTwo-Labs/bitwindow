import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:photon/pages/tabs/mempool_explorer_page.dart';
import 'package:photon/pages/tabs/withdrawals_page.dart';
import 'package:sail_ui/sail_ui.dart';

/// All the coins of the chain.
class PhotonUtxosView extends StatelessWidget {
  final MempoolExplorerViewModel model;

  const PhotonUtxosView({super.key, required this.model});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) {
      final formatter = GetIt.I.get<FormatterProvider>();
      final coins = model.utxos;
      final loading = model.isLoading;
      return ModernToolPage(
        title: 'UTXOs',
        actions: (context) => [
          ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: model.refresh),
        ],
        children: (context) => [
          ModernCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ModernSumRow('Total UTXOs', loading ? '—' : formatWithThousandSpacers(coins.length)),
                ModernSumRow('Total Value', loading ? '—' : formatter.formatSats(model.totalValue)),
                const ModernNote(mempoolNote),
              ],
            ),
          ),
          ModernListSliver(
            title: 'All UTXOs',
            error: model.errorMessage,
            loadingText: loading ? 'Loading UTXOs...' : null,
            emptyText: 'No UTXOs found',
            itemCount: coins.length,
            itemBuilder: (context, i) => ModernRow(
              key: ValueKey('coin_${coins[i].outpoint}'),
              icon: SailSVGAsset.coins,
              title: formatter.formatSats(coins[i].valueSats),
              subtitle: '${shortId(coins[i].address)} · ${coins[i].type.name}',
              onTap: () => ModernColumns.show(
                context,
                ofWallet: true,
                id: coins[i].outpoint,
                (context, close) => _CoinPanel(coin: coins[i], close: close),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _CoinPanel extends StatelessWidget {
  final SidechainUTXO coin;
  final Future<void> Function() close;

  const _CoinPanel({required this.coin, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'UTXO',
    close: close,
    children: [
      ModernBigValue(GetIt.I.get<FormatterProvider>().formatSats(coin.valueSats)),
      ModernSumRow('Type', coin.type.name),
      ModernValueRow('Address', coin.address, onTap: () => copyValue(context, 'Address', coin.address)),
      ModernValueRow('Outpoint', coin.outpoint, onTap: () => copyValue(context, 'Outpoint', coin.outpoint)),
    ],
  );
}

/// The withdrawal bundle that waits for the mainchain, and the coins it spends.
class PhotonWithdrawalsView extends StatelessWidget {
  final WithdrawalsViewModel model;

  const PhotonWithdrawalsView({super.key, required this.model});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) {
      final formatter = GetIt.I.get<FormatterProvider>();
      final bundle = model.bundle;
      final coins = bundle?.spendUtxos ?? const [];
      final failed = model.lastFailedHeight;
      return ModernToolPage(
        title: 'Withdrawals',
        actions: (context) => [
          ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: model.refresh),
        ],
        children: (context) => [
          ModernCard(
            title: 'Pending Bundle',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (model.errorMessage case final error?) ModernCardError(error),
                if (failed != null)
                  ModernCardError('Last failed bundle at height: ${formatWithThousandSpacers(failed)}'),
                if (bundle == null)
                  const ModernEmpty('No pending withdrawal bundle')
                else ...[
                  ModernSumRow('Height Created', formatWithThousandSpacers(bundle.heightCreated)),
                  ModernSumRow('Total Value', formatter.formatSats(bundle.totalValue)),
                  ModernSumRow('UTXOs', '${coins.length}'),
                ],
              ],
            ),
          ),
          if (bundle != null)
            ModernListSliver(
              title: 'Spent UTXOs',
              emptyText: 'No UTXOs in bundle',
              itemCount: coins.length,
              itemBuilder: (context, i) {
                final outpoint = formatOutPoint(coins[i].outPoint);
                final content = coins[i].output.content;
                return ModernRow(
                  key: ValueKey('spent_$outpoint'),
                  icon: SailSVGAsset.arrowUp,
                  accent: true,
                  title: content.type == OutputContentType.value ? formatter.formatSats(content.value!) : '-',
                  subtitle: shortOutput(outpoint),
                  trailing: SailSVG.fromAsset(
                    SailSVGAsset.iconCopy,
                    width: 16,
                    height: 16,
                    color: SailTheme.of(context).colors.textSecondary,
                  ),
                  onTap: () => copyValue(context, 'Outpoint', outpoint),
                );
              },
            ),
        ],
      );
    },
  );
}
