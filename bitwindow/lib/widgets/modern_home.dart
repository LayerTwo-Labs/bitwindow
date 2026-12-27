import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/wallet/create_timestamp_page.dart';
import 'package:bitwindow/pages/wallet/denability_page.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/mempool_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/soft_forks/soft_forks.dart';
import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:bitwindow/widgets/mempool_widget.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:bitwindow/widgets/modern_checks.dart';
import 'package:bitwindow/widgets/modern_drivechain.dart';
import 'package:bitwindow/widgets/modern_home_hero.dart';
import 'package:bitwindow/widgets/modern_news.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:bitwindow/widgets/modern_wallet_panels.dart';
import 'package:bitwindow/widgets/nav_controls.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;

/// The Home page of L1: the balance, the widgets of the user, and the last activity beside them.
class ModernHome extends StatelessWidget {
  static const _quote = 'quote_bar';

  const ModernHome({super.key});

  @override
  Widget build(BuildContext context) {
    final homepage = GetIt.I.get<HomepageProvider>();
    final wallet = GetIt.I.get<WalletReaderProvider>();
    return ViewModelBuilder<OverviewViewModel>.nonReactive(
      viewModelBuilder: () => OverviewViewModel(),
      builder: (context, model, _) => ListenableBuilder(
        listenable: Listenable.merge([homepage, wallet]),
        builder: (context, _) => ModernColumns(
          editing: homepage.editing,
          side: homepage.editing || wallet.hasNoWallet
              ? null
              : ActivityCard(
                  source: ActivitySource.l1(model),
                  onSeeAll: () async => openWalletSubtab('Overview'),
                ),
          child: WalletPanelRequests(
            child: HomepageHidden(
              ids: homepage.editing ? const {} : const {_quote},
              child: HomepageView(
                provider: homepage,
                editButton: false,
                header: const ModernHomeHero(),
                footer: HomeFooter(quote: homepage.widgets.any((widget) => widget.widgetId == _quote)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The last card of Home, and the quote under it.
class HomeFooter extends StatelessWidget {
  final bool quote;

  const HomeFooter({super.key, required this.quote});

  @override
  Widget build(BuildContext context) {
    final homepage = GetIt.I.get<HomepageProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernCard(
          title: 'Other Actions',
          child: Column(
            children: [
              ModernRow(
                key: const ValueKey('home_edit'),
                icon: SailSVGAsset.iconPen,
                title: 'Edit Home Page',
                subtitle: 'Choose cards and order',
                onTap: homepage.ready ? () async => homepage.startEdit() : null,
              ),
              ModernRow(
                icon: SailSVGAsset.clipboardPaste,
                title: 'Write a Check',
                onTap: () => openWriteCheck(context),
              ),
              ModernRow(
                icon: SailSVGAsset.clock,
                title: 'Timestamp File(s)',
                onTap: () => openCreateTimestamp(context),
              ),
            ],
          ),
        ),
        if (quote) const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: BitwindowQuoteBar()),
      ],
    );
  }
}

/// The stories, the drivechain events and the state of the chain: the full Coin News widget of Home.
class HomeOverview extends StatelessWidget {
  const HomeOverview({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<BitcoinConfProvider>(),
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        const CoinNewsSection(),
        const SizedBox(height: 24),
        DrivechainActivitySection(
          onSeeAll: GetIt.I.get<BitcoinConfProvider>().drivechainFeaturesAvailable ? showDrivechain : null,
        ),
        const SizedBox(height: modernGap),
        const HomeStatCards(),
      ],
    ),
  );
}

/// Latest block, Mempool, Deniability and Soft forks.
class HomeStatCards extends StatelessWidget {
  const HomeStatCards({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = GetIt.I.get<SyncProvider>();
    final blockchain = GetIt.I.get<BlockchainProvider>();
    final mempool = GetIt.I.get<MempoolProvider>();
    final wallet = GetIt.I.get<TransactionProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([
        sync,
        blockchain,
        mempool,
        wallet,
        GetIt.I.get<BinaryProvider>(),
        GetIt.I.get<NodeModeProvider>(),
      ]),
      builder: (context, _) {
        final colors = SailTheme.of(context).colors;
        Widget grey(String text) => ModernText(text, size: 14, color: colors.textSecondary);
        final tip = blockchain.blocks.firstOrNull;
        final height = tip?.height ?? sync.mainchainSyncInfo?.progressCurrent.toInt();
        final transactions = mempool.stats?.txCount;
        final now = DateTime.now();
        final denied = [
          for (final utxo in wallet.utxos)
            if (denialStatus(utxo) == DenialStatus.ongoing) utxo.denialInfo.nextExecutionTime.toDateTime(),
        ]..sort();
        return ModernCardGrid(
          columns: 4,
          minCardWidth: 160,
          children: [
            ModernStatCard(
              title: 'Latest Block',
              icon: SailSVGAsset.layers,
              value: height == null ? '—' : formatWithThousandSpacers(height),
              detail: LastBlockAge(
                lastBlockAt: tip?.blockTime ?? sync.mainchainSyncInfo?.lastBlockAt,
                blockInfo: null,
                compact: false,
                format: niceTimeOffset,
                builder: (context, age) => grey(age),
              ),
              onTap: () => ModernColumns.show(
                context,
                id: 'blocks',
                (context, close) => LatestBlocksPanel(close: close),
              ),
            ),
            ModernStatCard(
              title: 'Mempool',
              icon: SailSVGAsset.clock,
              value: transactions == null ? '—' : formatWithThousandSpacers(transactions),
              detail: grey(
                mempool.statsError != null && transactions == null
                    ? 'Not read'
                    : 'transaction${transactions == 1 ? '' : 's'}',
              ),
              onTap: () => ModernColumns.show(
                context,
                id: 'mempool',
                (context, close) => MempoolPanel(close: close),
              ),
            ),
            ModernStatCard(
              title: 'Deniability',
              icon: SailSVGAsset.eyeOff,
              value: wallet.coinsRead ? '${denied.length} active' : '—',
              detail: grey(
                !wallet.coinsRead
                    ? 'Not read'
                    : denied.isEmpty
                    ? 'No coins'
                    : denied.first.isAfter(now)
                    ? 'Next in ${niceTimeOffset(denied.first.difference(now))}'
                    : 'Next hop now',
              ),
              onTap: () async => openWalletSubtab('Deniability'),
            ),
            ModernStatCard(
              title: 'Soft Forks',
              icon: SailSVGAsset.badgeCheck,
              value: enforcedForksText(),
              detail: grey(GetIt.I.get<NodeModeProvider>().isFull ? 'by your node' : remoteEnforcerDetail),
              onTap: () async {
                SettingsPage.setSection(SettingsPage.sectionIndex('Soft Forks'));
                await GetIt.I.get<AppRouter>().navigate(SettingsRoute());
              },
            ),
          ],
        );
      },
    );
  }
}

/// The latest blocks. A row opens its block.
class LatestBlocksPanel extends StatelessWidget {
  final Future<void> Function() close;

  const LatestBlocksPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<TransactionsViewModel>.reactive(
    viewModelBuilder: () => TransactionsViewModel(),
    builder: (context, model, _) => ModernPanel(
      title: 'Latest Blocks',
      close: close,
      footer: ModernButton(
        'Block Explorer',
        onPressed: () async {
          await close();
          openNetworkSubtab(MiningPage.blockExplorerSubtabLabel);
        },
      ),
      children: [
        if (model.blocksError case final error?) ModernCardError(error),
        if (model.recentBlocks.isEmpty && model.blocksError == null) const ModernEmpty('No blocks yet'),
        for (final block in model.recentBlocks)
          ModernRow(
            icon: SailSVGAsset.layers,
            title: formatWithThousandSpacers(block.height),
            subtitle: eventTime(block.blockTime.toDateTime()),
            trailing: ModernAmount(
              '${formatWithThousandSpacers(block.txCount)} tx${block.txCount == 1 ? '' : 's'}',
              block.hasPool() ? block.pool.name : shortHash(block.hash),
            ),
            onTap: () async => openBlockInExplorer(block.hash),
          ),
      ],
    ),
  );
}

/// The state of the mempool and the latest transactions. A row opens its transaction.
class MempoolPanel extends StatelessWidget {
  final Future<void> Function() close;

  const MempoolPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) {
    final mempool = GetIt.I.get<MempoolProvider>();
    return ViewModelBuilder<TransactionsViewModel>.reactive(
      viewModelBuilder: () => TransactionsViewModel(),
      builder: (context, model, _) => ListenableBuilder(
        listenable: Listenable.merge([
          mempool,
          model.blockchainProvider.recentChanged,
          GetIt.I.get<FormatterProvider>(),
        ]),
        builder: (context, _) {
          final stats = mempool.stats;
          return ModernPanel(
            title: 'Mempool',
            close: close,
            children: [
              if (mempool.statsError ?? mempool.estimatesError case final error?) ModernCardError(error),
              if (stats != null) ...[
                ModernValueRow('Transactions', formatWithThousandSpacers(stats.txCount)),
                ModernValueRow('Size', formatVsize(stats.totalVsize)),
                ModernValueRow('Fees', GetIt.I.get<FormatterProvider>().formatSats(stats.totalFees.round())),
                ModernValueRow('Median Fee', '${stats.medianFeeRate.toStringAsFixed(1)} ${activeTicker.feeRate}'),
                for (final estimate in stats.feeEstimates)
                  ModernValueRow(
                    'Next ${estimate.blocks} Blocks',
                    '${estimate.feeRate.toStringAsFixed(1)} ${activeTicker.feeRate}',
                  ),
              ],
              const ModernGroupTitle('Latest Transactions'),
              if (model.recentError case final error?) ModernCardError(error),
              if (model.recentTransactions.isEmpty && model.recentError == null)
                const ModernEmpty('No transactions yet'),
              for (final tx in model.recentTransactions)
                ModernRow(
                  icon: SailSVGAsset.arrowRightLeft,
                  accent: tx.confirmedInBlock == 0,
                  title: shortHash(tx.txid),
                  subtitle: eventTime(tx.time.toDateTime()),
                  trailing: ModernAmount(
                    feeText(tx),
                    tx.confirmedInBlock == 0 ? 'Waits' : 'Block ${formatWithThousandSpacers(tx.confirmedInBlock)}',
                  ),
                  onTap: () async => showRecentTransaction(context, tx),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The fee of [transaction] as a rate, or as an amount when its size is unknown.
String feeText(RecentTransaction transaction) {
  final sats = transaction.feeSats.toInt();
  if (transaction.virtualSize == 0) {
    return '$sats ${sats == 1 ? activeTicker.subunitSingular : activeTicker.subunit}';
  }
  final rate = sats / transaction.virtualSize;
  return '${rate.toStringAsFixed(rate < 10 ? 1 : 0)} ${activeTicker.feeRate}';
}
