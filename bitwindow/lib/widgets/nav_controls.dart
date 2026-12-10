import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

const quoteBarWidgetId = 'quote_bar';

/// The wallet and network controls, shown in the quote bar when [inQuoteBar], else in the top nav.
class NavControls extends InheritedWidget {
  final Widget wallet;
  final Widget network;
  final bool inQuoteBar;

  const NavControls({
    super.key,
    required this.wallet,
    required this.network,
    required this.inQuoteBar,
    required super.child,
  });

  static NavControls? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<NavControls>();

  @override
  bool updateShouldNotify(NavControls oldWidget) => true;
}

class TelegramButton extends StatelessWidget {
  final String? label;

  const TelegramButton({super.key, this.label});

  @override
  Widget build(BuildContext context) {
    return SailButton(
      onPressed: () async => openUrl(Uri.parse('https://t.me/DcInsiders')),
      variant: label == null ? ButtonVariant.icon : ButtonVariant.outline,
      icon: SailSVGAsset.telegram,
      label: label,
      small: true,
    );
  }
}

/// The quote bar, with the nav controls on its left.
class BitwindowQuoteBar extends StatelessWidget {
  const BitwindowQuoteBar({super.key});

  @override
  Widget build(BuildContext context) {
    final controls = NavControls.maybeOf(context);
    return QuoteBar(
      leading: controls == null || !controls.inQuoteBar
          ? null
          : QuoteBarControls(
              rows: [
                (label: 'Network:', control: controls.network, action: const TelegramButton(label: 'Open Telegram')),
                (
                  label: 'Wallet:',
                  control: controls.wallet,
                  action: const NotificationBell(label: 'Set Notifications'),
                ),
              ],
            ),
    );
  }
}
