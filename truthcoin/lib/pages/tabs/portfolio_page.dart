import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:truthcoin/routing/open_market.dart';
import 'package:truthcoin/models/address_position.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/truthcoin_module.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:truthcoin/widgets/import_key_dialog.dart';
import 'package:truthcoin/widgets/market_card.dart';
import 'package:truthcoin/widgets/market_stat_tile.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

/// From this width the two tables sit side by side.
const double _sideBySideWidth = 1300;

@RoutePage()
class PortfolioPage extends StatelessWidget {
  const PortfolioPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<PortfolioViewModel>.reactive(
      viewModelBuilder: () => PortfolioViewModel(),
      onViewModelReady: (model) => model.init(),
      builder: (context, model, child) {
        final phone = SailStyleValues.phoneLayout(context);
        return QtPage(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (phone || constraints.maxWidth < 900) {
                return SingleChildScrollView(
                  child: SailColumn(
                    spacing: SailStyleValues.padding12,
                    children: [
                      if (phone) ...[_PhoneHeader(model: model), _StatTiles(model: model)] else _Header(model: model),
                      SizedBox(height: 360, child: _PositionsCard(model: model)),
                      SizedBox(height: 300, child: _YourMarketsCard(model: model)),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(model: model),
                  const SizedBox(height: SailStyleValues.padding12),
                  Expanded(
                    child: Flex(
                      direction: constraints.maxWidth >= _sideBySideWidth ? Axis.horizontal : Axis.vertical,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: SailStyleValues.padding12,
                      children: [
                        Expanded(flex: 3, child: _PositionsCard(model: model)),
                        Expanded(flex: 2, child: _YourMarketsCard(model: model)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// The head card: title, the wallet line, the four key numbers, and a "…" with Refresh and Markets.
class _Header extends StatelessWidget {
  final PortfolioViewModel model;

  const _Header({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) => PageHeadCard(
        title: 'Portfolio',
        subtitle: model.addresses.isEmpty
            ? 'No wallet address yet'
            : '${model.headlineAddress} · ${model.addresses.length} addresses',
        stats: [
          HeadStat(
            label: 'Portfolio value',
            value: formatter.formatSats(model.totalValueSats),
            caption: 'value of every open share',
          ),
          HeadStat(
            label: 'Open positions',
            value: '${model.positions.length}',
            caption: 'across ${model.activeMarkets} markets',
          ),
          HeadStat(
            label: 'Pays at most',
            value: formatter.formatSats(model.maxPayoutSats),
            caption: 'if your best outcome wins in each market',
          ),
          HeadStat(
            label: 'Your markets',
            value: '${model.yourMarkets.length}',
            caption: 'markets that you created',
          ),
        ],
        menuItems: () => [
          menuItem('Refresh', () => unawaited(model.load())),
          menuItem('Markets', () => model.openMarkets(context)),
          menuItem('Import private key', () => unawaited(model.importKey(context))),
        ],
      ),
    );
  }
}

class _PhoneHeader extends StatelessWidget {
  final PortfolioViewModel model;

  const _PhoneHeader({required this.model});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailColumn(
          spacing: SailStyleValues.padding04,
          children: [
            SailText.primary20('Portfolio', bold: true),
            SailText.secondary13(
              model.addresses.isEmpty
                  ? 'No wallet address yet'
                  : '${model.headlineAddress} · ${model.addresses.length} addresses',
            ),
          ],
        ),
        SailRow(
          spacing: SailStyleValues.padding08,
          children: [
            SailButton(
              plainLabel: true,
              label: 'Refresh',
              variant: ButtonVariant.secondary,
              small: true,
              loading: model.isLoading,
              onPressed: () async => model.load(),
            ),
            SailButton(
              plainLabel: true,
              label: 'Markets',
              small: true,
              onPressed: () async => model.openMarkets(context),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatTiles extends StatelessWidget {
  final PortfolioViewModel model;

  const _StatTiles({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) => MarketStatTileRow(
        tiles: [
          MarketStatTile(
            label: 'Portfolio value',
            value: formatter.formatSats(model.totalValueSats),
            caption: 'value of every open share',
          ),
          MarketStatTile(
            label: 'Open positions',
            value: '${model.positions.length}',
            caption: 'across ${model.activeMarkets} markets',
          ),
          MarketStatTile(
            label: 'Pays at most',
            value: formatter.formatSats(model.maxPayoutSats),
            caption: 'if your best outcome wins in each market',
          ),
          MarketStatTile(
            label: 'Your markets',
            value: '${model.yourMarkets.length}',
            caption: 'markets that you created',
          ),
        ],
      ),
    );
  }
}

class _PositionsCard extends StatelessWidget {
  final PortfolioViewModel model;

  const _PositionsCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    if (model.isLoading && model.positions.isEmpty) {
      return Center(
        child: SailSkeletonizer(
          enabled: true,
          description: 'Positions load',
          child: SailText.primary15('Positions load'),
        ),
      );
    }

    if (model.loadError != null) {
      return Center(
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SailText.primary15(model.loadError!),
            SailButton(plainLabel: true, label: 'Try again', small: true, onPressed: () async => model.load()),
          ],
        ),
      );
    }

    if (model.positions.isEmpty) {
      return Center(
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SailText.secondary15('You hold no share yet'),
            SailButton(
              plainLabel: true,
              label: 'Open the markets',
              small: true,
              onPressed: () async => model.openMarkets(context),
            ),
          ],
        ),
      );
    }

    return SailCard(
      title: 'Open positions',
      bottomPadding: false,
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, _) => SailTable(
          getRowId: (index) =>
              '${model.positions[index].address}-${model.positions[index].position.marketId}-'
              '${model.positions[index].position.outcomeIndex}',
          headerBuilder: (context) => const [
            SailTableHeaderCell(name: 'Market'),
            SailTableHeaderCell(name: 'Outcome'),
            SailTableHeaderCell(name: 'Shares'),
            SailTableHeaderCell(name: 'Price'),
            SailTableHeaderCell(name: 'Value'),
            SailTableHeaderCell(name: 'Pays if it wins'),
            SailTableHeaderCell(name: 'Address'),
          ],
          onDoubleTap: (rowId) {
            final holder = model.positions.firstWhere(
              (h) => '${h.address}-${h.position.marketId}-${h.position.outcomeIndex}' == rowId,
            );
            unawaited(model.openMarket(holder.position.marketId, holder.position.outcomeIndex));
          },
          contextMenuItems: (rowId) {
            final holder = model.positions.firstWhere(
              (h) => '${h.address}-${h.position.marketId}-${h.position.outcomeIndex}' == rowId,
            );
            return [
              menuItem(
                'Trade',
                () => unawaited(model.openMarket(holder.position.marketId, holder.position.outcomeIndex)),
              ),
            ];
          },
          rowBuilder: (context, row, selected) {
            final holder = model.positions[row];
            final position = holder.position;
            return [
              SailTableCell(value: model.marketTitle(position.marketId)),
              SailTableCell(value: model.outcomeLabel(position)),
              SailTableCell(value: formatShares(position.shares), monospace: true),
              SailTableCell(value: formatChance(position.currentPrice), monospace: true),
              SailTableCell(value: formatter.formatSats(position.currentValueSats), monospace: true),
              SailTableCell(value: formatter.formatSats(position.shares), monospace: true),
              SailTableCell(value: model.shortAddress(holder.address), monospace: true),
            ];
          },
          rowCount: model.positions.length,
          emptyPlaceholder: 'You hold no share yet',
        ),
      ),
    );
  }
}

class _YourMarketsCard extends StatelessWidget {
  final PortfolioViewModel model;

  const _YourMarketsCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final markets = model.yourMarkets;

    return SailCard(
      title: 'Your markets',
      subtitle: 'Markets that you created.',
      error: model.marketsError,
      bottomPadding: false,
      child: SizedBox(
        child: ListenableBuilder(
          listenable: formatter,
          builder: (context, _) => SailTable(
            getRowId: (index) => markets[index].marketId,
            headerBuilder: (context) => const [
              SailTableHeaderCell(name: 'Market'),
              SailTableHeaderCell(name: 'State'),
              SailTableHeaderCell(name: 'Volume'),
              SailTableHeaderCell(name: 'Liquidity'),
            ],
            onDoubleTap: (id) => unawaited(model.openMarket(id, null)),
            contextMenuItems: (id) => [menuItem('Open', () => unawaited(model.openMarket(id, null)))],
            rowBuilder: (context, row, selected) {
              final market = markets[row];
              return [
                SailTableCell(value: market.title),
                SailTableCell(
                  value: market.marketState.displayName,
                  child: StatusDotCell(
                    label: market.marketState.displayName,
                    tone: market.isTrading ? SailStatusTone.success : SailStatusTone.neutral,
                  ),
                ),
                SailTableCell(value: formatter.formatSats(market.totalVolumeSats), monospace: true),
                SailTableCell(value: formatter.formatBTC(market.liquidity), monospace: true),
              ];
            },
            rowCount: markets.length,
            emptyPlaceholder: 'You created no market yet',
          ),
        ),
      ),
    );
  }
}

/// A share count with thousands separators: 19,446.
String formatShares(int shares) => NumberFormat.decimalPattern('en_US').format(shares);

class PortfolioViewModel extends BaseViewModel {
  final MarketProvider _marketProvider = GetIt.I.get<MarketProvider>();
  final TruthcoinRPC _rpc = GetIt.I.get<TruthcoinRPC>();

  List<String> addresses = [];
  List<AddressPosition> positions = [];
  int totalValueSats = 0;
  int activeMarkets = 0;
  bool isLoading = false;
  String? loadError;
  String? marketsError;

  /// Opens the import form, and reads the wallet again after an import.
  Future<void> importKey(BuildContext context) async {
    final address = await showImportKeyDialog(context);
    if (address != null) await load();
  }

  /// Markets whose creator is one of the wallet addresses.
  List<MarketData> get yourMarkets => [
    for (final summary in _marketProvider.markets)
      if (_marketProvider.marketDetails[summary.marketId] case final market?)
        if (addresses.contains(market.marketMaker)) market,
  ];

  /// The first address stands for the wallet in the page header.
  String? get headlineAddress => addresses.isEmpty ? null : addresses.first;

  /// A trade shows in the positions only after the block that confirms it.
  SidechainTipWatch? _tipWatch;

  void init() {
    _marketProvider.addListener(_onProviderChange);
    _tipWatch = SidechainTipWatch(SidechainType.SIDECHAIN_TYPE_TRUTHCOIN, () => unawaited(load()));
    load();
  }

  void _onProviderChange() {
    notifyListeners();
  }

  /// The most the positions can pay: the largest stake of each market, as one share pays one sat.
  int get maxPayoutSats {
    final best = <String, Map<int, int>>{};
    for (final holder in positions) {
      final outcomes = best.putIfAbsent(holder.position.marketId, () => {});
      outcomes[holder.position.outcomeIndex] = (outcomes[holder.position.outcomeIndex] ?? 0) + holder.position.shares;
    }
    return best.values.fold(0, (sum, outcomes) => sum + outcomes.values.reduce((a, b) => a > b ? a : b));
  }

  /// The answer the shares stand for, as the market page names it.
  String outcomeLabel(SharePosition position) {
    final outcomes = _marketProvider.marketDetails[position.marketId]?.outcomes ?? const <MarketOutcome>[];
    final match = outcomes.where((outcome) => outcome.index == position.outcomeIndex);
    return match.isEmpty ? position.outcomeName : match.first.label;
  }

  String marketTitle(String marketId) {
    final match = _marketProvider.markets.where((m) => m.marketId == marketId);
    if (match.isNotEmpty) return match.first.title;
    return _marketProvider.marketDetails[marketId]?.title ?? marketId;
  }

  String shortAddress(String address) {
    if (address.length <= 14) return address;
    return '${address.substring(0, 6)}…${address.substring(address.length - 4)}';
  }

  /// Reads every wallet address, because a position sits on one address only.
  Future<void> load() async {
    // A refresh keeps what the page shows until the new read lands.
    isLoading = true;
    loadError = null;
    marketsError = null;
    notifyListeners();

    try {
      addresses = await _rpc.getWalletAddresses();
    } catch (e) {
      _fail('Failed to read the wallet addresses: $e');
      return;
    }

    await _marketProvider.loadMarkets();
    // market_list carries no creator, so the market details name it.
    await _marketProvider.loadMarketPrices(refresh: true);
    marketsError = _marketProvider.error ?? _marketProvider.priceError;

    final collected = <AddressPosition>[];
    final marketIds = <String>{};
    var value = 0;

    for (final address in addresses) {
      try {
        final response = await _rpc.marketPositions(address: address);
        final holdings = UserHoldings.fromJson(response);
        for (final position in holdings.positions) {
          collected.add(AddressPosition(address, position));
          marketIds.add(position.marketId);
        }
        value += holdings.totalValueSats;
      } catch (e) {
        _fail('Failed to load the positions of $address: $e');
        return;
      }
    }

    positions = collected..sort((a, b) => b.position.currentValueSats.compareTo(a.position.currentValueSats));
    activeMarkets = marketIds.length;
    totalValueSats = value;

    isLoading = false;
    notifyListeners();
  }

  /// Ends a load on [message]. Old figures beside an error would mislead, so they go.
  void _fail(String message) {
    loadError = message;
    addresses = [];
    positions = [];
    totalValueSats = 0;
    activeMarkets = 0;
    isLoading = false;
    notifyListeners();
  }

  void openMarkets(BuildContext context) {
    AutoRouterX(context).tabsRouter.setActiveIndex(ShellTabIndex.of(TruthcoinModule()).chainTab(0));
  }

  Future<void> openMarket(String marketId, int? outcomeIndex) async {
    await openMarketsRoute(
      MarketDetailRoute(marketId: marketId, initialOutcomeIndex: outcomeIndex),
    );
  }

  @override
  void dispose() {
    _tipWatch?.dispose();
    _marketProvider.removeListener(_onProviderChange);
    super.dispose();
  }
}
