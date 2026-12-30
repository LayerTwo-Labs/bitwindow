import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

class ChainSettingsModal extends StatefulWidget {
  final RPCConnection connection;
  final VoidCallback? onOpenConfConfigurator;

  /// True when another host runs the daemon, so no local binary exists.
  final bool remote;

  const ChainSettingsModal({
    super.key,
    required this.connection,
    this.onOpenConfConfigurator,
    this.remote = false,
  });

  @override
  State<ChainSettingsModal> createState() => _ChainSettingsModalState();
}

class _ChainSettingsModalState extends State<ChainSettingsModal> {
  int _tab = 0;

  Future<void> _startReset(BuildContext context, ChainSettingsViewModel model) async {
    if (!model.hasTarget()) {
      return;
    }

    BuildContext? confirmContext;
    await widgetDialog(
      context: context,
      title: resetToBlockTitle(model.target),
      maxWidth: 440,
      action: SailDialogAction(
        label: 'Confirm',
        variant: ButtonVariant.destructive,
        onPressed: () async {
          Navigator.of(confirmContext!).pop();
          model.runReset();
        },
      ),
      child: Builder(
        builder: (context) {
          confirmContext = context;
          return SailText.secondary13(resetToBlockWarning);
        },
      ),
    );
  }

  Future<void> _showWipeReset(BuildContext context, Binary binary) async {
    if (await wipeAndReinstall(context, binary) && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<ChainSettingsViewModel>.reactive(
      viewModelBuilder: () => ChainSettingsViewModel(widget.connection, remote: widget.remote),
      builder: (context, viewModel, child) {
        final theme = SailTheme.of(context);
        final binary = viewModel.binary;
        final menu = _menuItems(context, viewModel);
        final tabs = [
          (
            'Overview',
            () => widget.remote ? _RemoteOverviewTab(binary: binary) : _OverviewTab(viewModel: viewModel),
          ),
          if (!widget.remote) ('Paths', () => _PathsTab(viewModel: viewModel)),
          if (viewModel.isBitcoinCore)
            (
              'Chain',
              () {
                final noTarget = viewModel.noTarget;

                return SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FieldGroup(
                      children: [
                        _FieldRow(label: 'Network', value: viewModel.network.name),
                        _FieldRow(label: 'Core Height', value: viewModel.coreHeight),
                        _FieldRow(label: 'Enforcer Height', value: viewModel.enforcerHeight),
                      ],
                    ),
                    SailColumn(
                      spacing: SailStyleValues.padding08,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SailText.primary13('Reset to Block', bold: true),
                        SailText.secondary13(resetToBlockText),
                      ],
                    ),
                    SailRow(
                      spacing: SailStyleValues.padding08,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SailTextField(
                            controller: viewModel.resetTarget,
                            hintText: 'Height or block hash',
                            enabled: !viewModel.resetting,
                            errorText: noTarget ? noResetTarget : null,
                          ),
                        ),
                        SailButton(
                          label: 'Reset to Block',
                          variant: ButtonVariant.outline,
                          onPressed: viewModel.resetting ? null : () async => _startReset(context, viewModel),
                          loading: viewModel.resetting,
                          loadingLabel: viewModel.resetStep,
                        ),
                      ],
                    ),
                    ?_resetStatus(theme, viewModel),
                  ],
                );
              },
            ),
        ];
        final tab = _tab.clamp(0, tabs.length - 1);
        final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

        return Dialog(
          backgroundColor: theme.colors.backgroundSecondary,
          shape: RoundedRectangleBorder(
            borderRadius: theme.chrome.radiusLarge,
            side: BorderSide(color: theme.colors.border),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 640, maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(SailStyleValues.padding16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SailColumn(
                    spacing: SailStyleValues.padding12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailRow(
                        spacing: SailStyleValues.padding08,
                        children: [
                          Expanded(child: SailText.primary16(binary.name, bold: true)),
                          if (menu.isNotEmpty) SailRowMenuButton(items: () => _menuItems(context, viewModel)),
                          SailIconBoxButton(
                            icon: SailSVGAsset.x,
                            tooltip: 'Close',
                            onPressed: () async => Navigator.pop(context),
                          ),
                        ],
                      ),
                      SailText.secondary13(
                        widget.remote ? viewModel.place : '${viewModel.place} · version ${viewModel.version}',
                      ),
                    ],
                  ),
                  const SailSpacing(SailStyleValues.padding12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SailSegments(
                      labels: [for (final (label, _) in tabs) label],
                      activeIndex: tab,
                      onSelect: (index) => setState(() => _tab = index),
                    ),
                  ),
                  const SailSpacing(SailStyleValues.padding12),
                  Flexible(child: SingleChildScrollView(child: tabs[tab].$2())),
                  if (viewModel.showUpdateButton || viewModel.isUpdating) ...[
                    const SailSpacing(SailStyleValues.padding16),
                    SailDialogActionButton(
                      action: SailDialogAction(
                        label: 'Update',
                        loadingLabel: viewModel.isUpdating ? 'Updating' : null,
                        onPressed: () async {
                          if (!viewModel.isUpdating) {
                            await viewModel.handleUpdate(context);
                          }
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<SailMenuEntity> _menuItems(BuildContext context, ChainSettingsViewModel viewModel) {
    final theme = SailTheme.of(context);
    return [
      if (!widget.remote)
        SailMenuItem(
          onSelected: () => unawaited(_showWipeReset(context, viewModel.binary)),
          child: SailTooltip(
            message: 'Wipe ${viewModel.binary.name} binary, data, and wallets, then reinstall',
            child: SailText.primary13('Wipe and Reinstall', color: theme.colors.error),
          ),
        ),
      if (widget.onOpenConfConfigurator != null)
        SailMenuItem(
          onSelected: () {
            Navigator.pop(context);
            widget.onOpenConfConfigurator!();
          },
          child: SailText.primary13('Open Configurator'),
        ),
    ];
  }

  /// The area under the field: the failure, the live progress, or the result.
  Widget? _resetStatus(SailThemeData theme, ChainSettingsViewModel viewModel) {
    if (viewModel.noTarget) {
      return null;
    }
    if (viewModel.resetError case final error?) {
      return _ResetArea(children: [SailText.secondary12(error, color: theme.colors.error)]);
    }

    final reset = viewModel.reset;
    if (reset == null) {
      return SailText.secondary12(resetTargetHint);
    }

    if (reset.done) {
      final enforcerError = reset.enforcerError.isNotEmpty;
      return _ResetArea(
        children: [
          SailText.primary12(reset.message, bold: true),
          SailText.secondary12(
            enforcerResetResult(reset),
            color: enforcerError
                ? theme.colors.error
                : reset.enforcerChecked && !reset.enforcerRebuilt
                ? theme.colors.success
                : null,
          ),
        ],
      );
    }

    final forward =
        reset.phase == ResetPhase.RESET_PHASE_SYNC_FORWARD || reset.phase == ResetPhase.RESET_PHASE_ENFORCER;
    return _ResetArea(
      children: [
        SailRow(
          spacing: SailStyleValues.padding12,
          children: [
            _ResetStep(label: 'Moves Back', tone: forward ? SailStatusTone.success : SailStatusTone.warning),
            _ResetStep(label: 'Syncs Forward', tone: forward ? SailStatusTone.warning : SailStatusTone.neutral),
          ],
        ),
        if (reset.phase == ResetPhase.RESET_PHASE_SYNC_FORWARD && reset.blocksTotal != 0)
          ProgressBar(
            current: reset.blocksDone.toDouble(),
            goal: reset.blocksTotal.toDouble(),
            color: theme.colors.primary,
          ),
        SailText.secondary12(reset.message),
      ],
    );
  }
}

class _RemoteOverviewTab extends StatelessWidget {
  final Binary binary;

  const _RemoteOverviewTab({required this.binary});

  @override
  Widget build(BuildContext context) {
    return _FieldGroup(
      children: [
        const _FieldRow(label: 'Runs On', value: 'Remote validator'),
        if (binary.repoUrl.isNotEmpty) _FieldRow(label: 'Repository', value: binary.repoUrl, copyable: true),
      ],
    );
  }
}

class _OverviewTab extends StatelessWidget {
  final ChainSettingsViewModel viewModel;

  const _OverviewTab({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final binary = viewModel.binary;
    final downloadFile = viewModel.downloadFile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldGroup(
          children: [
            _FieldRow(label: 'Version', value: viewModel.version),
            if (binary.repoUrl.isNotEmpty) _FieldRow(label: 'Repository', value: binary.repoUrl, copyable: true),
            _FieldRow(
              label: 'Latest Release At',
              value: viewModel.releasedAt,
            ),
            _FieldRow(
              label: 'Installed At',
              value: viewModel.installedAt,
            ),
            if (downloadFile != null) _FieldRow(label: 'Download File', value: downloadFile, copyable: true),
          ],
        ),
        _HashVerificationSection(downloadInfo: binary.downloadInfo),
      ],
    );
  }
}

class _PathsTab extends StatelessWidget {
  final ChainSettingsViewModel viewModel;

  const _PathsTab({required this.viewModel});

  @override
  Widget build(BuildContext context) => _FieldGroup(
    children: [
      for (final (label, value) in viewModel.paths) _FieldRow(label: label, value: value, copyable: true),
    ],
  );
}

/// The grey box that holds the run or the result of a reset.
class _ResetArea extends StatelessWidget {
  final List<Widget> children;

  const _ResetArea({required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(SailStyleValues.padding12),
      decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

/// One step of a reset: a dot that is orange while it runs, green once it is done.
class _ResetStep extends StatelessWidget {
  final String label;
  final SailStatusTone tone;

  const _ResetStep({required this.label, required this.tone});

  @override
  Widget build(BuildContext context) {
    return SailRow(
      spacing: 6,
      children: [
        SailStatusDot(tone: tone),
        SailText.primary12(label),
      ],
    );
  }
}

double _labelWidth(BuildContext context) => SailStyleValues.phoneLayout(context) ? 112 : 150;

/// Detail rows on a grey box, a hairline between two rows.
class _FieldGroup extends StatelessWidget {
  final List<Widget> children;

  const _FieldGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
      decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) Container(height: 1, color: theme.colors.divider),
            child,
          ],
        ],
      ),
    );
  }
}

/// Label and value on one line, with an optional copy action.
class _FieldRow extends StatelessWidget {
  final String label;
  final String value;
  final bool copyable;

  const _FieldRow({required this.label, required this.value, this.copyable = false});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding08),
      child: SailRow(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _labelWidth(context),
            child: SailText.secondary13(label),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: SailStyleValues.thirteen.copyWith(color: theme.colors.text),
            ),
          ),
          if (copyable) CopyButton(text: value),
        ],
      ),
    );
  }
}

class _HashVerificationSection extends StatelessWidget {
  final DownloadInfo downloadInfo;

  const _HashVerificationSection({required this.downloadInfo});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final localHash = downloadInfo.hash;
    final releaseHash = downloadInfo.expectedHash;
    final isMismatch = downloadInfo.hashMatch == false;

    if (localHash == null && releaseHash == null) {
      return Padding(
        padding: const EdgeInsets.only(top: SailStyleValues.padding16),
        child: SailText.secondary12(
          noHashText,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: SailStyleValues.padding16),
        SailText.secondary12('HASH VERIFICATION', bold: true),
        const SizedBox(height: SailStyleValues.padding08),
        _FieldGroup(
          children: [
            if (localHash != null) _HashRow(label: 'Local SHA256', hash: localHash),
            if (releaseHash != null)
              _HashRow(
                label: 'Release Server',
                hash: releaseHash,
                isMismatch: localHash != null && releaseHash != localHash,
              ),
          ],
        ),
        const SizedBox(height: SailStyleValues.padding08),
        if (isMismatch)
          SailTooltip(
            message: hashMismatchText,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colors.formField,
                borderRadius: theme.chrome.radius,
                border: Border.all(color: theme.colors.error),
              ),
              child: Row(
                children: [
                  const SailStatusDot(tone: SailStatusTone.error),
                  const SizedBox(width: SailStyleValues.padding08),
                  Flexible(child: SailText.primary13(hashMismatchTitle)),
                ],
              ),
            ),
          )
        else if (downloadInfo.hashMatch == true)
          SailText.secondary12(hashMatchText, color: theme.colors.success)
        else
          SailText.secondary12(hashNotComparedText),
      ],
    );
  }
}

class _HashRow extends StatelessWidget {
  final String label;
  final String hash;
  final bool isMismatch;

  const _HashRow({
    required this.label,
    required this.hash,
    this.isMismatch = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return SailTooltip(
      message: hash,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding08),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _labelWidth(context),
              child: SailText.secondary13(label, color: isMismatch ? theme.colors.error : null),
            ),
            const SizedBox(width: SailStyleValues.padding16),
            Expanded(
              child: SelectableText(
                '${hash.substring(0, 16)}...${hash.substring(hash.length - 16)}',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  color: isMismatch ? theme.colors.error : theme.colors.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
