import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The top of a Home page: the balance in both units, and the round actions.
class ModernHero extends StatelessWidget {
  /// In BTC. Null shows [placeholder] and no other unit.
  final double? balance;
  final String placeholder;
  final bool loading;
  final String loadingText;
  final String? error;

  /// Shows after the balance in the other unit.
  final String? price;

  /// The parts of the line under the balance, such as "0.0600,0000 ECX unconfirmed".
  final List<String> notes;
  final Widget actions;

  /// Shows under the round actions.
  final Widget? footer;

  const ModernHero({
    super.key,
    required this.balance,
    this.placeholder = '-',
    this.loading = false,
    this.loadingText = 'Syncing wallet..',
    this.error,
    this.price,
    this.notes = const [],
    required this.actions,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final grey = SailTheme.of(context).colors.textSecondary;
    // The skeleton hides the zero.
    final balance = this.balance ?? (loading ? 0 : null);
    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) {
        final other = formatter.currentUnit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: modernGap),
            SailTooltip(
              message: error == null ? '' : 'Could not read the balance: $error',
              child: SailSkeletonizer(
                enabled: loading,
                description: loadingText,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ModernText(
                    balance == null ? placeholder : formatter.formatBTC(balance),
                    size: SailStyleValues.phoneLayout(context) ? 42 : 48,
                    bold: true,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (balance != null)
                  SailSkeletonizer(
                    enabled: loading,
                    description: loadingText,
                    child: UnitSwitch(
                      key: const ValueKey('home_unit'),
                      text: formatBitcoinWithUnit(balance, other),
                    ),
                  ),
                if (price case final price?) ModernText('${balance == null ? '' : ' · '}$price', color: grey),
              ],
            ),
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final (i, note) in notes.indexed)
                    ModernText(
                      i == notes.length - 1 ? note : '$note  ·  ',
                      size: 14,
                      maxLines: 3,
                      align: TextAlign.center,
                      color: grey,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 28),
            actions,
            SizedBox(height: footer == null ? 28 - modernGap : 28),
            ?footer,
          ],
        );
      },
    );
  }
}
