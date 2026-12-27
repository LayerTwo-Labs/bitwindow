import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_sidechains.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/sidechains/bmm_tab.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/modern/modern_bmm.dart';

/// Opens the bids for the blocks of the chain in [slot], or of the first chain that runs.
Future<void> showBmm(BuildContext context, {int? slot}) => ModernColumns.show(
  context,
  id: 'bmm',
  phonePage: true,
  (context, close) => BmmPanel(slot: slot, close: close),
);

SidechainSession? _sessionOf(int slot) {
  final hosted = GetIt.I.get<HostedChains>();
  final module = hosted.modules.firstWhereOrNull((m) => m.chain.slot == slot);
  return module == null ? null : hosted.session(module);
}

/// Bids on L1 to mine the next block of a sidechain.
class BmmPanel extends StatefulWidget {
  final int? slot;
  final Future<void> Function() close;

  const BmmPanel({super.key, this.slot, required this.close});

  @override
  State<BmmPanel> createState() => _BmmPanelState();
}

class _BmmPanelState extends State<BmmPanel> {
  late int? _slot = widget.slot;

  int? _firstSlot() =>
      (moveChains().firstWhereOrNull((c) => _sessionOf(c.slot) != null) ?? moveChains().firstOrNull)?.slot;

  Widget _chainRow(int slot) => ChainSelectRow(
    slot: slot,
    detail: 'Bid on ${activeTicker.name} to mine a ${chainName(slot)} block',
    onChanged: (slot) => setState(() => _slot = slot),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([GetIt.I.get<HostedChains>(), GetIt.I.get<SidechainProvider>()]),
      builder: (context, _) {
        final slot = _slot ??= _firstSlot();
        if (slot == null) {
          return ModernPanel(
            title: 'BMM',
            close: widget.close,
            children: const [ModernEmpty('No sidechains are active yet')],
          );
        }
        final session = _sessionOf(slot);
        if (session == null) {
          return _stopped(slot);
        }
        return ViewModelBuilder<BMMViewModel>.reactive(
          key: ObjectKey(session),
          viewModelBuilder: () => BMMViewModel(provider: session.bmm),
          builder: (context, model, _) => ListenableBuilder(
            listenable: GetIt.I.get<FormatterProvider>(),
            builder: (context, _) => ModernPanelStack(
              home: (context) => ModernBmmPanel(
                model: model,
                chain: _chainRow(slot),
                note: session.module.bmmNote(context),
                close: widget.close,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _stopped(int slot) => ViewModelBuilder<SidechainsViewModel>.reactive(
    key: ValueKey('bmm_stopped_$slot'),
    viewModelBuilder: () => SidechainsViewModel(),
    builder: (context, model, _) {
      final step = model.nodeStep(context, slot);
      return ModernPanel(
        title: 'BMM',
        close: widget.close,
        footer: step == null ? null : ModernButton(step.label, onPressed: step.run),
        children: [
          _chainRow(slot),
          ModernEmpty('${chainName(slot)} must run before you can bid.'),
          if (model.statusFor(slot) case final status? when status.tone == SailStatusTone.error)
            ModernCardError(status.detail ?? status.label),
        ],
      );
    },
  );
}
