import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// Shows the build, the paths and the chain of a daemon, in a panel. Classic shows a dialog, and [blur]s the app behind.
Future<void> showChainSettings(
  BuildContext context, {
  required RPCConnection connection,
  VoidCallback? onOpenConfConfigurator,
  bool remote = false,
  bool blur = true,
}) => SailTheme.of(context).isClassic
    ? (blur ? showThemedDialog<void> : showSailDialog<void>)(
        context: context,
        builder: (_) =>
            ChainSettingsModal(connection: connection, onOpenConfConfigurator: onOpenConfConfigurator, remote: remote),
      )
    : ModernColumns.step(
        context,
        id: 'chain_settings_${connection.binary.type.name}',
        toggle: false,
        (_, close) => ChainSettingsPanel(
          connection: connection,
          onOpenConfConfigurator: onOpenConfConfigurator,
          remote: remote,
          close: close,
        ),
      );

/// The build, the paths and the chain of one daemon.
class ChainSettingsPanel extends StatefulWidget {
  final RPCConnection connection;
  final VoidCallback? onOpenConfConfigurator;

  /// True when another host runs the daemon, so no local binary exists.
  final bool remote;
  final Future<void> Function() close;

  const ChainSettingsPanel({
    super.key,
    required this.connection,
    this.onOpenConfConfigurator,
    this.remote = false,
    required this.close,
  });

  @override
  State<ChainSettingsPanel> createState() => _ChainSettingsPanelState();
}

class _ChainSettingsPanelState extends State<ChainSettingsPanel> {
  late final ChainSettingsViewModel _model = ChainSettingsViewModel(widget.connection, remote: widget.remote);

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _wipe() async {
    if (await wipeAndReinstall(context, _model.binary)) {
      await widget.close();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final binary = _model.binary;
      final colors = SailTheme.of(context).colors;
      Widget copyRow(String title, String value) => ModernRow(
        icon: SailSVGAsset.iconCopy,
        title: title,
        subtitle: value,
        subtitleLines: 40,
        trailing: const SizedBox.shrink(),
        onTap: () => copyValue(context, title, value),
      );
      return ModernPanel(
        title: binary.name,
        close: widget.close,
        menuItems: widget.remote && widget.onOpenConfConfigurator == null
            ? null
            : () => [
                if (widget.onOpenConfConfigurator case final open?)
                  SailMenuItem(
                    onSelected: () async {
                      await widget.close();
                      open();
                    },
                    child: SailText.primary13('Open Configurator'),
                  ),
                if (!widget.remote)
                  SailMenuItem(
                    onSelected: () => unawaited(_wipe()),
                    child: SailText.primary13('Wipe and Reinstall', color: colors.error),
                  ),
              ],
        footer: _model.showUpdateButton || _model.isUpdating
            ? ModernButton(
                'Update',
                loading: _model.isUpdating,
                loadingLabel: 'Updating',
                onPressed: () => tryOrToast(context, 'Could not update ${binary.name}', () async {
                  await _model.update();
                  await _model.loadVersion();
                }),
              )
            : null,
        children: [
          ModernText(_model.place, size: 14, color: colors.textSecondary),
          const SizedBox(height: 8),
          if (widget.remote)
            const ModernValueRow('Runs On', 'Remote validator')
          else ...[
            ModernValueRow('Version', _model.version),
            ModernValueRow('Latest Release At', _model.releasedAt),
            ModernValueRow('Installed At', _model.installedAt),
          ],
          if (_model.isBitcoinCore) ...[
            ModernValueRow('Network', _model.network.toDisplayName()),
            ModernValueRow('Core Height', _model.coreHeight),
            ModernValueRow('Enforcer Height', _model.enforcerHeight),
            ModernRow(
              icon: SailSVGAsset.iconRestart,
              title: 'Reset to Block',
              onTap: () => ModernColumns.step(context, (_, close) => _ResetPanel(model: _model, close: close)),
            ),
          ],
          if (binary.repoUrl.isNotEmpty) copyRow('Repository', binary.repoUrl),
          if (!widget.remote) ...[
            if (_model.downloadFile case final file?) copyRow('Download File', file),
            const ModernGroupTitle('Paths'),
            for (final (label, value) in _model.paths) copyRow(label, value),
            const ModernGroupTitle('Hash Verification'),
            ..._hashes(copyRow, binary.downloadInfo, colors),
          ],
        ],
      );
    },
  );

  List<Widget> _hashes(Widget Function(String title, String value) copyRow, DownloadInfo info, SailColor colors) {
    if (info.hash == null && info.expectedHash == null) {
      return [ModernText(noHashText, size: 14, maxLines: 3, color: colors.textSecondary)];
    }
    return [
      if (info.hash case final hash?) copyRow('Local SHA256', hash),
      if (info.expectedHash case final hash?) copyRow('Release Server', hash),
      switch (info.hashMatch) {
        false => const ModernCardError('$hashMismatchTitle. $hashMismatchText'),
        true => ModernText(hashMatchText, size: 14, maxLines: 3, color: colors.success),
        null => ModernText(hashNotComparedText, size: 14, maxLines: 3, color: colors.textSecondary),
      },
    ];
  }
}

/// Moves Bitcoin Core back to a block, and shows the way forward to the tip again.
class _ResetPanel extends StatelessWidget {
  final ChainSettingsViewModel model;
  final Future<void> Function() close;

  const _ResetPanel({required this.model, required this.close});

  Future<void> _start(BuildContext context) async {
    if (!model.hasTarget()) {
      return;
    }
    if (await confirmInPanel(
      context,
      title: resetToBlockTitle(shortId(model.target, keep: 8)),
      text: resetToBlockWarning,
      action: 'Confirm',
      destructive: true,
    )) {
      model.runReset();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => ModernPanel(
      title: 'Reset to Block',
      close: close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.resetError case final error?) ModernFormError(error),
          ModernButton(
            'Reset to Block',
            loading: model.resetting,
            loadingLabel: model.reset == null ? model.resetStep : null,
            onPressed: () => _start(context),
          ),
        ],
      ),
      children: [
        ModernText(resetToBlockText, size: 14, maxLines: 8, color: SailTheme.of(context).colors.textSecondary),
        const SizedBox(height: 16),
        ModernField(
          controller: model.resetTarget,
          label: 'Height or Block Hash',
          enabled: !model.resetting,
          detail: model.reset == null ? resetTargetHint : null,
          error: model.noTarget ? noResetTarget : null,
        ),
        if (model.reset case final reset?) ...[const SizedBox(height: 8), ..._progress(context, reset)],
      ],
    ),
  );

  List<Widget> _progress(BuildContext context, ResetToBlockResponse reset) {
    if (reset.done) {
      return [
        ModernFactRow(
          icon: reset.enforcerError.isEmpty ? SailSVGAsset.circleCheck : SailSVGAsset.circleAlert,
          title: reset.message,
          titleLines: 4,
        ),
        if (reset.enforcerError.isEmpty)
          ModernText(enforcerResetResult(reset), size: 14, maxLines: 4)
        else
          ModernCardError(enforcerResetResult(reset)),
      ];
    }
    final forward =
        reset.phase == ResetPhase.RESET_PHASE_SYNC_FORWARD || reset.phase == ResetPhase.RESET_PHASE_ENFORCER;
    return [
      ModernFactRow(
        icon: forward ? SailSVGAsset.circleCheck : SailSVGAsset.clock,
        accent: !forward,
        title: 'Moves Back',
      ),
      ModernFactRow(icon: forward ? SailSVGAsset.clock : SailSVGAsset.circle, accent: forward, title: 'Syncs Forward'),
      if (reset.phase == ResetPhase.RESET_PHASE_SYNC_FORWARD && reset.blocksTotal != 0)
        ProgressBar(current: reset.blocksDone.toDouble(), goal: reset.blocksTotal.toDouble()),
      const SizedBox(height: 8),
      ModernText(reset.message, size: 14, maxLines: 4),
    ];
  }
}
