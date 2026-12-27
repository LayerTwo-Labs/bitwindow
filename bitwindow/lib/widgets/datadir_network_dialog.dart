import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// A network's display name, or its id while the catalog names none.
String networkLabel(String name, String id) => name.isNotEmpty ? name : id;

/// True when the app can run the network the blocks belong to: this build lists
/// it, and it reads this same directory. A directory that holds two networks
/// offers no switch, because either network reads one half of it only.
bool canSwitchToDetected(BitcoinConfProvider conf, GetDatadirNetworkResponse answer) {
  if (conf.hasPrivateBitcoinConf || answer.mixed || !answer.switchReadsBlocks) {
    return false;
  }
  return conf.networkOptions.any((option) => option.id == answer.detectedId);
}

/// Asks whether the app moves to the network of the blocks, in a panel or in a Classic dialog.
Future<bool> askDatadirNetworkSwitch(BuildContext context, GetDatadirNetworkResponse answer) async =>
    await (context.sailTheme.isClassic
        ? showThemedDialog<bool>(
            context: context,
            builder: (context) => DatadirNetworkDialog(answer: answer),
          )
        : askInPanel<bool>(context, (context, done) => DatadirNetworkDialog(answer: answer, done: done))) ??
    false;

/// States which network the blocks belong to and which one the app runs. Answers
/// true when the user picks the switch to the network of the blocks.
class DatadirNetworkDialog extends StatelessWidget {
  const DatadirNetworkDialog({super.key, required this.answer, this.done});

  final GetDatadirNetworkResponse answer;

  /// Closes the Modern panel. Null for the Classic dialog.
  final ModernAnswer<bool>? done;

  String get _detected => networkLabel(answer.detectedName, answer.detectedId);
  String get _selected => networkLabel(answer.selectedName, answer.selectedId);
  String get _first => networkLabel(answer.firstName, answer.firstId);

  @override
  Widget build(BuildContext context) {
    final conf = GetIt.I.get<BitcoinConfProvider>();
    final canSwitch = canSwitchToDetected(conf, answer);
    if (done case final done?) {
      return _panel(context, conf, done, canSwitch: canSwitch);
    }

    return SailDialog(
      title: _title,
      subtitle: _subtitle,
      withCloseButton: true,
      child: SailColumn(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.primary13(_cost),
          if (canSwitch)
            _repair(
              button: SailButton(
                label: _switch,
                variant: ButtonVariant.secondary,
                onPressed: () async => Navigator.of(context).pop(true),
              ),
              detail: _switchDetail,
            ),
          for (final note in _notes(conf)) SailText.secondary13(note),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, BitcoinConfProvider conf, ModernAnswer<bool> done, {required bool canSwitch}) {
    final grey = SailTheme.of(context).colors.textSecondary;
    return ModernPanel(
      key: const ValueKey('datadir_network_panel'),
      title: _title,
      close: done,
      footer: canSwitch ? ModernButton(_switch, onPressed: () => done(true)) : null,
      children: [
        ModernText(_subtitle, maxLines: 3),
        const SizedBox(height: 12),
        for (final text in [_cost, if (canSwitch) _switchDetail, ..._notes(conf)])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ModernText(text, size: 14, maxLines: 8, color: grey),
          ),
      ],
    );
  }

  static const _switchDetail = 'The app runs the network these blocks belong to.';

  String get _title => answer.mixed ? 'The Block Files Hold Two Networks' : 'The Blocks on Disk Are from $_detected';
  String get _subtitle => 'But you are on $_selected.';
  String get _switch => 'Switch to $_detected';

  /// What a start costs while the blocks stay as they are.
  String get _cost => answer.mixed
      ? '$_first records and $_detected records sit in one directory. No node reads every block until they '
            'all carry one magic.'
      : 'A start on $_selected rolls this chain back to the block the two networks share. Your balance '
            'then reads empty until the chain syncs again.';

  /// Why a repair is absent. One note per repair, and none while it is on offer.
  List<String> _notes(BitcoinConfProvider conf) {
    if (conf.hasPrivateBitcoinConf) {
      return ['Your own bitcoin.conf names the network. Change it there. Then restart BitWindow.'];
    }
    final canSwitch = canSwitchToDetected(conf, answer);
    return [
      if (!canSwitch && !answer.mixed && !answer.switchReadsBlocks)
        '$_detected reads another data directory. Point it at this one. Then switch.',
      if (!canSwitch && !answer.mixed && answer.switchReadsBlocks)
        'This build lists no network named ${answer.detectedId}.',
    ];
  }

  Widget _repair({required Widget button, required String detail}) => SailColumn(
    spacing: SailStyleValues.padding08,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [button, SailText.secondary13(detail)],
  );
}
