import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/market.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/providers/price_history_provider.dart';
import 'package:truthcoin/widgets/price_chart.dart';

/// Chance of an outcome, written in percent. One share pays one satoshi, so
/// the LMSR price of a share is also its chance.
String formatChance(double price) => '${(price * 100).round()}%';

/// The line under the top outcomes that names how many the card leaves out.
String moreOutcomesText(int count) => count == 1 ? '+ 1 more outcome' : '+ $count more outcomes';

/// Two letters that stand for the market, taken from the title.
String marketInitials(String title) {
  final words = title.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  final letters = words.map((w) => w[0].toUpperCase()).take(2).join();
  return letters.isEmpty ? '?' : letters;
}

/// A compact volume: 1.2 BTC, 340k sats.
String formatVolume(int sats) {
  if (sats >= 100000000) return '${(sats / 100000000).toStringAsFixed(sats >= 1000000000 ? 1 : 2)} BTC';
  if (sats >= 1000000) return '${(sats / 1000000).toStringAsFixed(1)}M sats';
  if (sats >= 1000) return '${(sats / 1000).toStringAsFixed(sats >= 100000 ? 0 : 1)}k sats';
  return '$sats sats';
}

/// The move of a chance over the last day, in points: +3 pts.
String formatChange(double points) => '${points >= 0 ? '+' : '−'}${points.abs().round()} pts';

/// A market in the grid, with the outcome prices the node reports.
class MarketCard extends StatelessWidget {
  /// Every card has this height, so a grid row lines up.
  static const double height = 236;

  final MarketSummary market;

  /// Full market data. The card shows prices as soon as it arrives.
  final MarketData? detail;

  /// Price series of the leading outcome, for the small chart.
  final List<PricePoint> history;

  /// Move of the leading outcome over the last day, in points.
  final double? dayChange;

  final VoidCallback onTap;
  final void Function(int outcomeIndex) onTradeOutcome;

  const MarketCard({
    super.key,
    required this.market,
    required this.detail,
    required this.onTap,
    required this.onTradeOutcome,
    this.history = const [],
    this.dayChange,
  });

  List<MarketOutcome> get _outcomes {
    final outcomes = [...?detail?.outcomes];
    outcomes.sort((a, b) => a.displayIndex.compareTo(b.displayIndex));
    return outcomes;
  }

  bool get _isBinary => market.outcomeCount == 2;

  /// The only decision of the market, when it asks for a number.
  MarketDimension? get _scale {
    final dimensions = detail?.dimensions ?? const <MarketDimension>[];
    return dimensions.length == 1 && dimensions.first.kind == MarketDimensionKind.scaled ? dimensions.first : null;
  }

  MarketOutcome? get _yesOutcome {
    final outcomes = _outcomes;
    if (outcomes.length != 2) return null;
    return outcomes.firstWhere(
      (o) => o.label.toLowerCase() == 'yes',
      orElse: () => outcomes.last,
    );
  }

  MarketOutcome? get _noOutcome {
    final outcomes = _outcomes;
    if (outcomes.length != 2) return null;
    final yes = _yesOutcome;
    return outcomes.firstWhere((o) => o != yes, orElse: () => outcomes.first);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    // The tap target sits inside the card: the selection area of SailCard
    // wins a tap over a detector around it.
    return SizedBox(
      height: height,
      child: SailCard(
        padding: false,
        child: SailTappable(
          onTap: () async => onTap(),
          borderRadius: theme.chrome.radiusLarge,
          child: Padding(
            padding: const EdgeInsets.all(SailStyleValues.padding16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CardHeader(
                  market: market,
                  yes: _isBinary && market.isTrading ? _yesOutcome : null,
                  scale: _scale,
                ),
                const SizedBox(height: SailStyleValues.padding12),
                Expanded(
                  child: !market.isTrading
                      ? _ClosedPrices(outcomes: _outcomes)
                      : _isBinary
                      ? _BinaryBody(
                          yes: _yesOutcome,
                          no: _noOutcome,
                          history: history,
                          dayChange: dayChange,
                          scaled: _scale != null,
                          onTradeOutcome: onTradeOutcome,
                        )
                      : _OutcomeList(outcomes: _outcomes, onTap: onTap),
                ),
                const SizedBox(height: SailStyleValues.padding12),
                _CardFooter(market: market, tags: detail?.tags ?? const []),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The colored tile with the market initials.
class MarketAvatar extends StatelessWidget {
  final String title;
  final double size;

  const MarketAvatar({super.key, required this.title, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final palette = theme.colors.chartPalette;
    final color = palette[title.codeUnits.fold(0, (sum, unit) => sum + unit) % palette.length];

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: theme.chrome.radius),
      child: SailText.primary12(marketInitials(title), color: color),
    );
  }
}

class _CardHeader extends StatelessWidget {
  final MarketSummary market;
  final MarketOutcome? yes;
  final MarketDimension? scale;

  const _CardHeader({required this.market, required this.yes, this.scale});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final expected = yes == null ? null : scale?.scaleValue(yes!.currentPrice);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MarketAvatar(title: market.title),
        const SizedBox(width: SailStyleValues.padding12),
        Expanded(
          child: SailText.primary14(market.title, bold: true, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        if (expected != null) ...[
          const SizedBox(width: SailStyleValues.padding12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SailText.primary20(formatScaleValue(expected), bold: true),
              SailText.secondary12('expected'),
            ],
          ),
        ] else if (yes != null) ...[
          const SizedBox(width: SailStyleValues.padding12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SailText.primary20(
                formatChance(yes!.currentPrice),
                bold: true,
                color: yes!.currentPrice >= 0.5 ? theme.colors.success : theme.colors.text,
              ),
              SailText.secondary12('chance'),
            ],
          ),
        ],
      ],
    );
  }
}

class _BinaryBody extends StatelessWidget {
  final MarketOutcome? yes;
  final MarketOutcome? no;
  final List<PricePoint> history;
  final double? dayChange;

  /// A scaled market buys Higher or Lower, and its price is no chance.
  final bool scaled;
  final void Function(int outcomeIndex) onTradeOutcome;

  const _BinaryBody({
    required this.yes,
    required this.no,
    required this.history,
    required this.dayChange,
    required this.onTradeOutcome,
    this.scaled = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final yes = this.yes;
    final no = this.no;
    final change = dayChange;
    final rising = (change ?? 0) >= 0;
    final trend = rising ? theme.colors.success : theme.colors.error;

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: change != null && change.abs() >= 1
                    ? SailText.secondary12('${formatChange(change)} today', color: trend)
                    : SailText.secondary12(history.length < 2 ? '' : 'No move today'),
              ),
              const SizedBox(width: SailStyleValues.padding16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Sparkline(points: history, color: trend, width: null, height: null),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SailStyleValues.padding08),
        if (yes == null || no == null)
          const Row(
            spacing: SailStyleValues.padding08,
            children: [
              Expanded(child: _PricePlaceholder()),
              Expanded(child: _PricePlaceholder()),
            ],
          )
        else
          Row(
            spacing: SailStyleValues.padding08,
            children: [
              Expanded(
                child: OutcomeTradeButton(
                  label: scaled ? 'Buy Higher' : 'Buy ${yes.label}',
                  price: scaled ? null : formatChance(yes.currentPrice),
                  tone: OutcomeTone.yes,
                  onTap: () => onTradeOutcome(yes.index),
                ),
              ),
              Expanded(
                child: OutcomeTradeButton(
                  label: scaled ? 'Buy Lower' : 'Buy ${no.label}',
                  price: scaled ? null : formatChance(no.currentPrice),
                  tone: OutcomeTone.no,
                  onTap: () => onTradeOutcome(no.index),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// An outcome with its chance, on a bar as wide as the chance.
class _PriceRow extends StatelessWidget {
  final MarketOutcome outcome;

  const _PriceRow({required this.outcome});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return ClipRRect(
      borderRadius: theme.chrome.radiusSmall,
      child: Stack(
        children: [
          Positioned.fill(
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: outcome.currentPrice.clamp(0.0, 1.0),
              child: ColoredBox(color: theme.colors.formField),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08, vertical: 4),
            child: Row(
              children: [
                Expanded(child: SailText.primary13(outcome.label)),
                SailText.primary13(formatChance(outcome.currentPrice)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A closed market shows its last prices, and takes no trade.
class _ClosedPrices extends StatelessWidget {
  final List<MarketOutcome> outcomes;

  const _ClosedPrices({required this.outcomes});

  @override
  Widget build(BuildContext context) {
    if (outcomes.isEmpty) {
      return const Align(alignment: Alignment.bottomCenter, child: _PricePlaceholder());
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SailStyleValues.padding04,
      children: [for (final outcome in outcomes.take(3)) _PriceRow(outcome: outcome)],
    );
  }
}

class _PricePlaceholder extends StatelessWidget {
  const _PricePlaceholder();

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return Container(
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
      child: SailText.secondary12('price loads'),
    );
  }
}

class _OutcomeList extends StatelessWidget {
  final List<MarketOutcome> outcomes;
  final VoidCallback onTap;

  const _OutcomeList({required this.outcomes, required this.onTap});

  @override
  Widget build(BuildContext context) {
    if (outcomes.isEmpty) {
      return const Column(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: SailStyleValues.padding08,
        children: [_PricePlaceholder(), _PricePlaceholder()],
      );
    }

    final byPrice = [...outcomes]..sort((a, b) => b.currentPrice.compareTo(a.currentPrice));

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final outcome in byPrice.take(3)) ...[
          _PriceRow(outcome: outcome),
          const SizedBox(height: 2),
        ],
        const Spacer(),
        Row(
          children: [
            Expanded(
              child: byPrice.length > 3
                  ? SailTappable(
                      onTap: () async => onTap(),
                      child: SailText.secondary12(moreOutcomesText(byPrice.length - 3)),
                    )
                  : const SizedBox.shrink(),
            ),
            SailButton(
              plainLabel: true,
              small: true,
              label: 'Trade',
              variant: ButtonVariant.secondary,
              onPressed: () async => onTap(),
            ),
          ],
        ),
      ],
    );
  }
}

class _CardFooter extends StatelessWidget {
  final MarketSummary market;
  final List<String> tags;

  const _CardFooter({required this.market, required this.tags});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SailText.secondary12(
            [
              '${formatVolume(market.volumeSats)} vol',
              if (market.outcomeCount > 2) '${market.outcomeCount} outcomes',
              if (tags.isNotEmpty) tags.first,
            ].join(' · '),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        SailStatusDot(
          tone: switch (market.marketState) {
            MarketState.trading => SailStatusTone.success,
            MarketState.ossified => SailStatusTone.neutral,
            MarketState.cancelled || MarketState.invalid => SailStatusTone.error,
          },
        ),
        const SizedBox(width: 6),
        SailText.secondary12(market.marketState.displayName),
      ],
    );
  }
}

enum OutcomeTone { yes, no }

/// A tinted button that buys one outcome.
class OutcomeTradeButton extends StatelessWidget {
  final String label;
  final String? price;
  final OutcomeTone tone;
  final VoidCallback onTap;

  const OutcomeTradeButton({
    super.key,
    required this.label,
    required this.tone,
    required this.onTap,
    this.price,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final color = tone == OutcomeTone.yes ? theme.colors.success : theme.colors.error;

    return SailTappable(
      onTap: () async => onTap(),
      borderRadius: theme.chrome.radius,
      child: Container(
        height: 36,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: theme.chrome.radius,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: SailStyleValues.padding04,
          children: [
            Flexible(
              child: SailText.primary13(label, color: color, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (price != null) SailText.primary13(price!, color: color),
          ],
        ),
      ),
    );
  }
}
