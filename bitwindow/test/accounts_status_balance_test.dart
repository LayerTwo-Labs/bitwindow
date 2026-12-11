import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/widgets/accounts_status_balance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'account_fixtures.dart';
import 'test_utils.dart';

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'qa';

  @override
  WalletData? get activeWallet => null;

  @override
  bool get hasNoWallet => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    await loadBundledFonts();
  });

  tearDown(() async => GetIt.I.reset());

  testWidgets('a failed balance read shows no old total in the status bar', (tester) async {
    GetIt.I.registerSingleton<AccountsProvider>(
      AccountsProvider.fixed(
        accounts: [
          const AccountInfo(
            key: bitcoinAccountKey,
            name: bitcoinAccountName,
            balanceSats: 127350000,
            balanceError: 'connection refused',
          ),
          ...fixtureAccounts.skip(1),
        ],
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.pumpSailPage(const AccountsStatusBalance());
    await tester.pumpAndSettle();

    expect(find.text('- on 3 chains'), findsOneWidget);
    expect(find.text(walletAmountText(127350000)), findsNothing);
  });
}
