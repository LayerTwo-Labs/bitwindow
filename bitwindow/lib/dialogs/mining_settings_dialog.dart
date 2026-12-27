import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The fields of the mining settings, from the settings of the server.
class MiningSettingsForm {
  final StratumProvider _stratum = GetIt.I.get<StratumProvider>();

  final TextEditingController port = TextEditingController();
  final TextEditingController threads = TextEditingController();
  final TextEditingController minDifficulty = TextEditingController();
  late bool cpuMining;
  late bool keepMining;

  MiningSettingsForm() {
    final settings = _stratum.status.settings;
    port.text = '${settings.port}';
    threads.text = '${settings.cpuThreads}';
    minDifficulty.text = settings.minDifficulty > 0 ? '${settings.minDifficulty.round()}' : '';
    cpuMining = settings.cpuMining;
    keepMining = settings.keepMiningOnClose;
  }

  void dispose() {
    port.dispose();
    threads.dispose();
    minDifficulty.dispose();
  }

  /// Saves the fields. Returns why it could not, or null.
  Future<String?> save() async {
    final portNumber = int.tryParse(port.text.trim());
    if (portNumber == null || portNumber < 1 || portNumber > 65535) {
      return 'The port must be a number from 1 to 65535';
    }
    final threadCount = int.tryParse(threads.text.trim());
    if (threadCount == null || threadCount < 1) {
      return 'The thread count must be 1 or more';
    }
    final difficultyText = minDifficulty.text.trim();
    final difficulty = difficultyText.isEmpty ? 0 : int.tryParse(difficultyText);
    if (difficulty == null || difficulty < 0) {
      return 'The minimum difficulty must be a number of 0 or more';
    }
    try {
      await _stratum.setMiningSettings(
        port: portNumber,
        cpuMining: cpuMining,
        cpuThreads: threadCount,
        keepMiningOnClose: keepMining,
        minDifficulty: difficulty.toDouble(),
      );
      return null;
    } catch (e) {
      return extractConnectException(e);
    }
  }
}

class MiningSettingsDialog extends StatefulWidget {
  const MiningSettingsDialog({super.key});

  @override
  State<MiningSettingsDialog> createState() => _MiningSettingsDialogState();
}

class _MiningSettingsDialogState extends State<MiningSettingsDialog> {
  final MiningSettingsForm _form = MiningSettingsForm();
  String? _error;

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final error = await _form.save();
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    return SailDialog(
      title: 'Mining Settings',
      error: _error,
      maxWidth: 520,
      withCloseButton: true,
      action: SailDialogAction(label: 'Save', onPressed: _save),
      child: SailColumn(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailTextField(
            controller: _form.port,
            label: 'Port',
            hintText: '3333',
            textFieldType: TextFieldType.number,
          ),
          SailTextField(
            controller: _form.minDifficulty,
            label: 'Minimum Difficulty',
            hintText: '8192',
            textFieldType: TextFieldType.number,
          ),
          _row(
            'Mine with This Computer',
            SailSwitch(value: _form.cpuMining, onChanged: (next) => setState(() => _form.cpuMining = next)),
          ),
          SailTextField(
            controller: _form.threads,
            label: 'CPU Threads',
            hintText: '4',
            textFieldType: TextFieldType.number,
          ),
          _row(
            'Keep Mining When BitWindow Closes',
            SailSwitch(value: _form.keepMining, onChanged: (next) => setState(() => _form.keepMining = next)),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, Widget control) {
    return SailRow(
      spacing: SailStyleValues.padding12,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: SailText.primary13(label)),
        control,
      ],
    );
  }
}
