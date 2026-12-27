import 'package:bitwindow/pages/mining/pools_tab.dart';
import 'package:bitwindow/providers/mining_pools_provider.dart';
import 'package:bitwindow/widgets/modern_network_stats.dart' show networkHashrateText;
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Mining Pools page.
class PoolsView extends StatefulWidget {
  final PoolsViewModel model;

  const PoolsView({super.key, required this.model});

  @override
  State<PoolsView> createState() => _PoolsViewState();
}

class _PoolsViewState extends State<PoolsView> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.model.listen(TickerMode.valuesOf(context).enabled);
  }

  Future<void> _open(BuildContext context, String slug) => ModernColumns.show(
    context,
    id: 'pool_$slug',
    phonePage: true,
    (context, close) => PoolDetails(model: widget.model, slug: slug, close: close),
  );

  /// The windows of time, and what the list of blocks covers.
  Widget _top(BuildContext context) {
    final provider = widget.model.provider;
    final grey = SailTheme.of(context).colors.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernPillTabs(
          labels: [for (final window in poolWindows) miningPoolWindowLabel(window)],
          selected: poolWindows.indexOf(provider.window),
          onChanged: (i) => provider.setWindow(poolWindows[i]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ModernText(widget.model.subtitle, size: 14, maxLines: 3, color: grey),
              if (provider.blockCount > 0)
                ModernText(
                  'Blocks ${formatWithThousandSpacers(provider.fromHeight)}'
                  ' to ${formatWithThousandSpacers(provider.toHeight)}',
                  size: 14,
                  color: grey,
                ),
              if (!provider.registryAvailable)
                ModernText(
                  'This network publishes no pool registry, so every block shows as Unknown.',
                  size: 14,
                  maxLines: 3,
                  color: grey,
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final provider = model.provider;
    final pools = provider.pools;
    return ModernToolPage(
      title: 'Mining Pools',
      children: (context) => [
        if (model.isLight)
          const ModernCard(child: ModernEmpty('Pools needs a full node.'))
        else
          ModernListSliver(
            title: 'Pools on the Network',
            trailing: provider.blockCount == 0
                ? null
                : ModernText(
                    networkHashrateText(provider.networkHashrate),
                    size: 14,
                    color: SailTheme.of(context).colors.textSecondary,
                  ),
            top: _top(context),
            error: provider.error,
            emptyText: 'No blocks recorded in this window',
            itemCount: pools.length,
            itemBuilder: (context, i) => _PoolRow(
              model: model,
              share: pools[i],
              onTap: () => _open(context, pools[i].pool.slug),
            ),
          ),
      ],
    );
  }
}

/// "Mining here" or "Selected" for the pool that gets the work of the stratum server.
String? _targetText(PoolsViewModel model, MiningPool pool) =>
    !model.mines || pool.stratumUrl.isEmpty || !model.isTarget(pool)
    ? null
    : model.stratum.running
    ? 'Mining here'
    : 'Selected';

class _PoolRow extends StatelessWidget {
  final PoolsViewModel model;
  final MiningPoolShare share;
  final Future<void> Function() onTap;

  const _PoolRow({required this.model, required this.share, required this.onTap});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('pool_row_${share.pool.slug}'),
    icon: SailSVGAsset.layers,
    title: share.pool.name,
    subtitle: [
      ?_targetText(model, share.pool),
      poolBlocksText(share.blockCount),
      '${share.emptyBlocks} empty',
    ].join(' · '),
    trailing: ModernAmount(formatShare(share.share), formatHashrate(share.estimatedHashrate), chevron: true),
    onTap: onTap,
  );
}

/// One pool: its share, its terms and the button that sends the work there.
class PoolDetails extends StatelessWidget {
  final PoolsViewModel model;
  final String slug;
  final Future<void> Function() close;

  const PoolDetails({super.key, required this.model, required this.slug, required this.close});

  Future<void> _mine(BuildContext context, MiningPool pool) async {
    if (!model.inCatalog(pool)) {
      await ModernPage.leave(context, close);
    }
    await model.mineHere(pool);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final share = model.provider.pools.firstWhereOrNull((share) => share.pool.slug == slug);
      if (share == null) {
        return ModernPanel(
          title: 'Pool',
          close: close,
          children: const [ModernEmpty('No blocks recorded in this window')],
        );
      }
      final pool = share.pool;
      final target = _targetText(model, pool);
      final stratum = pool.stratumUrl;
      return ModernPanel(
        key: const ValueKey('pool_panel'),
        title: pool.name,
        close: close,
        footer: target != null
            ? ModernButton(target, secondary: true, onPressed: null)
            : model.mines && stratum.isNotEmpty
            ? ModernButton('Mine Here', onPressed: () => _mine(context, pool))
            : null,
        children: [
          ModernBigValue(formatShare(share.share), detail: 'of the last ${poolBlocksText(model.provider.blockCount)}'),
          if (model.actionError case final error?) ModernFormError(error),
          ModernValueRow('Blocks', '${share.blockCount}'),
          ModernValueRow('Empty Blocks', '${share.emptyBlocks}'),
          ModernValueRow('Est. Hashrate', formatHashrate(share.estimatedHashrate)),
          ModernValueRow('Fee', pool.mode.isEmpty ? '—' : formatPoolFee(pool.feeBps)),
          ModernValueRow('Mode', pool.mode.isEmpty ? '—' : pool.mode),
          ModernValueRow(
            'Stratum',
            stratum.isEmpty ? '—' : stratum,
            onTap: stratum.isEmpty ? null : () => copyValue(context, 'Stratum', stratum),
          ),
        ],
      );
    },
  );
}
