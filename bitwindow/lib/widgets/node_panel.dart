import 'dart:async';

import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/daemon_panel.dart';
import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The state of the L1 programs, for the pill and the panel.
BottomNavViewModel nodeStatusModel() => BottomNavViewModel(
  additionalConnection: bitwindowConnection(),
  mainchainInfo: true,
  navigateToLogs: openLogWindow,
);

/// The state of the node as a word and a tone.
({String text, SailStatusTone tone}) nodeStatus(BottomNavViewModel model) {
  if (model.connectionColor == SailColorScheme.grey) {
    if (!model.needsBackends && !model.remoteChain.connected) {
      return model.remoteChain.connectionError == null
          ? (text: 'Connecting', tone: SailStatusTone.warning)
          : (text: 'Not connected', tone: SailStatusTone.error);
    }
    return (text: 'Synced', tone: SailStatusTone.success);
  }
  return (
    text: model.connectionStatus,
    tone: model.connectionColor == SailColorScheme.red ? SailStatusTone.error : SailStatusTone.warning,
  );
}

/// The sync of the enforcer. In [light] mode it knows no other tip, so the wallet source gives the goal.
SyncInfo? enforcerSync(SyncProvider sync, {required bool light}) {
  final (enforcer, source) = (sync.enforcerSyncInfo, sync.chainSourceSyncInfo);
  return light && enforcer != null && source != null && enforcer.progressCurrent < source.progressCurrent
      ? SyncInfo(
          progressCurrent: enforcer.progressCurrent,
          progressGoal: source.progressCurrent,
          lastBlockAt: enforcer.lastBlockAt,
          tipHash: enforcer.tipHash,
        )
      : enforcer;
}

/// The state of one program as a line, such as "Synced · block 902 118".
String daemonLine(DaemonState daemon, SyncInfo? sync) {
  if (daemon.connectionError case final error?) {
    return error;
  }
  if (!daemon.connected) {
    return daemon.startupError ?? (daemon.initializingBinary ? 'Starting' : 'Not running');
  }
  if (sync == null || sync.progressCurrent <= 0) {
    return 'Connected';
  }
  return sync.isSynced ? 'Synced · ${blockProgress(sync).toLowerCase()}' : blockProgress(sync);
}

/// Opens the node panel: updates, the network, the programs and the connection. A desktop shows it in the column of
/// [beside], from [nodeColumns].
Future<void> showNodePanel(
  BuildContext context,
  ChainNavActions actions, {
  GlobalKey<ModernColumnsState>? beside,
}) async {
  if (beside?.currentState case final columns? when !SailStyleValues.phoneLayout(context)) {
    columns.open(
      (context, close) => NodePanel(actions: actions, close: close),
      id: 'node_panel',
    );
    return;
  }
  return showSailSidePanel(
    context,
    (context, close) => ModernPanelStack(
      home: (context) => NodePanel(actions: actions, close: close),
    ),
  );
}

/// [page] of the desktop shell, with the column of the node panel at its right.
Widget nodeColumns(GlobalKey<ModernColumnsState> key, Widget page) => Padding(
  padding: const EdgeInsets.only(right: modernPageMargin, bottom: modernPageMargin),
  child: QtPageInsets(
    insets: const EdgeInsets.only(left: modernPageMargin),
    child: ModernColumns(key: key, reserveSide: false, child: page),
  ),
);

class NodePanel extends StatelessWidget {
  final ChainNavActions actions;
  final Future<void> Function() close;

  const NodePanel({super.key, required this.actions, required this.close});

  /// Closes the panel, then runs [action].
  Future<void> Function() _leave(FutureOr<void> Function() action) => () async {
    await close();
    await action();
  };

  Future<void> Function() _settings(String section) => _leave(() {
    SettingsPage.setSection(SettingsPage.sectionIndex(section));
    actions.rail.showL1();
    return GetIt.I.get<AppRouter>().navigate(SettingsRoute());
  });

  Future<void> Function() _network(String subtab) => _leave(() {
    actions.rail.showL1();
    openNetworkSubtab(subtab);
  });

  @override
  Widget build(BuildContext context) {
    final conf = GetIt.I.get<BitcoinConfProvider>();
    final blockchain = GetIt.I.get<BlockchainProvider>();
    final updates = GetIt.I.isRegistered<UpdateProvider>() ? GetIt.I.get<UpdateProvider>() : null;
    return ViewModelBuilder<BottomNavViewModel>.reactive(
      viewModelBuilder: nodeStatusModel,
      builder: (context, model, _) => ListenableBuilder(
        listenable: Listenable.merge([chainListSources(actions.rail), blockchain, ?updates, ?model.nodeMode]),
        builder: (context, _) {
          final light = model.nodeMode?.isLight ?? false;
          final sync = model.syncProvider;
          final colors = SailTheme.of(context).colors;
          final binaries = GetIt.I.get<BinaryProvider>();
          final chains = [
            if (conf.drivechainFeaturesAvailable)
              for (final module in chainGroups().yours)
                if (binaries.isConnected(railBinary(module)) || binaries.isInitializing(railBinary(module))) module,
          ];
          Future<void> Function() program(NodeProgram program) =>
              () async => ModernPanelStack.of(context).push((_) => DaemonPanel(program: program, close: close));
          return ModernPanel(
            title: 'Node',
            close: close,
            children: [
              if (updates != null && updates.updateAvailable)
                ModernRow(
                  icon: SailSVGAsset.arrowDown,
                  accent: true,
                  title: 'Update Available',
                  subtitle: 'Update to v${updates.latestVersion}',
                  onTap: () async => showUpdateDialog(context, updates),
                ),
              ModernRow(
                icon: SailSVGAsset.iconNetwork,
                title: 'Network',
                subtitle: conf.network.toDisplayName(),
                onTap: _settings('Network'),
              ),
              if (model.nodeMode case final mode?)
                ModernRow(
                  icon: SailSVGAsset.iconNetwork,
                  title: 'Node Mode',
                  subtitle: mode.isFull ? 'Full node' : 'Light',
                  onTap: _leave(NodeModeChip.open),
                ),
              const ModernGroupTitle('Running'),
              ModernRow(
                icon: SailSVGAsset.layers,
                title: 'Bitcoin Core',
                subtitle: light
                    ? 'Remote · ${daemonLine(model.remoteChain, sync.chainSourceSyncInfo)}'
                    : daemonLine(model.mainchain, sync.mainchainSyncInfo),
                onTap: program(NodeProgram.core),
              ),
              if (model.needsEnforcer || model.enforcer.connected)
                ModernRow(
                  icon: SailSVGAsset.shield,
                  title: 'Enforcer',
                  subtitle: [
                    if (model.enforcerIsRemote) 'Remote',
                    daemonLine(model.enforcer, enforcerSync(sync, light: light)),
                  ].join(' · '),
                  onTap: program(NodeProgram.enforcer),
                ),
              ModernRow(
                icon: SailSVGAsset.boxes,
                title: 'BitWindow',
                subtitle: daemonLine(model.additionalConnection.rpc, null),
                onTap: program(NodeProgram.bitwindow),
              ),
              for (final module in chains)
                ModernRow(
                  icon: chainRailIcon(module.chain.type),
                  iconColor: chainColor(module.chain.type),
                  title: module.appName,
                  subtitle: chainStatusText(sidechainNodeStatus(railBinary(module))),
                  onTap: _leave(() => actions.open(module.chain.registryKey, ShellPage.more)),
                ),
              MiningStatus(onTap: program(NodeProgram.core)),
              if (sync.walletSyncStatus case final scan when scan.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    spacing: 12,
                    children: [
                      SizedBox.square(dimension: 20, child: LoadingIndicator.insideButton(colors.text)),
                      Expanded(child: ModernText(scan, size: 14, maxLines: 3, color: colors.textSecondary)),
                    ],
                  ),
                ),
              // A light node has no local Bitcoin Core, so it has no peers of its own.
              if (model.needsBackends) ...[
                const ModernGroupTitle('Connection'),
                ModernRow(
                  icon: SailSVGAsset.iconConnectionStatus,
                  title: 'Peers',
                  subtitle: model.mainchain.connected
                      ? '${blockchain.peerCount} connected'
                      : 'Bitcoin Core does not run',
                  onTap: _network(MiningPage.overviewSubtabLabel),
                ),
                LastBlockAge(
                  lastBlockAt: sync.mainchainSyncInfo?.lastBlockAt,
                  blockInfo: null,
                  compact: false,
                  format: niceTimeOffset,
                  builder: (context, age) => ModernRow(
                    icon: SailSVGAsset.clock,
                    title: 'Last Block',
                    subtitle: age,
                    onTap: _network(MiningPage.blockExplorerSubtabLabel),
                  ),
                ),
              ],
              const ModernGroupTitle('Other Actions'),
              ModernRow(
                icon: SailSVGAsset.menu,
                title: 'View Logs',
                onTap: _network(MiningPage.logsSubtabLabel),
              ),
              ModernRow(icon: SailSVGAsset.refreshCw, title: 'Reset', onTap: _settings('Reset')),
            ],
          );
        },
      ),
    );
  }
}
