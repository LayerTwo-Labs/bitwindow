import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/soft_forks/remote_enforcer_dialog.dart';
import 'package:bitwindow/soft_forks/soft_forks.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;

/// The Overview card that lists each soft fork and the state of its enforcer.
class SoftForksWidget extends StatelessWidget {
  const SoftForksWidget({super.key});

  Future<void> _manage(BuildContext context) async {
    SettingsPage.setSection(SettingsPage.sectionIndex('Soft forks'));
    await AutoTabsRouter.of(context).navigate(SettingsRoute());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        GetIt.I.get<BinaryProvider>(),
        GetIt.I.get<NodeModeProvider>(),
        if (GetIt.I.isRegistered<SyncProvider>()) GetIt.I.get<SyncProvider>(),
      ]),
      builder: (context, _) => SailCard(
        title: 'Soft forks',
        widgetHeaderEnd: SailButton(
          label: 'Manage',
          variant: ButtonVariant.outline,
          small: true,
          onPressed: () => _manage(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SoftForkLine(
              name: SailText.secondary12('Soft fork'),
              status: SailText.secondary12('Status'),
              enforcer: SailText.secondary12('Enforcer'),
            ),
            for (final fork in softForks)
              _SoftForkLine(
                key: ValueKey('soft_forks_widget_${fork.name}'),
                name: SailText.primary13(fork.name),
                status: SidechainStatusCell(
                  status: softForkStatus(fork),
                  onDetail: remoteEnforcerEditable(fork) ? () => unawaited(showRemoteEnforcerDialog(context)) : null,
                ),
                enforcer: SailText.primary12(fork.binaryName),
              ),
          ],
        ),
      ),
    );
  }
}

class _SoftForkLine extends StatelessWidget {
  final Widget name;
  final Widget status;
  final Widget enforcer;

  const _SoftForkLine({super.key, required this.name, required this.status, required this.enforcer});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding08),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: SailTheme.of(context).colors.divider)),
      ),
      child: Row(
        children: [
          Expanded(flex: 2, child: name),
          Expanded(
            flex: 3,
            child: Align(alignment: Alignment.centerLeft, child: status),
          ),
          Expanded(flex: 3, child: enforcer),
        ],
      ),
    );
  }
}
