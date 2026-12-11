import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/providers/price_provider.dart';

/// The USD price of the active coin in the status bar, for example "ECX $18.21".
/// Only the Modern theme shows it, and only when a price is known.
class BarPrice extends StatelessWidget {
  const BarPrice({super.key});

  @override
  Widget build(BuildContext context) {
    if (SailTheme.of(context).style != SailThemeStyle.bitwindowV2) {
      return const SizedBox.shrink();
    }
    final prices = GetIt.I.get<PriceProvider>();
    return ListenableBuilder(
      listenable: prices,
      builder: (context, _) {
        final price = prices.usdPrice;
        if (price == null) {
          return const SizedBox.shrink();
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SailText.secondary12('${activeTicker.symbol} ${formatUsd(price)}'),
            const DividerDot(),
          ],
        );
      },
    );
  }
}
