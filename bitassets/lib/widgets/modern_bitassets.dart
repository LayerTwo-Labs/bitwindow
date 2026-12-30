import 'package:auto_route/auto_route.dart';
import 'package:bitassets/pages/tabs/amm_page.dart';
import 'package:bitassets/pages/tabs/asset_explorer_page.dart';
import 'package:bitassets/pages/tabs/auction_browser_page.dart';
import 'package:bitassets/pages/tabs/dutch_auction_page.dart';
import 'package:bitassets/pages/tabs/reserve_register_page.dart';
import 'package:bitassets/providers/favorites_provider.dart';
import 'package:bitassets/routing/router.dart';
import 'package:bitassets/widgets/asset_format.dart';
import 'package:bitassets/widgets/asset_issuance_wizard.dart';
import 'package:bitassets/widgets/modern_asset_panels.dart';
import 'package:bitassets/widgets/modern_auctions.dart';
import 'package:bitassets/widgets/modern_register_panel.dart';
import 'package:bitassets/widgets/modern_swap.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';

/// The BitAssets page: the assets of the wallet, the open auctions and all assets, with the panels of each action.
class ModernBitAssets extends StatefulWidget {
  final BitAssetsViewModel model;

  const ModernBitAssets({super.key, required this.model});

  @override
  State<ModernBitAssets> createState() => _ModernBitAssetsState();
}

class _ModernBitAssetsState extends State<ModernBitAssets> {
  final AmmSwapViewModel _swap = AmmSwapViewModel();
  final AuctionBrowserViewModel _auctions = AuctionBrowserViewModel();
  final DutchAuctionViewModel _create = DutchAuctionViewModel();
  final AssetIssuanceWizardViewModel _guide = AssetIssuanceWizardViewModel();
  final SendBitAssetViewModel _send = SendBitAssetViewModel();

  @override
  void dispose() {
    for (final model in [_swap, _auctions, _create, _guide, _send]) {
      model.dispose();
    }
    super.dispose();
  }

  Future<void> _openTab(PageRouteInfo tab) => GetIt.I.get<ChainNavigator>().openTab(tab);

  /// The auctions that run or wait, which match the search.
  List<DutchAuctionEntry> _openAuctions(String query) => [
    for (final auction in _auctions.allAuctions)
      if (_auctions.getAuctionStatus(auction) != 'Ended' &&
          '${auction.id} ${assetName(auction.baseAsset)} ${assetName(auction.quoteAsset)}'.toLowerCase().contains(
            query.toLowerCase(),
          ))
        auction,
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_auctions, GetIt.I.get<FavoritesProvider>(), GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) => _page(),
  );

  Widget _page() {
    final model = widget.model;
    final provider = model.provider;
    final query = model.searchController.text.trim();
    final found = model.entries;
    final mine = [
      for (final entry in found)
        if (provider.ownedHashes.contains(entry.hash)) entry,
    ];
    final others = [
      for (final entry in found)
        if (!provider.ownedHashes.contains(entry.hash)) entry,
    ];
    final loading = model.isLoading && provider.assetsError == null ? 'Loading bitassets...' : null;
    const noMatch = 'No assets match your search';
    return ModernToolPage(
      title: 'BitAssets',
      search: ModernSearch(model.searchController, 'Search bitassets...'),
      children: (context) => [
        ModernActionRow(
          children: [
            ModernAction(
              icon: SailSVGAsset.arrowDownUp,
              label: 'Swap',
              onTap: () => ModernColumns.show(
                context,
                ofWallet: true,
                id: 'swap',
                phonePage: true,
                (_, close) => SwapPanel(model: _swap, page: context, close: close),
              ),
            ),
            CreateAuctionAction(model: _create, browser: _auctions, label: 'Auction'),
            ModernAction(
              icon: SailSVGAsset.plus,
              label: 'Register',
              onTap: () => ModernColumns.show(
                context,
                ofWallet: true,
                id: 'register',
                phonePage: true,
                (_, close) => AssetFormPanel(model: model, guide: _guide, page: context, close: close),
              ),
            ),
            ModernAction(
              icon: SailSVGAsset.messageCircle,
              label: 'Messaging',
              onTap: () => _openTab(const BitAssetsMessagingRoute()),
            ),
          ],
        ),
        ModernListSliver(
          title: 'Your BitAssets',
          trailing: ModernLink(
            'Receive',
            onTap: () => ModernColumns.show(
              context,
              ofWallet: true,
              id: 'receive',
              (context, close) => ReceiveAssetPanel(close: close),
            ),
          ),
          error: provider.assetsError,
          loadingText: loading,
          emptyText: query.isEmpty ? 'Your wallet holds no BitAssets.' : noMatch,
          itemCount: mine.length,
          itemBuilder: (context, i) => AssetRow(entry: mine[i], amount: model.amountOf(mine[i].hash), send: _send),
        ),
        AuctionList(
          title: 'Auctions',
          trailing: ModernLink.seeAll(onTap: () => _openTab(const AuctionBrowserTabRoute())),
          model: _auctions,
          auctions: _openAuctions(query),
          emptyText: query.isEmpty ? 'No open auctions' : 'No auctions match your search',
        ),
        ModernListSliver(
          title: 'All BitAssets',
          trailing: ModernLink.seeAll(onTap: () => _openTab(const AssetExplorerTabRoute())),
          error: provider.assetsError,
          loadingText: loading,
          emptyText: query.isEmpty ? 'No other BitAssets registered yet' : noMatch,
          itemCount: others.length,
          itemBuilder: (context, i) => AssetRow(entry: others[i], send: _send),
        ),
      ],
    );
  }
}

/// The Explorer page: every BitAsset on the chain, with the counts and the favorites.
class ModernAssetExplorer extends StatefulWidget {
  final AssetExplorerViewModel model;

  const ModernAssetExplorer({super.key, required this.model});

  @override
  State<ModernAssetExplorer> createState() => _ModernAssetExplorerState();
}

class _ModernAssetExplorerState extends State<ModernAssetExplorer> {
  final SendBitAssetViewModel _send = SendBitAssetViewModel();

  @override
  void dispose() {
    _send.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final provider = model.bitAssetsProvider;
    final assets = model.filteredAssets;
    final searching = model.searchController.text.isNotEmpty;
    return ModernToolPage(
      title: 'Explorer',
      search: ModernSearch(model.searchController, 'Search by name or hash...'),
      actions: (context) => [
        ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: model.refresh),
        ModernRoundButton(
          icon: SailSVGAsset.plus,
          tooltip: 'Register Asset',
          onTap: () => GetIt.I.get<ChainNavigator>().openTab(const BitAssetsTabRoute()),
        ),
      ],
      tabs: ModernPillTabs(
        labels: ['All', 'Favorites ${model.favoritesCount}'],
        selected: model.showFavoritesOnly ? 1 : 0,
        onCard: false,
        onChanged: (index) => model.setShowFavoritesOnly(index == 1),
      ),
      children: (context) => [
        ModernCard(
          child: Column(
            children: [
              ModernSumRow('Total Assets', '${assets.length}'),
              ModernSumRow('With Encryption', '${model.assetsWithEncryption}'),
              ModernSumRow('With Signing Key', '${model.assetsWithSigning}'),
            ],
          ),
        ),
        ModernListSliver(
          title: 'Registered BitAssets',
          error: provider.assetsError,
          loadingText: model.isLoading && provider.assetsError == null ? 'Loading bitassets...' : null,
          emptyText: searching
              ? 'No assets match your search'
              : model.showFavoritesOnly
              ? 'No favorite assets yet'
              : 'No BitAssets registered yet',
          itemCount: assets.length,
          itemBuilder: (context, i) => AssetRow(
            entry: assets[i],
            amount: provider.ownedAmounts[assets[i].hash],
            send: _send,
          ),
        ),
      ],
    );
  }
}
