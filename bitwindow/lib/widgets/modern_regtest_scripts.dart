import 'dart:math';

import 'package:bitwindow/pages/regtest_scripts_page.dart';
import 'package:bitwindow/providers/regtest_scripts_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Regtest Scripts page: the scripts of one chain, and the log that all scripts share.
class ModernRegtestScripts extends StatefulWidget {
  const ModernRegtestScripts({super.key});

  @override
  State<ModernRegtestScripts> createState() => _ModernRegtestScriptsState();
}

class _ModernRegtestScriptsState extends State<ModernRegtestScripts> {
  RegtestTab _tab = RegtestTab.basic;

  @override
  Widget build(BuildContext context) {
    final scripts = GetIt.I.get<RegtestScriptsProvider>();
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = !SailStyleValues.phoneLayout(context) && constraints.maxWidth >= ModernColumns.twoColumnWidth;
        return ListenableBuilder(
          listenable: scripts,
          builder: (context, _) {
            final log = _Log(lines: scripts.log);
            return ModernToolPage(
              title: 'Regtest Scripts',
              tabs: ModernPillTabs(
                labels: [for (final tab in RegtestTab.values) tab.title],
                selected: _tab.index,
                onCard: false,
                onChanged: (i) => setState(() => _tab = RegtestTab.values[i]),
              ),
              side: wide ? ModernPanel(title: 'Log', close: null, children: [log]) : null,
              children: (context) => [
                ModernCard(
                  title: '${_tab.title} Scripts',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ModernText(
                        scriptsHint,
                        size: 14,
                        maxLines: 3,
                        color: SailTheme.of(context).colors.textSecondary,
                      ),
                      const SizedBox(height: 8),
                      for (final script in RegtestScript.inTab(_tab)) _ScriptRow(scripts: scripts, script: script),
                    ],
                  ),
                ),
                if (!wide) ModernCard(title: 'Log', child: log),
              ],
            );
          },
        );
      },
    );
  }
}

SailSVGAsset _icon(RegtestScript script) => switch (script) {
  RegtestScript.resetEnvironment => SailSVGAsset.refreshCw,
  RegtestScript.mine5000 => SailSVGAsset.layers,
  RegtestScript.continuousBlocks => SailSVGAsset.pickaxe,
  RegtestScript.deniability => SailSVGAsset.eyeOff,
  RegtestScript.multisigLounge => SailSVGAsset.key,
  RegtestScript.bitDrive => SailSVGAsset.fileText,
  RegtestScript.zSideRoundTrip => SailSVGAsset.shield,
  RegtestScript.truthcoinActivity => SailSVGAsset.activity,
  RegtestScript.btcGuestMine => SailSVGAsset.pickaxe,
  RegtestScript.btcGuestReorg => SailSVGAsset.split,
  RegtestScript.coinShiftSwapRoundTrip => SailSVGAsset.arrowRightLeft,
  RegtestScript.registerTwoBitNames => SailSVGAsset.atSign,
  RegtestScript.findBlockThunder ||
  RegtestScript.findBlockZSide ||
  RegtestScript.findBlockBitNames2 ||
  RegtestScript.findBlockTruthcoin ||
  RegtestScript.findBlockCoinShift => SailSVGAsset.pickaxe,
  RegtestScript.roundTripThunder ||
  RegtestScript.roundTripZSide ||
  RegtestScript.roundTripBitNames2 ||
  RegtestScript.roundTripTruthcoin ||
  RegtestScript.roundTripCoinShift => SailSVGAsset.refreshCw,
  RegtestScript.activateThunder ||
  RegtestScript.activateZSide ||
  RegtestScript.activateBitNames2 ||
  RegtestScript.activateTruthcoin ||
  RegtestScript.activateCoinShift => SailSVGAsset.play,
};

/// One script. A tap runs it, or cancels it while it runs.
class _ScriptRow extends StatelessWidget {
  final RegtestScriptsProvider scripts;
  final RegtestScript script;

  const _ScriptRow({required this.scripts, required this.script});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final running = scripts.running == script;
    final (label, color) = switch (scripts.status[script]!) {
      ScriptStatus.idle => ('Run', null),
      ScriptStatus.done => ('Done', null),
      ScriptStatus.failed => ('Failed', colors.error),
      ScriptStatus.running when scripts.cancelling => ('Cancelling', null),
      ScriptStatus.running when hasProgress(script) => ('Running · ${(scripts.progress * 100).floor()}%', null),
      ScriptStatus.running => ('Running', null),
    };
    return Semantics(
      button: true,
      label: running ? 'Cancel' : 'Run',
      child: ModernRow(
        key: ValueKey('script_${script.name}'),
        icon: _icon(script),
        accent: running,
        title: script.title,
        subtitle: _description(script),
        subtitleLines: 5,
        trailing: Row(
          spacing: 14,
          children: [
            ModernText(label, color: color),
            SailSVG.fromAsset(
              running ? SailSVGAsset.x : SailSVGAsset.chevronRight,
              width: 14,
              height: 14,
              color: colors.textSecondary,
            ),
          ],
        ),
        onTap: running
            ? (scripts.cancelling ? null : () async => scripts.cancel())
            : (scripts.busy ? null : () => runRegtestScript(context, script)),
      ),
    );
  }
}

/// The steps of the scripts, with the newest at the bottom.
class _Log extends StatelessWidget {
  final List<RegtestLogLine> lines;

  const _Log({required this.lines});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    if (lines.isEmpty) {
      return const ModernEmpty('Run a script to see its steps here.');
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: max(240, MediaQuery.sizeOf(context).height - 200)),
      child: ListView.builder(
        key: const ValueKey('regtest_log'),
        reverse: true,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: lines.length,
        itemBuilder: (context, i) {
          final line = lines[lines.length - 1 - i];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                ModernText(logTime(line.time), size: 14, color: colors.textSecondary),
                Expanded(
                  child: ModernText(
                    line.text,
                    size: 14,
                    maxLines: 50,
                    align: TextAlign.end,
                    color: line.error ? colors.error : null,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _description(RegtestScript script) => script == RegtestScript.continuousBlocks
    ? 'Open Mining, set to find a block every 20 seconds. Turn on the switch to start.'
    : script.description;
