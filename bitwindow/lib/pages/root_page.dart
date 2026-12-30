import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/dialogs/change_password_dialog.dart';
import 'package:bitwindow/dialogs/encrypt_wallet_dialog.dart';
import 'package:bitwindow/dialogs/merkle_tree_dialog.dart';
import 'package:bitwindow/dialogs/network_statistics_dialog.dart';
import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/main.dart';
import 'package:bitwindow/pages/merchants/chain_merchants_dialog.dart';
import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/more_page.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/settings/settings_network.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/pages/wallet/bitcoin_uri_dialog.dart';
import 'package:bitwindow/pages/wallet/create_timestamp_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/widgets/modern_psbt_signer.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:bitwindow/utils/navigation_registry.dart';
import 'package:bitwindow/widgets/accounts_status_balance.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/datadir_network_notice.dart';
import 'package:bitwindow/widgets/edit_wallet_flow.dart';
import 'package:bitwindow/widgets/fork_countdown_timer.dart';
import 'package:bitwindow/widgets/import_descriptor_dialog.dart';
import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:bitwindow/widgets/lock_wallet_action.dart';
import 'package:bitwindow/widgets/modern_bitcoin_uri.dart';
import 'package:bitwindow/widgets/modern_checks.dart';
import 'package:bitwindow/widgets/modern_message_signer.dart';
import 'package:bitwindow/widgets/modern_paper_wallet.dart';
import 'package:bitwindow/widgets/modern_phone_shell.dart';
import 'package:bitwindow/widgets/modern_proof_of_funds.dart';
import 'package:bitwindow/widgets/modern_top_bar.dart';
import 'package:bitwindow/widgets/modern_wallet_menu.dart';
import 'package:bitwindow/widgets/modern_wallet_panels.dart';
import 'package:bitwindow/widgets/nav_controls.dart';
import 'package:bitwindow/widgets/new_block_button.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:bitwindow/widgets/node_panel.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:bitwindow/widgets/peer_count.dart';
import 'package:bitwindow/widgets/proof_of_funds_modal.dart';
import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/router.gr.dart' as sail_routes;
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:window_manager/window_manager.dart';

/// Opens a tab of the Wallet page.
void openWalletSubtab(String subtab) {
  final classic = SailApp.activeStyle == SailThemeStyle.classic;
  if (WalletPanel.ofLabel(subtab) case final panel? when !classic) {
    openWalletPanel(panel);
    return;
  }
  GetIt.I.get<ChainRail>()
    ..walletUnderMore = !const {'Overview', 'Send', 'Receive'}.contains(subtab)
    ..showL1();
  GetIt.I.get<AppRouter>().navigate(WalletRoute());
  WalletPage.openSubtab(subtab);
}

/// Opens the wallet tool [label] of a code search hit in Modern. False when Classic or [label] is null.
bool openModernWalletSource(BuildContext context, String? label) {
  if (label == null || context.sailTheme.isClassic) {
    return false;
  }
  if (label == 'PSBT Signer') {
    unawaited(showPsbtSigner(context));
  } else {
    openWalletSubtab(label);
  }
  return true;
}

/// Opens BitDrive: the wallet tab, or the window of Classic.
Future<void> openBitDrive() async {
  if (SailApp.activeStyle == SailThemeStyle.classic) {
    await GetIt.I.get<WindowProvider>().open(SubWindowTypes.bitDrive);
    return;
  }
  openWalletSubtab('BitDrive');
}

/// Opens the graffiti: a dialog in Classic, the wallet tab in Modern.
void openGraffiti(BuildContext context) {
  if (SailApp.activeStyle != SailThemeStyle.classic) {
    openWalletSubtab(WalletPage.graffitiSubtabLabel);
    return;
  }
  showThemedDialog(
    context: context,
    builder: (context) => const SailModal(child: SizedBox(width: 900, height: 700, child: GraffitiExplorerView())),
  );
}

/// Opens a tab of the Network page.
void openNetworkSubtab(String subtab) {
  GetIt.I.get<ChainRail>().showL1();
  GetIt.I.get<AppRouter>().navigate(const MiningRoute());
  MiningPage.openSubtab(subtab);
}

/// Asks for a bitcoin: link, and fills the send form with it.
Future<void> openBitcoinUriLink(BuildContext context) async {
  void use(BitcoinURI uri) {
    openWalletSubtab('Send');
    WalletPage.handleBitcoinURI(uri);
  }

  if (!context.sailTheme.isClassic) {
    return showBitcoinUri(context, onUse: use);
  }
  final result = await showThemedDialog<BitcoinURI>(
    context: context,
    builder: (context) => BitcoinURIDialog(network: GetIt.I.get<BitcoinConfProvider>().network),
  );
  if (result != null) {
    use(result);
  }
}

bool _opensInApp(BuildContext context) => !context.sailTheme.isClassic && !hasDesktopWindow;

/// Opens the multisig lounge in a window, or as a wallet page where the app has no windows.
void openMultisigLounge(BuildContext context) => _opensInApp(context)
    ? openWalletSubtab('Multisig Lounge')
    : unawaited(GetIt.I.get<WindowProvider>().open(SubWindowTypes.multisigLounge));

/// Opens the message signer in a window, or as a panel where the app has no windows.
void openMessageSigner(BuildContext context) => unawaited(
  _opensInApp(context) ? showMessageSigner(context) : GetIt.I.get<WindowProvider>().open(SubWindowTypes.messageSigner),
);

/// The top tab router. Only the nav changes the tab, not a swipe.
AutoTabsRouter rootTabsRouter({Key? key, required List<PageRouteInfo> routes, required AutoTabsTabBarBuilder builder}) {
  return AutoTabsRouter.tabBar(
    key: key,
    duration: Duration.zero,
    physics: const NeverScrollableScrollPhysics(),
    routes: routes,
    builder: builder,
  );
}

@RoutePage()
class RootPage extends StatefulWidget {
  const RootPage({super.key});

  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> with WidgetsBindingObserver, WindowListener {
  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final HomepageProvider _homepageProvider = GetIt.I.get<HomepageProvider>();
  final BitcoinConfProvider _confProvider = GetIt.I.get<BitcoinConfProvider>();
  final BitnamesRPC _bitnamesRPC = GetIt.I.get<BitnamesRPC>();
  final _routerKey = GlobalKey<AutoTabsRouterState>();
  final _clientSettings = GetIt.I<ClientSettings>();

  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();
  bool _isWalletSwitching = false;
  List<PlatformMenuItem>? _cachedMenuList;
  bool? _cachedMenuListEncrypted;
  bool? _cachedMenuListHasWallet;
  DateTime? _lastShiftPress;
  final CodeSearchService _codeSearchService = CodeSearchService();
  final FullModeDataDirWatch _dataDirWatch = FullModeDataDirWatch();

  List<Topic> get topics => _newsProvider.topics;

  bool get _classic => SailApp.activeStyle == SailThemeStyle.classic;

  List<({int id, PageRouteInfo route, TopNavRoute nav})> get _navTabs => [
    ...bitwindowNavTabs(
      drivechain: _confProvider.drivechainFeaturesAvailable,
      regtest: _confProvider.network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST,
      classic: _classic,
    ),
    if (!_classic)
      (
        id: TabIndices.more,
        route: const MoreRoute(),
        nav: const TopNavRoute(label: 'More', icon: SailSVGAsset.ellipsis),
      ),
  ];

  int _tabIndex(int id) {
    final i = _navTabs.indexWhere((t) => t.id == id);
    return i < 0 ? 0 : i;
  }

  final ChainRail _rail = GetIt.I.get<ChainRail>();
  int? _shownTab;

  /// Shows the L1 tab [id], also while the rail shows a sidechain.
  void _showTab(int id) {
    _rail.showL1();
    _routerKey.currentState?.controller?.setActiveIndex(_tabIndex(id));
  }

  /// The nav page that holds the L1 tab on screen. Null for Drivechain.
  ShellPage? _l1Page(TabsRouter tabs) => switch (_navTabs[tabs.activeIndex].id) {
    TabIndices.overview => ShellPage.home,
    TabIndices.wallet => _rail.walletUnderMore ? ShellPage.more : ShellPage.activity,
    TabIndices.sidechains => null,
    _ => ShellPage.more,
  };

  void _openL1(ShellPage page) {
    switch (page) {
      case ShellPage.home:
        _showTab(TabIndices.overview);
      case ShellPage.activity:
        openWalletSubtab('Overview');
      case ShellPage.more:
        _showTab(TabIndices.more);
    }
  }

  ChainNavActions _navActions(TabsRouter tabs) => ChainNavActions(
    rail: _rail,
    l1Page: () => _l1Page(tabs),
    openL1: _openL1,
    openDrivechain: () => _showTab(TabIndices.sidechains),
  );

  /// The tab groups of the arrow keys in the modern look: one for each page of the nav.
  List<List<int>> get _keyGroups {
    const pages = [TabIndices.overview, TabIndices.wallet, TabIndices.sidechains, TabIndices.more];
    final ids = [for (final t in _navTabs) t.id];
    return [
      for (final page in pages)
        if (ids.contains(page))
          [
            ids.indexOf(page),
            if (page == TabIndices.more)
              for (final (i, id) in ids.indexed)
                if (!pages.contains(id)) i,
          ],
    ];
  }

  Listenable get _walletMenuSources => Listenable.merge([
    GetIt.I<ForkProvider>(),
    if (GetIt.I.isRegistered<AccountsProvider>()) GetIt.I<AccountsProvider>(),
  ]);

  WalletDropdown _walletDropdown(BuildContext context) => WalletDropdown(
    maxWidth: 200,
    summaries: walletMenuSummaries(),
    moreActions: [
      WalletMenuAction(
        icon: SailSVGAsset.plus,
        label: 'Generate Wallet',
        onSelected: () => unawaited(openGenerateWallet(context)),
      ),
      WalletMenuAction(
        icon: SailSVGAsset.arrowDown,
        label: 'Import Descriptor',
        onSelected: () => unawaited(showImportDescriptorDialog(context)),
      ),
    ],
    currentWallet: _walletReader.availableWallets.where((w) => w.id == _walletReader.activeWalletId).firstOrNull,
    availableWallets: _walletReader.availableWallets,
    walletsNeedingAttention: GetIt.I<ForkProvider>().walletsWithClaims,
    onWalletSelected: (walletId) => _switchWallet(context, walletId),
    onCreateWallet: () async {
      await GetIt.I.get<AppRouter>().push(CreateAnotherWalletRoute());
    },
    onEditWallet: (wallet) async => editWallet(context, wallet),
    noWalletActions: (
      onGenerate: () => unawaited(openGenerateWallet(context)),
      onPasteSeed: () => unawaited(openPasteSeed(context)),
      onImportDescriptor: () => unawaited(showImportDescriptorDialog(context)),
    ),
  );

  Future<void> _switchWallet(BuildContext context, String walletId) async {
    if (_isWalletSwitching) {
      return;
    }

    void showSwitchError(Object e) {
      GetIt.I.get<Logger>().e('Failed to switch wallet: $e');
      if (mounted) {
        showSailToast(
          this.context,
          'Could not switch wallet: ${extractConnectException(e)}',
          variant: SailToastVariant.destructive,
        );
      }
    }

    // Resolve anything the backend needs from the
    // user before the spinner goes up.
    final String switchDataDir;
    try {
      switchDataDir = await _walletReader.resolveSwitchRequirements(context, walletId);
    } on NetworkChangeDeclined {
      return;
    } catch (e) {
      showSwitchError(e);
      return;
    }

    setState(() => _isWalletSwitching = true);
    try {
      await _walletReader
          .switchWallet(walletId, dataDir: switchDataDir)
          .timeout(
            const Duration(minutes: 5),
            onTimeout: () => throw TimeoutException('switchWallet timed out'),
          );
    } catch (e) {
      showSwitchError(e);
    } finally {
      if (mounted) {
        setState(() => _isWalletSwitching = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _homepageProvider.addListener(_onHomepageChanged);
    _walletReader.addListener(_onProviderChanged);
    _bitnamesRPC.addListener(_onProviderChanged);
    _confProvider.addListener(_onNetworkChange);
    _initializeWindowManager();
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    _codeSearchService.loadFiles();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tab = _routerKey.currentState?.controller?.current.name;
      GetIt.I.get<Logger>().i('STARTUP: root page opened on $tab');
      _dataDirWatch.start();
    });
  }

  void _onNetworkChange() {
    if (mounted) {
      // The menu carries network-only items, such as Solo Mine.
      setState(() => _cachedMenuList = null);
    }
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    // Double-shift detection
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.shiftLeft || event.logicalKey == LogicalKeyboardKey.shiftRight)) {
      final now = DateTime.now();
      if (_lastShiftPress != null && now.difference(_lastShiftPress!).inMilliseconds < 400) {
        _lastShiftPress = null;
        _openCommandPalette();
        return true;
      } else {
        _lastShiftPress = now;
      }
    }

    // Cmd+Shift+P / Ctrl+Shift+P
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyP) {
      final isMetaPressed = HardwareKeyboard.instance.isMetaPressed;
      final isControlPressed = HardwareKeyboard.instance.isControlPressed;
      final isShiftPressed = HardwareKeyboard.instance.isShiftPressed;

      if (isShiftPressed && (Platform.isMacOS ? isMetaPressed : isControlPressed)) {
        _openCommandPalette();
        return true;
      }
    }

    final tabs = _routerKey.currentState?.controller;
    if (tabs != null &&
        mounted &&
        _rail.request == null &&
        !_homepageProvider.editing &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      return handleTabKey(
        event,
        tabs,
        groups: _classic ? null : _keyGroups,
        current: _classic || tabs.activeIndex != _tabIndex(TabIndices.wallet) || !_rail.walletUnderMore
            ? null
            : _keyGroups.length - 1,
        // The Activity page is one tab of the wallet page.
        onSelect: _classic
            ? null
            : (n) => _keyGroups[n].first == _tabIndex(TabIndices.wallet)
                  ? _openL1(ShellPage.activity)
                  : _showTab(_navTabs[_keyGroups[n].first].id),
      );
    }
    return false;
  }

  void _onHomepageChanged() {
    setState(() {});
  }

  void _onProviderChanged() {
    setState(() {});
  }

  Future<void> _initializeWindowManager() async {
    if (!hasDesktopWindow) {
      return;
    }
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
  }

  List<CommandItem> _getMenuCommands() {
    return [
      // Wallet
      CommandItem(
        label: 'Create New Wallet',
        category: 'Wallet',
        onSelected: () => GetIt.I.get<AppRouter>().push(CreateAnotherWalletRoute()),
      ),
      CommandItem(
        label: 'Import Wallet Seed',
        category: 'Wallet',
        onSelected: () => GetIt.I.get<AppRouter>().push(CreateAnotherWalletRoute()),
      ),
      CommandItem(
        label: 'Backup',
        category: 'Wallet',
        onSelected: () => GetIt.I.get<AppRouter>().push(BackupWalletRoute(appName: 'bitwindow')),
      ),
      CommandItem(
        label: 'Restore',
        category: 'Wallet',
        onSelected: () => GetIt.I.get<AppRouter>().push(
          const sail_routes.RestoreWalletRoute(),
        ),
      ),
      CommandItem(
        label: 'Address Book',
        category: 'Banking',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.addressbook),
      ),
      CommandItem(
        label: 'HD Wallet Explorer',
        category: 'Crypto Tools',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.hdWallet),
      ),

      // Banking
      CommandItem(label: 'Send Money', category: 'Banking', onSelected: () => openWalletSubtab('Send')),
      CommandItem(label: 'Request Money', category: 'Banking', onSelected: () => openWalletSubtab('Receive')),
      CommandItem(
        label: 'See Wallet Transactions',
        category: 'Banking',
        onSelected: () => openWalletSubtab('Overview'),
      ),
      CommandItem(
        label: 'Deniability',
        category: 'Banking',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.deniability),
      ),
      CommandItem(
        label: 'Multisig Lounge',
        category: 'Banking',
        onSelected: () => openMultisigLounge(context),
      ),
      CommandItem(
        label: 'Transaction Censorship',
        category: 'Banking',
        onSelected: () => openTransactionCensorship(),
      ),
      CommandItem(
        label: 'Write a Check',
        category: 'Banking',
        onSelected: () => openWriteCheck(context),
      ),

      // Use Bitcoin
      CommandItem(
        label: 'M4 Explorer',
        category: 'Use Bitcoin',
        onSelected: () {
          if (!_confProvider.networkSupportsSidechains) {
            GetIt.I.get<AppRouter>().push(
              ComingSoonRoute(
                router: GetIt.I.get<AppRouter>(),
                message: "The M4 Explorer would let you view sidechain withdrawals, coins flowing safely back to mainnet. But alas, Drivechains aren't activated yet.",
              ),
            );
            return;
          }
          openWithdrawalAdmin();
        },
      ),
      CommandItem(
        label: 'Timestamp File(s)',
        category: 'Use Bitcoin',
        onSelected: () => openCreateTimestamp(context),
      ),
      CommandItem(
        label: 'BitDrive',
        category: 'Use Bitcoin',
        onSelected: openBitDrive,
      ),
      CommandItem(
        label: 'Sign / Verify Message',
        category: 'Use Bitcoin',
        onSelected: () => openMessageSigner(context),
      ),
      if (_confProvider.drivechainFeaturesAvailable)
        CommandItem(
          label: 'Sidechains',
          category: 'Use Bitcoin',
          onSelected: () {
            _showTab(TabIndices.sidechains);
          },
        ),

      // Crypto Tools
      CommandItem(
        label: 'Block Explorer',
        category: 'Crypto Tools',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.blockExplorer),
      ),
      CommandItem(
        label: 'Hash Calculator',
        category: 'Crypto Tools',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.hashCalculator),
      ),
      CommandItem(
        label: 'Converter',
        category: 'Crypto Tools',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.converter),
      ),
      if (hasMiningTab() && (minesHere() || regtestMines()))
        CommandItem(
          label: 'Mine',
          category: 'Work for Bitcoin',
          onSelected: () => openNetworkSubtab(MiningPage.miningSubtabLabel),
        ),
      if (hasMiningTab())
        CommandItem(
          label: 'Mining Pools',
          category: 'Work for Bitcoin',
          onSelected: () => openNetworkSubtab(MiningPage.poolsSubtabLabel),
        ),

      // This Node
      CommandItem(
        label: 'Debug Window',
        category: 'This Node',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.debug),
      ),
      CommandItem(
        label: 'Options',
        category: 'This Node',
        onSelected: () {
          _showTab(TabIndices.settings);
        },
      ),
      CommandItem(
        label: 'View Logs',
        category: 'This Node',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.logs),
      ),
      CommandItem(label: openLogsLabel(), category: 'This Node', onSelected: openLogs),

      for (final module in hostedModules)
        for (final (n, tab) in shellTabRoutes(module).indexed)
          CommandItem(
            label: shellTabLabels(module)[n],
            category: module.appName,
            onSelected: () => ChainWindowNavigator(module.chain).openTab(tab),
          ),

      // Help
      CommandItem(
        label: 'Documentation',
        category: 'Help',
        onSelected: () => openUrl(Uri.parse('https://drivechain.info')),
      ),
      CommandItem(
        label: 'Report Issue',
        category: 'Help',
        onSelected: () => openUrl(Uri.parse('https://github.com/LayerTwo-Labs/drivechain-frontends/issues')),
      ),
    ];
  }

  void _openCommandPalette() {
    SailCommandPalette.show(
      context,
      (dialogContext) => SailCommandPalette(
        commands: [
          for (final cmd in _getMenuCommands())
            SailCommandPaletteItem(label: cmd.label, category: cmd.category, onSelected: cmd.onSelected),
        ],
        matches: (item, query) =>
            item.label.toLowerCase().contains(query) || item.category.toLowerCase().contains(query),
        searchResults: (query) => [
          for (final result in _codeSearchService.search(query))
            SailCommandPaletteItem(
              label: result.matchedLine,
              category: result.fileName,
              subtitle: 'Line ${result.lineNumber}',
              onSelected: () => _navigateToFileContext(result.filePath, result.matchedLine),
            ),
        ],
      ),
    );
  }

  void _navigateToFileContext(String filePath, String matchedLine) {
    final fileName = filePath.split('/').last;
    final target = navigationRegistry[fileName];

    if (target == null) {
      return;
    }

    if (openModernWalletSource(context, target.subtabLabel)) {
      return;
    }

    _showTab(target.tabIndex);

    if (target.sectionLabel case final label?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        SettingsPage.setSection(SettingsPage.sectionIndex(label));
      });
    }

    if (target.subtabLabel case final label?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => WalletPage.openSubtab(label));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = SailApp.of(context);
    // Rebuild on a style change: the style sets the router's tab order.
    SailTheme.of(context);

    // Reuse menu list identity across rebuilds. PlatformMenuBar on macOS
    // pushes the menus to the native NSMenu on every fresh list — that close
    // animation is what users see as "toolbar resets every 5s" (the
    // 5s BlockchainProvider tick triggers a RootPage rebuild via
    // _onProviderChanged). The list only varies on the wallet state.
    final hasWallet = !_walletReader.hasNoWallet;
    final encrypted = _walletReader.encrypted;
    if (_cachedMenuListEncrypted != encrypted || _cachedMenuListHasWallet != hasWallet) {
      _cachedMenuListEncrypted = encrypted;
      _cachedMenuListHasWallet = hasWallet;
      _cachedMenuList = null;
    }

    return Stack(
      children: [
        CrossPlatformMenuBar(
          key: ValueKey('crossPlatformMenuBar'),
          menus: _cachedMenuList ??= [
            // First menu will be Apple menu (system provided)
            PlatformMenu(
              label: 'bitwindow',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'About BitWindow',
                      onSelected: () => showAbout(context),
                    ),
                    PlatformMenuItem(
                      label: 'Change Theme',
                      onSelected: () async {
                        final log = GetIt.I.get<Logger>();

                        final themeSetting = await _clientSettings.getValue(ThemeSetting());
                        final currentTheme = themeSetting.value;

                        final SailThemeValues nextTheme = currentTheme.toggleTheme();

                        await _clientSettings.setValue(ThemeSetting().withValue(nextTheme));
                        await app.loadTheme(nextTheme);
                        log.d('Theme change complete from ${currentTheme.name} to ${nextTheme.name}');
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Edit Home Page',
                      onSelected: () {
                        _showTab(TabIndices.overview);
                        _homepageProvider.startEdit();
                      },
                    ),
                  ],
                ),
                PlatformMenuItemGroup(members: buildVisibilityMenuItems()),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Quit BitWindow',
                      shortcut: const SingleActivator(LogicalKeyboardKey.keyQ, meta: true),
                      onSelected: () async {
                        if (GetIt.I.isRegistered<HostedChains>()) {
                          await GetIt.I.get<HostedChains>().closeAll();
                        }
                        await GetIt.I.get<BinaryProvider>().onShutdown(
                          shutdownOptions: ShutdownOptions(
                            router: GetIt.I.get<AppRouter>(),
                            onComplete: () async {
                              exit(0);
                            },
                            showShutdownPage: false,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),

            // Now our actual menus start
            PlatformMenu(
              label: 'Wallet',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Create New Wallet',
                      onSelected: () async {
                        await GetIt.I.get<AppRouter>().push(CreateAnotherWalletRoute());
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Import Wallet Seed',
                      onSelected: () async {
                        await GetIt.I.get<AppRouter>().push(CreateAnotherWalletRoute());
                      },
                    ),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Backup',
                      onSelected: () async {
                        await GetIt.I.get<AppRouter>().push(BackupWalletRoute(appName: 'bitwindow'));
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Restore',
                      onSelected: () async {
                        await GetIt.I.get<AppRouter>().push(
                          const sail_routes.RestoreWalletRoute(),
                        );
                      },
                    ),
                  ],
                ),
                ...encryptionMenuGroups(
                  encrypted: encrypted,
                  hasWallet: hasWallet,
                  onEncrypt: () {
                    if (context.sailTheme.isClassic) {
                      showThemedDialog(context: context, builder: (context) => const EncryptWalletDialog());
                    } else {
                      unawaited(encryptWallet(context));
                    }
                  },
                  onLock: () => unawaited(lockWalletNow(context)),
                  onChangePassword: () {
                    if (context.sailTheme.isClassic) {
                      showThemedDialog(context: context, builder: (context) => const ChangePasswordDialog());
                    } else {
                      unawaited(changeWalletPassword(context));
                    }
                  },
                  onRemoveEncryption: () {
                    GetIt.I.get<AppRouter>().push(RemoveEncryptionRoute());
                  },
                ),
              ],
            ),

            // Banking menu (first custom menu)
            PlatformMenu(
              label: 'Banking',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(label: 'Send Money', onSelected: () => openWalletSubtab('Send')),
                    PlatformMenuItem(label: 'Request Money', onSelected: () => openWalletSubtab('Receive')),
                    PlatformMenuItem(label: 'See Wallet Transactions', onSelected: () => openWalletSubtab('Overview')),
                    PlatformMenuItem(
                      label: 'Address Book',
                      onSelected: () {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        windowProvider.open(SubWindowTypes.addressbook);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Open URI Link',
                      onSelected: () => unawaited(openBitcoinUriLink(context)),
                    ),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Deniability',
                      onSelected: () async {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        await windowProvider.open(SubWindowTypes.deniability);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Proof of Funds',
                      onSelected: () {
                        if (context.sailTheme.isClassic) {
                          showThemedDialog(context: context, builder: (context) => const ProofOfFundsModal());
                        } else {
                          unawaited(showProofOfFunds(context));
                        }
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Multisig Lounge',
                      onSelected: () => openMultisigLounge(context),
                    ),
                    PlatformMenuItem(
                      label: 'Transaction Censorship',
                      onSelected: () async {
                        await openTransactionCensorship();
                      },
                    ),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Paper Wallet',
                      onSelected: () {
                        showPaperWallet(context);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Write a Check',
                      onSelected: () => openWriteCheck(context),
                    ),
                  ],
                ),
              ],
            ),

            // Use Bitcoin menu
            PlatformMenu(
              label: 'Use Bitcoin',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'M4 Explorer',
                      onSelected: () async {
                        await openWithdrawalAdmin();
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Broadcast CoinNews',
                      onSelected: () => displayBroadcastNewsDialog(context),
                    ),
                    PlatformMenuItem(
                      label: 'Timestamp File(s)',
                      onSelected: () => openCreateTimestamp(context),
                    ),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenu(
                      label: 'Blockchain Data Storage',
                      menus: [
                        PlatformMenuItem(
                          label: 'OP_RETURN Graffiti',
                          onSelected: () => openGraffiti(context),
                        ),
                        PlatformMenuItem(
                          label: 'BitDrive',
                          onSelected: openBitDrive,
                        ),
                      ],
                    ),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Sign / Verify Message',
                      onSelected: () => openMessageSigner(context),
                    ),
                    PlatformMenuItem(
                      label: 'Chain Merchants',
                      onSelected: () => showChainMerchants(context),
                    ),
                    if (_confProvider.drivechainFeaturesAvailable)
                      PlatformMenuItem(
                        label: 'Sidechains',
                        onSelected: () {
                          _showTab(TabIndices.sidechains);
                        },
                      ),
                  ],
                ),
              ],
            ),

            // Work for Bitcoin menu
            PlatformMenu(
              label: 'Work for Bitcoin',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    if (hasMiningTab() && (minesHere() || regtestMines()))
                      PlatformMenuItem(
                        label: 'Mine',
                        onSelected: () => openNetworkSubtab(MiningPage.miningSubtabLabel),
                      ),
                    PlatformMenuItem(
                      label: 'Network Statistics',
                      onSelected: () {
                        if (!context.sailTheme.isClassic) {
                          return openNetworkSubtab(MiningPage.overviewSubtabLabel);
                        }
                        showThemedDialog(context: context, builder: (context) => const NetworkStatisticsPage());
                      },
                    ),
                    if (hasMiningTab())
                      PlatformMenuItem(
                        label: 'Mining Pools',
                        onSelected: () => openNetworkSubtab(MiningPage.poolsSubtabLabel),
                      ),
                    PlatformMenuItem(
                      label: 'Sidechain Activation',
                      onSelected: () {
                        if (!_confProvider.networkSupportsSidechains) {
                          GetIt.I.get<AppRouter>().push(
                            ComingSoonRoute(
                              router: GetIt.I.get<AppRouter>(),
                              message: 'As a miner, this is where you would propose new sidechains and vote on sidechain proposals. Once a proposal receives enough votes, the sidechain becomes active and users can deposit funds.',
                            ),
                          );
                          return;
                        }
                        openSidechainActivation();
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Sidechain Withdrawal Admin',
                      onSelected: () async {
                        if (!_confProvider.networkSupportsSidechains) {
                          await GetIt.I.get<AppRouter>().push(
                            ComingSoonRoute(
                              router: GetIt.I.get<AppRouter>(),
                              message: "The M4 Explorer is where you would see the status of sidechain withdrawals, and see coins flowing safely back to mainnet. But alas, Drivechains aren't activated yet.",
                            ),
                          );
                          return;
                        }
                        await openWithdrawalAdmin();
                      },
                    ),
                  ],
                ),
              ],
            ),

            // Crypto Tools menu
            PlatformMenu(
              label: 'Crypto Tools',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Block Explorer',
                      onSelected: () async {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        await windowProvider.open(SubWindowTypes.blockExplorer);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Hash Calculator',
                      onSelected: () {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        windowProvider.open(SubWindowTypes.hashCalculator);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Merkle Tree',
                      onSelected: () {
                        showMerkleTree(context);
                      },
                    ),
                    PlatformMenuItem(label: 'Signatures', onSelected: null),
                    PlatformMenuItem(
                      label: 'Converter',
                      onSelected: () {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        windowProvider.open(SubWindowTypes.converter);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'HD Wallet Explorer',
                      onSelected: () {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        windowProvider.open(SubWindowTypes.hdWallet);
                      },
                    ),
                  ],
                ),
              ],
            ),

            // This Node menu
            PlatformMenu(
              label: 'This Node',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Debug Window',
                      onSelected: () async {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        await windowProvider.open(SubWindowTypes.debug);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Options',
                      onSelected: () {
                        _showTab(TabIndices.settings);
                      },
                    ),
                    PlatformMenuItem(label: 'Command-Line Options', onSelected: null),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'View Logs',
                      onSelected: GetIt.I.get<WindowProvider>().logFile.existsSync()
                          ? () async {
                              final windowProvider = GetIt.I.get<WindowProvider>();
                              await windowProvider.open(SubWindowTypes.logs);
                            }
                          : null,
                    ),
                    openLogsMenuItem(),
                  ],
                ),
              ],
            ),

            // Help menu with search command
            PlatformMenu(
              label: 'Help',
              menus: [
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Search Commands...',
                      shortcut: SingleActivator(
                        LogicalKeyboardKey.keyK,
                        meta: Platform.isMacOS,
                        control: !Platform.isMacOS,
                      ),
                      onSelected: () => _openCommandPalette(),
                    ),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Documentation',
                      onSelected: () async {
                        await openUrl(Uri.parse('https://drivechain.info'));
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Report Issue',
                      onSelected: () async {
                        await openUrl(Uri.parse('https://github.com/LayerTwo-Labs/drivechain-frontends/issues'));
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
          child: KeyedSubtree(
            key: ValueKey('router_${_confProvider.drivechainFeaturesAvailable}'),
            child: rootTabsRouter(
              key: _routerKey,
              routes: [for (final t in _navTabs) t.route],
              builder: (context, child, controller) {
                final theme = SailTheme.of(context);

                final phone = SailStyleValues.phoneLayout(context);
                final modern = !theme.isClassic;
                final tabsRouter = AutoTabsRouter.of(context);
                _rail.inUse = modern;
                if (_shownTab != tabsRouter.activeIndex) {
                  if (_shownTab != null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) => _rail.showL1());
                  }
                  _shownTab = tabsRouter.activeIndex;
                }
                final controlsInQuote =
                    !phone && !modern && _homepageProvider.widgets.any((w) => w.widgetId == quoteBarWidgetId);
                final walletControl = _isWalletSwitching
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: LoadingIndicator.insideButton(theme.colors.primary),
                          ),
                          const SizedBox(width: 12),
                          SailText.primary13('Switching wallet...', bold: true),
                        ],
                      )
                    : ListenableBuilder(
                        listenable: _walletMenuSources,
                        builder: (context, _) => _walletDropdown(context),
                      );
                final networkControl = SailDropdownButton<String>(
                  value: _confProvider.currentNetworkOptionId,
                  items: networkDropdownItems(_confProvider, _confProvider.networkOptions),
                  onChanged: (String? id) async {
                    final option = id == null ? null : _confProvider.optionById(id);
                    if (option == null || _confProvider.hasPrivateBitcoinConf) {
                      return;
                    }
                    await swapNetworkWithDatadirPrompt(
                      context,
                      _confProvider,
                      _confProvider.networkFromOption(option),
                      networkId: option.id,
                    );
                  },
                );
                final l1Page = ForkCountdownHeader(
                  child: Column(
                    children: [
                      const NotificationBanner(),
                      Expanded(
                        child: NavControls(
                          wallet: walletControl,
                          network: networkControl,
                          inQuoteBar: controlsInQuote,
                          child: child,
                        ),
                      ),
                    ],
                  ),
                );
                if (modern) {
                  return SailSelectionArea(
                    child: SailScaffold(
                      backgroundColor: theme.colors.background,
                      body: ShellMenus(
                        menus: phoneMenus(_cachedMenuList!),
                        child: _modernShell(context, _navActions(tabsRouter), l1Page),
                      ),
                    ),
                  );
                }
                return SailSelectionArea(
                  child: SailScaffold(
                    backgroundColor: theme.colors.background,
                    drawer: phone
                        ? TopNavDrawer(routes: [for (final t in _navTabs) t.nav], menus: phoneMenus(_cachedMenuList!))
                        : null,
                    appBar: TopNav(
                      height: SailTheme.of(context).chrome.density.topNavHeight,
                      locked: _homepageProvider.editing,
                      routes: withGroupSeparators([
                        for (final t in _navTabs) (id: t.id, nav: t.nav),
                      ], classic: theme.isClassic),
                      showBell: !controlsInQuote,
                      leadingWidget: controlsInQuote ? null : walletControl,
                      endWidget: controlsInQuote
                          ? null
                          : SailRow(children: [networkControl, if (!phone) const TelegramButton()]),
                    ),
                    body: Column(
                      children: [
                        Expanded(child: l1Page),
                        if (!_homepageProvider.editing) const StatusBar(),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const NotificationToastOverlay(),
      ],
    );
  }

  /// [look] at font scale 1, for an app inside this one, whose text the outer scale already scales.
  static SailAppLook _unscaled(SailAppLook look) =>
      SailAppLook(theme: look.theme, font: look.font, fontScale: 1, style: look.style);

  /// Keeps the open page when a resize changes the layout around it.
  final GlobalKey _shownPageKey = GlobalKey();
  final _nodeColumns = GlobalKey<ModernColumnsState>();

  /// The modern layout: the side nav and the top bar, or the header and the tab bar of a phone.
  Widget _modernShell(BuildContext context, ChainNavActions actions, Widget l1Page) => ListenableBuilder(
    listenable: _rail,
    builder: (context, _) => _modernLayout(context, actions, l1Page),
  );

  Widget _modernLayout(BuildContext context, ChainNavActions actions, Widget l1Page) {
    final sidechains = _confProvider.drivechainFeaturesAvailable;
    // The editor of Home has its own bar, so the nav shows again on the other pages.
    final locked = _homepageProvider.editing && _rail.request == null && actions.l1Page() == ShellPage.home;
    final wallet = _walletReader.availableWallets.where((w) => w.id == _walletReader.activeWalletId).firstOrNull;
    final over = _rail.over;
    final phone = phoneShellShown(context);
    _rail.sideNav = !phone;
    final page = Stack(
      key: _shownPageKey,
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: over != null,
          child: TickerMode(
            enabled: over == null,
            child: ModernBack(onBack: openMore, child: _shownChain(context, l1Page)),
          ),
        ),
        if (over != null) ModernBack(onBack: () async => _rail.closeOver(), child: over),
      ],
    );
    if (phone) {
      return ModernPhoneShell(
        actions: actions,
        sidechains: sidechains,
        walletName: _isWalletSwitching ? 'Switching wallet...' : wallet?.name,
        onSearch: _openCommandPalette,
        onWallet: () => unawaited(showWalletMenu(context, onSelect: (id) => _switchWallet(context, id))),
        locked: locked,
        child: QtPageInsets(insets: modernPhoneInsets, child: page),
      );
    }
    return ChainRailLayout(
      actions: actions,
      sidechains: sidechains,
      locked: locked,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ModernColumns.maxContentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ModernTopBar(
                locked: locked,
                onSearch: _openCommandPalette,
                onNode: () => unawaited(showNodePanel(context, actions, beside: _nodeColumns)),
                onSettings: () => _showTab(TabIndices.settings),
                wallet: _isWalletSwitching
                    ? const ModernWalletSwitching()
                    : ModernWalletPicker(wallet: wallet, onSelect: (id) => _switchWallet(context, id)),
              ),
              Expanded(child: nodeColumns(_nodeColumns, page)),
            ],
          ),
        ),
      ),
    );
  }

  /// L1 with its tabs, or the view of the selected sidechain.
  Widget _shownChain(BuildContext context, Widget l1Page) {
    final request = _rail.request;
    if (request == null) {
      return l1Page;
    }
    return EmbeddedChain(
      child: SidechainWindowApp(
        key: const ValueKey('rail_chain'),
        arguments: request,
        log: GetIt.I.get<Logger>(),
        look: _unscaled(SailApp.of(context).look),
      ),
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _homepageProvider.removeListener(_onHomepageChanged);
    _walletReader.removeListener(_onProviderChanged);
    _bitnamesRPC.removeListener(_onProviderChanged);
    _confProvider.removeListener(_onNetworkChange);
    _dataDirWatch.dispose();
    // dispose() must NOT shut the app down. It runs on any unmount — a rebuild
    // that replaces RootPage, an inline widget-error swap, a route change — and
    // tearing down the backend here is what turned a single component failure
    // into a full app crash. Shutdown is driven solely by onWindowClose() (the
    // real OS close, intercepted via setPreventClose) and the signal handlers
    // in main().
    windowManager.removeListener(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void onWindowClose() async {
    // Stop the boot checks before the drain, so no request of ours waits on a
    // daemon that is on its way out.
    if (GetIt.I.isRegistered<DatadirNetworkWatcher>()) {
      GetIt.I.get<DatadirNetworkWatcher>().dispose();
    }
    if (GetIt.I.isRegistered<HostedChains>()) {
      await GetIt.I.get<HostedChains>().closeAll();
    }
    // BinaryProvider.onShutdown relays to bitwindowd.Stop, which acks fast.
    // drivechaind is detached and finishes its ~90s bitcoind drain in the
    // background. Window destroys in milliseconds — no force-kill path, no
    // shutdown page, no double-X handling needed.
    await GetIt.I.get<BinaryProvider>().onShutdown(
      shutdownOptions: ShutdownOptions(
        router: GetIt.I.get<AppRouter>(),
        onComplete: () async {
          await windowManager.destroy();
        },
        showShutdownPage: false,
      ),
    );
  }
}

// Single source of truth for the nav tabs, in display order. The Sidechains
// tab is omitted when the network has no drivechain backend (mainnet runs a
// wallet-only electrum mode), so the router routes and the TopNav routes stay
// index-aligned and navigation resolves by logical id, never a fixed literal.
List<({int id, PageRouteInfo route, TopNavRoute nav})> bitwindowNavTabs({
  required bool drivechain,
  bool regtest = false,
  bool classic = false,
}) {
  final tabs = _navTabsInModernOrder(drivechain: drivechain, regtest: regtest);
  return classic ? tabs.sortedBy<num>((t) => _classicNavOrder.indexOf(t.id)) : tabs;
}

/// Classic tab order, in groups split by a line.
const _classicNavGroups = [
  [TabIndices.overview],
  [TabIndices.wallet, TabIndices.network, TabIndices.tools],
  [TabIndices.sidechains, TabIndices.regtestScripts],
  [TabIndices.console, TabIndices.settings],
];
final _classicNavOrder = _classicNavGroups.expand((g) => g).toList();

/// The nav routes of [tabs]; Classic draws a line before the first tab of each group.
List<TopNavRoute> withGroupSeparators(Iterable<({int id, TopNavRoute nav})> tabs, {required bool classic}) {
  if (!classic) {
    return [for (final t in tabs) t.nav];
  }
  int group(int id) => _classicNavGroups.indexWhere((g) => g.contains(id));
  final list = tabs.toList();
  return [
    for (final (i, t) in list.indexed)
      i > 0 && group(t.id) != group(list[i - 1].id)
          ? TopNavRoute(
              label: t.nav.label,
              icon: t.nav.icon,
              onTap: t.nav.onTap,
              optionalKey: t.nav.optionalKey,
              drawerLabel: t.nav.drawerLabel,
              drawerFooter: t.nav.drawerFooter,
              alsoActiveFor: t.nav.alsoActiveFor,
              enabled: t.nav.enabled,
              separatorBefore: true,
            )
          : t.nav,
  ];
}

List<({int id, PageRouteInfo route, TopNavRoute nav})> _navTabsInModernOrder({
  required bool drivechain,
  required bool regtest,
}) => [
  (
    id: TabIndices.overview,
    route: OverviewRoute(),
    nav: const TopNavRoute(label: 'Overview', icon: SailSVGAsset.house),
  ),
  (
    id: TabIndices.wallet,
    route: WalletRoute(),
    nav: const TopNavRoute(label: 'Send/Receive', icon: SailSVGAsset.wallet),
  ),
  if (drivechain)
    (
      id: TabIndices.sidechains,
      route: SidechainsRoute(),
      nav: const TopNavRoute(label: 'Sidechains', icon: SailSVGAsset.arrowRightLeft),
    ),
  (
    id: TabIndices.network,
    route: const MiningRoute(),
    nav: const TopNavRoute(label: 'Network', icon: SailSVGAsset.iconGlobe),
  ),
  (
    id: TabIndices.tools,
    route: const LearnRoute(),
    nav: const TopNavRoute(label: 'Tools', icon: SailSVGAsset.iconTools),
  ),
  (
    id: TabIndices.console,
    route: const ConsoleRoute(),
    nav: const TopNavRoute(label: 'Console', icon: SailSVGAsset.iconTerminal),
  ),
  if (regtest)
    (
      id: TabIndices.regtestScripts,
      route: const RegtestScriptsRoute(),
      nav: const TopNavRoute(label: 'Regtest Scripts', icon: SailSVGAsset.flaskConical),
    ),
  (
    id: TabIndices.settings,
    route: SettingsRoute(),
    nav: const TopNavRoute(label: 'Settings', icon: SailSVGAsset.settings, drawerFooter: true),
  ),
];

/// The line and the total of each wallet in the wallet menu.
Map<String, WalletMenuSummary>? walletMenuSummaries() {
  if (!GetIt.I.isRegistered<AccountsProvider>()) {
    return null;
  }
  final formatter = GetIt.I<FormatterProvider>();
  final accounts = GetIt.I<AccountsProvider>();
  final totals = SailApp.activeStyle == SailThemeStyle.classic ? accounts.walletTotals : accounts.ownTotals;
  return {
    for (final MapEntry(:key, :value) in totals.entries)
      key: WalletMenuSummary(
        subtitle: value.subtitle,
        total: value.totalSats == null
            ? null
            : formatter.formatSats(value.totalSats!).replaceAll(' ${formatter.currentUnit.symbol}', ''),
        unit: formatter.currentUnit.symbol,
      ),
  };
}

/// The connection to bitwindowd.
ConnectionMonitor bitwindowConnection() => ConnectionMonitor(rpc: GetIt.I.get<BitwindowRPC>(), name: 'BitWindow');

/// Window width under which each part of the status bar goes compact.
const double statusBarFullWidth = 1440;

class StatusBar extends StatefulWidget {
  const StatusBar({super.key});

  @override
  State<StatusBar> createState() => _StatusBarState();
}

class _StatusBarState extends State<StatusBar> {
  BlockchainProvider get blockchainProvider => GetIt.I.get<BlockchainProvider>();
  BalanceProvider get balanceProvider => GetIt.I.get<BalanceProvider>();
  BitcoinConfProvider get confProvider => GetIt.I.get<BitcoinConfProvider>();

  @override
  void initState() {
    super.initState();
    blockchainProvider.addListener(_onChange);
    blockchainProvider.mainchain.addListener(_onChange);
    balanceProvider.addListener(_onChange);
    confProvider.addListener(_onChange);
  }

  void _onChange() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < statusBarFullWidth;
    return CompactBarsWidth(
      width: statusBarFullWidth,
      child: BottomNav(
        additionalConnection: bitwindowConnection(),
        balance: GetIt.I.isRegistered<AccountsProvider>() ? const AccountsStatusBalance() : null,
        modeChip: const NodeModeChip(),
        onRunLocally: NodeModeChip.open,
        navigateToLogs: openLogWindow,
        onOpenConfConfigurator: () {
          GetIt.I.get<AppRouter>().push(const BitcoinConfEditorRoute());
        },
        onOpenEnforcerConfConfigurator: () {
          GetIt.I.get<AppRouter>().push(const EnforcerConfEditorRoute());
        },
        mainchainInfo: true,
        balanceEndWidgets: const [GetCoinsButton()],
        endWidgets: [
          // Electrum wallets run no local bitcoind, so block height and peer
          // counts don't apply — only show them when a Bitcoin Core backend runs.
          if (NodeModeProvider.runsLocalBackends) ...[
            SailSkeletonizer(
              description: 'Waiting for bitcoind to connect..',
              enabled: !blockchainProvider.mainchain.connected,
              child: LastBlockAge(
                lastBlockAt: blockchainProvider.syncProvider.mainchainSyncInfo?.lastBlockAt,
                blockInfo: blockchainProvider.blocks.firstOrNull?.toPretty(),
                compact: compact,
              ),
            ),
            const DividerDot(),
            if (NewBlockButton.visible) ...[const NewBlockButton(), const DividerDot()],
            SailSkeletonizer(
              description: 'Waiting for bitcoind to connect..',
              enabled: !blockchainProvider.mainchain.connected,
              child: PeerCount(count: blockchainProvider.peerCount),
            ),
            const DividerDot(),
          ],
          ResetButton(
            compact: compact,
            onTap: () async {
              SettingsPage.setSection(SettingsPage.sectionIndex('Reset'));
              await AutoTabsRouter.of(context).navigate(SettingsRoute());
            },
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    blockchainProvider.removeListener(_onChange);
    blockchainProvider.mainchain.removeListener(_onChange);
    balanceProvider.removeListener(_onChange);
    confProvider.removeListener(_onChange);
    super.dispose();
  }
}

extension on Block {
  String toPretty() {
    return 'Block $height\nBlockTime=${formatTime(blockTime.toDateTime())}\nHash=$hash';
  }
}

// A PlatformMenuItemGroup with no members fails the macOS menu bar.
List<PlatformMenuItem> encryptionMenuGroups({
  required bool encrypted,
  required bool hasWallet,
  required VoidCallback onEncrypt,
  required VoidCallback onLock,
  required VoidCallback onChangePassword,
  required VoidCallback onRemoveEncryption,
}) {
  final members = [
    if (!encrypted && hasWallet) PlatformMenuItem(label: 'Encrypt Wallet', onSelected: onEncrypt),
    if (encrypted) PlatformMenuItem(label: 'Lock Wallet', onSelected: onLock),
    if (encrypted) PlatformMenuItem(label: 'Change Password', onSelected: onChangePassword),
    if (encrypted) PlatformMenuItem(label: 'Remove Encryption', onSelected: onRemoveEncryption),
  ];
  if (members.isEmpty) {
    return [];
  }
  return [PlatformMenuItemGroup(members: members)];
}

/// The menus without the items a phone has no use for: window controls, mining and the file manager.
List<PlatformMenuItem> phoneMenus(List<PlatformMenuItem> menus) {
  final hidden = {'Quit BitWindow', 'Minimize BitWindow', 'Mine', 'Mining Pools', openLogsLabel()};
  List<PlatformMenuItem> keep(List<PlatformMenuItem> items) => [
    for (final item in items)
      if (item is PlatformMenuItemGroup)
        PlatformMenuItemGroup(members: keep(item.members))
      else if (item is PlatformMenu)
        PlatformMenu(label: item.label, menus: keep(item.menus))
      else if (!hidden.contains(item.label))
        item,
  ];
  return keep(menus);
}

List<PlatformMenuItem> buildVisibilityMenuItems() {
  // Minimize on every platform — `windowManager.hide()` removes the window
  // from the dock/taskbar with no first-party way to bring it back (issue
  // #1657: "process is still running but no way to bring the window back
  // after that"). Minimize keeps the dock icon and Alt-Tab entry, so a
  // single click restores the window. Cmd/Ctrl+M is the standard system
  // shortcut for window minimize.
  return [
    PlatformMenuItem(
      label: 'Minimize BitWindow',
      shortcut: const SingleActivator(LogicalKeyboardKey.keyM, meta: true),
      onSelected: () async {
        await windowManager.minimize();
      },
    ),
  ];
}

class AboutBitwindowDialog extends StatelessWidget {
  const AboutBitwindowDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailModal(
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(SailStyleValues.padding16),
        decoration: BoxDecoration(
          color: theme.colors.backgroundSecondary,
          borderRadius: theme.chrome.radiusLarge,
          border: Border.all(color: theme.colors.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: SailText.primary15('About Drivechain', bold: true)),
                SailIconBoxButton(
                  icon: SailSVGAsset.x,
                  tooltip: 'Close',
                  onPressed: () async => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: SailStyleValues.padding16),
            Flexible(
              child: SingleChildScrollView(
                child: AboutText(size: 13, link: TextStyle(color: theme.colors.primary)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the About text: a dialog in Classic, a panel in Modern.
Future<void> showAbout(BuildContext context) => context.sailTheme.isClassic
    ? showThemedDialog<void>(context: context, builder: (_) => const AboutBitwindowDialog())
    : ModernColumns.show(
        context,
        id: 'about',
        (_, close) => ModernPanel(
          title: 'About Drivechain',
          close: close,
          children: const [
            AboutText(size: 16, link: TextStyle(decoration: TextDecoration.underline)),
          ],
        ),
      );

/// The copyright, the licences and the links of the app.
class AboutText extends StatelessWidget {
  final double size;

  /// The style of a link.
  final TextStyle link;

  const AboutText({super.key, required this.size, required this.link});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailSelectableText.rich(
      TextSpan(
        style: TextStyle(
          fontSize: size,
          color: theme.colors.text,
          fontFamily: theme.chrome.textFamily(),
          height: 1.5,
        ),
        children: [
          const TextSpan(text: 'BitWindow — GUI for the BIP300/301 sidechain enforcer.\n\n'),
          const TextSpan(text: 'Copyright (C) 2009-2026 The Drivechain developers\n'),
          const TextSpan(text: 'Copyright (C) 2009-2026 The Bitcoin Core developers\n\n'),
          const TextSpan(text: 'Please contribute if you find Drivechain useful. Visit '),
          TextSpan(
            text: 'https://drivechain.info',
            style: link,
            recognizer: TapGestureRecognizer()
              ..onTap = () async {
                await openUrl(Uri.parse('https://drivechain.info'));
              },
          ),
          const TextSpan(text: ' for further information about the software.\n'),
          const TextSpan(text: 'The source code for this application is available from '),
          TextSpan(
            text: 'https://github.com/LayerTwo-Labs/drivechain-frontends',
            style: link,
            recognizer: TapGestureRecognizer()
              ..onTap = () async {
                await openUrl(Uri.parse('https://github.com/LayerTwo-Labs/drivechain-frontends'));
              },
          ),
          const TextSpan(text: '. The source code for the underlying enforcer is available from '),
          TextSpan(
            text: 'https://github.com/LayerTwo-Labs/bip300301_enforcer',
            style: link,
            recognizer: TapGestureRecognizer()
              ..onTap = () async {
                await openUrl(Uri.parse('https://github.com/LayerTwo-Labs/bip300301_enforcer'));
              },
          ),
          const TextSpan(text: '.\n\n'),
          const TextSpan(text: 'This is experimental software.\n'),
          const TextSpan(
            text: 'Distributed under the MIT software license, see the accompanying file COPYING or ',
          ),
          TextSpan(
            text: 'https://opensource.org/licenses/MIT',
            style: link,
            recognizer: TapGestureRecognizer()
              ..onTap = () async {
                await openUrl(Uri.parse('https://opensource.org/licenses/MIT'));
              },
          ),
          const TextSpan(text: '\n\n'),
          const TextSpan(
            text: 'This product includes software developed by the OpenSSL Project for use in the OpenSSL Toolkit ',
          ),
          TextSpan(
            text: 'https://www.openssl.org',
            style: link,
            recognizer: TapGestureRecognizer()
              ..onTap = () async {
                await openUrl(Uri.parse('https://www.openssl.org'));
              },
          ),
          const TextSpan(
            text: ' and cryptographic software written by Eric Young and UPnP software written by Thomas Bernard.',
          ),
        ],
      ),
    );
  }
}
