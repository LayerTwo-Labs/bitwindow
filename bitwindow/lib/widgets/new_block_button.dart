import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Mines one block to the wallet on regtest.
class NewBlockButton extends StatelessWidget {
  const NewBlockButton({super.key});

  /// Whether the button shows: regtest with a running enforcer.
  static bool get visible => RegtestMiningProvider.isRegtest && GetIt.I.isRegistered<RegtestMiningProvider>();

  @override
  Widget build(BuildContext context) {
    final miner = GetIt.I.get<RegtestMiningProvider>();
    return ListenableBuilder(
      listenable: miner,
      builder: (context, _) {
        final button = SailButton(
          onPressed: miner.mineOne,
          label: 'New Block',
          loading: miner.mining,
          loadingLabel: 'Mining',
          disabled: !miner.ready,
          variant: ButtonVariant.secondary,
          insideTable: true,
        );
        final error = miner.error;
        return SailTooltip(
          message: error ?? (miner.ready ? 'Mine one block to your wallet' : 'Waiting for the enforcer'),
          child: error == null
              ? button
              : SailRow(
                  spacing: SailStyleValues.padding08,
                  children: [
                    button,
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: SailInlineError(error, maxLines: 1),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
