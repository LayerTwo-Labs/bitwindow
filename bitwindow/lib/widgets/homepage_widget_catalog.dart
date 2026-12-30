import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/sidechains/slot_list.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/wallet/denability_page.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:bitwindow/widgets/fast_withdrawal_tab.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:bitwindow/widgets/mempool_widget.dart';
import 'package:bitwindow/widgets/modern_deniability.dart';
import 'package:bitwindow/widgets/modern_graffiti.dart';
import 'package:bitwindow/widgets/nav_controls.dart';
import 'package:bitwindow/widgets/network_stats_widget.dart';
import 'package:bitwindow/widgets/peers_table_widget.dart';
import 'package:bitwindow/widgets/soft_forks_widget.dart';
import 'package:bitwindow/widgets/traffic_graph_widget.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

class HomepageWidgetCatalog {
  static final Map<String, HomepageWidgetInfo> _widgets = {
    'quote_bar': HomepageWidgetInfo(
      id: 'quote_bar',
      name: 'Quotes',
      sizes: [WidgetSize.bar],
      group: 'News',
      builder: (_) => const BitwindowQuoteBar(),
    ),
    'coin_news': HomepageWidgetInfo(
      id: 'coin_news',
      name: 'Coin News',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'News',
      fullOnPhones: true,
      covers: coinNewsCovers,
      builder: (size) => size == WidgetSize.full
          ? const FeeCoinNewsFull()
          : ViewModelBuilder<FeeCoinNewsViewModel>.reactive(
              viewModelBuilder: () => FeeCoinNewsViewModel(),
              builder: (context, newsModel, child) => const FeeCoinNewsView(),
            ),
    ),
    'hacker_coin_news': HomepageWidgetInfo(
      id: 'hacker_coin_news',
      name: 'Hacker Coin News',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'News',
      fullOnPhones: true,
      builder: (size) => size == WidgetSize.full
          ? ViewModelBuilder<CoinNewsLargeViewModel>.reactive(
              viewModelBuilder: () => CoinNewsLargeViewModel(),
              builder: (context, newsModel, child) => const CoinNewsLargeView(),
            )
          : ViewModelBuilder<CoinNewsViewModel>.reactive(
              viewModelBuilder: () => CoinNewsViewModel(),
              builder: (context, newsModel, child) => const CoinNewsView(),
            ),
    ),
    'fireplace_stats': HomepageWidgetInfo(
      id: 'fireplace_stats',
      name: 'Dashboard Stats',
      sizes: [WidgetSize.full],
      group: 'Chain',
      builder: (_) => const FireplaceStats(),
    ),
    'latest_transactions': HomepageWidgetInfo(
      id: 'latest_transactions',
      name: 'Latest Transactions',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'Chain',
      builder: (_) => ViewModelBuilder<TransactionsViewModel>.reactive(
        viewModelBuilder: () => TransactionsViewModel(),
        builder: (context, model, child) {
          return SailCard(
            bottomPadding: false,
            title: 'Latest Transactions',
            error: model.recentError,
            child: SizedBox(
              height: 300,
              child: ListenableBuilder(
                listenable: model.blockchainProvider.recentChanged,
                builder: (context, _) => LatestTransactionTable(
                  entries: model.recentTransactions,
                  readFailed: model.recentError != null,
                ),
              ),
            ),
          );
        },
      ),
    ),
    'latest_blocks': HomepageWidgetInfo(
      id: 'latest_blocks',
      name: 'Latest Blocks',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'Chain',
      builder: (_) => ViewModelBuilder<TransactionsViewModel>.reactive(
        viewModelBuilder: () => TransactionsViewModel(),
        builder: (context, model, child) {
          return SailCard(
            title: 'Latest Blocks',
            error: model.blocksError,
            bottomPadding: false,
            child: SizedBox(
              height: 300,
              child: LatestBlocksTable(blocks: model.recentBlocks, readFailed: model.blocksError != null),
            ),
          );
        },
      ),
    ),
    'mempool': HomepageWidgetInfo(
      id: 'mempool',
      name: 'Mempool',
      sizes: [WidgetSize.full],
      group: 'Chain',
      builder: (_) => const MempoolWidget(),
    ),
    'block_explorer': HomepageWidgetInfo(
      id: 'block_explorer',
      name: 'Block Explorer',
      sizes: [WidgetSize.full],
      group: 'Chain',
      builder: (_) => SizedBox(height: 500, child: const BlockExplorerDialog()),
    ),
    'graffiti_explorer': HomepageWidgetInfo(
      id: 'graffiti_explorer',
      name: 'Graffiti Explorer',
      sizes: [WidgetSize.full],
      group: 'Chain',
      subtitle: 'Browse blockchain graffiti and OP_RETURN data',
      builder: (_) => Builder(
        builder: (context) => context.sailTheme.isClassic
            ? const SizedBox(height: 500, child: GraffitiExplorerView())
            : const GraffitiCard(),
      ),
    ),
    'network_traffic': HomepageWidgetInfo(
      id: 'network_traffic',
      name: 'Network Traffic',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'Network',
      subtitle: 'Bandwidth over time',
      builder: (_) => const TrafficGraphWidget(),
    ),
    'network_stats': HomepageWidgetInfo(
      id: 'network_stats',
      name: 'Network Stats',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'Network',
      subtitle: 'Connection summary',
      builder: (_) => const NetworkStatsWidget(),
    ),
    'peers_table': HomepageWidgetInfo(
      id: 'peers_table',
      name: 'Connected Peers',
      sizes: [WidgetSize.full],
      group: 'Network',
      builder: (_) => SizedBox(height: 400, child: const PeersTableWidget()),
    ),
    'sidechains_compact': HomepageWidgetInfo(
      id: 'sidechains_compact',
      name: 'Sidechains',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'Wallet and sidechains',
      builder: (_) => ViewModelBuilder<SidechainsViewModel>.reactive(
        viewModelBuilder: () => SidechainsViewModel(),
        builder: (context, model, child) {
          return const SizedBox(
            height: 300,
            child: SidechainSlotList(showInactive: false, addRemove: false, selectable: false),
          );
        },
      ),
    ),
    'soft_forks': HomepageWidgetInfo(
      id: 'soft_forks',
      name: 'Soft Forks',
      sizes: [WidgetSize.half, WidgetSize.full],
      group: 'Chain',
      builder: (_) => const SoftForksWidget(),
    ),
    'drivechain_activity': HomepageWidgetInfo(
      id: 'drivechain_activity',
      name: 'Drivechain Activity',
      sizes: [WidgetSize.full],
      group: 'Chain',
      builder: (_) => const DrivechainActivityCard(),
    ),
    'deniability': HomepageWidgetInfo(
      id: 'deniability',
      name: 'Deniability',
      sizes: [WidgetSize.full],
      group: 'Wallet and sidechains',
      builder: (_) => Builder(
        builder: (context) => context.sailTheme.isClassic
            ? const SizedBox(height: 300, child: DeniabilityTab(newWindowButton: null))
            : const DeniabilityCard(),
      ),
    ),
    'fast_withdrawal': HomepageWidgetInfo(
      id: 'fast_withdrawal',
      name: 'Fast Withdrawal',
      sizes: [WidgetSize.full],
      group: 'Wallet and sidechains',
      subtitle: 'Quickly withdraw L2 coins to your L1-wallet',
      builder: (_) => const FastWithdrawalTab(),
    ),
  };

  static Map<String, HomepageWidgetInfo> getCatalogMap() {
    return Map.from(_widgets);
  }
}
