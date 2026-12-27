import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/main.dart' show SubWindowTypes;
import 'package:bitwindow/pages/learn_page.dart';
import 'package:bitwindow/pages/merchants/chain_merchants_dialog.dart';
import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/modern_message_signer.dart';
import 'package:bitwindow/widgets/modern_paper_wallet.dart';
import 'package:bitwindow/widgets/modern_proof_of_funds.dart';
import 'package:bitwindow/widgets/modern_psbt_signer.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The menu bar menus, for a phone, which has no menu bar.
class ShellMenus extends InheritedWidget {
  final List<PlatformMenuItem> menus;

  const ShellMenus({super.key, required this.menus, required super.child});

  static List<PlatformMenuItem> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellMenus>()?.menus ?? const [];

  @override
  bool updateShouldNotify(ShellMenus oldWidget) => menus != oldWidget.menus;
}

/// One tool of the More page.
class MoreItem {
  final String label;
  final SailSVGAsset icon;
  final Future<void> Function()? onTap;

  const MoreItem(this.label, this.icon, this.onTap);
}

/// The groups of the L1 More page, in order.
Map<String, List<MoreItem>> moreGroups(BuildContext context) {
  final router = GetIt.I.get<AppRouter>();
  MoreItem wallet(String label, SailSVGAsset icon) => MoreItem(label, icon, () async => openWalletSubtab(label));
  MoreItem coins(String label, SailSVGAsset icon) => MoreItem(label, icon, () {
    openWalletSubtab(label);
    return GetIt.I.get<TransactionProvider>().fetch();
  });
  MoreItem tool(String label, SailSVGAsset icon) => MoreItem(label, icon, () async {
    await router.navigate(const LearnRoute());
    LearnPage.openSubtab(label);
  });
  MoreItem network(String label, SailSVGAsset icon, String subtab) =>
      MoreItem(label, icon, () async => openNetworkSubtab(subtab));
  MoreItem window(String label, SailSVGAsset icon, SailWindow target) =>
      MoreItem(label, icon, () async => GetIt.I.get<WindowProvider>().open(target));
  MoreItem link(String label, SailSVGAsset icon, String url) => MoreItem(label, icon, () => openUrl(Uri.parse(url)));

  return {
    'Wallet': [
      wallet('UTXOs', SailSVGAsset.coins),
      window('Address Book', SailSVGAsset.atSign, SubWindowTypes.addressbook),
      wallet('Checks', SailSVGAsset.clipboardPaste),
      MoreItem('Paper Wallet', SailSVGAsset.wallet, () => showPaperWallet(context)),
      coins('Deniability', SailSVGAsset.eyeOff),
      coins(WalletPage.consolidateSubtabLabel, SailSVGAsset.layers),
      wallet('Multisig Lounge', SailSVGAsset.shield),
      MoreItem('PSBT Signer', SailSVGAsset.iconPen, () => showPsbtSigner(context)),
      MoreItem('Proof of Funds', SailSVGAsset.badgeCheck, () => showProofOfFunds(context)),
      MoreItem('Open URI Link', SailSVGAsset.externalLink, () => openBitcoinUriLink(context)),
      MoreItem(
        'Transaction Censorship',
        SailSVGAsset.eye,
        openTransactionCensorship,
      ),
      MoreItem('Chain Merchants', SailSVGAsset.landmark, () => showChainMerchants(context)),
      if (GetIt.I.get<BitcoinConfProvider>().drivechainFeaturesAvailable)
        wallet(WalletPage.startersSubtabLabel, SailSVGAsset.key),
    ],
    'Use Bitcoin': [
      wallet('Timestamps', SailSVGAsset.clock),
      wallet('BitDrive', SailSVGAsset.folder),
      MoreItem('Broadcast CoinNews', SailSVGAsset.newspaper, () => displayBroadcastNewsDialog(context)),
      MoreItem(
        'OP_RETURN Graffiti',
        SailSVGAsset.messageCircle,
        () async => openWalletSubtab(WalletPage.graffitiSubtabLabel),
      ),
      MoreItem('Sign / Verify Message', SailSVGAsset.iconPen, () => showMessageSigner(context)),
    ],
    'Tools': [
      network('Block Explorer', SailSVGAsset.search, MiningPage.blockExplorerSubtabLabel),
      MoreItem('Console', SailSVGAsset.iconTerminal, () async => router.navigate(const ConsoleRoute())),
      wallet('Decode Transaction', SailSVGAsset.fileText),
      tool('HD Wallet Explorer', SailSVGAsset.wallet),
      tool('Hash Calculator', SailSVGAsset.copy),
      tool('Merkle Tree', SailSVGAsset.split),
      tool('Converter', SailSVGAsset.arrowRightLeft),
      if (hasMiningTab() && (minesHere() || regtestMines() || signetOnly()))
        network('Mining', SailSVGAsset.pickaxe, MiningPage.miningSubtabLabel),
      if (hasMiningTab()) network('Mining Pools', SailSVGAsset.boxes, MiningPage.poolsSubtabLabel),
      network('Network Statistics', SailSVGAsset.iconNetwork, MiningPage.overviewSubtabLabel),
      window('Debug Window', SailSVGAsset.bug, SubWindowTypes.debug),
      network('View Logs', SailSVGAsset.menu, MiningPage.logsSubtabLabel),
      if (GetIt.I.get<BitcoinConfProvider>().drivechainFeaturesAvailable)
        MoreItem(
          'Sidechain Activation',
          SailSVGAsset.badgeCheck,
          openSidechainActivation,
        ),
      if (RegtestMiningProvider.isRegtest)
        MoreItem(
          'Regtest Scripts',
          SailSVGAsset.flaskConical,
          () async => router.navigate(const RegtestScriptsRoute()),
        ),
    ],
    'Help': [
      tool(LearnPage.learnSubtabLabel, SailSVGAsset.bookOpen),
      link('Documentation', SailSVGAsset.fileText, 'https://drivechain.info'),
      link('Report Issue', SailSVGAsset.triangleAlert, 'https://github.com/LayerTwo-Labs/drivechain-frontends/issues'),
      link('Telegram', SailSVGAsset.telegram, 'https://t.me/DcInsiders'),
    ],
  };
}

/// The icon of each menu bar item that the More page of a phone lists.
const Map<String, SailSVGAsset> menuIcons = {
  'About BitWindow': SailSVGAsset.info,
  'Change Theme': SailSVGAsset.darkMode,
  'Edit Home Page': SailSVGAsset.iconPen,
  'Create New Wallet': SailSVGAsset.plus,
  'Import Wallet Seed': SailSVGAsset.arrowDown,
  'Backup': SailSVGAsset.iconDownload,
  'Restore': SailSVGAsset.upload,
  'Encrypt Wallet': SailSVGAsset.lock,
  'Lock Wallet': SailSVGAsset.lock,
  'Change Password': SailSVGAsset.key,
  'Remove Encryption': SailSVGAsset.x,
};

/// Every tool of L1, in groups.
@RoutePage()
class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    return ListenableBuilder(
      listenable: GetIt.I.get<BitcoinConfProvider>(),
      builder: (context, _) => MoreView(
        groups: (context) => {
          ...moreGroups(context),
          if (phone)
            for (final menu in ShellMenus.of(context).whereType<PlatformMenu>())
              if (menu.label == 'bitwindow' || menu.label == 'Wallet')
                menu.label == 'Wallet' ? 'Manage Wallets' : 'BitWindow': [
                  for (final item in flatMenuItems(menu.menus))
                    MoreItem(
                      item.label,
                      menuIcons[item.label] ?? SailSVGAsset.chevronRight,
                      item.onSelected == null ? null : () async => item.onSelected!(),
                    ),
                  if (menu.label == 'bitwindow')
                    MoreItem(
                      'Settings',
                      SailSVGAsset.settings,
                      () async => GetIt.I.get<AppRouter>().navigate(SettingsRoute()),
                    ),
                ],
        },
      ),
    );
  }
}

/// Cards of tools under the title More.
class MoreView extends StatelessWidget {
  /// The rows of each group. The context is of the page column, so a row can open a panel beside the page.
  final Map<String, List<MoreItem>> Function(BuildContext context) groups;

  /// Shows above the groups.
  final Widget? top;

  const MoreView({super.key, required this.groups, this.top});

  @override
  Widget build(BuildContext context) => QtPage(
    child: ModernColumns(
      child: Builder(
        builder: (context) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: modernGap,
            children: [
              const ModernText('More', size: 28),
              ?top,
              for (final MapEntry(:key, :value) in groups(context).entries)
                ModernCard(
                  title: key,
                  child: ModernRowGrid(
                    children: [
                      for (final item in value)
                        ModernRow(
                          key: ValueKey('more_${item.label}'),
                          icon: item.icon,
                          title: item.label,
                          onTap: item.onTap,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
