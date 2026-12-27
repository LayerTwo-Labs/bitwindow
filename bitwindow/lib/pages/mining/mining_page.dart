import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/dialogs/network_statistics_dialog.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/mining/mining_tab.dart';
import 'package:bitwindow/pages/mining/pools_tab.dart';
import 'package:bitwindow/pages/mining/regtest_mining_tab.dart';
import 'package:bitwindow/pages/mining/signet_mining_tab.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// False on a phone. Mining and the pool list need a full node, and a phone runs light mode only.
bool hasMiningTab({bool? mobile}) => !(mobile ?? isMobile);

/// Mining runs on eCash only, so other networks show the Pools tab alone.
bool minesHere() {
  return GetIt.I.get<BitcoinConfProvider>().network == BitcoinNetwork.BITCOIN_NETWORK_ECASH;
}

/// On signet one server signs every block.
bool signetOnly() => GetIt.I.get<BitcoinConfProvider>().network == BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

/// On regtest the user mines every block from the Mining tab.
bool regtestMines() => RegtestMiningProvider.isRegtest && GetIt.I.isRegistered<RegtestMiningProvider>();

/// The Network tab: the network overview, the block explorer, mining and the logs.
@RoutePage()
class MiningPage extends StatelessWidget {
  const MiningPage({super.key});

  static const String overviewSubtabLabel = 'Overview';
  static const String blockExplorerSubtabLabel = 'Block Explorer';
  static const String miningSubtabLabel = 'Mining';
  static const String poolsSubtabLabel = 'Pools';
  static const String logsSubtabLabel = 'Logs';

  static final GlobalKey<InlineTabBarState> tabKey = GlobalKey<InlineTabBarState>();

  /// The stratum URL of a pool to fill into the custom pool form. The Mining
  /// tab reads it and sets it back to null.
  static final ValueNotifier<String?> requestedPoolUrl = ValueNotifier(null);

  /// The tab a caller asked for before the page mounted. The next build opens
  /// it.
  static String? _pendingSubtab;

  @visibleForTesting
  static String? get pendingSubtab => _pendingSubtab;

  /// Opens a tab by label. A page that is not on screen yet opens the tab as
  /// it arrives.
  static void openSubtab(String label) {
    final state = tabKey.currentState;
    if (state == null) {
      _pendingSubtab = label;
      return;
    }
    final index = state.widget.tabs.indexWhere((tab) => tab.label == label);
    if (index < 0) {
      return;
    }
    state.setIndex(index, null);
  }

  /// Opens the Mining tab with the custom pool form filled for [stratumUrl].
  static void mineAt(String stratumUrl) {
    requestedPoolUrl.value = stratumUrl;
    openSubtab(miningSubtabLabel);
  }

  @override
  Widget build(BuildContext context) {
    if (_pendingSubtab case final label?) {
      _pendingSubtab = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => openSubtab(label));
    }
    // A kept-alive tab that is not shown stops the tickers and listeners below it.
    final tabs = TabsRouterScope.of(context, watch: true)?.controller;
    final shown = tabs == null || tabs.current.name == MiningRoute.name;
    final mining = hasMiningTab();
    return TickerMode(
      enabled: shown,
      child: QtPage(
        child: InlineTabBar(
          key: tabKey,
          hideStrip: true,
          tabs: [
            // The statistics poll while they show, so they leave with the tab.
            SingleTabItem(
              label: overviewSubtabLabel,
              child: shown ? const NetworkStatisticsPage(embedded: true) : const SizedBox.shrink(),
            ),
            const SingleTabItem(label: blockExplorerSubtabLabel, child: BlockExplorerDialog()),
            if (mining && minesHere()) const SingleTabItem(label: miningSubtabLabel, child: MiningTab()),
            if (mining && regtestMines()) const SingleTabItem(label: miningSubtabLabel, child: RegtestMiningTab()),
            if (mining && signetOnly()) const SingleTabItem(label: miningSubtabLabel, child: SignetMiningTab()),
            if (mining) const SingleTabItem(label: poolsSubtabLabel, child: PoolsTab()),
            const SingleTabItem(label: logsSubtabLabel, child: _Logs()),
          ],
        ),
      ),
    );
  }
}

/// The app log, as the View Logs window shows it.
class _Logs extends StatelessWidget {
  const _Logs();

  @override
  Widget build(BuildContext context) =>
      LogPage(logPath: GetIt.I.get<WindowProvider>().logFile.path, title: 'Bitwindow Logs', backBar: false);
}
