import 'dart:math';

import 'package:bitassets/pages/tabs/amm_page.dart';
import 'package:bitassets/providers/asset_analytics_provider.dart';
import 'package:bitassets/widgets/amm_analytics_widget.dart';
import 'package:bitassets/widgets/asset_format.dart';
import 'package:bitassets/widgets/modern_swap.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The AMM page: the swap, the liquidity pools and the calculator of the impermanent loss.
class ModernAmm extends StatelessWidget {
  final AmmSwapViewModel model;

  const ModernAmm({super.key, required this.model});

  @override
  Widget build(BuildContext page) => ViewModelBuilder<AmmAnalyticsViewModel>.reactive(
    viewModelBuilder: AmmAnalyticsViewModel.new,
    builder: (context, analytics, _) => ModernToolPage(
      title: 'AMM',
      actions: (context) => [
        if (SailStyleValues.phoneLayout(context))
          ModernRoundButton(
            icon: SailSVGAsset.arrowDownUp,
            tooltip: 'Swap Direction',
            onTap: () async => model.swapAssets(),
          ),
        ModernRoundButton(
          icon: SailSVGAsset.refreshCw,
          tooltip: 'Refresh',
          onTap: analytics.analyticsProvider.fetch,
        ),
      ],
      children: (context) => [
        ListenableBuilder(
          listenable: model.amountSpendController,
          builder: (context, _) => ModernCard(
            title: 'Swap',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwapFields(model: model),
                const SizedBox(height: 12),
                SwapFooter(model: model, page: page),
              ],
            ),
          ),
        ),
        ModernListSliver(
          title: 'Liquidity Pools',
          top: analytics.pools.isEmpty
              ? null
              : Column(
                  children: [
                    ModernSumRow('Active Pools', '${analytics.pools.length}'),
                    if (_nativeTvl(analytics.pools) case final total?)
                      ModernSumRow('Total TVL', assetAmount(nativeAssetId, total)),
                  ],
                ),
          error: analytics.analyticsProvider.poolsError,
          loadingText: analytics.isLoading && analytics.pools.isEmpty ? 'Loading pools...' : null,
          emptyText: 'No active pools',
          itemCount: analytics.pools.length,
          itemBuilder: (context, i) => _PoolRow(pool: analytics.pools[i], analytics: analytics),
        ),
        _LossCard(model: analytics),
      ],
    ),
  );
}

class _PoolRow extends StatelessWidget {
  final PoolAnalytics pool;
  final AmmAnalyticsViewModel analytics;

  const _PoolRow({required this.pool, required this.analytics});

  @override
  Widget build(BuildContext context) {
    final sats = _poolSats(pool);
    final largest = _nativeLargest(analytics.pools);
    return ModernRow(
      icon: SailSVGAsset.arrowDownUp,
      title: pool.pairName,
      subtitle: sats == null || largest == null
          ? null
          : '${(100 * sats / largest).toStringAsFixed(0)}% of the largest pool',
      trailing: ModernAmount(
        sats == null ? assetAmount(pool.asset0, pool.tvl) : assetAmount(nativeAssetId, sats),
        'TVL',
        chevron: true,
      ),
      onTap: () => ModernColumns.show(
        context,
        ofWallet: true,
        id: 'pool_${pool.asset0}_${pool.asset1}',
        phonePage: true,
        (context, close) => PoolPanel(pool: pool, close: close),
      ),
    );
  }
}

/// The value of [pool] in sats. Null when the pool holds no native coin.
int? _poolSats(PoolAnalytics pool) => isNativeAsset(pool.asset0) ? pool.tvl : null;

int? _nativeTvl(List<PoolAnalytics> pools) {
  final values = pools.map(_poolSats).nonNulls;
  return values.isEmpty ? null : values.reduce((a, b) => a + b);
}

int? _nativeLargest(List<PoolAnalytics> pools) {
  final values = pools.map(_poolSats).nonNulls.where((sats) => sats > 0);
  return values.isEmpty ? null : values.reduce(max);
}

/// One liquidity pool: its price and its reserves.
class PoolPanel extends StatelessWidget {
  final PoolAnalytics pool;
  final Future<void> Function() close;

  const PoolPanel({super.key, required this.pool, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) => ModernPanel(
      title: pool.pairName,
      close: close,
      children: [
        ModernBigValue(
          pool.priceRatio > 0 ? pool.priceRatio.toStringAsFixed(4) : '—',
          detail: '${assetUnit(pool.asset0)} for 1 ${assetUnit(pool.asset1)}',
        ),
        ModernSumRow('Reserve 0', assetAmount(pool.asset0, pool.reserve0)),
        ModernSumRow('Reserve 1', assetAmount(pool.asset1, pool.reserve1)),
        ModernSumRow('LP Tokens', formatWithThousandSpacers(pool.outstandingLpTokens)),
        ModernValueRow(
          'Creation TXID',
          pool.creationTxid,
          onTap: () => copyValue(context, 'Creation TXID', pool.creationTxid),
        ),
        const ModernGroupTitle('Other Actions'),
        ModernRow(
          icon: SailSVGAsset.copy,
          title: 'Copy Pool Pair',
          onTap: () => copyValue(context, 'Pool Pair', pool.pairName),
        ),
      ],
    ),
  );
}

/// The calculator of the impermanent loss for a price change.
class _LossCard extends StatelessWidget {
  static const _choices = ['0.5', '0.75', '1.5', '2', '3', '5'];

  final AmmAnalyticsViewModel model;

  const _LossCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final loss = model.impermanentLoss;
    return ModernCard(
      title: 'Impermanent Loss Calculator',
      child: ModernFields(
        children: [
          ModernField(
            controller: model.priceChangeController,
            label: 'Price Change Multiplier',
            hint: 'e.g., 2 for 2x price increase',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          ModernPillTabs(
            labels: [for (final choice in _choices) '${choice}x'],
            selected: _choices.indexOf(model.priceChangeController.text),
            onChanged: (index) => model.setPriceChange(_choices[index]),
          ),
          ModernSumRow('Impermanent Loss', loss == null ? '—' : '${loss.toStringAsFixed(2)}%'),
          if (loss != null) ModernText(model.ilExplanation, size: 14, maxLines: 4),
          ModernText(
            'Impermanent loss occurs when the price ratio of pooled assets changes. '
            'The loss is "impermanent" because it can be recovered if prices return to original ratio.',
            size: 14,
            maxLines: 6,
            color: SailTheme.of(context).colors.textSecondary,
          ),
          ModernText(
            'Formula: IL = 2√r / (1+r) - 1, where r = price ratio',
            size: 14,
            maxLines: 2,
            color: SailTheme.of(context).colors.textSecondary,
          ),
        ],
      ),
    );
  }
}
