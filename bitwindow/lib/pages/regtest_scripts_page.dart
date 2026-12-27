import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/providers/regtest_scripts_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/modern_regtest_scripts.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class RegtestScriptsPage extends StatelessWidget {
  const RegtestScriptsPage({super.key});

  @override
  Widget build(BuildContext context) => QtPage(
    child: context.sailTheme.isClassic ? const RegtestScriptsView() : const ModernRegtestScripts(),
  );
}

const scriptsHint = 'Each script mines its own blocks. Mining pauses for anything else while one runs.';

/// The regtest scripts in a tab per chain, each with a Run button, above their shared log.
class RegtestScriptsView extends StatelessWidget {
  const RegtestScriptsView({super.key});

  @override
  Widget build(BuildContext context) {
    return InlineTabBar(
      tabs: [
        for (final tab in RegtestTab.values)
          SingleTabItem(
            label: tab.title,
            child: _ScriptTab(tab: tab),
          ),
      ],
    );
  }
}

class _ScriptTab extends StatelessWidget {
  final RegtestTab tab;

  const _ScriptTab({required this.tab});

  @override
  Widget build(BuildContext context) {
    final scripts = GetIt.I.get<RegtestScriptsProvider>();
    return ListenableBuilder(
      listenable: scripts,
      builder: (context, _) {
        final card = SailCard(
          title: '${tab.title} Scripts',
          subtitle: scriptsHint,
          child: SailColumn(
            spacing: SailStyleValues.padding08,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final script in RegtestScript.inTab(tab)) _ScriptRow(scripts: scripts, script: script),
            ],
          ),
        );
        return SailColumn(
          spacing: SailStyleValues.padding12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            card,
            Expanded(child: _Log(lines: scripts.log)),
          ],
        );
      },
    );
  }
}

class _ScriptRow extends StatelessWidget {
  final RegtestScriptsProvider scripts;
  final RegtestScript script;

  const _ScriptRow({required this.scripts, required this.script});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final running = scripts.running == script;
    final status = scripts.status[script]!;
    return SailRow(
      spacing: SailStyleValues.padding12,
      children: [
        // Fixed width so the titles line up whichever button shows.
        SizedBox(
          width: 96,
          child: running
              ? SailButton(
                  label: 'Cancel',
                  variant: ButtonVariant.secondary,
                  disabled: scripts.cancelling,
                  skipLoading: true,
                  onPressed: () async => scripts.cancel(),
                )
              : SailButton(
                  label: 'Run',
                  disabled: scripts.busy,
                  skipLoading: true,
                  onPressed: () => runRegtestScript(context, script),
                ),
        ),
        Expanded(
          child: SailColumn(
            spacing: SailStyleValues.padding04,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary13(script.title, bold: true),
              SailText.secondary12(script.description),
              if (running && hasProgress(script))
                LinearProgressIndicator(
                  value: scripts.progress,
                  minHeight: 4,
                  color: theme.colors.primary,
                  backgroundColor: theme.colors.border,
                ),
            ],
          ),
        ),
        SizedBox(
          width: 64,
          child: switch (status) {
            ScriptStatus.done => SailText.secondary12('Done', color: theme.colors.success),
            ScriptStatus.failed => SailText.secondary12('Failed', color: theme.colors.error),
            ScriptStatus.running => SailText.secondary12(scripts.cancelling ? 'Cancelling' : 'Running'),
            ScriptStatus.idle => const SizedBox.shrink(),
          },
        ),
      ],
    );
  }
}

/// Starts [script]. A reset asks first.
Future<void> runRegtestScript(BuildContext context, RegtestScript script) async {
  if (script == RegtestScript.resetEnvironment && !await _confirmReset(context)) {
    return;
  }
  if (script == RegtestScript.continuousBlocks) {
    openMining();
  }
  unawaited(GetIt.I.get<RegtestScriptsProvider>().run(script));
}

/// True for a script that knows its share of blocks mined.
bool hasProgress(RegtestScript script) => script == RegtestScript.mine5000 || script == RegtestScript.resetEnvironment;

Future<bool> _confirmReset(BuildContext context) async {
  const title = 'Reset the Regtest Environment?';
  const text =
      'This stops Bitcoin Core, the enforcer and every sidechain, deletes the regtest chain and starts again '
      'at block 0. Wallet files move to wallet_backups.';
  const action = 'Reset';
  if (!context.sailTheme.isClassic) {
    return confirmInPanel(context, title: title, text: text, action: action, destructive: true);
  }
  final confirmed = await showThemedDialog<bool>(
    context: context,
    builder: (dialogContext) => SailAlertCard(
      title: title,
      subtitle: text,
      confirmText: action,
      confirmButtonVariant: ButtonVariant.destructive,
      onConfirm: () async => Navigator.of(dialogContext).pop(true),
      onCancel: () async => Navigator.of(dialogContext).pop(false),
    ),
  );
  return confirmed == true;
}

/// The clock time of a log line.
String logTime(DateTime t) => [t.hour, t.minute, t.second].map((n) => n.toString().padLeft(2, '0')).join(':');

class _Log extends StatelessWidget {
  final List<RegtestLogLine> lines;

  const _Log({required this.lines});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailCard(
      title: 'Log',
      child: lines.isEmpty
          ? SailText.secondary12('Run a script to see its steps here.')
          : ListView.builder(
              reverse: true,
              itemCount: lines.length,
              itemBuilder: (context, i) {
                final line = lines[lines.length - 1 - i];
                return SailText.primary12(
                  '${logTime(line.time)}  ${line.text}',
                  monospace: true,
                  color: line.error ? theme.colors.error : null,
                );
              },
            ),
    );
  }
}

/// Opens Network > Mining.
void openMining() {
  GetIt.I.get<AppRouter>().navigate(const MiningRoute());
  MiningPage.openSubtab(MiningPage.miningSubtabLabel);
}
