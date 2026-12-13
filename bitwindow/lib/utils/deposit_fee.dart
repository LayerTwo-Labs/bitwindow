import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Confirmation targets, in blocks, a deposit can be paid for.
const List<int> depositFeeTargets = [1, 3, 6, 24];

String depositFeeTargetLabel(int confTarget) => confTarget == 1 ? 'Next block (1)' : '$confTarget blocks';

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

  DepositFeeEstimate(this.controller, {this.confTarget = 1});

  int get vBytes => depositTxVBytes;

  int get feeSats => feeSatsForRate(satPerVByte: satPerVByte, txVBytes: vBytes);

  String get hint {
    if (!estimated) {
      return 'No fee estimate yet. Paying the ${_rate(minimumFeeRate)} sat/vB minimum.';
    }
    return '$feeSats sats at ${_rate(satPerVByte)} sat/vB, for a $vBytes vB deposit.';
  }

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
    if (target != confTarget || walletId != this.walletId || (keepEdits && controller.text != before)) {
      return;
    }
    estimated = rate != null;
    satPerVByte = rate ?? minimumFeeRate;
    controller.text = satoshiToBTC(feeSats).toStringAsFixed(8);
  }

  static String _rate(double satPerVByte) =>
      satPerVByte == satPerVByte.roundToDouble() ? satPerVByte.toStringAsFixed(0) : satPerVByte.toStringAsFixed(2);
}
