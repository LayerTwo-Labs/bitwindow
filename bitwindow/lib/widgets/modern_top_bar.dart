import 'package:bitwindow/widgets/node_panel.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/providers/price_provider.dart';

/// The bar over the page: Search at the left; the node, the price, notifications, settings and the wallet at the right.
class ModernTopBar extends StatelessWidget {
  /// Under this width Search is a round button.
  static const double _wide = 700;

  /// The maximum width of the node pill and of the wallet.
  static const double _pillMax = 220;

  /// The width of the bell, Settings, the wallet picture and their gaps. The node pill gets the rest first.
  static const double _fixedNarrow = 2 * modernControlHeight + 8 + 8 + modernGap + 64;

  final VoidCallback onSearch;
  final VoidCallback onNode;
  final VoidCallback onSettings;
  final Widget wallet;

  /// Dims the bar and blocks its taps, while the user edits the home page.
  final bool locked;

  const ModernTopBar({
    super.key,
    required this.onSearch,
    required this.onNode,
    required this.onSettings,
    required this.wallet,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    final prices = GetIt.I.get<PriceProvider>();
    return ListenableBuilder(
      listenable: prices,
      builder: (context, _) => _bar(context, pricePillText(prices.usdPrice)),
    );
  }

  Widget _bar(BuildContext context, String? price) {
    return IgnorePointer(
      ignoring: locked,
      child: Opacity(
        opacity: locked ? 0.4 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(modernPageMargin, modernGap, modernPageMargin, modernGap),
          child: SizedBox(
            height: modernControlHeight,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= _wide;
                final pillMax = wide
                    ? _pillMax
                    : (constraints.maxWidth - modernControlHeight - modernGap - _fixedNarrow).clamp(0.0, _pillMax);
                // The price shows only when Search, the node pill and the wallet keep their full width.
                final taken = wide
                    ? _SearchField.widthOf(context) + modernGap + _fixedNarrow - 64 + 2 * _pillMax
                    : modernControlHeight + modernGap + _fixedNarrow + _pillMax;
                final shown = price != null && constraints.maxWidth - taken >= PricePill.widthOf(context, price) + 8;
                final right = Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: pillMax),
                      child: NodePill(onTap: onNode),
                    ),
                    if (shown) ...[const SizedBox(width: 8), PricePill(text: price)],
                    const SizedBox(width: 8),
                    const ModernBell(),
                    const SizedBox(width: 8),
                    ModernRoundButton(
                      key: const ValueKey('top_bar_settings'),
                      icon: SailSVGAsset.settings,
                      tooltip: 'Settings',
                      onTap: () async => onSettings(),
                    ),
                    const SizedBox(width: modernGap),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: _pillMax),
                        child: wallet,
                      ),
                    ),
                  ],
                );
                return Row(
                  children: wide
                      ? [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 360),
                                child: _SearchField(onTap: onSearch),
                              ),
                            ),
                          ),
                          const SizedBox(width: modernGap),
                          right,
                        ]
                      : [
                          ModernRoundButton(
                            key: const ValueKey('top_bar_search'),
                            icon: SailSVGAsset.search,
                            tooltip: 'Search',
                            onTap: () async => onSearch(),
                          ),
                          const SizedBox(width: modernGap),
                          Expanded(
                            child: Align(alignment: Alignment.centerRight, child: right),
                          ),
                        ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

double _textWidth(BuildContext context, String text) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: ModernText.styleOf(context)),
    textDirection: TextDirection.ltr,
    textScaler: ModernText.scalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

/// The price pill text, such as "ECX $15.62". Null while no price is known.
String? pricePillText(double? usd) => usd != null && usd > 0 ? '${activeTicker.symbol} ${formatUsd(usd)}' : null;

/// The coin price in the top bar, such as "ECX $15.62".
class PricePill extends StatelessWidget {
  static const double _padding = 16;

  final String text;

  const PricePill({super.key, required this.text});

  /// The width of the pill with [text].
  static double widthOf(BuildContext context, String text) => _textWidth(context, text) + 2 * _padding;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('top_bar_price'),
    height: modernControlHeight,
    padding: const EdgeInsets.symmetric(horizontal: _padding),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: SailTheme.of(context).colors.backgroundSecondary,
      borderRadius: BorderRadius.circular(modernControlHeight / 2),
    ),
    child: ModernText(text),
  );
}

class _SearchField extends StatelessWidget {
  final VoidCallback onTap;

  const _SearchField({required this.onTap});

  /// The width of the field with its whole label.
  static double widthOf(BuildContext context) => 18 + 16 + 12 + _textWidth(context, 'Search') + 18;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SelectionContainer.disabled(
      child: SailTappable(
        key: const ValueKey('top_bar_search'),
        onTap: () async => onTap(),
        borderRadius: BorderRadius.circular(modernControlHeight / 2),
        child: Container(
          height: modernControlHeight,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: theme.colors.backgroundSecondary,
            borderRadius: BorderRadius.circular(modernControlHeight / 2),
          ),
          child: Row(
            children: [
              SailSVG.fromAsset(SailSVGAsset.search, width: 16, height: 16, color: theme.colors.textSecondary),
              const SizedBox(width: 12),
              Expanded(child: ModernText('Search', color: theme.colors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The state of the node, such as "Synced". A tap opens the node panel.
class NodePill extends StatelessWidget {
  final VoidCallback onTap;

  const NodePill({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BottomNavViewModel>.reactive(
    viewModelBuilder: nodeStatusModel,
    builder: (context, model, _) {
      final status = nodeStatus(model);
      return ModernStatusPill(
        key: const ValueKey('top_bar_node'),
        text: status.text,
        tone: status.tone,
        onTap: onTap,
      );
    },
  );
}

/// The place of the wallet picker while the app opens another wallet.
class ModernWalletSwitching extends StatelessWidget {
  const ModernWalletSwitching({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox.square(dimension: 20, child: LoadingIndicator.insideButton(SailTheme.of(context).colors.primary)),
      const SizedBox(width: 10),
      const Flexible(child: ModernText('Switching wallet...', bold: true)),
    ],
  );
}

/// The closed wallet picker: the picture, the name and a chevron.
class ModernWalletTrigger extends StatelessWidget {
  final WalletMetadata? wallet;
  final VoidCallback toggle;

  const ModernWalletTrigger({super.key, required this.wallet, required this.toggle});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final wallet = this.wallet;
    return SelectionContainer.disabled(
      child: SailTappable(
        key: const ValueKey('top_bar_wallet'),
        onTap: () async => toggle(),
        borderRadius: BorderRadius.circular(modernControlHeight / 2),
        child: SizedBox(
          height: modernControlHeight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (wallet != null) ...[
                WalletBlobAvatar(gradient: wallet.gradient, size: 32),
                const SizedBox(width: 10),
              ],
              Flexible(child: ModernText(wallet?.name ?? 'No wallet', bold: true)),
              const SizedBox(width: 10),
              SailSVG.fromAsset(SailSVGAsset.chevronDown, width: 12, height: 12, color: theme.colors.text),
            ],
          ),
        ),
      ),
    );
  }
}
