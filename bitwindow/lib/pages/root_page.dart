import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:collection/collection.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/pages/settings/settings_network.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/pages/accounts/accounts_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/utils/navigation_registry.dart';
import 'package:bitwindow/dialogs/change_password_dialog.dart';
import 'package:bitwindow/dialogs/encrypt_wallet_dialog.dart';
import 'package:bitwindow/dialogs/merkle_tree_dialog.dart';
import 'package:bitwindow/dialogs/network_statistics_dialog.dart';
import 'package:bitwindow/dialogs/paper_wallet_dialog.dart';
import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/main.dart';
import 'package:bitwindow/pages/merchants/chain_merchants_dialog.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/wallet/bitcoin_uri_dialog.dart';
import 'package:bitwindow/providers/ecash_migration_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/widgets/new_block_button.dart';
import 'package:bitwindow/widgets/peer_count.dart';
import 'package:bitwindow/widgets/import_descriptor_dialog.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:bitwindow/widgets/nav_controls.dart';
import 'package:bitwindow/widgets/datadir_network_notice.dart';
import 'package:bitwindow/widgets/ecash_migration_dialog.dart';
import 'package:bitwindow/widgets/edit_wallet_flow.dart';
import 'package:bitwindow/widgets/fork_countdown_timer.dart';
import 'package:bitwindow/widgets/proof_of_funds_modal.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:bitwindow/utils/second_clock.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/pages/router.gr.dart' as sail_routes;
import 'package:sail_ui/sail_ui.dart';
import 'package:window_manager/window_manager.dart';

/// Opens a tab of the Wallet page.
void openWalletSubtab(String subtab) {
  GetIt.I.get<AppRouter>().navigate(WalletRoute());
  WalletPage.openSubtab(subtab);
}

/// Opens a tab of the Network page.
void _openNetwork(String subtab) {
  GetIt.I.get<AppRouter>().navigate(const MiningRoute());
  MiningPage.openSubtab(subtab);
}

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

/// Switches the top tab on Ctrl+Left/Right (wrapping) and Alt+1..9. A focused text field keeps Ctrl+arrows.
bool handleTabKey(KeyEvent event, TabsRouter tabs) {
  final kb = HardwareKeyboard.instance;
  final key = event.logicalKey;
  if (event is KeyUpEvent || kb.isShiftPressed || kb.isMetaPressed || tabs.pageCount == 0) {
    return false;
  }
  final inTextField = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;
  if (kb.isControlPressed &&
      !kb.isAltPressed &&
      (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowLeft)) {
    if (inTextField) return false;
    tabs.setActiveIndex((tabs.activeIndex + (key == LogicalKeyboardKey.arrowRight ? 1 : -1)) % tabs.pageCount);
    return true;
  }
  final n = key.keyId - LogicalKeyboardKey.digit1.keyId;
  // macOS types characters with Option+digit.
  final altDigitTypes = inTextField && defaultTargetPlatform == TargetPlatform.macOS;
  if (event is KeyDownEvent &&
      kb.isAltPressed &&
      !kb.isControlPressed &&
      !altDigitTypes &&
      n >= 0 &&
      n < 9 &&
      n < tabs.pageCount) {
    tabs.setActiveIndex(n);
    return true;
  }
  return false;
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

  List<({int id, PageRouteInfo route, TopNavRoute nav})> get _navTabs => bitwindowNavTabs(
    drivechain: _confProvider.drivechainFeaturesAvailable,
    regtest: _confProvider.network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST,
    onSidechains: _openSidechainsTab,
  );

  void _openSidechainsTab() {
    final tabsRouter = _routerKey.currentState?.controller;
    if (tabsRouter == null) {
      return;
    }
    unawaited(openSidechainsTab(tabsRouter, _tabIndex(TabIndices.sidechains)));
  }

  int _tabIndex(int id) {
    final i = _navTabs.indexWhere((t) => t.id == id);
    return i < 0 ? 0 : i;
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
    if (tabs != null && mounted && !_homepageProvider.editing && (ModalRoute.isCurrentOf(context) ?? true)) {
      return handleTabKey(event, tabs);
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
          sail_routes.RestoreWalletRoute(
            bootBinaries: (log) async => rebootBitwindowBackend(log),
            binariesToStop: [BitcoinCore(), Enforcer(), BitWindow()],
          ),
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
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.multisigLounge),
      ),
      CommandItem(
        label: 'Transaction Censorship',
        category: 'Banking',
        onSelected: () => GetIt.I.get<AppRouter>().push(const TransactionCensorshipRoute()),
      ),
      CommandItem(
        label: 'Write a Check',
        category: 'Banking',
        onSelected: () => GetIt.I.get<AppRouter>().push(CreateCheckRoute()),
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
          GetIt.I.get<AppRouter>().push(M4ExplorerRoute());
        },
      ),
      CommandItem(
        label: 'Timestamp File(s)',
        category: 'Use Bitcoin',
        onSelected: () => GetIt.I.get<AppRouter>().push(const CreateTimestampRoute()),
      ),
      CommandItem(
        label: 'BitDrive',
        category: 'Use Bitcoin',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.bitDrive),
      ),
      CommandItem(
        label: 'Sign / Verify Message',
        category: 'Use Bitcoin',
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.messageSigner),
      ),
      if (_confProvider.drivechainFeaturesAvailable)
        CommandItem(
          label: 'Sidechains',
          category: 'Use Bitcoin',
          onSelected: () {
            final tabsRouter = _routerKey.currentState?.controller;
            tabsRouter?.setActiveIndex(_tabIndex(TabIndices.sidechains));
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
          onSelected: () => _openNetwork(MiningPage.miningSubtabLabel),
        ),
      if (hasMiningTab())
        CommandItem(
          label: 'Mining Pools',
          category: 'Work for Bitcoin',
          onSelected: () => _openNetwork(MiningPage.poolsSubtabLabel),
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
          final tabsRouter = _routerKey.currentState?.controller;
          tabsRouter?.setActiveIndex(_tabIndex(TabIndices.settings));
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
    showThemedDialog(
      context: context,
      builder: (dialogContext) => SailCommandPalette(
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
    final tabsRouter = _routerKey.currentState?.controller;
    final fileName = filePath.split('/').last;
    final target = navigationRegistry[fileName];

    if (target == null) {
      return;
    }

    tabsRouter?.setActiveIndex(_tabIndex(target.tabIndex));

    if (target.sectionIndex != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        SettingsPage.setSection(target.sectionIndex!);
      });
    }

    if (target.subtabIndex != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WalletPage.setSubtab(target.subtabIndex!);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = SailApp.of(context);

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
                      label: 'About bitwindow',
                      onSelected: () {
                        showThemedDialog(context: context, builder: (context) => const AboutBitwindowDialog());
                      },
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
                        _routerKey.currentState?.controller?.setActiveIndex(_tabIndex(TabIndices.overview));
                        _homepageProvider.startEdit();
                      },
                    ),
                  ],
                ),
                PlatformMenuItemGroup(members: buildVisibilityMenuItems()),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Quit bitwindow',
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
                          sail_routes.RestoreWalletRoute(
                            bootBinaries: (log) async => rebootBitwindowBackend(log),
                            binariesToStop: [BitcoinCore(), Enforcer(), BitWindow()],
                          ),
                        );
                      },
                    ),
                  ],
                ),
                ...encryptionMenuGroups(
                  encrypted: encrypted,
                  hasWallet: hasWallet,
                  onEncrypt: () {
                    showThemedDialog(context: context, builder: (context) => const EncryptWalletDialog());
                  },
                  onChangePassword: () {
                    showThemedDialog(context: context, builder: (context) => const ChangePasswordDialog());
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
                      onSelected: () async {
                        final result = await showThemedDialog<BitcoinURI>(
                          context: context,
                          builder: (context) => BitcoinURIDialog(network: GetIt.I.get<BitcoinConfProvider>().network),
                        );
                        if (result != null) {
                          openWalletSubtab('Send');
                          WalletPage.handleBitcoinURI(result);
                        }
                      },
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
                        showThemedDialog(context: context, builder: (context) => const ProofOfFundsModal());
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Multisig Lounge',
                      onSelected: () {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        windowProvider.open(SubWindowTypes.multisigLounge);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Transaction Censorship',
                      onSelected: () async {
                        await GetIt.I.get<AppRouter>().push(const TransactionCensorshipRoute());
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
                      onSelected: () async {
                        await GetIt.I.get<AppRouter>().push(CreateCheckRoute());
                      },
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
                        await GetIt.I.get<AppRouter>().push(M4ExplorerRoute());
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Broadcast CoinNews',
                      onSelected: () => displayBroadcastNewsDialog(context),
                    ),
                    PlatformMenuItem(
                      label: 'Timestamp File(s)',
                      onSelected: () async {
                        await GetIt.I.get<AppRouter>().push(const CreateTimestampRoute());
                      },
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
                          onSelected: () {
                            showThemedDialog(
                              context: context,
                              builder: (context) => const SailModal(
                                child: SizedBox(width: 900, height: 700, child: GraffitiExplorerView()),
                              ),
                            );
                          },
                        ),
                        PlatformMenuItem(
                          label: 'BitDrive',
                          onSelected: () {
                            final windowProvider = GetIt.I.get<WindowProvider>();
                            windowProvider.open(SubWindowTypes.bitDrive);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                PlatformMenuItemGroup(
                  members: [
                    PlatformMenuItem(
                      label: 'Sign / Verify Message',
                      onSelected: () {
                        final windowProvider = GetIt.I.get<WindowProvider>();
                        windowProvider.open(SubWindowTypes.messageSigner);
                      },
                    ),
                    PlatformMenuItem(
                      label: 'Chain Merchants',
                      onSelected: () {
                        showThemedDialog(context: context, builder: (context) => const ChainMerchantsDialog());
                      },
                    ),
                    if (_confProvider.drivechainFeaturesAvailable)
                      PlatformMenuItem(
                        label: 'Sidechains',
                        onSelected: () {
                          final tabsRouter = _routerKey.currentState?.controller;
                          tabsRouter?.setActiveIndex(_tabIndex(TabIndices.sidechains));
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
                      PlatformMenuItem(label: 'Mine', onSelected: () => _openNetwork(MiningPage.miningSubtabLabel)),
                    PlatformMenuItem(
                      label: 'Network Statistics',
                      onSelected: () {
                        showThemedDialog(context: context, builder: (context) => const NetworkStatisticsPage());
                      },
                    ),
                    if (hasMiningTab())
                      PlatformMenuItem(
                        label: 'Mining Pools',
                        onSelected: () => _openNetwork(MiningPage.poolsSubtabLabel),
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
                        GetIt.I.get<AppRouter>().push(SidechainActivationManagementRoute());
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
                        await GetIt.I.get<AppRouter>().push(M4ExplorerRoute());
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
                        showThemedDialog(context: context, builder: (context) => const MerkleTreeDialog());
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
                        final tabsRouter = _routerKey.currentState?.controller;
                        tabsRouter?.setActiveIndex(_tabIndex(TabIndices.settings));
                      },
                    ),
                    PlatformMenuItem(label: 'Command-line options', onSelected: null),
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
                final controlsInQuote = !phone && _homepageProvider.widgets.any((w) => w.widgetId == quoteBarWidgetId);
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
                        listenable: Listenable.merge([
                          GetIt.I<ForkProvider>(),
                          if (GetIt.I.isRegistered<AccountsProvider>()) GetIt.I<AccountsProvider>(),
                        ]),
                        builder: (context, _) => WalletDropdown(
                          summaries: walletMenuSummaries(),
                          moreActions: [
                            WalletMenuAction(
                              icon: SailSVGAsset.plus,
                              label: 'Generate wallet',
                              onSelected: () => unawaited(openGenerateWallet(context)),
                            ),
                            WalletMenuAction(
                              icon: SailSVGAsset.arrowDown,
                              label: 'Import descriptor',
                              onSelected: () => unawaited(showImportDescriptorDialog(context)),
                            ),
                          ],
                          currentWallet: _walletReader.availableWallets
                              .where((w) => w.id == _walletReader.activeWalletId)
                              .firstOrNull,
                          availableWallets: _walletReader.availableWallets,
                          walletsNeedingAttention: GetIt.I<ForkProvider>().walletsWithClaims,
                          onWalletSelected: (walletId) async {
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
                          },
                          onCreateWallet: () async {
                            await GetIt.I.get<AppRouter>().push(CreateAnotherWalletRoute());
                          },
                          onEditWallet: (wallet) async => editWallet(context, wallet),
                          noWalletActions: (
                            onGenerate: () => unawaited(openGenerateWallet(context)),
                            onPasteSeed: () => unawaited(openPasteSeed(context)),
                            onImportDescriptor: () => unawaited(showImportDescriptorDialog(context)),
                          ),
                        ),
                      );
                final networkControl = SailDropdownButton<String>(
                  value: _confProvider.currentNetworkOptionId,
                  items: [
                    for (final option in _confProvider.networkOptions)
                      SailDropdownItem<String>(value: option.id, label: option.displayName),
                  ],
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
                return SailSelectionArea(
                  child: SailScaffold(
                    backgroundColor: theme.colors.background,
                    drawer: phone
                        ? TopNavDrawer(routes: [for (final t in _navTabs) t.nav], menus: phoneMenus(_cachedMenuList!))
                        : null,
                    appBar: TopNav(
                      height: SailTheme.of(context).chrome.density.topNavHeight,
                      locked: _homepageProvider.editing,
                      routes: [for (final t in _navTabs) t.nav],
                      showBell: !controlsInQuote,
                      leadingWidget: controlsInQuote ? null : walletControl,
                      endWidget: controlsInQuote
                          ? null
                          : SailRow(children: [networkControl, if (!phone) const TelegramButton()]),
                    ),
                    body: Column(
                      children: [
                        Expanded(
                          child: ForkCountdownHeader(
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
                          ),
                        ),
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
  VoidCallback? onSidechains,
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
      nav: TopNavRoute(label: 'Sidechains', icon: SailSVGAsset.arrowRightLeft, onTap: onSidechains),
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
  return {
    for (final MapEntry(:key, :value) in GetIt.I<AccountsProvider>().walletTotals.entries)
      key: WalletMenuSummary(
        subtitle: value.subtitle,
        total: value.totalSats == null
            ? null
            : formatter.formatSats(value.totalSats!).replaceAll(' ${formatter.currentUnit.symbol}', ''),
        unit: formatter.currentUnit.symbol,
      ),
  };
}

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
  BitwindowRPC get bitwindow => GetIt.I.get<BitwindowRPC>();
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
    final migration = GetIt.I.get<ECashMigrationProvider>();
    return ListenableBuilder(listenable: migration, builder: (context, _) => _bottomNav(context, migration));
  }

  Widget _bottomNav(BuildContext context, ECashMigrationProvider migration) {
    final swap = migration.status;
    final compact = MediaQuery.sizeOf(context).width < statusBarFullWidth;
    return CompactBarsWidth(
      width: statusBarFullWidth,
      child: BottomNav(
        statusOverride: migration.swapping && swap != null
            ? BottomNavStatusOverride(
                label: migration.navLabel,
                onTap: () =>
                    unawaited(openECashMigration(context, fromId: swap.fromId, toId: swap.toId, initialStatus: swap)),
              )
            : null,
        additionalConnection: ConnectionMonitor(rpc: bitwindow, name: 'BitWindow'),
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
          if (GetIt.I.isRegistered<HostedChains>()) const HostedLeadingBundle(),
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
              SettingsPage.setSection(5);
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

/// "Last block: N ago" with the block tooltip. It ticks each second on its own,
/// so the status bar around it does not rebuild.
class LastBlockAge extends StatefulWidget {
  final Timestamp? lastBlockAt;
  final String? blockInfo;
  final bool compact;

  const LastBlockAge({super.key, required this.lastBlockAt, required this.blockInfo, required this.compact});

  @override
  State<LastBlockAge> createState() => _LastBlockAgeState();
}

class _LastBlockAgeState extends State<LastBlockAge> {
  bool _ticking = false;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(LastBlockAge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  // An unknown block time shows no clock, so nothing ticks.
  void _syncTimer() {
    final ticking = widget.lastBlockAt != null;
    if (ticking == _ticking) {
      return;
    }
    _ticking = ticking;
    if (ticking) {
      SecondClock.shared.addListener(_tick);
    } else {
      SecondClock.shared.removeListener(_tick);
    }
  }

  void _tick() => setState(() {});

  String _timeSinceLastBlock() {
    final lastBlockAt = widget.lastBlockAt;
    if (lastBlockAt == null) {
      return 'Unknown';
    }

    return '${compactDuration(DateTime.now().difference(lastBlockAt.toDateTime()))} ago';
  }

  @override
  void dispose() {
    if (_ticking) {
      SecondClock.shared.removeListener(_tick);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final age = _timeSinceLastBlock();
    final lastBlock = 'Last block: $age';
    if (!widget.compact) {
      return SailTooltip(message: widget.blockInfo ?? '', child: SailText.secondary12(lastBlock));
    }
    return SailTooltip(
      message: [lastBlock, ?widget.blockInfo].join('\n'),
      child: SailRow(
        spacing: SailStyleValues.padding04,
        children: [
          SailSVG.icon(SailSVGAsset.clock, width: 12, color: context.sailTheme.colors.textSecondary),
          SailText.secondary12(age),
        ],
      ),
    );
  }
}

String formatTimeDifference(int value, String unit) {
  if (value < 0) {
    value = 0;
  }
  return '$value $unit${value == 1 ? '' : 's'}';
}

extension on Block {
  String toPretty() {
    return 'Block $height\nBlockTime=${blockTime.toDateTime().toLocal().format()}\nHash=$hash';
  }
}

// A PlatformMenuItemGroup with no members fails the macOS menu bar.
List<PlatformMenuItem> encryptionMenuGroups({
  required bool encrypted,
  required bool hasWallet,
  required VoidCallback onEncrypt,
  required VoidCallback onChangePassword,
  required VoidCallback onRemoveEncryption,
}) {
  final members = [
    if (!encrypted && hasWallet) PlatformMenuItem(label: 'Encrypt Wallet', onSelected: onEncrypt),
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
  final hidden = {'Quit bitwindow', 'Minimize bitwindow', 'Mine', 'Mining Pools', openLogsLabel()};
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
      label: 'Minimize bitwindow',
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
                child: SailSelectableText.rich(
                  TextSpan(
                    style: TextStyle(
                      fontSize: 13,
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
                        style: TextStyle(color: theme.colors.primary),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () async {
                            await openUrl(Uri.parse('https://drivechain.info'));
                          },
                      ),
                      const TextSpan(text: ' for further information about the software.\n'),
                      const TextSpan(text: 'The source code for this application is available from '),
                      TextSpan(
                        text: 'https://github.com/LayerTwo-Labs/drivechain-frontends',
                        style: TextStyle(color: theme.colors.primary),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () async {
                            await openUrl(Uri.parse('https://github.com/LayerTwo-Labs/drivechain-frontends'));
                          },
                      ),
                      const TextSpan(text: '. The source code for the underlying enforcer is available from '),
                      TextSpan(
                        text: 'https://github.com/LayerTwo-Labs/bip300301_enforcer',
                        style: TextStyle(color: theme.colors.primary),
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
                        style: TextStyle(color: theme.colors.primary),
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
                        style: TextStyle(color: theme.colors.primary),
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
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
