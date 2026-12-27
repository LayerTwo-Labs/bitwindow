import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/daemon_panel.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart' show BitcoinConfEditorRoute;
import 'package:sail_ui/sail_ui.dart';

/// Stands in for the Drivechain page until the enforcer is ready: the state of the L1 programs, and their start.
class ModernL1Gate extends StatelessWidget {
  final SidechainsViewModel model;

  const ModernL1Gate({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final gate = model.l1Gate;
    final colors = SailTheme.of(context).colors;
    final local = NodeModeProvider.runsLocalBackends;
    Future<void> Function() program(NodeProgram program) =>
        () => ModernColumns.step(
          context,
          (context, close) => DaemonPanel(program: program, close: close),
        );
    return SingleChildScrollView(
      child: ModernCard(
        title: l1GateTitle(gate),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernText(l1GateText(gate), maxLines: 8, color: colors.textSecondary),
            const SizedBox(height: 8),
            if (gate == L1Gate.unavailable) ...[
              ModernText(
                lightSidechainNetworksLine(model.remoteEnforcerNetworks),
                maxLines: 4,
                color: colors.textSecondary,
              ),
              const SizedBox(height: 8),
              ModernText('Your Bitcoin wallet still uses Electrum.', maxLines: 4, color: colors.textSecondary),
            ] else ...[
              if (local)
                DaemonStatus(
                  daemon: model.mainchainConnection,
                  sync: model.mainchainSyncInfo,
                  title: NodeProgram.core.label,
                  onTap: program(NodeProgram.core),
                ),
              DaemonStatus(
                daemon: model.enforcerConnection,
                sync: model.enforcerSyncInfo,
                wait: model.enforcerInfoMessage,
                remote: !local,
                title: NodeProgram.enforcer.label,
                onTap: program(NodeProgram.enforcer),
              ),
            ],
            if (gate == L1Gate.stopped && local) ...[
              ModernConnectionActions(onRetry: model.restartL1),
              const SizedBox(height: 8),
              const ModernNote('The first start must download and check the chain.'),
              ModernTaskButton(
                'Start Bitcoin Core + Enforcer',
                onPressed: () => tryOrToast(context, 'Could not start Bitcoin Core + Enforcer', model.startL1),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The two ways out of a failed mainchain connection.
class ModernConnectionActions extends StatelessWidget {
  final Future<void> Function() onRetry;

  const ModernConnectionActions({super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModernTaskRow(
        key: const ValueKey('retry_connection'),
        icon: SailSVGAsset.iconRestart,
        title: 'Retry Connection',
        onTap: () => tryOrToast(context, 'Could not retry the connection', onRetry),
      ),
      ModernRow(
        key: const ValueKey('reconfigure_mainchain'),
        icon: SailSVGAsset.iconPen,
        title: 'Reconfigure Mainchain Connection',
        titleLines: 2,
        onTap: () async => GetIt.I.get<AppRouter>().push(BitcoinConfEditorRoute()),
      ),
    ],
  );
}
