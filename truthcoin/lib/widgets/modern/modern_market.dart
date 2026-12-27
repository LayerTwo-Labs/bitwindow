import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/address_position.dart';
import 'package:truthcoin/models/market.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/pages/market_detail_page.dart';
import 'package:truthcoin/pages/tabs/portfolio_page.dart';
import 'package:truthcoin/providers/price_history_provider.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:truthcoin/widgets/market_card.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart';
import 'package:truthcoin/widgets/price_chart.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

/// The price of one share, such as "0.63 sats".
String sharePrice(double price) => '${price.toStringAsFixed(2)} ${activeTicker.subunit}';

/// Opens the trade panel of [model] beside the page.
Future<void> showTradePanel(BuildContext context, MarketDetailViewModel model) => ModernColumns.show(
  context,
  ofWallet: true,
  id: 'trade',
  toggle: false,
  phonePage: true,
  (context, close) => TradePanel(model: model, close: close),
);

/// The page of one market: its price, outcomes, positions and rules, with the trade panel beside it.
class MarketDetailView extends StatefulWidget {
  final MarketDetailViewModel model;

  const MarketDetailView({super.key, required this.model});

  @override
  State<MarketDetailView> createState() => _MarketDetailViewState();
}

class _MarketDetailViewState extends State<MarketDetailView> {
  bool _opened = false;

  MarketDetailViewModel get _model => widget.model;

  /// Opens the trade panel once: beside a wide page, or for an outcome that the user picked to trade.
  void _openOnce(BuildContext context) {
    if (_opened) return;
    _opened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if (roomForPanel(context) || _model.initialOutcomeIndex != null) {
        unawaited(showTradePanel(context, _model));
      }
    });
  }

  List<Widget> _cards(BuildContext context, MarketData market) {
    final matching = _model.matchingOutcomes;
    final outcomes = matching.length == 2 && !_model.hasQuestions ? yesFirst(matching) : matching;
    final hidden = _model.orderedOutcomes.length - outcomes.length;
    return [
      _PriceCard(model: _model, market: market),
      if (_model.hasQuestions) _QuestionsCard(model: _model),
      ModernListSliver(
        title: 'Outcomes',
        emptyText: 'The node reports no outcome price.',
        itemCount: outcomes.length + (hidden > 0 ? 1 : 0),
        itemBuilder: (context, i) => i == outcomes.length
            ? ModernGreyText('$hidden outcome${hidden == 1 ? '' : 's'} hidden by your picks.')
            : _OutcomeRow(model: _model, outcome: outcomes[i]),
      ),
      _PositionsCard(model: _model),
      _RulesCard(model: _model, market: market),
      _FactsCard(market: market),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final market = _model.market;
    return QtPage(
      child: ListenableBuilder(
        listenable: GetIt.I.get<FormatterProvider>(),
        builder: (context, _) => ModernToolPage(
          title: market?.title ?? 'Market',
          titleLines: 3,
          onBack: () async => AutoRouter.of(context).replaceAll([const MarketExplorerRoute()]),
          actions: (context) => [
            Builder(
              builder: (context) => ModernRoundButton(
                key: const ValueKey('market_menu'),
                icon: SailSVGAsset.menu,
                tooltip: 'More Actions',
                onTap: () => openRowMenu(context, [
                  menuItem('Refresh', () => unawaited(_model.load())),
                  if (market != null) menuItem('Trade', () => unawaited(showTradePanel(context, _model))),
                  if (_model.canAddLiquidity)
                    menuItem('Add Liquidity', () => unawaited(showLiquidityPanel(context, _model))),
                ]),
              ),
            ),
          ],
          children: (context) {
            if (_model.isLoading) {
              return const [ModernCard(child: ModernSkeletonRows(description: 'Market loads'))];
            }
            if (market == null) {
              return [
                ModernMessageCard(
                  _model.marketError ?? 'Market not found',
                  error: true,
                  action: 'Try Again',
                  onAction: _model.load,
                ),
              ];
            }
            _openOnce(context);
            return _cards(context, market);
          },
        ),
      ),
    );
  }
}

/// The price of the selected outcome, with the line of its history.
class _PriceCard extends StatefulWidget {
  final MarketDetailViewModel model;
  final MarketData market;

  const _PriceCard({required this.model, required this.market});

  @override
  State<_PriceCard> createState() => _PriceCardState();
}

class _PriceCardState extends State<_PriceCard> {
  PriceRange _range = PriceRange.week;
  PricePoint? _hovered;

  @override
  Widget build(BuildContext context) {
    final history = GetIt.I.get<PriceHistoryProvider>();
    final model = widget.model;
    final lead = model.chartOutcome;
    if (lead == null) {
      return const ModernCard(child: ModernEmpty('The node reports no outcome price.'));
    }
    final scale = lead.coordinates.firstOrNull == 1 ? widget.market.scale : null;
    final key = '${widget.market.marketId}:${lead.index}';
    return ModernCard(
      child: ListenableBuilder(
        listenable: history,
        builder: (context, _) {
          final hovered = _hovered;
          final price = hovered?.price ?? lead.currentPrice;
          final change = history.dayChangePoints(key);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ModernBigValue(
                scale == null ? formatChance(price) : formatScaleValue(scale.scaleValue(price) ?? 0),
                detail: [
                  [
                    scale == null ? lead.label : 'Expected',
                    'Volume ${GetIt.I.get<FormatterProvider>().formatSats(widget.market.totalVolumeSats)}',
                  ].join(' · '),
                  hovered != null
                      ? DateFormat.MMMd().add_Hm().format(hovered.at)
                      : [
                          if (change != null && change.abs() >= 1) '${formatChange(change)} today',
                          model.tradeAge,
                        ].join(' · '),
                ].join('\n'),
              ),
              PriceChart(
                key: ValueKey(_range),
                plain: true,
                height: 180,
                points: history.seriesFor(key, range: _range),
                color: SailTheme.of(context).colors.orange,
                onHover: (point) => setState(() => _hovered = point),
              ),
              const SizedBox(height: 20),
              ModernPillTabs(
                labels: [for (final range in PriceRange.values) range.label],
                selected: _range.index,
                onChanged: (index) => setState(() {
                  _range = PriceRange.values[index];
                  _hovered = null;
                }),
              ),
              if (model.priceHistoryError case final error?) ModernCardError(error),
            ],
          );
        },
      ),
    );
  }
}

/// The questions of a market with more than one decision. Each answer narrows the outcomes.
class _QuestionsCard extends StatelessWidget {
  static const int _any = -1;

  final MarketDetailViewModel model;

  const _QuestionsCard({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Pick Your Outcome',
    trailing: ModernLink('Clear', onTap: () async => model.clearPicks()),
    child: ModernFields(
      children: [
        for (final (i, question) in model.questions.indexed)
          ModernSelect<int>(
            label: question.name,
            options: {
              _any: 'Any Answer',
              for (final (answer, option) in question.options.indexed) answer: option,
            },
            selected: model.picks[i] ?? _any,
            onChanged: (answer) => model.setPick(i, answer == _any ? null : answer),
          ),
        ModernText(
          '${model.matchingOutcomes.length} of ${model.orderedOutcomes.length} outcomes match',
          size: 14,
          color: SailTheme.of(context).colors.textSecondary,
        ),
      ],
    ),
  );
}

/// One outcome: its volume and price. A tap selects it to trade.
class _OutcomeRow extends StatelessWidget {
  final MarketDetailViewModel model;
  final MarketOutcome outcome;

  const _OutcomeRow({required this.model, required this.outcome});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final selected = model.selectedOutcome?.index == outcome.index;
    return SelectionContainer.disabled(
      child: Semantics(
        button: true,
        selected: selected,
        child: SailTappable(
          key: ValueKey('outcome_${outcome.index}'),
          onTap: () async {
            model.selectOutcome(outcome);
            await showTradePanel(context, model);
          },
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ModernText(outcome.label, maxLines: 2),
                      ModernText(
                        'Volume ${GetIt.I.get<FormatterProvider>().formatSats(outcome.volumeSats)}',
                        size: 14,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                ),
                ModernText(formatChance(outcome.currentPrice)),
                SizedBox.square(
                  dimension: 16,
                  child: selected ? SailSVG.fromAsset(SailSVGAsset.check, color: colors.text) : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The shares that the wallet holds in this market. A tap sells them.
class _PositionsCard extends StatelessWidget {
  final MarketDetailViewModel model;

  const _PositionsCard({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Your Positions in This Market',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (model.positionsError case final error?)
          ModernCardError(error)
        else if (model.positions.isEmpty)
          const ModernEmpty('This wallet holds no share of this market.'),
        for (final holder in model.positions) _PositionRow(model: model, holder: holder),
      ],
    ),
  );
}

class _PositionRow extends StatelessWidget {
  final MarketDetailViewModel model;
  final AddressPosition holder;

  const _PositionRow({required this.model, required this.holder});

  @override
  Widget build(BuildContext context) {
    final position = holder.position;
    final formatter = GetIt.I.get<FormatterProvider>();
    final colors = SailTheme.of(context).colors;
    final phone = SailStyleValues.phoneLayout(context);
    return ModernRow(
      key: ValueKey('position_${holder.address}_${position.outcomeIndex}'),
      icon: phone ? null : SailSVGAsset.coins,
      title: '${formatShares(position.shares)} ${position.outcomeName} shares',
      titleLines: 2,
      subtitle: 'Average price ${sharePrice(position.avgPurchasePrice)} · ${shortAddress(holder.address)}',
      subtitleLines: phone ? 2 : 1,
      trailing: _Profit(
        value: formatter.formatSats(position.currentValueSats),
        profit: phone
            ? position.pnlDisplay
            : '${position.unrealizedPnlSats > 0 ? '+' : ''}${formatter.formatSats(position.unrealizedPnlSats)}'
                  ' (${position.pnlDisplay})',
        color: position.isProfit ? colors.success : colors.error,
      ),
      onTap: () async {
        model.sellPosition(holder);
        await showTradePanel(context, model);
      },
    );
  }
}

/// A value over its profit, and a chevron.
class _Profit extends StatelessWidget {
  final String value;
  final String profit;
  final Color color;

  const _Profit({required this.value, required this.profit, required this.color});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 14,
    children: [
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ModernText(value),
          ModernText(profit, size: 14, color: color),
        ],
      ),
      SailSVG.fromAsset(
        SailSVGAsset.chevronRight,
        width: 14,
        height: 14,
        color: SailTheme.of(context).colors.textSecondary,
      ),
    ],
  );
}

class _RulesCard extends StatelessWidget {
  final MarketDetailViewModel model;
  final MarketData market;

  const _RulesCard({required this.model, required this.market});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Rules',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernText(
          market.description.isEmpty ? 'The creator gave no rules.' : market.description,
          maxLines: 100,
        ),
        const ModernGreyText('The Truthcoin oracle vote settles the market.'),
        if (market.resolution case final resolution?) ...[
          const ModernGroupTitle('Resolved'),
          ModernText(resolution.summary, maxLines: 20),
        ],
        if (model.canAddLiquidity)
          ModernRow(
            key: const ValueKey('market_liquidity'),
            icon: SailSVGAsset.plus,
            title: 'Add Liquidity',
            onTap: () => showLiquidityPanel(context, model),
          ),
      ],
    ),
  );
}

class _FactsCard extends StatelessWidget {
  final MarketData market;

  const _FactsCard({required this.market});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'About This Market',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ModernGreyText('A share pays 1 sat if its outcome wins, so its price is the chance.'),
        ModernValueRow('Status', market.marketState.displayName),
        ModernValueRow('Outcomes', '${market.outcomes.length}'),
        if (market.tags.isNotEmpty) ModernValueRow('Topics', market.tags.join(', ')),
        ModernValueRow('Liquidity', GetIt.I.get<FormatterProvider>().formatBTC(market.liquidity)),
        ModernValueRow('Trading Fee', market.tradingFeePercent),
        if (market.marketMaker.isNotEmpty)
          ModernValueRow(
            'Creator',
            shortAddress(market.marketMaker),
            onTap: () => copyValue(context, 'Creator', market.marketMaker),
          ),
        ModernValueRow(
          'Market ID',
          market.shortId,
          onTap: () => copyValue(context, 'Market ID', market.marketId),
        ),
      ],
    ),
  );
}

/// Buys or sells shares of the selected outcome.
class TradePanel extends StatelessWidget {
  final MarketDetailViewModel model;
  final Future<void> Function() close;

  const TradePanel({super.key, required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) => ListenableBuilder(
      listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) {
        final market = model.market;
        if (market == null) {
          return ModernPanel(
            title: 'Trade',
            close: close,
            children: [
              if (model.isLoading)
                const ModernSkeletonRows(description: 'Market loads')
              else
                ModernEmpty(model.marketError ?? 'Market not found'),
            ],
          );
        }
        if (!market.isTrading) {
          return ModernPanel(
            title: 'Trading Closed',
            close: close,
            children: [ModernEmpty('The market state is ${market.marketState.displayName}.')],
          );
        }
        return model.tradeMode == TradeMode.buy ? _buy(context) : _sell(context);
      },
    ),
  );

  Widget _panel({required List<Widget> children, required List<Widget> footer}) => ModernPanel(
    key: const ValueKey('trade_panel'),
    title: 'Trade',
    close: close,
    busy: model.isExecuting,
    footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: footer),
    children: [
      ModernPillTabs(
        labels: const ['Buy', 'Sell'],
        selected: model.tradeMode.index,
        onChanged: (index) => model.setTradeMode(TradeMode.values[index]),
      ),
      ...children,
    ],
  );

  String _averagePrice(TradePreview? preview) {
    if (preview == null || preview.shares == 0) return noValue;
    final price = preview.costSats / preview.shares;
    return model.market?.scale == null ? sharePrice(price) : model.priceText(price);
  }

  Widget _buy(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final preview = model.preview;
    final outcome = model.selectedOutcome;
    final profit = preview == null ? 0 : preview.shares - preview.totalCostSats;
    String sats(int? value) => value == null ? noValue : formatter.formatSats(value);
    return _panel(
      children: [
        ModernCountField(
          controller: model.sharesController,
          unit: 'shares',
          detail: 'Balance ${formatter.formatBTC(model.walletBalance)}',
          onChanged: (_) => model.updatePreview(),
        ),
        Center(
          child: ModernPillTabs(
            labels: const ['+100', '+1,000', '+10,000'],
            selected: -1,
            onChanged: (index) => model.addShares(const [100, 1000, 10000][index]),
          ),
        ),
        const SizedBox(height: 8),
        _OutcomePicker(model: model),
        const SizedBox(height: 8),
        ModernValueRow(
          'Average Price',
          _averagePrice(preview),
        ),
        ModernValueRow('Trading Fee', sats(preview?.feeSats)),
        ModernValueRow('Total Cost', sats(preview?.totalCostSats)),
        ModernValueRow('Most You Pay', sats(model.buyLimitSats)),
        ModernValueRow(model.afterTradeLabel, preview == null ? noValue : model.priceText(preview.postTradePrice)),
        ModernValueRow(
          outcome == null ? 'Payout If You Are Right' : 'Payout If ${outcome.label} Wins',
          sats(preview?.shares),
        ),
        ModernValueRow('Profit', profit > 0 ? '+${sats(profit)}' : noValue),
      ],
      footer: [
        if (model.previewError case final error?) ModernFormError(error),
        if (model.buyCostsTooMuch) const ModernFormError('The total cost is above the wallet balance.'),
        const ModernNote('The price moves with the size of the trade. A buy fails past 2% above the quote.'),
        const SizedBox(height: 8),
        ModernButton(
          outcome == null ? 'Buy' : 'Buy ${outcome.label}',
          loading: model.isExecuting,
          onPressed: preview == null || model.buyCostsTooMuch ? null : () => model.buy(context),
        ),
      ],
    );
  }

  Widget _sell(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final preview = model.sellPreview;
    final outcome = model.selectedOutcome;
    final tooMany = model.sellShares > model.sellerShares;
    String sats(int? value) => value == null ? noValue : formatter.formatSats(value);
    return _panel(
      children: [
        ModernCountField(
          controller: model.sellSharesController,
          unit: 'shares',
          detail: 'You hold ${formatShares(model.sellerShares)} shares',
          onChanged: (_) => model.updateSellPreview(),
          onMax: model.sellerShares <= 0 ? null : model.sellEverything,
        ),
        _OutcomePicker(model: model),
        const SizedBox(height: 8),
        if (model.walletAddresses.length > 1)
          ModernSelect<String>(
            label: 'Sell From',
            options: {for (final address in model.walletAddresses) address: shortAddress(address)},
            selected: model.sellerAddress,
            onChanged: model.setSellerAddress,
          ),
        const SizedBox(height: 8),
        ModernValueRow('Trading Fee', sats(preview?.tradingFeeSats)),
        ModernValueRow('You Receive', sats(preview?.netProceedsSats)),
        ModernValueRow('Least You Receive', sats(model.sellFloorSats)),
        ModernValueRow(model.afterTradeLabel, preview == null ? noValue : model.priceText(preview.newPrice)),
      ],
      footer: [
        if (model.positionsError case final error?)
          ModernFormError(error)
        else if (model.walletAddresses.isEmpty)
          const ModernFormError('The wallet reports no address.')
        else if (tooMany)
          const ModernFormError('You hold fewer shares than the sell asks for.'),
        if (model.sellError case final error?) ModernFormError(error),
        ModernButton(
          outcome == null ? 'Sell' : 'Sell ${outcome.label}',
          loading: model.isExecuting,
          onPressed: preview == null || tooMany ? null : () => model.sell(context),
        ),
      ],
    );
  }
}

/// The outcome to trade: two boxes, a menu for more outcomes, or the picked answer of each question.
class _OutcomePicker extends StatelessWidget {
  final MarketDetailViewModel model;

  const _OutcomePicker({required this.model});

  @override
  Widget build(BuildContext context) {
    final outcomes = model.orderedOutcomes;
    void select(int index) => model.selectOutcome(outcomes.firstWhere((outcome) => outcome.index == index));
    if (model.hasQuestions) {
      return _PickedAnswers(model: model);
    }
    if (outcomes.length == 2) {
      return ModernChoices<int>(
        choices: [
          for (final outcome in yesFirst(outcomes))
            ModernChoice(outcome.index, outcome.label, formatChance(outcome.currentPrice)),
        ],
        selected: model.selectedOutcome?.index,
        onChanged: select,
      );
    }
    return ModernSelect<int>(
      label: 'Outcome',
      options: {
        for (final outcome in outcomes) outcome.index: '${outcome.label} ${formatChance(outcome.currentPrice)}',
      },
      selected: model.selectedOutcome?.index,
      onChanged: select,
    );
  }
}

class _PickedAnswers extends StatelessWidget {
  final MarketDetailViewModel model;

  const _PickedAnswers({required this.model});

  @override
  Widget build(BuildContext context) {
    final selected = model.selectedOutcome;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, question) in model.questions.indexed)
          ModernValueRow(
            question.name,
            switch (model.picks[i]) {
              null => 'Not picked',
              final answer => question.options[answer],
            },
          ),
        if (selected == null)
          const ModernGreyText('Pick an answer for each question.')
        else
          ModernValueRow('Price', formatChance(selected.currentPrice)),
      ],
    );
  }
}

/// Opens the form that adds liquidity to the market of [model].
Future<void> showLiquidityPanel(BuildContext context, MarketDetailViewModel model) => ModernColumns.show(
  context,
  ofWallet: true,
  id: 'liquidity',
  toggle: false,
  (context, close) => _LiquidityPanel(model: model, close: close),
);

class _LiquidityPanel extends StatelessWidget {
  final MarketDetailViewModel model;
  final Future<void> Function() close;

  const _LiquidityPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) => ModernPanel(
      key: const ValueKey('liquidity_panel'),
      title: 'Add Liquidity',
      close: close,
      busy: model.isAddingLiquidity,
      footer: ModernButton(
        'Add Liquidity',
        loading: model.isAddingLiquidity,
        onPressed: model.liquidityAmountSats <= 0
            ? null
            : () async {
                if (await model.addLiquidity(context) && context.mounted) {
                  await close();
                }
              },
      ),
      children: [
        ModernCountField(
          controller: model.liquidityController,
          unit: activeTicker.subunit,
          detail: 'Liquidity now ${GetIt.I.get<FormatterProvider>().formatBTC(model.market?.liquidity ?? 0)}',
          onChanged: (_) => model.onLiquidityChanged(),
        ),
        const ModernGreyText('More liquidity moves the price less per trade. The subsidy goes to the market treasury.'),
      ],
    ),
  );
}
