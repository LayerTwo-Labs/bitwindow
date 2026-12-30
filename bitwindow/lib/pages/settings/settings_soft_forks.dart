import 'dart:async';

import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/soft_forks/remote_enforcer_dialog.dart';
import 'package:bitwindow/soft_forks/soft_forks.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;

/// The soft forks the node enforces, one card each.
class SettingsSoftForks extends StatelessWidget {
  const SettingsSoftForks({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        GetIt.I.get<BinaryProvider>(),
        GetIt.I.get<NodeModeProvider>(),
        if (GetIt.I.isRegistered<SyncProvider>()) GetIt.I.get<SyncProvider>(),
      ]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (theme.isClassic) ...[
            SailText.primary13('Soft Forks', bold: true),
            const SailSpacing(SailStyleValues.padding04),
          ],
          (theme.isClassic ? SailText.secondary12 : SailText.secondary13)(
            'Each soft fork runs its own enforcer beside Bitcoin Core. '
            'Your node follows only blocks that every enforcer accepts.',
          ),
          const SailSpacing(SailStyleValues.padding12),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 640;
              final width = wide ? (constraints.maxWidth - SailStyleValues.padding12) / 2 : constraints.maxWidth;
              return Wrap(
                spacing: SailStyleValues.padding12,
                runSpacing: SailStyleValues.padding12,
                children: [
                  for (final fork in softForks)
                    SizedBox(
                      width: width,
                      child: SoftForkCard(fork: fork, status: softForkStatus(fork)),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// One soft fork: name, BIPs, the rules it adds, its switch, and the state of its enforcer.
class SoftForkCard extends StatelessWidget {
  final SoftFork fork;
  final SidechainStatus status;

  const SoftForkCard({super.key, required this.fork, required this.status});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final key = ValueKey('soft_fork_${fork.name}');
    if (!theme.isClassic) {
      return _ModernSoftFork(key: key, fork: fork, status: status);
    }
    return Container(
      key: key,
      padding: const EdgeInsets.all(SailStyleValues.padding16),
      decoration: theme.chrome.panel(theme.colors),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SailText.primary14(fork.name, bold: true),
                        if (fork.byDefault) ...[
                          const SailSpacing(SailStyleValues.padding08),
                          const SailBadge('Default'),
                        ],
                      ],
                    ),
                    const SailSpacing(2),
                    SailText.secondary12(fork.bips),
                  ],
                ),
              ),
              if (fork.comingSoon)
                const SailBadge('Coming soon', tone: SailBadgeTone.warning)
              else
                // The node has no other rule set yet, so the default stays on.
                Opacity(
                  opacity: 0.4,
                  child: IgnorePointer(
                    child: SailToggle(value: fork.byDefault, onChanged: (_) {}),
                  ),
                ),
            ],
          ),
          const SailSpacing(SailStyleValues.padding12),
          SailText.secondary12(fork.summary),
          const SailSpacing(SailStyleValues.padding12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final rule in fork.rules) SailBadge(rule)],
          ),
          const SailSpacing(SailStyleValues.padding12),
          Container(height: 1, color: theme.colors.divider),
          const SailSpacing(SailStyleValues.padding12),
          _Line(
            label: 'Status',
            child: SidechainStatusCell(
              status: status,
              onDetail: remoteEnforcerEditable(fork) ? () => unawaited(showRemoteEnforcerDialog(context)) : null,
            ),
          ),
          const SailSpacing(SailStyleValues.padding08),
          _Line(label: 'Enforcer', child: SailText.primary12(fork.binaryName)),
        ],
      ),
    );
  }
}

class _ModernSoftFork extends StatelessWidget {
  final SoftFork fork;
  final SidechainStatus status;

  const _ModernSoftFork({super.key, required this.fork, required this.status});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final detail = status.detail;
    final editable = detail != null && remoteEnforcerEditable(fork);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ModernText(fork.name, bold: true),
                    ModernText(fork.bips, size: 14, maxLines: 3, color: colors.textSecondary),
                  ],
                ),
              ),
              if (!fork.comingSoon)
                Opacity(
                  opacity: 0.4,
                  child: IgnorePointer(
                    child: SailToggle(value: fork.byDefault, onChanged: (_) {}),
                  ),
                ),
            ],
          ),
        ),
        ModernText(fork.summary, size: 14, maxLines: 6),
        const SizedBox(height: 4),
        if (fork.byDefault) const ModernValueRow('Default', 'On'),
        ModernValueRow('Rules', fork.rules.join(', ')),
        ModernValueRow(
          'Status',
          detail == null || editable ? status.label : '${status.label} · $detail',
          color: status.tone == SailStatusTone.error ? colors.error : null,
        ),
        if (editable)
          ModernRow(
            key: const ValueKey('sidechain_status_detail'),
            title: detail,
            titleLines: 4,
            onTap: () => showRemoteEnforcerDialog(context),
          ),
        ModernValueRow('Enforcer', fork.binaryName),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final Widget child;

  const _Line({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 120, child: SailText.secondary12(label)),
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: child),
        ),
      ],
    );
  }
}
