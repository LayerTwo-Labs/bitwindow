import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/market.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/providers/price_history_provider.dart';
import 'package:truthcoin/routing/open_market.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:truthcoin/widgets/market_card.dart';
import 'package:truthcoin/widgets/modern/modern_markets.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

const double _cardGap = 12;
const int _maxCardsPerRow = 4;

/// A card holds its content at this width.
const double _minCardWidth = 300;

/// The page reads the chain price series of this many markets.
const int _maxCardCharts = 24;

/// Below this width the page stacks its head and drops the list view.
const double _narrowWidth = 760;

/// Below this width the filter bar puts its topics on a second row.
const double _oneRowFilterWidth = 1000;

@RoutePage()
class MarketExplorerPage extends StatelessWidget {
  const MarketExplorerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<MarketExplorerViewModel>.reactive(
      viewModelBuilder: () => MarketExplorerViewModel(),
      onViewModelReady: (model) => model.init(),
      builder: (context, model, child) => context.sailTheme.isClassic
          ? LayoutBuilder(
              builder: (context, constraints) => _ExplorerBody(model: model, width: constraints.maxWidth),
            )
          : MarketsView(model: model),
    );
  }
}

class _ExplorerBody extends StatelessWidget {
  final MarketExplorerViewModel model;
  final double width;

  const _ExplorerBody({required this.model, required this.width});

  @override
  Widget build(BuildContext context) {
    if (SailStyleValues.phoneLayout(context) || width < _narrowWidth) {
      return QtPage(
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          children: [
            _HeaderSection(model: model),
            if (model.historyError case final error?) SailInlineError(error),
            _FilterDropdown(model: model),
            Expanded(child: _MarketGrid(model: model)),
          ],
        ),
      );
    }

    final selected = model.view == MarketView.list ? model.selectedMarket : null;
    return QtPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ExplorerHead(model: model),
          if (model.historyError case final error?) ...[
            const SizedBox(height: SailStyleValues.padding12),
            SailInlineError(error),
          ],
          const SizedBox(height: SailStyleValues.padding12),
          _FilterBar(model: model),
          const SizedBox(height: SailStyleValues.padding12),
          Expanded(
            child: model.view == MarketView.cards
                ? _MarketGrid(model: model)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: SailCard(bottomPadding: false, child: _MarketTable(model: model)),
                      ),
                      if (selected != null) ...[
                        const SizedBox(width: SailStyleValues.padding12),
                        MarketSidePanel(
                          market: selected,
                          detail: model.marketDetails[selected.marketId],
                          onClose: () => model.selectMarket(null),
                          onOpen: () => model.openMarket(selected.marketId),
                          onTradeOutcome: (index) => model.openMarket(selected.marketId, outcomeIndex: index),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// The head of the page: title, totals, search and Create market.
class _ExplorerHead extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _ExplorerHead({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, _) => SailStrip(
            lead: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SailText.primary16('Prediction Markets', bold: true),
                SailText.secondary12(
                  [
                    if (model.isLoadingPrices) 'Prices load' else 'Trade on what happens next',
                    ?model.priceError,
                  ].join(' · '),
                ),
              ],
            ),
            stats: [
              if (wide) ...[
                SailStat(label: 'Markets', value: '${model.totalMarkets}'),
                SailStat(label: 'Live', value: '${model.activeMarkets}'),
                SailStat(label: 'Traded', value: formatVolume(model.totalVolumeSats)),
              ],
            ],
            actions: [
              SizedBox(
                width: wide ? 240 : 150,
                child: _SearchField(model: model),
              ),
              SailButton(
                plainLabel: true,
                label: 'Create Market',
                icon: SailSVGAsset.plus,
                onPressed: () async => model.openCreateMarket(),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// State segments, topic chips, sort and the cards or list switch.
class _FilterBar extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _FilterBar({required this.model});

  @override
  Widget build(BuildContext context) {
    final states = Segments<MarketState?>(
      value: model.stateFilter,
      onChanged: model.onStateFilterChanged,
      items: [
        (null, 'All ${model.totalMarkets}'),
        for (final state in MarketState.values)
          if (model.countOf(state) > 0) (state, '${state.displayName} ${model.countOf(state)}'),
      ],
    );
    final topics = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: SailStyleValues.padding08,
        children: [
          for (final tag in model.availableTags)
            TopicChip(
              label: tag,
              selected: model.tagFilter == tag,
              onTap: () => model.onTagFilterChanged(model.tagFilter == tag ? null : tag),
            ),
        ],
      ),
    );
    final controls = [
      const SizedBox(width: SailStyleValues.padding12),
      SizedBox(width: 150, child: _SortDropdown(model: model)),
      const SizedBox(width: SailStyleValues.padding08),
      Segments<MarketView>(
        value: model.view,
        onChanged: model.setView,
        items: const [(MarketView.cards, 'Cards'), (MarketView.list, 'List')],
      ),
      const SizedBox(width: SailStyleValues.padding08),
      SailIconBoxButton(
        icon: SailSVGAsset.refreshCw,
        tooltip: 'Refresh',
        size: 34,
        onPressed: () async => model.loadMarkets(refresh: true),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _oneRowFilterWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: SailStyleValues.padding08,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(alignment: Alignment.centerLeft, child: states),
                  ),
                  ...controls,
                ],
              ),
              if (model.availableTags.isNotEmpty) topics,
            ],
          );
        }

        return Row(
          children: [
            Flexible(flex: 3, child: states),
            const SizedBox(width: SailStyleValues.padding12),
            Expanded(child: topics),
            ...controls,
          ],
        );
      },
    );
  }
}

/// A topic of the filter bar. The picked topic is filled.
class TopicChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const TopicChip({super.key, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return SailTappable(
      onTap: () async => onTap(),
      borderRadius: theme.chrome.radius,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? theme.colors.text : theme.colors.backgroundSecondary,
          borderRadius: theme.chrome.radius,
          border: Border.all(color: selected ? theme.colors.text : theme.colors.border),
        ),
        child: SailText.primary13(label, color: selected ? theme.colors.background : theme.colors.textSecondary),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _SearchField({required this.model});

  @override
  Widget build(BuildContext context) {
    return SailTextField(
      controller: model.searchController,
      hintText: 'Search markets',
      onChanged: model.onSearchChanged,
      prefixIcon: Padding(
        padding: const EdgeInsets.only(left: SailStyleValues.padding10),
        child: SailSVG.fromAsset(SailSVGAsset.search, width: 14, height: 14, color: SailTheme.of(context).colors.icon),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 14),
    );
  }
}

/// The name of each order of the market list.
const Map<MarketSort, String> marketSortLabels = {
  MarketSort.volume: 'Top Volume',
  MarketSort.created: 'Newest',
  MarketSort.title: 'A to Z',
};

class _SortDropdown extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _SortDropdown({required this.model});

  @override
  Widget build(BuildContext context) {
    return SailDropdownButton<MarketSort>(
      value: model.sortBy,
      items: [
        for (final MapEntry(key: sort, value: label) in marketSortLabels.entries)
          SailDropdownItem<MarketSort>(value: sort, label: label),
      ],
      onChanged: (sort) {
        if (sort != null) model.onSortChanged(sort);
      },
    );
  }
}

/// One filter dropdown: All, each tag, and each market state.
class _FilterDropdown extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _FilterDropdown({required this.model});

  @override
  Widget build(BuildContext context) {
    return SailDropdownButton<MarketFilter>(
      value: model.filter,
      items: [
        const SailDropdownItem<MarketFilter>(value: MarketFilter.all, label: 'All'),
        for (final tag in model.availableTags) SailDropdownItem<MarketFilter>(value: MarketFilter.tag(tag), label: tag),
        for (final state in MarketState.values)
          SailDropdownItem<MarketFilter>(value: MarketFilter.state(state), label: state.displayName),
      ],
      onChanged: (filter) {
        if (filter != null) model.onFilterChanged(filter);
      },
    );
  }
}

/// The All, tag or state filter of the market list.
class MarketFilter {
  final String? tag;
  final MarketState? state;

  const MarketFilter._() : tag = null, state = null;

  static const all = MarketFilter._();
  const MarketFilter.tag(String this.tag) : state = null;
  const MarketFilter.state(MarketState this.state) : tag = null;

  @override
  bool operator ==(Object other) => other is MarketFilter && other.tag == tag && other.state == state;

  @override
  int get hashCode => Object.hash(tag, state);
}

SailStatusTone marketTone(MarketState state) => switch (state) {
  MarketState.trading => SailStatusTone.success,
  MarketState.ossified => SailStatusTone.neutral,
  MarketState.cancelled || MarketState.invalid => SailStatusTone.error,
};

/// The outcomes of [detail] in display order.
List<MarketOutcome> sortedOutcomes(MarketData? detail) =>
    [...?detail?.outcomes]..sort((a, b) => a.displayIndex.compareTo(b.displayIndex));

/// The Yes outcome of a two-outcome market, else the last.
MarketOutcome? yesOutcome(List<MarketOutcome> outcomes) {
  if (outcomes.length != 2) return null;
  return outcomes.firstWhere((o) => o.label.toLowerCase() == 'yes', orElse: () => outcomes.last);
}

/// The outcome a market leads with: Yes, or else the likeliest.
MarketOutcome? leadOutcome(List<MarketOutcome> outcomes) => outcomes.isEmpty
    ? null
    : yesOutcome(outcomes) ?? ([...outcomes]..sort((a, b) => b.currentPrice.compareTo(a.currentPrice))).first;

/// The two price lines of a market row.
(String, String) priceLines(List<MarketOutcome> outcomes) {
  if (outcomes.isEmpty) return ('price loads', '');
  if (outcomes.length == 2) {
    final yes = yesOutcome(outcomes)!;
    final no = outcomes.firstWhere((o) => o != yes);
    return ('${yes.label} ${formatChance(yes.currentPrice)}', '${no.label} ${formatChance(no.currentPrice)}');
  }
  final byPrice = [...outcomes]..sort((a, b) => b.currentPrice.compareTo(a.currentPrice));
  String label(MarketOutcome o) => '${o.label} ${formatChance(o.currentPrice)}';
  final first = byPrice.take(2).map(label).join(' · ');
  final rest = byPrice.skip(2).take(1).map(label).toList();
  if (byPrice.length > 3) rest.add(moreOutcomesText(byPrice.length - 3));
  return (first, rest.join(' · '));
}

String marketMetaLine(MarketSummary market, MarketData? detail) {
  return ['${market.outcomeCount} outcomes', ...?detail?.tags.take(2)].join(' · ');
}

/// The "…" items of a market: Buy each side of a live two-outcome market, and Trade.
List<SailMenuEntity> marketMenuItems(
  MarketSummary market,
  MarketData? detail, {
  required VoidCallback onTrade,
  required void Function(int outcomeIndex) onTradeOutcome,
}) {
  final outcomes = sortedOutcomes(detail);
  final yes = yesOutcome(outcomes);
  return [
    if (market.isTrading && yes != null) ...[
      menuItem('Buy ${yes.label}', () => onTradeOutcome(yes.index)),
      for (final no in outcomes.where((o) => o != yes)) menuItem('Buy ${no.label}', () => onTradeOutcome(no.index)),
    ],
    menuItem('Trade', onTrade),
  ];
}

class _MarketTable extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _MarketTable({required this.model});

  @override
  Widget build(BuildContext context) {
    if (model.isLoading && model.markets.isEmpty) {
      return Center(
        child: SailSkeletonizer(
          enabled: true,
          description: 'Markets load',
          child: SailText.primary15('Markets load'),
        ),
      );
    }

    if (model.marketError != null) {
      return _ListMessage(
        message: model.marketError!,
        action: 'Try Again',
        onAction: () => unawaited(model.loadMarkets(refresh: true)),
      );
    }

    if (model.markets.isEmpty) {
      return model.hasFilter
          ? _ListMessage(message: 'No market matches the filter', action: 'Clear Filters', onAction: model.clearFilters)
          : _ListMessage(
              message: 'No market yet',
              action: 'Create the First Market',
              onAction: () => unawaited(model.openCreateMarket()),
            );
    }

    final markets = model.markets;
    return SailTable(
      getRowId: (index) => markets[index].marketId,
      cellHeight: 56,
      selectedRowId: model.selectedMarket?.marketId,
      onRowTap: (id) => model.selectMarket(id),
      onDoubleTap: (id) => model.openMarket(id),
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Market'),
        SailTableHeaderCell(name: 'Prices'),
        SailTableHeaderCell(name: 'Volume', alignment: Alignment.centerRight),
        SailTableHeaderCell(name: 'Status'),
      ],
      contextMenuItems: (id) {
        final market = markets.firstWhere((m) => m.marketId == id);
        return marketMenuItems(
          market,
          model.marketDetails[id],
          onTrade: () => model.openMarket(id),
          onTradeOutcome: (index) => model.openMarket(id, outcomeIndex: index),
        );
      },
      rowBuilder: (context, row, selected) {
        final market = markets[row];
        final detail = model.marketDetails[market.marketId];
        final (first, second) = priceLines(sortedOutcomes(detail));
        return [
          SailTableCell(
            value: market.title,
            child: _TwoLines(market.title, marketMetaLine(market, detail)),
          ),
          SailTableCell(value: first, child: second.isEmpty ? null : _TwoLines(first, second)),
          SailTableCell(value: formatVolume(market.volumeSats), alignment: Alignment.centerRight),
          SailTableCell(
            value: market.marketState.displayName,
            child: StatusDotCell(
              label: market.marketState.displayName,
              tone: marketTone(market.marketState),
            ),
          ),
        ];
      },
      rowCount: markets.length,
    );
  }
}

/// A value of a list row with a second line under it.
class _TwoLines extends StatelessWidget {
  final String value;
  final String secondary;

  const _TwoLines(this.value, this.secondary);

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary13(value, maxLines: 1),
        const SizedBox(height: 1),
        SailText.primary12(secondary, color: SailTheme.of(context).colors.textSecondary, maxLines: 1),
      ],
    );
  }
}

/// The 380 px panel of the selected market: its leading price, one trade button and its numbers.
class MarketSidePanel extends StatelessWidget {
  final MarketSummary market;
  final MarketData? detail;
  final VoidCallback onClose;
  final VoidCallback onOpen;
  final void Function(int outcomeIndex) onTradeOutcome;

  const MarketSidePanel({
    super.key,
    required this.market,
    required this.detail,
    required this.onClose,
    required this.onOpen,
    required this.onTradeOutcome,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final outcomes = sortedOutcomes(detail);
    final lead = leadOutcome(outcomes);

    return SailSidePanel(
      title: 'Market',
      menuItems: () => marketMenuItems(market, detail, onTrade: onOpen, onTradeOutcome: onTradeOutcome),
      onClose: () async => onClose(),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailText.primary15(market.title, bold: true),
          if (lead != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary24(formatChance(lead.currentPrice), bold: true),
                SailText.secondary15(lead.label),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: SailStatusPill(
              label: market.marketState.displayName,
              tone: marketTone(market.marketState),
            ),
          ),
          SailButton(
            label: market.isTrading && lead != null ? 'Buy ${lead.label} ${formatChance(lead.currentPrice)}' : 'Trade',
            onPressed: () async => market.isTrading && lead != null ? onTradeOutcome(lead.index) : onOpen(),
          ),
          if (outcomes.isNotEmpty) ...[
            const SailDetailHeading('Outcome Prices'),
            SailDetailGroup(
              fill: SailDetailFill.canvas,
              children: [
                for (final outcome in outcomes)
                  SailDetailLine(wrap: true, label: outcome.label, value: formatChance(outcome.currentPrice)),
              ],
            ),
          ],
          const SailDetailHeading('Market'),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailDetailLine(wrap: true, label: 'Outcomes', value: '${market.outcomeCount}'),
              if (detail != null) SailDetailLine(wrap: true, label: 'Trading Fee', value: detail!.tradingFeePercent),
              SailDetailLine(wrap: true, label: 'Volume', value: formatter.formatSats(market.volumeSats)),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderSection extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _HeaderSection({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) => SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          SailColumn(
            spacing: SailStyleValues.padding04,
            children: [
              SailText.primary24('Prediction Markets', bold: true),
              SailText.secondary12(
                '${model.totalMarkets} markets  ·  ${model.activeMarkets} live  ·  '
                '${formatter.formatBTC(model.totalVolumeBTC)} traded',
              ),
            ],
          ),
          Wrap(
            spacing: SailStyleValues.padding08,
            runSpacing: SailStyleValues.padding08,
            children: [
              SizedBox(width: 180, child: _SearchField(model: model)),
              SizedBox(width: 150, child: _SortDropdown(model: model)),
              SailButton(
                plainLabel: true,
                label: 'Create Market',
                icon: SailSVGAsset.plus,
                onPressed: () async => model.openCreateMarket(),
              ),
              SailRowMenuButton(
                items: () => [menuItem('Refresh', () => unawaited(model.loadMarkets(refresh: true)))],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What the list shows in place of markets: a message and one way forward.
class _ListMessage extends StatelessWidget {
  final String message;
  final String action;
  final VoidCallback onAction;

  const _ListMessage({required this.message, required this.action, required this.onAction});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SailColumn(
        spacing: SailStyleValues.padding16,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SailText.secondary15(message),
          SailButton(
            plainLabel: true,
            label: action,
            variant: ButtonVariant.secondary,
            onPressed: () async => onAction(),
          ),
        ],
      ),
    );
  }
}

final _placeholderMarket = MarketSummary.fromJson({
  'market_id': '',
  'title': 'A market title that takes up about two lines of a card',
  'outcome_count': 2,
  'state': 'trading',
});

class _MarketGrid extends StatelessWidget {
  final MarketExplorerViewModel model;

  const _MarketGrid({required this.model});

  @override
  Widget build(BuildContext context) {
    final loading = model.isLoading && model.markets.isEmpty;

    if (!loading && model.marketError != null) {
      return _ListMessage(
        message: model.marketError!,
        action: 'Try Again',
        onAction: () => unawaited(model.loadMarkets(refresh: true)),
      );
    }

    if (!loading && model.markets.isEmpty) {
      return model.hasFilter
          ? _ListMessage(message: 'No market matches the filter', action: 'Clear Filters', onAction: model.clearFilters)
          : _ListMessage(
              message: 'No market yet',
              action: 'Create the First Market',
              onAction: () => unawaited(model.openCreateMarket()),
            );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final fit = ((constraints.maxWidth + _cardGap) / (_minCardWidth + _cardGap)).floor();
        final columns = fit.clamp(1, _maxCardsPerRow);

        return SailSkeletonizer(
          enabled: loading,
          description: 'Markets load',
          child: GridView.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisExtent: MarketCard.height,
              crossAxisSpacing: _cardGap,
              mainAxisSpacing: _cardGap,
            ),
            itemCount: loading ? columns * 2 : model.markets.length,
            itemBuilder: (context, index) {
              if (loading) {
                return MarketCard(market: _placeholderMarket, detail: null, onTap: () {}, onTradeOutcome: (_) {});
              }
              final market = model.markets[index];
              return MarketCard(
                market: market,
                detail: model.marketDetails[market.marketId],
                history: model.historyOf(market),
                dayChange: model.dayChangeOf(market),
                onTap: () => model.openMarket(market.marketId),
                onTradeOutcome: (outcomeIndex) => model.openMarket(market.marketId, outcomeIndex: outcomeIndex),
              );
            },
          ),
        );
      },
    );
  }
}

class MarketExplorerViewModel extends BaseViewModel {
  final MarketProvider _marketProvider = GetIt.I.get<MarketProvider>();
  final TextEditingController searchController = TextEditingController();

  /// Live markets come first, each group in the picked order.
  List<MarketSummary> get markets {
    final all = _marketProvider.filteredMarkets;
    return [...all.where((m) => m.isTrading), ...all.where((m) => !m.isTrading)];
  }

  Map<String, MarketData> get marketDetails => _marketProvider.marketDetails;
  bool get isLoading => _marketProvider.isLoading;
  bool get isLoadingPrices => _marketProvider.isLoadingPrices;
  String? get marketError => _marketProvider.error;
  String? get priceError => _marketProvider.priceError;
  String get searchQuery => _marketProvider.searchQuery;
  MarketState? get stateFilter => _marketProvider.stateFilter;
  String? get tagFilter => _marketProvider.tagFilter;
  List<String> get availableTags => _marketProvider.availableTags;
  MarketSort get sortBy => _marketProvider.sortBy;

  MarketFilter get filter => tagFilter != null
      ? MarketFilter.tag(tagFilter!)
      : stateFilter != null
      ? MarketFilter.state(stateFilter!)
      : MarketFilter.all;

  MarketView get view => _marketProvider.view;
  void setView(MarketView view) => _marketProvider.setView(view);

  bool get hasFilter => stateFilter != null || tagFilter != null || _marketProvider.searchQuery.isNotEmpty;

  int countOf(MarketState state) => _marketProvider.markets.where((m) => m.marketState == state).length;

  PriceHistoryProvider? get _history =>
      GetIt.I.isRegistered<PriceHistoryProvider>() ? GetIt.I.get<PriceHistoryProvider>() : null;

  /// The outcome a card leads with: Yes, or else the likeliest.
  String? _leadKey(MarketSummary market) {
    final lead = leadOutcome(sortedOutcomes(marketDetails[market.marketId]));
    return lead == null ? null : '${market.marketId}:${lead.index}';
  }

  List<PricePoint> historyOf(MarketSummary market) {
    final key = _leadKey(market);
    return key == null ? const [] : _history?.seriesFor(key, range: PriceRange.week) ?? const [];
  }

  double? dayChangeOf(MarketSummary market) {
    final key = _leadKey(market);
    return key == null ? null : _history?.dayChangePoints(key);
  }

  String? _selectedId;

  /// The market of the side panel, while it is in the list.
  MarketSummary? get selectedMarket => markets.where((m) => m.marketId == _selectedId).firstOrNull;

  void selectMarket(String? marketId) {
    _selectedId = marketId;
    notifyListeners();
  }

  void onFilterChanged(MarketFilter filter) {
    _marketProvider.setTagFilter(filter.tag);
    _marketProvider.setStateFilter(filter.state);
  }

  int get totalMarkets => _marketProvider.markets.length;
  int get activeMarkets => _marketProvider.markets.where((m) => m.isTrading).length;
  int get totalVolumeSats => _marketProvider.markets.fold(0, (sum, m) => sum + m.volumeSats);
  double get totalVolumeBTC => _marketProvider.markets.fold(0.0, (sum, m) => sum + satoshiToBTC(m.volumeSats));

  /// A new market shows only after the block that confirms it.
  SidechainTipWatch? _tipWatch;

  void init() {
    _marketProvider.addListener(_onProviderChange);
    _history?.addListener(_onProviderChange);
    _tipWatch = SidechainTipWatch(SidechainType.SIDECHAIN_TYPE_TRUTHCOIN, () => unawaited(loadMarkets(refresh: true)));
    // The load notifies the market page too, and that page still listens
    // while the back button builds this page.
    WidgetsBinding.instance.addPostFrameCallback((_) => loadMarkets());
  }

  void _onProviderChange() {
    notifyListeners();
  }

  Future<void> loadMarkets({bool refresh = false}) async {
    await _marketProvider.loadMarkets();
    await _marketProvider.loadMarketPrices(refresh: refresh);
    await _loadHistories();
  }

  /// Why the price series of some markets did not load.
  String? historyError;

  /// The chain price series of the first markets on the page, for the card charts.
  Future<void> _loadHistories() async {
    final history = _history;
    if (history == null) return;
    final rpc = GetIt.I.get<TruthcoinRPC>();
    final failed = <String>[];
    String? firstError;
    for (final market in markets.where((m) => m.isTrading).take(_maxCardCharts)) {
      try {
        await history.loadFromNode(rpc, market.marketId);
      } catch (e) {
        failed.add(market.marketId);
        firstError ??= extractConnectException(e);
      }
    }
    historyError = failed.isEmpty
        ? null
        : 'Failed to load the price history of ${failed.length} market${failed.length == 1 ? '' : 's'}: $firstError';
    notifyListeners();
  }

  void onSearchChanged(String query) {
    _marketProvider.setSearchQuery(query);
  }

  void onStateFilterChanged(MarketState? state) {
    _marketProvider.setStateFilter(state);
  }

  void onTagFilterChanged(String? tag) {
    _marketProvider.setTagFilter(tag);
  }

  void clearFilters() {
    searchController.clear();
    _marketProvider.setSearchQuery('');
    _marketProvider.setStateFilter(null);
    _marketProvider.setTagFilter(null);
  }

  void onSortChanged(MarketSort sort) {
    _marketProvider.setSort(sort, ascending: sort == MarketSort.title);
  }

  Future<void> openMarket(String marketId, {int? outcomeIndex}) async {
    await openMarketsRoute(
      MarketDetailRoute(marketId: marketId, initialOutcomeIndex: outcomeIndex),
    );
  }

  Future<void> openCreateMarket() async {
    await openMarketsRoute(const MarketCreationRoute());
    // A new market carries no price yet, so the grid reads the list again.
    await loadMarkets();
  }

  @override
  void dispose() {
    _tipWatch?.dispose();
    _marketProvider.removeListener(_onProviderChange);
    _history?.removeListener(_onProviderChange);
    searchController.dispose();
    super.dispose();
  }
}
