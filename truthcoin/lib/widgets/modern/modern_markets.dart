import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/address_position.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/models/market.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/pages/market_explorer_page.dart';
import 'package:truthcoin/providers/voting_provider.dart';
import 'package:truthcoin/routing/open_market.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:truthcoin/widgets/market_card.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

/// The Markets page: the open markets, the closed ones, and the other pages of the chain.
class MarketsView extends StatefulWidget {
  final MarketExplorerViewModel model;

  const MarketsView({super.key, required this.model});

  @override
  State<MarketsView> createState() => _MarketsViewState();
}

class _MarketsViewState extends State<MarketsView> {
  MarketExplorerViewModel get _model => widget.model;

  @override
  void initState() {
    super.initState();
    // The query outlives this page, so the field shows it.
    _model.searchController
      ..text = _model.searchQuery
      ..addListener(_onQuery);
  }

  @override
  void dispose() {
    _model.searchController.removeListener(_onQuery);
    super.dispose();
  }

  void _onQuery() => _model.onSearchChanged(_model.searchController.text);

  List<SailMenuEntity> _menu(BuildContext context) => [
    menuItem('Refresh', () => unawaited(_model.loadMarkets(refresh: true))),
    const SailMenuItemDivider(),
    _filterItem('All ${_model.totalMarkets}', _model.stateFilter == null, () => _model.onStateFilterChanged(null)),
    for (final state in MarketState.values)
      if (_model.countOf(state) > 0)
        _filterItem(
          '${state.displayName} ${_model.countOf(state)}',
          _model.stateFilter == state,
          () => _model.onStateFilterChanged(state),
        ),
    if (_model.availableTags.isNotEmpty) const SailMenuItemDivider(),
    for (final tag in _model.availableTags)
      _filterItem(tag, _model.tagFilter == tag, () => _model.onTagFilterChanged(_model.tagFilter == tag ? null : tag)),
    const SailMenuItemDivider(),
    for (final MapEntry(key: sort, value: label) in marketSortLabels.entries)
      _filterItem(label, _model.sortBy == sort, () => _model.onSortChanged(sort)),
  ];

  static SailMenuItem _filterItem(String label, bool active, VoidCallback onSelected) => SailMenuItem(
    onSelected: onSelected,
    child: SailText.primary12(label, bold: active),
  );

  List<Widget> _lists() {
    final markets = _model.markets;
    if (_model.marketError case final error? when !(_model.isLoading && markets.isEmpty)) {
      return [
        ModernMessageCard(
          error,
          error: true,
          action: 'Try Again',
          onAction: () => _model.loadMarkets(refresh: true),
        ),
      ];
    }
    if (markets.isEmpty && !_model.isLoading) {
      return [
        _model.hasFilter
            ? ModernMessageCard(
                'No market matches the filter',
                action: 'Clear Filters',
                onAction: () async => _model.clearFilters(),
              )
            : ModernMessageCard(
                'No market yet',
                action: 'Create the First Market',
                onAction: _model.openCreateMarket,
              ),
      ];
    }
    final open = markets.where((market) => market.isTrading).toList();
    final closed = markets.where((market) => !market.isTrading).toList();
    final error = [?_model.priceError, ?_model.historyError].join('\n');
    final formatter = GetIt.I.get<FormatterProvider>();
    return [
      if (open.isNotEmpty || markets.isEmpty)
        ModernListSliver(
          title: 'Open Markets',
          trailing: markets.isEmpty
              ? null
              : ModernText(
                  _model.isLoadingPrices ? 'Prices load' : 'Traded ${formatter.formatSats(_model.totalVolumeSats)}',
                  size: 14,
                  color: SailTheme.of(context).colors.textSecondary,
                ),
          error: error.isEmpty ? null : error,
          loadingText: markets.isEmpty ? 'Markets load' : null,
          emptyText: '',
          itemCount: open.length,
          itemBuilder: (context, i) => _MarketRow(market: open[i], model: _model),
        ),
      if (closed.isNotEmpty)
        ModernListSliver(
          title: 'Closed Markets',
          error: open.isNotEmpty || error.isEmpty ? null : error,
          emptyText: '',
          itemCount: closed.length,
          itemBuilder: (context, i) => _MarketRow(market: closed[i], model: _model),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => QtPage(
    child: ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) => ModernToolPage(
        title: 'Markets',
        search: ModernSearch(_model.searchController, 'Search markets'),
        menuItems: _menu,
        pills: [
          if (_model.stateFilter case final state?)
            ModernFilterPill(state.displayName, onClear: () => _model.onStateFilterChanged(null)),
          if (_model.tagFilter case final tag?) ModernFilterPill(tag, onClear: () => _model.onTagFilterChanged(null)),
        ],
        children: (context) => [
          ..._lists(),
          _OtherActions(onCreate: _model.openCreateMarket),
        ],
      ),
    ),
  );
}

class _MarketRow extends StatelessWidget {
  final MarketSummary market;
  final MarketExplorerViewModel model;

  const _MarketRow({required this.market, required this.model});

  @override
  Widget build(BuildContext context) {
    final detail = model.marketDetails[market.marketId];
    final lead = leadOutcome(sortedOutcomes(detail));
    final expected = lead == null ? null : detail?.scale?.scaleValue(lead.currentPrice);
    final change = model.dayChangeOf(market);
    return GestureDetector(
      onSecondaryTapUp: (_) => openRowMenu(
        context,
        marketMenuItems(
          market,
          detail,
          onTrade: () => model.openMarket(market.marketId),
          onTradeOutcome: (index) => model.openMarket(market.marketId, outcomeIndex: index),
        ),
      ),
      child: ModernRow(
        key: ValueKey('market_${market.marketId}'),
        icon: SailSVGAsset.scale,
        title: market.title,
        titleLines: 2,
        subtitle: [
          if (!market.isTrading) market.marketState.displayName,
          'Volume ${GetIt.I.get<FormatterProvider>().formatSats(market.volumeSats)}',
          if (change != null && change.abs() >= 1) '${formatChange(change)} today',
          marketMetaLine(market, detail),
        ].join(' · '),
        trailing: lead == null
            ? null
            : expected == null
            ? ModernAmount(formatChance(lead.currentPrice), lead.label, chevron: true)
            : ModernAmount(formatScaleValue(expected), 'expected', chevron: true),
        onTap: () => model.openMarket(market.marketId),
      ),
    );
  }
}

/// The rows to Create market, Portfolio, Voting and Channels, with what waits in each.
class _OtherActions extends StatelessWidget {
  final Future<void> Function() onCreate;

  const _OtherActions({required this.onCreate});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ChainSummaryModel>.reactive(
    viewModelBuilder: ChainSummaryModel.new,
    onViewModelReady: (model) => model.init(),
    builder: (context, model, _) => ModernCard(
      title: 'Other Actions',
      child: Column(
        children: [
          ModernRow(
            key: const ValueKey('markets_create'),
            icon: SailSVGAsset.plus,
            title: 'Create Market',
            subtitle: 'Ask a question that voters can settle',
            onTap: onCreate,
          ),
          ModernRow(
            key: const ValueKey('markets_portfolio'),
            icon: SailSVGAsset.coins,
            title: 'Portfolio',
            subtitle: model.positionsText,
            trailing: model.hasPositions ? satsAmount(model.positionsValue) : null,
            onTap: () => openHomeTab(const PortfolioRoute()),
          ),
          ModernRow(
            key: const ValueKey('markets_voting'),
            icon: SailSVGAsset.badgeCheck,
            accent: model.openDecisions > 0,
            title: 'Voting',
            subtitle: model.votingText,
            onTap: () => openHomeTab(const VotingDashboardRoute()),
          ),
          ModernRow(
            key: const ValueKey('markets_channels'),
            icon: SailSVGAsset.arrowRightLeft,
            title: 'Channels',
            subtitle: model.channelsText,
            onTap: () => openHomeTab(const ChannelsRoute()),
          ),
        ],
      ),
    ),
  );
}

/// What the wallet holds and what waits for it on the chain, in one line for each page.
class ChainSummaryModel extends BaseViewModel {
  final TruthcoinRPC _rpc = GetIt.I.get<TruthcoinRPC>();
  VotingProvider? get _voting => GetIt.I.isRegistered<VotingProvider>() ? GetIt.I.get<VotingProvider>() : null;

  List<AddressPosition>? _positions;
  int positionsValue = 0;
  String? _positionsError;
  List<OwnChannel>? _channels;
  String? _channelsError;
  SidechainTipWatch? _tipWatch;

  bool get hasPositions => _positions?.isNotEmpty ?? false;

  String get positionsText =>
      _positionsError ??
      switch (_positions) {
        null => 'Positions load',
        final positions when positions.isEmpty => 'You hold no share yet',
        final positions => plural(positions.length, 'open position'),
      };

  /// The decisions of the open period with no answer, while no ballot of it is sealed.
  int get openDecisions {
    final voting = _voting;
    final period = voting?.currentPeriod;
    if (voting == null || period == null || !period.isActive) return 0;
    if (voting.sealedBallots.any((ballot) => ballot.$1 == period.periodId)) return 0;
    return voting.pendingDecisions.length;
  }

  String get votingText {
    final count = openDecisions;
    return _voting?.error ?? (count == 0 ? 'No decision waits for your answer' : _waiting(count));
  }

  static String _waiting(int count) => '${plural(count, 'decision')} wait${count == 1 ? 's' : ''} for your answer';

  String get channelsText {
    final channels = _channels;
    if (_channelsError case final error?) return error;
    if (channels == null) return 'Channels load';
    if (channels.isEmpty) return 'No channel yet';
    final open = channels.where((channel) => channel.status == ChannelStatus.open).length;
    final closing = channels.where((channel) => channel.status == ChannelStatus.closing).length;
    return ['$open open', if (closing > 0) '$closing closing'].join(' · ');
  }

  void init() {
    _voting?.addListener(notifyListeners);
    _tipWatch = SidechainTipWatch(SidechainType.SIDECHAIN_TYPE_TRUTHCOIN, () => unawaited(load()));
    // The voting provider tells its other pages of the load, and they may still build.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(load()));
  }

  Future<void> load() => Future.wait([_loadPositions(), _loadChannels(), _loadVoting()]);

  Future<void> _loadPositions() async {
    try {
      final read = await readPositions(_rpc, await _rpc.getWalletAddresses());
      _positions = read.positions;
      positionsValue = read.valueSats;
      _positionsError = null;
    } on PositionsUnread catch (e) {
      _positionsError = e.message;
    } catch (e) {
      _positionsError = 'Failed to read the wallet addresses: ${extractConnectException(e)}';
    }
    if (_positionsError != null) _positions = null;
    notifyListeners();
  }

  Future<void> _loadChannels() async {
    try {
      _channels = OwnChannel.listFromJson(await _rpc.channelListMine());
      _channelsError = null;
    } catch (e) {
      _channelsError = 'Failed to load the channels: ${extractConnectException(e)}';
    }
    notifyListeners();
  }

  Future<void> _loadVoting() async {
    await _voting?.loadSlotStatus();
    await _voting?.loadCurrentPeriod();
  }

  @override
  void dispose() {
    _voting?.removeListener(notifyListeners);
    _tipWatch?.dispose();
    super.dispose();
  }
}
