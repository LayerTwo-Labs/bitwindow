import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/node_panel.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart' show BitcoinConfEditorRoute, EnforcerConfEditorRoute;
import 'package:sail_ui/sail_ui.dart';

/// A program of the node.
enum NodeProgram {
  core('Bitcoin Core'),
  enforcer('Enforcer'),
  bitwindow('BitWindow');

  final String label;

  const NodeProgram(this.label);
}

/// One program of the node: its state, its logs, its settings, and Start or Stop.
class DaemonPanel extends StatelessWidget {
  final NodeProgram program;
  final Future<void> Function() close;

  const DaemonPanel({super.key, required this.program, required this.close});

  @override
  Widget build(BuildContext context) {
    final binaries = GetIt.I.get<BinaryProvider>();
    final downloads = GetIt.I.isRegistered<DownloadProvider>() ? GetIt.I.get<DownloadProvider>() : null;
    return ViewModelBuilder<BottomNavViewModel>.reactive(
      viewModelBuilder: nodeStatusModel,
      builder: (context, model, _) => ListenableBuilder(
        listenable: Listenable.merge([binaries, ?downloads]),
        builder: (context, _) {
          final sync = model.syncProvider;
          final local = NodeModeProvider.runsLocalBackends;
          // Light mode reads Bitcoin Core and the enforcer from another host.
          final elsewhere = program != NodeProgram.bitwindow && (model.nodeMode?.isLight ?? false);
          final (DaemonState daemon, SyncInfo? info, String? wait) = switch (program) {
            NodeProgram.core => (elsewhere ? model.remoteChain : model.mainchain, sync.mainchainSyncInfo, null),
            NodeProgram.enforcer => (model.enforcer, enforcerSync(sync, light: elsewhere), model.enforcerWait),
            NodeProgram.bitwindow => (
              model.additionalConnection.rpc,
              model.additionalSyncInfo,
              additionalDaemonWait(
                headerSyncPending: false,
                waitsForCore: model.additionalSyncInfo?.waitsForCore ?? false,
              ),
            ),
          };
          final remote = elsewhere || (program == NodeProgram.enforcer && !local);
          final binary = binaries.binaries.firstWhereOrNull((binary) => binary.name == daemon.binary.name);
          final download = downloads?.statusFor(daemon.binary.type);
          final running = daemon.connected || daemon.initializingBinary || download != null;
          final router = GetIt.I.get<AppRouter>();
          final (confName, editConf) = switch (program) {
            NodeProgram.core => ('bitcoin.conf', () => router.push(const BitcoinConfEditorRoute())),
            NodeProgram.enforcer => ('enforcer.conf', () => router.push(const EnforcerConfEditorRoute())),
            NodeProgram.bitwindow => (null, null),
          };
          return ModernPanel(
            title: program.label,
            close: close,
            footer: binary == null || remote
                ? null
                : ModernButton(
                    running ? 'Stop' : 'Start',
                    secondary: running,
                    loading: daemon.stoppingBinary,
                    onPressed: () => tryOrToast(
                      context,
                      'Could not ${running ? 'stop' : 'start'} ${program.label}',
                      () => running ? binaries.stop(binary) : binaries.restart(binary),
                    ),
                  ),
            children: [
              const ModernGroupTitle('Status'),
              DaemonStatus(
                daemon: daemon,
                sync: elsewhere && program == NodeProgram.core ? null : info,
                wait: elsewhere ? null : wait,
                remote: remote,
                download: download,
                startupLog: binary?.startupLogs.lastOrNull?.message,
              ),
              if (!elsewhere || daemon is RPCConnection || (binary?.updateAvailable ?? false))
                const ModernGroupTitle('Other Actions'),
              if (binary != null && binary.updateAvailable)
                ModernRow(
                  icon: SailSVGAsset.arrowDown,
                  accent: true,
                  title: 'Update',
                  onTap: () => tryOrToast(context, 'Could not update ${program.label}', () => binaries.update(binary)),
                ),
              if (!elsewhere) ...[
                DaemonLogsRow(daemon, open: openLogWindow),
                if (editConf != null)
                  ModernRow(icon: SailSVGAsset.iconPen, title: 'Edit $confName', onTap: () async => editConf()),
              ],
              if (daemon case final RPCConnection connection)
                ModernRow(
                  icon: SailSVGAsset.settings,
                  title: 'Settings',
                  subtitle: remote ? 'Repository' : 'Version, paths and reinstall',
                  onTap: () => showChainSettings(
                    context,
                    connection: connection,
                    onOpenConfConfigurator: editConf == null || remote ? null : () => editConf(),
                    remote: remote,
                  ),
                ),
              // Drivechaind starts the other programs, so it has no Start or Stop.
              if (model.drivechaind case final drivechaind? when program == NodeProgram.bitwindow) ...[
                ModernGroupTitle(drivechaind.binary.name),
                DaemonStatus(daemon: drivechaind),
                DaemonLogsRow(drivechaind, open: openLogWindow),
              ],
            ],
          );
        },
      ),
    );
  }
}
