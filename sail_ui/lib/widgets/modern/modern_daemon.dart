import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The block that [sync] is at, such as "Block 902 118".
String blockProgress(SyncInfo sync) {
  final block = 'Block ${formatWithThousandSpacers(sync.progressCurrent.toInt())}';
  return sync.isSynced ? block : '$block of ${formatWithThousandSpacers(sync.progressGoal.toInt())}';
}

/// Opens the logs of [daemon]. Dim while there are none.
class DaemonLogsRow extends StatelessWidget {
  final DaemonState daemon;
  final void Function(String name, String logPath, BinaryType type) open;

  const DaemonLogsRow(this.daemon, {super.key, required this.open});

  @override
  Widget build(BuildContext context) {
    final binary = daemon.binary;
    return ModernRow(
      icon: SailSVGAsset.menu,
      title: 'View Logs',
      onTap: hasDaemonLogs(binary) ? () async => open(binary.binary, binary.logPath(), binary.type) : null,
    );
  }
}

/// The state of [daemon], its progress and its last message. With [onTap] it is a row with the name [title].
class DaemonStatus extends StatelessWidget {
  final DaemonState daemon;
  final SyncInfo? sync;
  final String? wait;
  final bool remote;
  final DownloadProgress? download;
  final String? startupLog;
  final String? title;
  final Future<void> Function()? onTap;

  const DaemonStatus({
    super.key,
    required this.daemon,
    this.sync,
    this.wait,
    this.remote = false,
    this.download,
    this.startupLog,
    this.title,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final sync = this.sync;
    final download = this.download;
    final failed = daemon.connectionError != null && !remote;
    final synced = sync == null || sync.isSynced;
    final (icon, state) = switch (daemon) {
      _ when download != null => (SailSVGAsset.arrowDown, 'Downloading'),
      DaemonState(stoppingBinary: true) => (SailSVGAsset.clock, 'Stopping'),
      _ when failed => (SailSVGAsset.circleAlert, 'Not connected'),
      DaemonState(connected: true) when wait != null => (SailSVGAsset.clock, 'Waiting'),
      DaemonState(connected: true) when sync == null => (SailSVGAsset.circleCheck, 'Connected'),
      DaemonState(connected: true) when synced => (SailSVGAsset.circleCheck, 'Synced'),
      DaemonState(connected: true) => (SailSVGAsset.clock, 'Syncing'),
      DaemonState(initializingBinary: true) => (SailSVGAsset.clock, 'Starting'),
      _ => (SailSVGAsset.circle, 'Not running'),
    };
    final message = daemonStatusMessage(daemon, infoMessage: wait, remote: remote, startupLog: startupLog);
    final mainchain = sync != null && sync.mainchainSyncing ? mainchainSyncText(sync.mainchainSyncPhase) : null;
    final details = [
      if (remote) 'Remote',
      if (daemon.connected && sync != null && sync.progressCurrent > 0)
        switch (mainchain) {
          (final label, final unit)? =>
            '$label: ${formatWithThousandSpacers(sync.progressCurrent.toInt())} of '
                '${formatWithThousandSpacers(sync.progressGoal.toInt())}$unit',
          null => blockProgress(sync),
        },
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onTap case final onTap?)
          ModernRow(
            icon: icon,
            title: title ?? daemon.binary.name,
            subtitle: [state, ...details].join(' · '),
            onTap: onTap,
          )
        else
          ModernFactRow(icon: icon, title: state, subtitle: details.join(' · ')),
        if (download != null)
          DownloadStatusRow(name: daemon.binary.name, download: download)
        else if (daemon.connected && sync != null && wait == null)
          for (final row
              in mainchain == null
                  ? BlockStatus.rowsFor(sync)
                  : [SyncRow(mainchain.$1, sync.progressCurrent, sync.progressGoal)])
            if (row.current < row.goal) ...[
              const SizedBox(height: 8),
              ModernText(row.label, size: 14, color: colors.textSecondary),
              const SizedBox(height: 4),
              ProgressBar(current: row.current, goal: row.goal, hideProgressInside: true),
            ],
        if (message.trim().isNotEmpty && message.trim() != state)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ModernText(
              message.trim(),
              size: 14,
              maxLines: 200,
              color: failed ? colors.error : colors.textSecondary,
            ),
          ),
      ],
    );
  }
}

/// The state of one program and its actions, as a group of a panel.
class ModernDaemonGroup extends StatelessWidget {
  final DaemonConnectionCard card;

  const ModernDaemonGroup(this.card, {super.key});

  @override
  Widget build(BuildContext context) {
    final binaries = GetIt.I.get<BinaryProvider>();
    final downloads = GetIt.I.isRegistered<DownloadProvider>() ? GetIt.I.get<DownloadProvider>() : null;
    final daemon = card.connection;
    final name = daemon.binary.name;
    return ListenableBuilder(
      listenable: Listenable.merge([binaries, ?downloads]),
      builder: (context, _) {
        final binary = binaries.binaries.firstWhereOrNull((b) => b.name == name);
        final download = downloads?.statusFor(daemon.binary.type);
        final running = daemon.connected || daemon.initializingBinary || download != null;
        final action = card.remoteBadge || daemon.stoppingBinary
            ? null
            : running
            ? card.stopDaemon
            : card.restartDaemon;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernGroupTitle(name),
            DaemonStatus(
              daemon: daemon,
              sync: card.syncInfo,
              wait: card.infoMessage,
              remote: card.remote,
              download: download,
              startupLog: binary?.startupLogs.lastOrNull?.message,
            ),
            if (binary != null && binary.updateAvailable)
              ModernRow(
                icon: SailSVGAsset.arrowDown,
                accent: true,
                title: 'Update',
                onTap: () => tryOrToast(context, 'Could not update $name', () => binaries.update(binary)),
              ),
            if (action != null)
              ModernRow(
                icon: running ? SailSVGAsset.stop : SailSVGAsset.play,
                title: running ? 'Stop' : 'Start',
                onTap: () => tryOrToast(context, 'Could not ${running ? 'stop' : 'start'} $name', action),
              ),
            if (card.navigateToLogs case final open? when !card.remoteBadge) DaemonLogsRow(daemon, open: open),
            if (daemon case final RPCConnection connection)
              ModernRow(
                icon: SailSVGAsset.settings,
                title: 'Settings',
                onTap: () => showChainSettings(
                  context,
                  connection: connection,
                  onOpenConfConfigurator: card.onOpenConfConfigurator,
                  remote: card.remote,
                ),
              ),
            if (card.deleteFunction case final delete?)
              ModernRow(icon: SailSVGAsset.iconDelete, title: 'Delete', onTap: delete),
          ],
        );
      },
    );
  }
}
