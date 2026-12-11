import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// A maturing amount without padding zeros, e.g. '250' or '1 234 sats'.
String compactMaturing(double btc, BitcoinUnit unit) {
  if (unit == BitcoinUnit.btc && btc == btc.truncateToDouble()) {
    return '${btc.toInt()}';
  }
  return formatBitcoinWithUnit(btc, unit);
}

/// The left end of the status bar: "2.1100,0000 BTC on 3 chains".
class AccountsStatusBalance extends StatelessWidget {
  const AccountsStatusBalance({super.key});

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    final formatter = GetIt.I<FormatterProvider>();
    final balance = GetIt.I.isRegistered<BalanceProvider>() ? GetIt.I<BalanceProvider>() : null;
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, formatter, ?balance]),
      builder: (context, _) {
        if (accounts.accounts.isEmpty || GetIt.I<WalletReaderProvider>().hasNoWallet) {
          return SailText.secondary12('No wallet');
        }
        final count = accounts.accounts.length;
        final error = accounts.balanceError;
        final total = error == null ? formatter.formatSats(accounts.totalSats) : '-';
        final maturing = error == null ? balance?.maturingBalance ?? 0 : 0.0;
        final maturingText = maturing > 0 ? ' (+${compactMaturing(maturing, formatter.currentUnit)} maturing)' : '';
        return SailTooltip(
          message: error == null ? 'Total of every chain' : 'Could not read the balance: $error',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SailStatusDot(tone: error == null ? SailStatusTone.neutral : SailStatusTone.error),
              const SizedBox(width: 8),
              SailText.secondary12('$total on $count chain${count == 1 ? '' : 's'}$maturingText'),
            ],
          ),
        );
      },
    );
  }
}
