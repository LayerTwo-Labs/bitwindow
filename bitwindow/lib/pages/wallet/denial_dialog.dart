import 'dart:math';

import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide DetailRow;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

String _hopWord(int count) => count == 1 ? 'hop' : 'hops';

/// The inputs of a denial of one UTXO, or of all of [utxos], and its start.
class DenialModel extends BaseViewModel {
  final BitwindowRPC api = GetIt.I.get<BitwindowRPC>();
  final TransactionProvider transactionProvider = GetIt.I.get<TransactionProvider>();

  final String? output;
  final int? valueSats;
  final List<UnspentOutput>? utxos;

  final hopsController = TextEditingController(text: DenialDialog.defaultHops);
  final minutesController = TextEditingController(text: DenialDialog.defaultMinutes);
  final hoursController = TextEditingController(text: DenialDialog.defaultHours);
  final daysController = TextEditingController(text: DenialDialog.defaultDays);
  final List<AmountController> targetSizeControllers = [];

  bool isProcessing = false;
  int processedCount = 0;
  String? errorMessage;

  DenialModel({this.output, this.valueSats, this.utxos}) {
    for (final controller in _texts) {
      controller.addListener(notifyListeners);
    }
  }

  List<TextEditingController> get _texts => [hopsController, minutesController, hoursController, daysController];

  bool get isBatch => utxos != null && utxos!.isNotEmpty;

  int get hops => int.tryParse(hopsController.text) ?? 3;

  /// The server uses at most one target size per hop.
  int get maxTargetSizes => max(hops, 0);

  bool get canAddTargetSize => targetSizeControllers.length < maxTargetSizes;

  /// The UTXOs of a batch that pay for the hops.
  List<UnspentOutput> get payingUtxos =>
      utxos?.where((u) => u.valueSats.toInt() >= DenialDialog.minValueSats(hops)).toList() ?? [];

  int get utxoCount => isBatch ? payingUtxos.length : 1;

  int get totalFeeSats => maxTargetSizes * DenialDialog.feePerHopSats * utxoCount;

  /// Which UTXOs a batch starts on.
  String get batchText => utxoCount == utxos!.length
      ? 'Starting deniability on $utxoCount UTXOs'
      : 'Starting deniability on $utxoCount of ${utxos!.length} UTXOs. The others are too small for $hops ${_hopWord(hops)}.';

  String get actionLabel => isProcessing
      ? (isBatch ? 'Processing ($processedCount/$utxoCount)...' : 'Starting...')
      : (isBatch ? 'Deny All' : 'Start');

  /// Why the denial cannot start, or null.
  String? get inputError {
    if (hops < 1) {
      return 'Enter 1 hop or more.';
    }
    if (getTotalSeconds() < 1) {
      return 'Enter a delay of 1 minute or more.';
    }
    final paying = payingUtxos;
    if (isBatch && paying.isEmpty) {
      return 'No UTXO can pay for $hops ${_hopWord(hops)}.';
    }
    final value = isBatch ? paying.map((u) => u.valueSats.toInt()).reduce(min) : valueSats;
    if (value != null && value < DenialDialog.minValueSats(hops)) {
      final most = DenialDialog.maxHops(value);
      return most == 0
          ? 'This UTXO is too small to pay for a hop.'
          : 'This UTXO can pay for $most ${_hopWord(most)} at most.';
    }
    final sizes = targetSizes;
    if (sizes.any((s) => s < DenialDialog.dustSats)) {
      final least = GetIt.I<FormatterProvider>().formatSats(DenialDialog.dustSats);
      return 'Enter a target size of $least or more.';
    }
    if (value != null && value < DenialDialog.minValueSats(hops, sizes)) {
      return 'Target sizes sum exceeds available balance after fees';
    }
    return null;
  }

  /// The target sizes the current hop count can use. The rest stay for a higher hop count.
  List<AmountController> get activeTargetSizeControllers => targetSizeControllers.take(maxTargetSizes).toList();

  bool get isNormal => _uses(
    DenialDialog.defaultHops,
    DenialDialog.defaultMinutes,
    DenialDialog.defaultHours,
    DenialDialog.defaultDays,
  );

  bool get isParanoid => _uses(
    DenialDialog.paranoidHops,
    DenialDialog.paranoidMinutes,
    DenialDialog.paranoidHours,
    DenialDialog.paranoidDays,
  );

  bool _uses(String hops, String minutes, String hours, String days) =>
      hopsController.text == hops &&
      minutesController.text == minutes &&
      hoursController.text == hours &&
      daysController.text == days;

  Future<void> setNormalDefaults() async {
    hopsController.text = DenialDialog.defaultHops;
    minutesController.text = DenialDialog.defaultMinutes;
    hoursController.text = DenialDialog.defaultHours;
    daysController.text = DenialDialog.defaultDays;
  }

  Future<void> setParanoidDefaults() async {
    hopsController.text = DenialDialog.paranoidHops;
    minutesController.text = DenialDialog.paranoidMinutes;
    hoursController.text = DenialDialog.paranoidHours;
    daysController.text = DenialDialog.paranoidDays;
  }

  int getTotalSeconds() {
    final minutes = int.tryParse(minutesController.text) ?? 0;
    final hours = int.tryParse(hoursController.text) ?? 0;
    final days = int.tryParse(daysController.text) ?? 0;

    return minutes * 60 + hours * 3600 + days * 86400;
  }

  /// The target sizes that the user entered, in satoshis.
  List<int> get targetSizes => activeTargetSizeControllers
      .map((c) => parseAmountToSatoshis(c.text.text.trim(), c.unit))
      .where((s) => s > 0)
      .toList();

  /// Get target UTXO sizes distributed randomly across hops.
  /// Returns a sparse array where the value at each index is the target amount
  /// (0 means random split for that hop).
  /// This ensures target amounts are created at random points during the denial process.
  List<int>? getTargetUtxoSizes() {
    final userSizes = targetSizes;
    if (userSizes.isEmpty) {
      return null;
    }

    // Create a sparse array of size 'hops', initialized to 0 (meaning random split)
    final distributed = List<int>.filled(hops, 0);

    // Randomly assign each target size to a unique hop
    final availableHops = List<int>.generate(hops, (i) => i);
    availableHops.shuffle(Random());

    for (var i = 0; i < userSizes.length && i < availableHops.length; i++) {
      distributed[availableHops[i]] = userSizes[i];
    }

    return distributed;
  }

  void addTargetSize() {
    if (canAddTargetSize) {
      targetSizeControllers.add(AmountController()..addListener(notifyListeners));
      notifyListeners();
    }
  }

  void removeTargetSize(AmountController size) {
    targetSizeControllers.remove(size);
    size.dispose();
    notifyListeners();
  }

  /// Returns true when each denial started. A failure sets [errorMessage].
  Future<bool> start() async {
    errorMessage = inputError;
    if (errorMessage != null) {
      notifyListeners();
      return false;
    }
    final outputs = isBatch ? [for (final utxo in payingUtxos) utxo.output] : [output!];
    final numHops = hops;
    final delaySeconds = getTotalSeconds();
    final targetUtxoSizes = getTargetUtxoSizes();

    isProcessing = true;
    processedCount = 0;
    notifyListeners();
    for (final output in outputs) {
      try {
        await api.bitwindowd.createDenial(
          txid: output.split(':').first,
          vout: int.parse(output.split(':').last),
          numHops: numHops,
          delaySeconds: delaySeconds,
          targetUtxoSizes: targetUtxoSizes,
        );
        processedCount++;
        notifyListeners();
      } catch (e) {
        errorMessage = isBatch ? 'Failed on UTXO $output: $e' : 'Failed: $e';
        break;
      }
    }

    await transactionProvider.fetch();
    isProcessing = false;
    notifyListeners();
    return errorMessage == null;
  }

  @override
  void dispose() {
    for (final controller in _texts) {
      controller.dispose();
    }
    for (final size in targetSizeControllers) {
      size.dispose();
    }
    super.dispose();
  }
}

class DenialDialog extends StatefulWidget {
  /// For single UTXO mode, pass the output string (txid:vout)
  final String? output;

  /// For single UTXO mode, the value in satoshis
  final int? valueSats;

  /// For batch mode, pass a list of UTXOs
  final List<UnspentOutput>? utxos;

  /// Fee per hop in satoshis (matches server/engines/deniability_engine.go)
  static const int feePerHopSats = 10000;

  static const int dustSats = 546;

  /// The smallest UTXO that pays for [hops] and [targetSizes]. Matches DenialMinValue in server/engines/deniability_engine.go.
  static int minValueSats(int hops, [List<int> targetSizes = const []]) =>
      hops * (feePerHopSats + dustSats) +
      dustSats +
      targetSizes.fold<int>(0, (sum, s) => sum + max<int>(s, dustSats) - dustSats);

  /// The most hops that a UTXO of [valueSats] pays for.
  static int maxHops(int valueSats) => max((valueSats - dustSats) ~/ (feePerHopSats + dustSats), 0);

  // Default values for normal mode
  static const String defaultHops = '3';
  static const String defaultMinutes = '15';
  static const String defaultHours = '0';
  static const String defaultDays = '0';

  // Default values for paranoid mode
  static const String paranoidHops = '6';
  static const String paranoidMinutes = '0';
  static const String paranoidHours = '0';
  static const String paranoidDays = '2';

  const DenialDialog({
    super.key,
    this.output,
    this.valueSats,
    this.utxos,
  }) : assert(output != null || utxos != null, 'Either output or utxos must be provided');

  @override
  State<DenialDialog> createState() => _DenialDialogState();
}

class _DenialDialogState extends State<DenialDialog> {
  late final DenialModel _model = DenialModel(
    output: widget.output,
    valueSats: widget.valueSats,
    utxos: widget.utxos,
  );

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (await _model.start() && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _model, builder: (context, _) => _dialog(context));

  Widget _dialog(BuildContext context) {
    final sizes = _model.activeTargetSizeControllers;
    final formatter = GetIt.I<FormatterProvider>();
    final isProcessing = _model.isProcessing;
    final buttonLabel = _model.actionLabel;

    final dialog = SailDialog(
      title: _model.isBatch ? 'Deny All UTXOs' : 'Start Automatic Denial',
      maxWidth: 700,
      maxHeight: 850,
      withCloseButton: !isProcessing,
      action: SailDialogAction(
        label: buttonLabel,
        loadingLabel: isProcessing ? buttonLabel : null,
        onPressed: _start,
      ),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_model.isBatch) ...[
            SailText.primary15(_model.batchText),
            const SailSpacing(SailStyleValues.padding08),
          ],

          // Delay input row
          SailText.primary15('Send coins to yourself...'),
          SailRow(
            spacing: SailStyleValues.padding08,
            children: [
              SailText.primary15('...with random delays of up to'),
              Expanded(
                child: SailTextField(
                  controller: _model.minutesController,
                  size: TextFieldSize.small,
                  textFieldType: TextFieldType.number,
                  hintText: '0',
                  enabled: !isProcessing,
                ),
              ),
              SailText.primary15('min'),
              Expanded(
                child: SailTextField(
                  controller: _model.hoursController,
                  size: TextFieldSize.small,
                  textFieldType: TextFieldType.number,
                  hintText: '0',
                  enabled: !isProcessing,
                ),
              ),
              SailText.primary15('hr'),
              Expanded(
                child: SailTextField(
                  controller: _model.daysController,
                  size: TextFieldSize.small,
                  textFieldType: TextFieldType.number,
                  hintText: '0',
                  enabled: !isProcessing,
                ),
              ),
              SailText.primary15('day(s)...'),
            ],
          ),

          // Hops input row
          SailRow(
            spacing: SailStyleValues.padding08,
            children: [
              SailText.primary15('...and stop after'),
              SizedBox(
                width: 90,
                child: SailTextField(
                  controller: _model.hopsController,
                  size: TextFieldSize.small,
                  textFieldType: TextFieldType.number,
                  hintText: '3 hops',
                  enabled: !isProcessing,
                ),
              ),
              SailText.primary15('hops.'),
            ],
          ),

          SailText.secondary13(
            'Fee: ${formatter.formatSats(DenialDialog.feePerHopSats)} per hop, '
            '${formatter.formatSats(_model.totalFeeSats)} in total.',
          ),

          // Target UTXO sizes (optional)
          SailText.secondary13('With at least one UTXO of size:'),
          for (int i = 0; i < sizes.length; i++)
            SailRow(
              spacing: SailStyleValues.padding08,
              children: [
                SizedBox(
                  width: 150,
                  child: SailTextField(
                    controller: sizes[i].text,
                    size: TextFieldSize.small,
                    textFieldType: sizes[i].unit == BitcoinUnit.btc ? TextFieldType.bitcoin : TextFieldType.number,
                    hintText: sizes[i].unit.symbol,
                    enabled: !isProcessing,
                  ),
                ),
                if (i == sizes.length - 1 && _model.canAddTargetSize)
                  SailButton(
                    label: '+',
                    onPressed: () async => _model.addTargetSize(),
                    variant: ButtonVariant.ghost,
                    disabled: isProcessing,
                  ),
              ],
            ),
          if (_model.targetSizeControllers.isEmpty)
            SailButton(
              label: '+ Add target size',
              onPressed: () async => _model.addTargetSize(),
              variant: ButtonVariant.ghost,
              disabled: isProcessing,
            ),

          // Default buttons
          SailRow(
            spacing: SailStyleValues.padding08,
            children: [
              SailText.primary15('Defaults:'),
              SailButton(
                label: 'Normal',
                onPressed: _model.setNormalDefaults,
                variant: ButtonVariant.secondary,
                disabled: isProcessing,
              ),
              SailButton(
                label: 'Paranoid',
                onPressed: _model.setParanoidDefaults,
                variant: ButtonVariant.secondary,
                disabled: isProcessing,
              ),
            ],
          ),

          if (_model.errorMessage case final error?) ...[
            const SailSpacing(SailStyleValues.padding08),
            SailText.primary13(
              error,
              color: SailTheme.of(context).colors.error,
              overflow: TextOverflow.clip,
            ),
          ],
        ],
      ),
    );

    return PopScope(canPop: !isProcessing, child: dialog);
  }
}
