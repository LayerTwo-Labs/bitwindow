import 'dart:async';

import 'package:bitwindow/pages/mining/mining_parts.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Regtest mining: the user is the only miner.
class RegtestMiningTab extends StatefulWidget {
  const RegtestMiningTab({super.key});

  @override
  State<RegtestMiningTab> createState() => _RegtestMiningTabState();
}

class _RegtestMiningTabState extends State<RegtestMiningTab> {
  RegtestMiningProvider get _miner => GetIt.I.get<RegtestMiningProvider>();
  late final TextEditingController _interval = TextEditingController(text: '${_miner.intervalSeconds}');
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _interval.dispose();
    super.dispose();
  }

  // Waits for typing to pause, so a half-typed '120' never runs a 1 s timer.
  void _onIntervalChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () => _applyInterval(text));
  }

  void _applyInterval(String text) {
    _debounce?.cancel();
    final seconds = int.tryParse(text);
    if (seconds != null) {
      _miner.setInterval(seconds);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _miner,
      builder: (context, _) {
        final miner = _miner;
        return SailColumn(
          spacing: SailStyleValues.padding12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailStrip(
              lead: const MiningStripLead(
                title: 'Regtest',
                subtitle: 'You are in regtest mode, so you are the only miner.',
              ),
              stats: [MiningStat(label: 'Blocks found', value: '${miner.blocksFound}')],
              actions: [
                SailButton(
                  label: 'Find next block',
                  loading: miner.mining,
                  loadingLabel: 'Mining',
                  disabled: !miner.ready,
                  onPressed: miner.mineOne,
                ),
              ],
            ),
            SailRow(
              spacing: SailStyleValues.padding08,
              children: [
                SailCheckbox(
                  value: miner.autoMine,
                  onChanged: (on) {
                    _applyInterval(_interval.text);
                    miner.setAutoMine(on);
                  },
                  label: 'Automatically find a new block every',
                ),
                SizedBox(
                  width: 64,
                  child: SailTextField(
                    controller: _interval,
                    hintText: '60',
                    dense: true,
                    textFieldType: TextFieldType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: _onIntervalChanged,
                    onSubmitted: (text) {
                      _applyInterval(text);
                      _interval.text = '${miner.intervalSeconds}';
                    },
                  ),
                ),
                SailText.primary13('seconds'),
              ],
            ),
            if (!miner.ready) SailText.secondary12('Waiting for the enforcer'),
            if (miner.error case final error?) SailInlineError(error),
          ],
        );
      },
    );
  }
}
