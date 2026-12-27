import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Confirmation targets, in blocks, a deposit can be paid for.
const List<int> depositFeeTargets = [1, 3, 6, 24];

String depositFeeTargetLabel(int confTarget) => confTarget == 1 ? 'Next Block (1)' : '$confTarget Blocks';

/// The size of a deposit: a couple of inputs, the sidechain output and change.
int get depositTxVBytes => estimateTxVBytes(numInputs: 2, numOutputs: 2);

/// The rate a deposit falls back to when no backend can estimate one.
const double minimumFeeRate = 1;

/// Holds the deposit fee field on an estimated rate.
class DepositFeeEstimate {
  final TextEditingController controller;

  int confTarget;
  double satPerVByte = minimumFeeRate;
  bool estimated = false;

  /// True when the last read gave no rate, so the fee pays the minimum.
  bool failed = false;

  DepositFeeEstimate(this.controller, {this.confTarget = 1});

  int get vBytes => depositTxVBytes;

  int get feeSats => feeSatsForRate(satPerVByte: satPerVByte, txVBytes: vBytes);

  String get hint {
    if (!estimated) {
      return 'No fee estimate yet. Paying the ${_rate(minimumFeeRate)} ${activeTicker.feeRate} minimum.';
    }
    return '$feeSats ${activeTicker.subunit} at ${_rate(satPerVByte)} ${activeTicker.feeRate}, for a $vBytes vB deposit.';
  }

  bool _closed = false;

  /// Stops writes to [controller]. Call it before the controller goes away.
  void close() => _closed = true;

  /// The wallet the deposit spends from. Its backend estimates the rate.
  String? walletId;

  /// Fills the fee field from the rate of [walletId] for [target], or from the minimum rate
  /// when no backend can estimate one. [keepEdits] keeps a typed fee.
  Future<void> refresh(int target, {required String? walletId, bool keepEdits = false}) async {
    confTarget = target;
    this.walletId = walletId;
    final before = controller.text;
    double? rate;
    try {
      rate = await feeRateForTarget(target, walletId: walletId);
    } catch (_) {
      rate = null;
    }
    // A later pick may have overtaken this read while it was in flight.
    if (_closed || target != confTarget || walletId != this.walletId || (keepEdits && controller.text != before)) {
      return;
    }
    estimated = rate != null;
    failed = rate == null;
    satPerVByte = rate ?? minimumFeeRate;
    controller.text = satoshiToBTC(feeSats).toStringAsFixed(8);
  }

  static String _rate(double satPerVByte) =>
      satPerVByte == satPerVByte.roundToDouble() ? satPerVByte.toStringAsFixed(0) : satPerVByte.toStringAsFixed(2);
}
