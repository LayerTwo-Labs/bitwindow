import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/address_position.dart';
import 'package:truthcoin/models/market.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/providers/price_history_provider.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:truthcoin/widgets/market_card.dart';
import 'package:truthcoin/widgets/price_chart.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

const double _panelWidth = 348;

/// Miner fee of one trade, as the node counts it.

/// Below this width the trade panel sits under the market, not beside it.
const double _twoColumnWidth = 900;

/// Below this width the range buttons move under the price.
const double _priceHeaderWidth = 520;

/// Dropdown value of "Any answer". Answer indexes start at 0.
const int _anyAnswer = -1;

enum TradeMode { buy, sell }

@RoutePage()
class MarketDetailPage extends StatelessWidget {
  final String marketId;

  /// Outcome the market grid asks for. The panel selects it at startup.
  final int? initialOutcomeIndex;

  const MarketDetailPage({
    super.key,
    @PathParam('marketId') required this.marketId,
    this.initialOutcomeIndex,
  });

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<MarketDetailViewModel>.reactive(
      viewModelBuilder: () => MarketDetailViewModel(
        marketId: marketId,
        initialOutcomeIndex: initialOutcomeIndex,
      ),
      onViewModelReady: (model) => model.init(),
      builder: (context, model, child) {
        if (model.isLoading) {
          return QtPage(
            child: Center(
              child: SailSkeletonizer(
                enabled: true,
                description: 'Market loads',
                child: SailText.primary15('Market loads'),
              ),
            ),
          );
        }

        final market = model.market;
        if (market == null) {
          return QtPage(
            child: Center(
              child: SailColumn(
                spacing: SailStyleValues.padding16,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SailText.primary15(model.marketError ?? 'Market not found'),
                  SailButton(
                    plainLabel: true,
                    label: 'Try again',
                    small: true,
                    onPressed: () async => model.load(),
                  ),
                ],
              ),
            ),
          );
        }

        final content = [
          _BackRow(model: model),
          _MarketHeaderCard(market: market),
          if (model.hasQuestions) _PickOutcomeCard(model: model),
          _PriceCard(model: model, market: market),
          if (market.outcomes.length != 2 || model.hasQuestions) _OutcomePricesCard(model: model, market: market),
          _MarketTabs(model: model, market: market),
        ];
        final panel = [
          _TradePanel(model: model, market: market),
          _MarketFactsCard(market: market),
        ];

        return QtPage(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < _twoColumnWidth) {
                return SingleChildScrollView(
                  child: SailColumn(
                    spacing: SailStyleValues.padding12,
                    children: [...content, ...panel],
                  ),
                );
              }

              return SailRow(
                spacing: SailStyleValues.padding16,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.max,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: SailColumn(spacing: SailStyleValues.padding12, children: content),
                    ),
                  ),
                  SizedBox(
                    width: _panelWidth,
                    child: SingleChildScrollView(
                      child: SailColumn(spacing: SailStyleValues.padding12, children: panel),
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

class _BackRow extends StatelessWidget {
  final MarketDetailViewModel model;

  const _BackRow({required this.model});

  @override
  Widget build(BuildContext context) {
    return SailRow(
      spacing: SailStyleValues.padding04,
      mainAxisSize: MainAxisSize.max,
      children: [
        BackLink(
          label: 'Markets',
          onTap: () => AutoRouter.of(context).replaceAll([const MarketExplorerRoute()]),
        ),
        const Spacer(),
        SailRowMenuButton(
          items: () => [
            menuItem('Refresh', () => unawaited(model.load())),
            if (model.canAddLiquidity && model.market != null)
              menuItem('Add liquidity', () => unawaited(showAddLiquidity(context, model, model.market!))),
          ],
        ),
      ],
    );
  }
}

/// Shows the Add liquidity form in a dialog. A successful add closes it.
Future<void> showAddLiquidity(BuildContext context, MarketDetailViewModel model, MarketData market) async {
  await widgetDialog(
    context: context,
    title: 'Add liquidity',
    maxWidth: 480,
    child: ListenableBuilder(
      listenable: model,
      builder: (dialogContext, _) => _AddLiquidityForm(model: model, market: market),
    ),
  );
}

class _MarketHeaderCard extends StatelessWidget {
  final MarketData market;

  const _MarketHeaderCard({required this.market});

  @override
  Widget build(BuildContext context) {
    return SailCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MarketAvatar(title: market.title, size: 48),
          const SizedBox(width: SailStyleValues.padding16),
          Expanded(
            child: SailColumn(
              spacing: SailStyleValues.padding08,
              children: [
                SailText.primary20(market.title, bold: true),
                Wrap(
                  spacing: SailStyleValues.padding10,
                  runSpacing: SailStyleValues.padding04,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SailStatusPill(
                      label: market.marketState.displayName,
                      tone: market.isTrading ? SailStatusTone.success : SailStatusTone.neutral,
                    ),
                    SailText.secondary12('${formatVolume(market.totalVolumeSats)} volume'),
                    SailText.secondary12('${market.outcomes.length} outcomes'),
                    for (final tag in market.tags) SailBadge(tag),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OutcomePricesCard extends StatelessWidget {
  final MarketDetailViewModel model;
  final MarketData market;

  const _OutcomePricesCard({required this.model, required this.market});

  @override
  Widget build(BuildContext context) {
    if (model.hasQuestions) return _QuestionPricesCard(model: model);

    final theme = SailTheme.of(context);
    final formatter = GetIt.I.get<FormatterProvider>();
    final outcomes = model.orderedOutcomes;

    return SailCard(
      title: 'Outcome prices',
      subtitle: 'A share pays 1 sat if its outcome wins, so its price is the chance.',
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, _) => _SideScroll(
          minWidth: 560,
          child: SailColumn(
            spacing: SailStyleValues.padding12,
            children: [
              for (final outcome in outcomes)
                SailRow(
                  spacing: SailStyleValues.padding12,
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    SizedBox(
                      width: 160,
                      child: SailText.primary14(
                        outcome.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Expanded(
                      child: _PriceBar(
                        fraction: outcome.currentPrice.clamp(0, 1).toDouble(),
                        color: theme.colors.success,
                      ),
                    ),
                    SizedBox(
                      width: 60,
                      child: SailText.primary13(formatChance(outcome.currentPrice)),
                    ),
                    SizedBox(
                      width: 110,
                      child: SailText.secondary12('${formatVolume(outcome.volumeSats)} vol'),
                    ),
                    _OutcomeAction(model: model, outcome: outcome),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Selected" for the outcome of the trade panel, else a "…" with Trade.
class _OutcomeAction extends StatelessWidget {
  final MarketDetailViewModel model;
  final MarketOutcome outcome;

  const _OutcomeAction({required this.model, required this.outcome});

  @override
  Widget build(BuildContext context) {
    if (model.selectedOutcome?.index == outcome.index) {
      return const SizedBox(
        width: 96,
        child: StatusDotCell(label: 'Selected', tone: SailStatusTone.success),
      );
    }
    return SizedBox(
      width: 96,
      child: Align(
        alignment: Alignment.centerRight,
        child: SailRowMenuButton(items: () => [menuItem('Trade', () => model.selectOutcome(outcome))]),
      ),
    );
  }
}

class _PickOutcomeCard extends StatelessWidget {
  final MarketDetailViewModel model;

  const _PickOutcomeCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final questions = model.questions;

    return SailCard(
      title: 'Pick your outcome',
      subtitle: 'Answer each question to narrow the outcomes. Leave "Any answer" to see all.',
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          for (var i = 0; i < questions.length; i++)
            SailColumn(
              spacing: SailStyleValues.padding04,
              children: [
                SailText.primary13(questions[i].name, bold: true),
                SizedBox(
                  width: 300,
                  child: SailDropdownButton<int>(
                    value: model.picks[i] ?? _anyAnswer,
                    items: [
                      SailDropdownItem<int>(value: _anyAnswer, label: 'Any answer'),
                      for (var answer = 0; answer < questions[i].options.length; answer++)
                        SailDropdownItem<int>(value: answer, label: questions[i].options[answer]),
                    ],
                    onChanged: (answer) {
                      if (answer == null) return;
                      model.setPick(i, answer == _anyAnswer ? null : answer);
                    },
                  ),
                ),
              ],
            ),
          SailRow(
            spacing: SailStyleValues.padding08,
            mainAxisSize: MainAxisSize.max,
            children: [
              Expanded(
                child: SailText.secondary12(
                  '${model.matchingOutcomes.length} of ${model.orderedOutcomes.length} outcomes match',
                ),
              ),
              SailButton(
                plainLabel: true,
                label: 'Clear',
                variant: ButtonVariant.ghost,
                small: true,
                onPressed: () async => model.clearPicks(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The outcome table of a market with two or more questions. Each row shows
/// its answer to every question, and the picks filter the rows.
class _QuestionPricesCard extends StatelessWidget {
  final MarketDetailViewModel model;

  const _QuestionPricesCard({required this.model});

  static const double _answerWidth = 160;
  static const double _priceWidth = 90;
  static const double _volumeWidth = 140;
  static const double _buttonWidth = 120;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I.get<FormatterProvider>();
    final questions = model.questions;
    final outcomes = model.matchingOutcomes;
    final hidden = model.orderedOutcomes.length - outcomes.length;
    final minWidth =
        questions.length * _answerWidth +
        _priceWidth +
        _volumeWidth +
        _buttonWidth +
        (questions.length + 2) * SailStyleValues.padding12;

    return SailCard(
      title: 'Outcome prices',
      subtitle: 'A share pays 1 sat if its outcome wins, so its price is the chance.',
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, _) => SailColumn(
          spacing: SailStyleValues.padding12,
          children: [
            _SideScroll(
              minWidth: minWidth,
              child: SailColumn(
                spacing: SailStyleValues.padding10,
                children: [
                  SailRow(
                    spacing: SailStyleValues.padding12,
                    mainAxisSize: MainAxisSize.max,
                    children: [
                      for (final question in questions)
                        Expanded(
                          child: SailText.secondary12(question.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      SizedBox(width: _priceWidth, child: SailText.secondary12('Price')),
                      SizedBox(width: _volumeWidth, child: SailText.secondary12('Volume')),
                      const SizedBox(width: _buttonWidth),
                    ],
                  ),
                  for (final outcome in outcomes)
                    SailRow(
                      spacing: SailStyleValues.padding12,
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        for (var i = 0; i < questions.length; i++)
                          Expanded(child: SailText.primary13(questions[i].options[outcome.coordinates[i]])),
                        SizedBox(
                          width: _priceWidth,
                          child: SailText.primary13(
                            formatChance(outcome.currentPrice),
                            bold: true,
                            color: theme.colors.success,
                          ),
                        ),
                        SizedBox(
                          width: _volumeWidth,
                          child: SailText.primary13(formatter.formatSats(outcome.volumeSats)),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: _buttonWidth),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: 1,
                            child: _OutcomeAction(model: model, outcome: outcome),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (hidden > 0) SailText.secondary12('$hidden outcome${hidden == 1 ? '' : 's'} hidden by your picks.'),
          ],
        ),
      ),
    );
  }
}

/// Lets a wide table scroll sideways inside a narrow window.
class _SideScroll extends StatelessWidget {
  final double minWidth;
  final Widget child;

  const _SideScroll({required this.minWidth, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= minWidth) return child;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: minWidth, child: child),
        );
      },
    );
  }
}

class _PriceBar extends StatelessWidget {
  final double fraction;
  final Color color;

  const _PriceBar({required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          Container(
            height: 6,
            decoration: BoxDecoration(
              color: theme.colors.backgroundSecondary,
              borderRadius: SailStyleValues.borderRadiusSmall,
            ),
          ),
          Container(
            height: 6,
            width: constraints.maxWidth * fraction,
            decoration: BoxDecoration(
              color: color,
              borderRadius: SailStyleValues.borderRadiusSmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _RulesCard extends StatelessWidget {
  final MarketData market;

  const _RulesCard({required this.market});

  @override
  Widget build(BuildContext context) {
    return SailCard(
      title: 'Rules',
      subtitle: 'The Truthcoin oracle vote settles the market.',
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          SailText.primary13(
            market.description.isEmpty ? 'The creator gave no rules.' : market.description,
            overflow: TextOverflow.clip,
          ),
          if (market.resolution != null)
            SailAlert(
              variant: SailAlertVariant.info,
              title: 'Resolved',
              description: market.resolution!.summary,
            ),
        ],
      ),
    );
  }
}

class _HoldersCard extends StatelessWidget {
  final MarketDetailViewModel model;

  const _HoldersCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final positions = model.positions;

    return SailCard(
      title: 'Your positions in this market',
      subtitle: positions.isEmpty ? 'This wallet holds no share of this market.' : null,
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, _) => SailColumn(
          spacing: SailStyleValues.padding08,
          children: [
            if (model.positionsError != null) SailInlineError(model.positionsError!),
            _SideScroll(
              minWidth: 640,
              child: SailColumn(
                spacing: SailStyleValues.padding08,
                children: [
                  if (positions.isNotEmpty)
                    SailRow(
                      spacing: SailStyleValues.padding12,
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        Expanded(flex: 3, child: SailText.secondary12('Address')),
                        Expanded(flex: 2, child: SailText.secondary12('Outcome')),
                        Expanded(flex: 2, child: SailText.secondary12('Shares')),
                        Expanded(flex: 2, child: SailText.secondary12('Average price')),
                        Expanded(flex: 2, child: SailText.secondary12('Value')),
                        Expanded(flex: 2, child: SailText.secondary12('Profit')),
                      ],
                    ),
                  for (final holder in positions)
                    SailRow(
                      spacing: SailStyleValues.padding12,
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        Expanded(
                          flex: 3,
                          child: SailText.primary13(holder.address, monospace: true),
                        ),
                        Expanded(flex: 2, child: SailText.primary13(holder.position.outcomeName)),
                        Expanded(flex: 2, child: SailText.primary13('${holder.position.shares}')),
                        Expanded(
                          flex: 2,
                          child: SailText.primary13(formatChance(holder.position.avgPurchasePrice)),
                        ),
                        Expanded(
                          flex: 2,
                          child: SailText.primary13(formatter.formatSats(holder.position.currentValueSats)),
                        ),
                        Expanded(
                          flex: 2,
                          child: SailText.primary13(
                            holder.position.pnlDisplay,
                            color: holder.position.isProfit
                                ? SailTheme.of(context).colors.success
                                : SailTheme.of(context).colors.error,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TradePanel extends StatelessWidget {
  final MarketDetailViewModel model;
  final MarketData market;

  const _TradePanel({required this.model, required this.market});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    if (!market.isTrading) {
      return SailCard(
        title: 'Trading closed',
        child: SailText.secondary13('The market state is ${market.marketState.displayName}.'),
      );
    }

    return SailCard(
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, _) => SailColumn(
          spacing: SailStyleValues.padding12,
          children: [
            Segments<TradeMode>(
              expand: true,
              items: const [(TradeMode.buy, 'Buy'), (TradeMode.sell, 'Sell')],
              value: model.tradeMode,
              onChanged: model.setTradeMode,
            ),
            if (model.hasQuestions) _PickedOutcome(model: model) else _OutcomeSelector(model: model),
            if (model.tradeMode == TradeMode.buy)
              ..._buyFields(context, formatter)
            else
              ..._sellFields(context, formatter),
          ],
        ),
      ),
    );
  }

  String get _afterTradeLabel => market.scale == null ? 'Chance after trade' : 'Expected after trade';

  /// A share price as a chance, or as the scale value it stands for in a scaled market.
  String _price(double price) {
    final coordinate = model.selectedOutcome?.coordinates.firstOrNull;
    final value = coordinate == null ? null : market.scale?.scaleValueAt(coordinate, price);
    return value == null ? formatChance(price) : formatScaleValue(value);
  }

  List<Widget> _buyFields(BuildContext context, FormatterProvider formatter) {
    final preview = model.preview;
    final outcome = model.selectedOutcome;

    return [
      SailRow(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.max,
        children: [
          Expanded(child: SailText.secondary12('Shares')),
          SailText.secondary12('balance ${formatter.formatBTC(model.walletBalance)}'),
        ],
      ),
      SailTextField(
        controller: model.sharesController,
        hintText: 'Shares to buy',
        textFieldType: TextFieldType.number,
        onChanged: (_) => model.updatePreview(),
      ),
      Segments<int>(
        expand: true,
        value: null,
        items: const [(100, '+100'), (1000, '+1,000'), (10000, '+10,000')],
        onChanged: model.addShares,
      ),
      if (model.previewError != null) SailInlineError(model.previewError!),
      if (model.buyCostsTooMuch)
        SailAlert(
          variant: SailAlertVariant.warning,
          description: 'The total cost is above the wallet balance.',
        ),
      if (preview != null) ...[
        _SummaryBox(
          rows: [
            ('Average price', _price(preview.shares == 0 ? 0 : preview.costSats / preview.shares)),
            ('Trading fee', formatter.formatSats(preview.feeSats)),
            ('Total cost', formatter.formatSats(preview.totalCostSats)),
            (_afterTradeLabel, _price(preview.postTradePrice)),
          ],
        ),
        _Payout(
          label: outcome == null ? 'Payout if you are right' : 'Payout if ${outcome.label} wins',
          payoutSats: preview.shares,
          profitSats: preview.shares - preview.totalCostSats,
        ),
      ],
      SizedBox(
        width: double.infinity,
        child: SailButton(
          plainLabel: true,
          label: outcome == null ? 'Buy' : 'Buy ${outcome.label}',
          loading: model.isExecuting,
          disabled: preview == null || model.buyCostsTooMuch,
          onPressed: () async {
            if (preview == null || outcome == null) return;
            final confirmed = await confirmTrade(
              context,
              title: 'Buy ${outcome.label}',
              action: 'Buy',
              rows: [
                ('Market', model.market?.title ?? ''),
                ('Shares', '${preview.shares}'),
                ('Total cost', formatter.formatSats(preview.totalCostSats)),
                ('Most you pay', formatter.formatSats(model.buyLimitSats ?? preview.totalCostSats)),
                ('Payout if ${outcome.label} wins', formatter.formatSats(preview.shares)),
              ],
            );
            if (confirmed && context.mounted) await model.executeBuy(context);
          },
        ),
      ),
      SailText.secondary12('The price moves with the size of the trade. A buy fails past 2% above the quote.'),
    ];
  }

  List<Widget> _sellFields(BuildContext context, FormatterProvider formatter) {
    final preview = model.sellPreview;
    final outcome = model.selectedOutcome;

    return [
      if (model.walletAddresses.isEmpty)
        SailText.primary13('The wallet reports no address.')
      else if (model.walletAddresses.length > 1) ...[
        SailText.secondary12('Sell from'),
        SailDropdownButton<String>(
          value: model.sellerAddress,
          items: [
            for (final address in model.walletAddresses)
              SailDropdownItem<String>(value: address, label: address, monospace: true),
          ],
          onChanged: (address) {
            if (address != null) model.setSellerAddress(address);
          },
        ),
      ],
      SailRow(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.max,
        children: [
          Expanded(child: SailText.secondary12('Shares')),
          SailText.secondary12('you hold ${model.sellerShares}'),
        ],
      ),
      SailRow(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.max,
        children: [
          Expanded(
            child: SailTextField(
              controller: model.sellSharesController,
              hintText: 'Shares to sell',
              textFieldType: TextFieldType.number,
              onChanged: (_) => model.updateSellPreview(),
            ),
          ),
          SailButton(
            plainLabel: true,
            label: 'Max',
            variant: ButtonVariant.secondary,
            small: true,
            disabled: model.sellerShares <= 0,
            onPressed: () async => model.sellEverything(),
          ),
        ],
      ),
      if (model.sellError != null) SailInlineError(model.sellError!),
      if (model.sellShares > model.sellerShares)
        SailAlert(
          variant: SailAlertVariant.warning,
          description: 'You hold fewer shares than the sell asks for.',
        ),
      if (preview != null)
        _SummaryBox(
          rows: [
            ('Trading fee', formatter.formatSats(preview.tradingFeeSats)),
            ('You receive', formatter.formatSats(preview.netProceedsSats)),
            (_afterTradeLabel, _price(preview.newPrice)),
          ],
        ),
      SizedBox(
        width: double.infinity,
        child: SailButton(
          plainLabel: true,
          label: outcome == null ? 'Sell' : 'Sell ${outcome.label}',
          loading: model.isExecuting,
          disabled: preview == null || model.sellShares > model.sellerShares,
          onPressed: () async {
            if (preview == null || outcome == null) return;
            final confirmed = await confirmTrade(
              context,
              title: 'Sell ${outcome.label}',
              action: 'Sell',
              rows: [
                ('Market', model.market?.title ?? ''),
                ('Shares', '${model.sellShares}'),
                ('You receive', formatter.formatSats(preview.netProceedsSats)),
                ('Least you receive', formatter.formatSats(model.sellFloorSats ?? preview.netProceedsSats)),
              ],
            );
            if (confirmed && context.mounted) await model.executeSell(context);
          },
        ),
      ),
    ];
  }
}

/// What a buy pays when its outcome wins, and the profit over its cost.
class _Payout extends StatelessWidget {
  final String label;
  final int payoutSats;
  final int profitSats;

  const _Payout({required this.label, required this.payoutSats, required this.profitSats});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I.get<FormatterProvider>();

    return DecoratedBox(
      decoration: BoxDecoration(color: theme.colors.success.withValues(alpha: 0.10), borderRadius: theme.chrome.radius),
      child: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding12),
        child: Row(
          children: [
            Expanded(child: SailText.secondary13(label)),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SailText.primary16(formatter.formatSats(payoutSats), bold: true, color: theme.colors.success),
                if (profitSats > 0) SailText.secondary12('+${formatter.formatSats(profitSats)} profit'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A label and its value, where either may wrap.
class _ConfirmRow extends StatelessWidget {
  final String label;
  final String value;

  const _ConfirmRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: SailText.secondary13(label)),
        const SizedBox(width: SailStyleValues.padding12),
        Flexible(child: SailText.primary13(value, textAlign: TextAlign.end)),
      ],
    );
  }
}

/// Asks before a trade leaves the wallet. Answers true on confirm.
Future<bool> confirmTrade(
  BuildContext context, {
  required String title,
  required String action,
  required List<(String, String)> rows,
}) async {
  final confirmed = await showThemedDialog<bool>(
    context: context,
    builder: (dialogContext) => SailDialog(
      title: title,
      subtitle: 'Check the trade before it goes to the chain.',
      maxWidth: 440,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Back',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(dialogContext).pop(false),
        ),
        SailButton(
          plainLabel: true,
          label: 'Confirm ${action.toLowerCase()}',
          onPressed: () async => Navigator.of(dialogContext).pop(true),
        ),
      ],
      child: SailDetailGroup(
        children: [for (final (label, value) in rows) _ConfirmRow(label: label, value: value)],
      ),
    ),
  );
  return confirmed ?? false;
}

class _AddLiquidityForm extends StatelessWidget {
  final MarketDetailViewModel model;
  final MarketData market;

  const _AddLiquidityForm({required this.model, required this.market});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) => SailColumn(
        spacing: SailStyleValues.padding12,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailText.secondary13(
            'More liquidity moves the price less per trade. The subsidy goes to the market treasury.',
          ),
          SailTextField(
            controller: model.liquidityController,
            label: 'Amount (${activeTicker.subunit})',
            hintText: '50000',
            textFieldType: TextFieldType.number,
            onChanged: (_) => model.onLiquidityChanged(),
          ),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailDetailLine(wrap: true, label: 'Liquidity now', value: formatter.formatBTC(market.liquidity)),
            ],
          ),
          SailButton(
            plainLabel: true,
            label: 'Add liquidity',
            loading: model.isAddingLiquidity,
            disabled: model.liquidityAmountSats <= 0,
            onPressed: () async {
              final added = await model.addLiquidity(context);
              if (added && context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
    );
  }
}

/// The outcomes with Yes first, as on a market card.
List<MarketOutcome> yesFirst(List<MarketOutcome> outcomes) {
  int rank(MarketOutcome outcome) => outcome.label.toLowerCase() == 'yes' ? 0 : 1;
  return [...outcomes]..sort((a, b) => rank(a).compareTo(rank(b)));
}

class _OutcomeSelector extends StatelessWidget {
  final MarketDetailViewModel model;

  const _OutcomeSelector({required this.model});

  @override
  Widget build(BuildContext context) {
    final outcomes = model.orderedOutcomes;

    if (outcomes.length == 2) {
      return Segments<int>(
        expand: true,
        items: [
          for (final outcome in yesFirst(outcomes))
            (outcome.index, '${outcome.label} ${formatChance(outcome.currentPrice)}'),
        ],
        value: model.selectedOutcome?.index,
        onChanged: (index) => model.selectOutcome(outcomes.firstWhere((o) => o.index == index)),
      );
    }

    return SailColumn(
      spacing: SailStyleValues.padding04,
      children: [
        SailText.secondary12('Outcome'),
        SailDropdownButton<int>(
          value: model.selectedOutcome?.index,
          items: [
            for (final outcome in outcomes)
              SailDropdownItem<int>(
                value: outcome.index,
                label: '${outcome.label}  ${formatChance(outcome.currentPrice)}',
              ),
          ],
          onChanged: (index) {
            if (index == null) return;
            model.selectOutcome(outcomes.firstWhere((o) => o.index == index));
          },
        ),
        SailText.secondary12(
          'Chance ${model.selectedOutcome == null ? '—' : formatChance(model.selectedOutcome!.currentPrice)}',
        ),
      ],
    );
  }
}

/// The answer the page holds for each question, and the price of the outcome
/// when every question has an answer.
class _PickedOutcome extends StatelessWidget {
  final MarketDetailViewModel model;

  const _PickedOutcome({required this.model});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final questions = model.questions;
    final selected = model.selectedOutcome;

    return SailColumn(
      spacing: SailStyleValues.padding08,
      children: [
        SailText.secondary12('Outcome'),
        for (var i = 0; i < questions.length; i++)
          SailRow(
            spacing: SailStyleValues.padding08,
            mainAxisSize: MainAxisSize.max,
            children: [
              Expanded(child: SailText.secondary13(questions[i].name)),
              if (model.picks[i] == null)
                SailText.secondary13('Not picked')
              else
                SailText.primary13(questions[i].options[model.picks[i]!], bold: true),
            ],
          ),
        if (selected != null)
          SailRow(
            spacing: SailStyleValues.padding08,
            mainAxisSize: MainAxisSize.max,
            children: [
              Expanded(child: SailText.secondary13('Price')),
              SailText.primary13(formatChance(selected.currentPrice), bold: true, color: theme.colors.success),
            ],
          )
        else
          SailText.secondary12('Pick an answer for each question in "Pick your outcome", or press Trade on a row.'),
      ],
    );
  }
}

class _SummaryBox extends StatelessWidget {
  final List<(String, String)> rows;

  const _SummaryBox({required this.rows});

  @override
  Widget build(BuildContext context) {
    return SailDetailGroup(
      fill: SailDetailFill.canvas,
      children: [for (final (label, value) in rows) SailDetailLine(wrap: true, label: label, value: value)],
    );
  }
}

class _MarketFactsCard extends StatelessWidget {
  final MarketData market;

  const _MarketFactsCard({required this.market});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return SailCard(
      title: 'About this market',
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, _) => SailDetailGroup(
          fill: SailDetailFill.canvas,
          children: [
            SailDetailLine(wrap: true, label: 'Volume', value: formatter.formatSats(market.totalVolumeSats)),
            SailDetailLine(wrap: true, label: 'Liquidity', value: formatter.formatBTC(market.liquidity)),
            SailDetailLine(wrap: true, label: 'Trading fee', value: market.tradingFeePercent),
            if (market.marketMaker.isNotEmpty)
              SailDetailLine(wrap: true, label: 'Creator', value: shortAddress(market.marketMaker)),
            SailDetailLine(wrap: true, label: 'Market id', value: market.shortId),
          ],
        ),
      ),
    );
  }
}

/// The headline price of the market, with the chart of its price series.
class _PriceCard extends StatefulWidget {
  final MarketDetailViewModel model;
  final MarketData market;

  const _PriceCard({required this.model, required this.market});

  @override
  State<_PriceCard> createState() => _PriceCardState();
}

class _PriceCardState extends State<_PriceCard> {
  PriceRange _range = PriceRange.week;

  /// The point under the pointer. The headline reads it while it is set.
  PricePoint? _hovered;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final history = GetIt.I.get<PriceHistoryProvider>();
    final outcomes = widget.model.orderedOutcomes;
    if (outcomes.isEmpty) {
      return SailCard(child: SailText.secondary13('The node reports no outcome price.'));
    }

    // The chart follows the outcome the page selects, so a categorical
    // market charts the row the trade panel holds.
    final selected = widget.model.selectedOutcome;
    final lead = selected != null && outcomes.any((outcome) => outcome.index == selected.index)
        ? outcomes.firstWhere((outcome) => outcome.index == selected.index)
        : outcomes.firstWhere(
            (outcome) => outcome.label.toLowerCase() == 'yes',
            orElse: () => outcomes.last,
          );
    final other = outcomes.length == 2 ? outcomes.firstWhere((outcome) => outcome != lead) : null;
    final seriesKey = '${widget.market.marketId}:${lead.index}';
    final scale = widget.market.scale;

    return SailCard(
      child: ListenableBuilder(
        listenable: history,
        builder: (context, _) {
          final change = history.dayChangePoints(seriesKey);
          final lastTrade = history.lastTradeHeight(widget.market.marketId);
          final tip = widget.model.tipHeight;
          final blocksAgo = lastTrade == null || tip == null ? null : max(0, tip - lastTrade);
          final age = blocksAgo == null
              ? 'no trade yet'
              : 'last trade $blocksAgo block${blocksAgo == 1 ? '' : 's'} ago';

          final shown = _hovered?.price ?? lead.currentPrice;
          final rising = (change ?? 0) >= 0;
          final trend = rising ? theme.colors.success : theme.colors.error;

          final priceBlock = SailColumn(
            spacing: SailStyleValues.padding04,
            children: [
              SailText.secondary13(lead.label),
              SailRow(
                spacing: SailStyleValues.padding08,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SailText.primary24(
                    scale == null
                        ? '${formatChance(shown)} chance'
                        : lead.coordinates.firstOrNull == 1
                        ? 'Expected ${formatScaleValue(scale.scaleValue(shown) ?? 0)}'
                        : 'Price ${formatChance(shown)}',
                    bold: true,
                  ),
                  if (_hovered == null && change != null && change.abs() >= 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: SailText.primary13('${formatChange(change)} today', color: trend),
                    ),
                ],
              ),
              SailText.secondary12(
                other == null ? age : '${other.label} ${formatChance(other.currentPrice)}  ·  $age',
              ),
            ],
          );

          final ranges = SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Segments<PriceRange>(
              items: [for (final range in PriceRange.values) (range, range.label)],
              value: _range,
              onChanged: (range) => setState(() {
                _range = range;
                _hovered = null;
              }),
            ),
          );

          final chart = PriceChart(
            key: ValueKey(_range),
            points: history.seriesFor(seriesKey, range: _range),
            color: trend,
            formatPrice: scale != null && lead.coordinates.firstOrNull == 1
                ? (price) => formatScaleValue(scale.scaleValue(price) ?? 0)
                : null,
            onHover: (point) => setState(() => _hovered = point),
          );

          return LayoutBuilder(
            builder: (context, constraints) => SailColumn(
              spacing: SailStyleValues.padding12,
              children: [
                if (constraints.maxWidth < _priceHeaderWidth) ...[
                  priceBlock,
                  ranges,
                ] else
                  SailRow(
                    spacing: SailStyleValues.padding12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.max,
                    children: [priceBlock, const Spacer(), ranges],
                  ),
                chart,
                if (widget.model.priceHistoryError != null) SailText.secondary12(widget.model.priceHistoryError!),
              ],
            ),
          );
        },
      ),
    );
  }
}

enum _MarketTab { rules, holders }

/// The market page sections, one at a time, as the design shows them.
class _MarketTabs extends StatefulWidget {
  final MarketDetailViewModel model;
  final MarketData market;

  const _MarketTabs({required this.model, required this.market});

  @override
  State<_MarketTabs> createState() => _MarketTabsState();
}

class _MarketTabsState extends State<_MarketTabs> {
  _MarketTab _tab = _MarketTab.rules;

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding12,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Segments<_MarketTab>(
            items: const [(_MarketTab.rules, 'Rules'), (_MarketTab.holders, 'Your position')],
            value: _tab,
            onChanged: (tab) => setState(() => _tab = tab),
          ),
        ),
        switch (_tab) {
          _MarketTab.rules => _RulesCard(market: widget.market),
          _MarketTab.holders => _HoldersCard(model: widget.model),
        },
      ],
    );
  }
}

class MarketDetailViewModel extends BaseViewModel {
  final String marketId;
  final int? initialOutcomeIndex;
  final MarketProvider _marketProvider = GetIt.I.get<MarketProvider>();
  final SidechainBalanceProvider _balanceProvider = GetIt.I.get<SidechainBalanceProvider>();
  final TruthcoinRPC _rpc = GetIt.I.get<TruthcoinRPC>();
  final PriceHistoryProvider _priceHistory = GetIt.I.get<PriceHistoryProvider>();
  SyncProvider? get _sync => GetIt.I.isRegistered<SyncProvider>() ? GetIt.I.get<SyncProvider>() : null;

  /// Sidechain tip height from the sync poll.
  int? tipHeight;
  String? priceHistoryError;

  final TextEditingController sharesController = TextEditingController();
  final TextEditingController sellSharesController = TextEditingController();
  final TextEditingController liquidityController = TextEditingController();
  bool isAddingLiquidity = false;

  /// The market of this page only. Two detail pages can sit in one stack, so
  /// the page never reads the shared selection of the provider.
  MarketData? market;

  /// True during the first read of the market. A trade never sets it, so the page keeps its place.
  bool isLoading = true;
  String? marketError;

  MarketOutcome? selectedOutcome;

  /// The picked answer of each question. Null is "Any answer".
  List<int?> picks = [];
  TradeMode tradeMode = TradeMode.buy;
  TradePreview? preview;
  String? previewError;
  MarketSellResponse? sellPreview;
  String? sellError;
  bool isExecuting = false;

  /// Counts the preview requests, so a late answer never wins.
  int _previewRequest = 0;
  int _sellPreviewRequest = 0;

  /// Positions of the wallet in this market, one entry per address.
  List<AddressPosition> positions = [];
  String? positionsError;

  /// Addresses of this wallet. A sell spends the shares of one of them.
  List<String> walletAddresses = [];
  String? sellerAddress;

  double get walletBalance => _balanceProvider.balance;

  /// Shares the seller address holds in the selected outcome.
  int get sellerShares {
    final outcome = selectedOutcome;
    if (outcome == null) return 0;
    final match = positions.where(
      (p) => p.address == sellerAddress && p.position.outcomeIndex == outcome.index,
    );
    return match.isEmpty ? 0 : match.first.position.shares;
  }

  /// True when the buy costs more than the wallet holds.
  bool get buyCostsTooMuch {
    final total = preview?.totalCostSats;
    if (total == null) return false;
    return satoshiToBTC(total) > walletBalance;
  }

  /// amplify_beta spends an input of the creator address, so only its wallet adds liquidity.
  bool get canAddLiquidity {
    final current = market;
    return current != null && current.isTrading && walletAddresses.contains(current.marketMaker);
  }

  int get liquidityAmountSats => int.tryParse(liquidityController.text) ?? 0;

  void onLiquidityChanged() {
    notifyListeners();
  }

  /// True when the node takes the liquidity transaction.
  Future<bool> addLiquidity(BuildContext context) async {
    if (liquidityAmountSats <= 0) return false;

    isAddingLiquidity = true;
    notifyListeners();

    final txid = await _marketProvider.addLiquidity(marketId: marketId, amountSats: liquidityAmountSats);

    isAddingLiquidity = false;

    if (txid != null) {
      liquidityController.clear();
      if (context.mounted) {
        showSailToast(context, 'Liquidity added: ${_shortTxid(txid)}', variant: SailToastVariant.success);
      }
    } else if (context.mounted) {
      showSailToast(
        context,
        _marketProvider.error ?? 'The liquidity transaction failed',
        variant: SailToastVariant.destructive,
      );
    }

    notifyListeners();
    return txid != null;
  }

  int get shares => int.tryParse(sharesController.text) ?? 0;
  int get sellShares => int.tryParse(sellSharesController.text) ?? 0;

  List<MarketOutcome> get orderedOutcomes {
    final outcomes = [...?market?.outcomes];
    outcomes.sort((a, b) => a.displayIndex.compareTo(b.displayIndex));
    return outcomes;
  }

  /// The questions of a market with two or more dimensions. Empty for a
  /// market of one dimension.
  List<MarketDimension> get questions {
    final dimensions = market?.dimensions ?? const [];
    return dimensions.length >= 2 ? dimensions : const [];
  }

  bool get hasQuestions => questions.isNotEmpty;

  /// The outcomes that agree with every pick.
  List<MarketOutcome> get matchingOutcomes => [
    for (final outcome in orderedOutcomes)
      if (_matchesPicks(outcome)) outcome,
  ];

  bool _matchesPicks(MarketOutcome outcome) {
    for (var i = 0; i < picks.length; i++) {
      if (picks[i] != null && outcome.coordinates[i] != picks[i]) return false;
    }
    return true;
  }

  /// Sets the answer of one question. With an answer for every question, the
  /// page selects the one outcome that matches. Else it selects no outcome.
  void setPick(int question, int? answer) {
    picks = [...picks]..[question] = answer;
    _selectPicked();
  }

  void clearPicks() {
    picks = List<int?>.filled(questions.length, null);
    _selectPicked();
  }

  void _selectPicked() {
    final outcome = picks.contains(null) ? null : matchingOutcomes.first;
    _setSelection(outcome);
  }

  MarketDetailViewModel({required this.marketId, this.initialOutcomeIndex});

  void init() {
    _marketProvider.addListener(_onProviderChange);
    _balanceProvider.addListener(_onProviderChange);
    _sync?.addListener(_onSyncChange);
    tipHeight = _truthcoinTip();
    load();
  }

  int? _truthcoinTip() {
    final info = _sync?.sidechains[SidechainType.SIDECHAIN_TYPE_TRUTHCOIN];
    if (info == null || info.mainchainSyncing) return tipHeight;
    return info.progressCurrent.toInt();
  }

  void _onSyncChange() {
    final tip = _truthcoinTip();
    if (tip == tipHeight) return;
    tipHeight = tip;
    notifyListeners();
    unawaited(loadPriceHistory());
  }

  bool _historyLoading = false;
  bool _historyStale = false;

  /// Runs one load at a time. A call during a load runs one more load after it.
  Future<void> loadPriceHistory() async {
    if (_historyLoading) {
      _historyStale = true;
      return;
    }
    _historyLoading = true;
    do {
      _historyStale = false;
      try {
        await _priceHistory.loadFromNode(_rpc, marketId);
        priceHistoryError = null;
      } catch (e) {
        priceHistoryError = 'Could not load the price history: $e';
      }
    } while (_historyStale);
    _historyLoading = false;
    notifyListeners();
  }

  Future<void> load() async {
    market = null;
    marketError = null;
    selectedOutcome = null;
    picks = [];
    positions = [];
    _previewRequest++;
    _sellPreviewRequest++;
    preview = null;
    previewError = null;
    sellPreview = null;
    sellError = null;
    sharesController.clear();
    sellSharesController.clear();
    notifyListeners();

    isLoading = true;
    notifyListeners();
    await loadWalletAddresses();
    await loadMarket();
    isLoading = false;
    notifyListeners();
    await loadPriceHistory();
  }

  void _onProviderChange() {
    // A trade reloads the market, so a page that already holds one takes the
    // fresh entry. A page whose own load failed keeps its error state.
    final fresh = _marketProvider.marketDetails[marketId];
    if (market != null && fresh != null && !identical(fresh, market)) {
      market = fresh;
      // The selection names an outcome of the old snapshot, so it reads the
      // same index in the new one.
      final index = selectedOutcome?.index;
      if (index != null) {
        for (final outcome in fresh.outcomes) {
          if (outcome.index == index) {
            selectedOutcome = outcome;
            break;
          }
        }
      }
    }
    notifyListeners();
  }

  Future<void> loadMarket() async {
    // The call answers its own result, so a failed load of another market
    // never hides this one.
    final loaded = await _marketProvider.loadMarket(marketId);
    market = loaded;
    marketError = loaded == null ? _marketProvider.error ?? 'Market not found' : null;

    final outcomes = orderedOutcomes;
    picks = List<int?>.filled(questions.length, null);
    if (hasQuestions) {
      final initial = outcomes.where((o) => o.index == initialOutcomeIndex);
      if (initial.isNotEmpty) selectOutcome(initial.first);
    } else if (outcomes.isNotEmpty) {
      selectedOutcome = outcomes.firstWhere(
        (o) => o.index == initialOutcomeIndex,
        orElse: () => _defaultOutcome(outcomes),
      );
    }
    notifyListeners();

    await loadPositions();
  }

  /// Yes leads a binary market. Any other market leads with the best price.
  MarketOutcome _defaultOutcome(List<MarketOutcome> outcomes) {
    final yes = outcomes.where((o) => o.name.toLowerCase() == 'yes');
    if (outcomes.length == 2 && yes.isNotEmpty) return yes.first;
    return outcomes.reduce((a, b) => b.currentPrice > a.currentPrice ? b : a);
  }

  Future<void> loadWalletAddresses() async {
    try {
      walletAddresses = await _rpc.getWalletAddresses();
    } catch (e) {
      walletAddresses = [];
      positionsError = 'Failed to read the wallet addresses: $e';
      notifyListeners();
      return;
    }

    // The read worked, so an error of an older try stops here.
    positionsError = null;
    sellerAddress = walletAddresses.isEmpty ? null : walletAddresses.first;
    notifyListeners();
  }

  void setSellerAddress(String address) {
    sellerAddress = address;
    sellSharesController.clear();
    sellPreview = null;
    notifyListeners();
  }

  /// Put every share the address holds into the sell field.
  Future<void> sellEverything() async {
    if (sellerShares <= 0) return;
    sellSharesController.text = '$sellerShares';
    await updateSellPreview();
  }

  /// Reads the position of every wallet address in this market. The node
  /// scopes market_positions to one address.
  Future<void> loadPositions() async {
    if (walletAddresses.isEmpty) {
      // The address error of loadWalletAddresses stands.
      positions = [];
      notifyListeners();
      return;
    }

    final collected = <AddressPosition>[];

    for (final address in walletAddresses) {
      try {
        final response = await _rpc.marketPositions(address: address, marketId: marketId);
        for (final position in UserHoldings.fromJson(response).positions) {
          collected.add(AddressPosition(address, position));
        }
      } catch (e) {
        positions = [];
        positionsError = 'Failed to load the positions of $address: $e';
        notifyListeners();
        return;
      }
    }

    positions = collected;
    positionsError = null;
    notifyListeners();
  }

  /// Adds [more] shares to the buy field.
  void addShares(int more) {
    sharesController.text = '${shares + more}';
    unawaited(updatePreview());
  }

  /// The most a buy pays: the quote and a 2 percent slippage step.
  int? get buyLimitSats {
    final total = preview?.totalCostSats;
    return total == null ? null : total + (total ~/ 50).clamp(1, 1 << 30);
  }

  /// The least a sell takes: the quote less a 2 percent slippage step.
  int? get sellFloorSats {
    final net = sellPreview?.netProceedsSats;
    return net == null ? null : (net - (net ~/ 50).clamp(1, 1 << 30)).clamp(0, net);
  }

  void setTradeMode(TradeMode mode) {
    tradeMode = mode;
    notifyListeners();
  }

  /// Selects [outcome] to trade. In a market with questions, the picks take
  /// the answers of the outcome.
  void selectOutcome(MarketOutcome outcome) {
    if (hasQuestions) picks = [...outcome.coordinates];
    _setSelection(outcome);
  }

  void _setSelection(MarketOutcome? outcome) {
    _previewRequest++;
    _sellPreviewRequest++;
    selectedOutcome = outcome;
    preview = null;
    sellPreview = null;
    previewError = null;
    sellError = null;
    notifyListeners();
  }

  Future<void> updatePreview() async {
    if (selectedOutcome == null || shares <= 0) {
      _previewRequest++;
      preview = null;
      previewError = null;
      notifyListeners();
      return;
    }

    // Drop the old quote at once. A stale quote must never arm the button
    // while the new one loads.
    final request = ++_previewRequest;
    preview = null;
    previewError = null;
    notifyListeners();

    final result = await _marketProvider.buySharesPreview(
      marketId: marketId,
      outcomeIndex: selectedOutcome!.index,
      shares: shares,
    );
    if (request != _previewRequest) return;

    if (result.hasError) {
      preview = null;
      previewError = result.error;
    } else {
      preview = result;
      previewError = null;
    }

    notifyListeners();
  }

  Future<void> updateSellPreview() async {
    final address = sellerAddress ?? '';
    if (selectedOutcome == null || sellShares <= 0 || address.isEmpty) {
      _sellPreviewRequest++;
      sellPreview = null;
      sellError = null;
      notifyListeners();
      return;
    }

    final request = ++_sellPreviewRequest;
    sellPreview = null;
    sellError = null;
    notifyListeners();

    final result = await _marketProvider.sellSharesPreview(
      marketId: marketId,
      outcomeIndex: selectedOutcome!.index,
      shares: sellShares,
      sellerAddress: address,
    );
    if (request != _sellPreviewRequest) return;

    sellPreview = result;
    sellError = result == null ? 'The node gave no sell preview' : null;
    notifyListeners();
  }

  Future<void> executeBuy(BuildContext context) async {
    if (selectedOutcome == null || shares <= 0 || preview == null) return;

    isExecuting = true;
    notifyListeners();

    // The node rejects a buy without a cost limit. max_cost caps the market
    // charge, so it holds the previewed cost and a 2 percent slippage step.
    // The node pays its own miner fee, which max_cost never covers.
    final limit = buyLimitSats;
    final txid = await _marketProvider.buyShares(
      marketId: marketId,
      outcomeIndex: selectedOutcome!.index,
      shares: shares,
      maxCost: limit,
    );

    isExecuting = false;

    if (txid != null) {
      sharesController.clear();
      preview = null;
      await loadPositions();
      if (context.mounted) {
        showSailToast(context, 'Bought shares: ${_shortTxid(txid)}', variant: SailToastVariant.success);
      }
    } else if (context.mounted) {
      showSailToast(
        context,
        _marketProvider.error ?? 'The buy failed',
        variant: SailToastVariant.destructive,
      );
    }

    notifyListeners();
  }

  Future<void> executeSell(BuildContext context) async {
    final address = sellerAddress ?? '';
    if (selectedOutcome == null || sellShares <= 0 || address.isEmpty || sellPreview == null) return;

    isExecuting = true;
    notifyListeners();

    final floor = sellFloorSats;
    final txid = await _marketProvider.sellShares(
      marketId: marketId,
      outcomeIndex: selectedOutcome!.index,
      shares: sellShares,
      sellerAddress: address,
      minProceeds: floor,
    );

    isExecuting = false;

    if (txid != null) {
      sellSharesController.clear();
      sellPreview = null;
      await loadPositions();
      if (context.mounted) {
        showSailToast(context, 'Sold shares: ${_shortTxid(txid)}', variant: SailToastVariant.success);
      }
    } else if (context.mounted) {
      showSailToast(
        context,
        _marketProvider.error ?? 'The sell failed',
        variant: SailToastVariant.destructive,
      );
    }

    notifyListeners();
  }

  String _shortTxid(String txid) => txid.length > 16 ? txid.substring(0, 16) : txid;

  @override
  void dispose() {
    _marketProvider.removeListener(_onProviderChange);
    _balanceProvider.removeListener(_onProviderChange);
    _sync?.removeListener(_onSyncChange);
    sharesController.dispose();
    sellSharesController.dispose();
    liquidityController.dispose();
    super.dispose();
  }
}

/// The first 8 and last 4 characters of an address.
String shortAddress(String address) =>
    address.length <= 14 ? address : '${address.substring(0, 8)}…${address.substring(address.length - 4)}';
