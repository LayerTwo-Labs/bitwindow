import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/accounts/accounts_page.dart';
import 'package:bitwindow/pages/accounts/sidechain_account_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Shows the Accounts home, or the account in [selectedAccount].
Future<void> openAccountsHome() async {
  selectedAccount.value = null;
  await GetIt.I.get<AppRouter>().navigate(SidechainsRoute(children: [const AccountsRoute()]));
}

/// Opens the slot list of the Sidechains page under Accounts.
Future<void> openSidechainSlots() =>
    GetIt.I.get<AppRouter>().navigate(SidechainsRoute(children: [const SidechainSlotsRoute()]));

/// The first page of the Accounts tab: all accounts, or one sidechain account. A phone shows the slot list.
@RoutePage()
class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (SailStyleValues.phoneLayout(context)) {
      return const SidechainSlotsPage();
    }
    return QtPage(
      child: ValueListenableBuilder<String?>(
        valueListenable: selectedAccount,
        builder: (context, account, _) =>
            account == null ? const AccountsHome() : SidechainAccountPage(key: ValueKey(account), accountKey: account),
      ),
    );
  }
}
