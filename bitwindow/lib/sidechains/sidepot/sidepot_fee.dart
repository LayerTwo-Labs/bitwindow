import 'package:sail_ui/sail_ui.dart';

/// A move counts only if an eCash block takes it while the round's clock runs, and the next-block estimate
/// is the floor of that block as the mempool stands now. With blocks hours apart the floor rises before the
/// block comes, so a move pays a multiple of the estimate. Its transaction is about 250 vB.
const entryFeeMultiple = 3;

/// The most a move pays per vB when the fee field is empty.
const entryFeeCap = 100;

/// The most a typed fee rate can be, in sat/vB.
const maxTypedFeeRate = 1000;

/// The fee rate a move pays when the fee field is empty, from the next-block estimate in sat/vB.
int entryFeeRate(double nextBlockSatPerVbyte) =>
    (nextBlockSatPerVbyte * entryFeeMultiple).ceil().clamp(1, entryFeeCap).toInt();

/// The typed fee rate, or [suggested] when [typed] is empty. Null lets the wallet set the rate.
int? moveFeeRate(String typed, int? suggested) {
  final text = typed.trim();
  if (text.isEmpty) {
    return suggested;
  }
  final rate = int.tryParse(text);
  if (rate == null || rate < 1 || rate > maxTypedFeeRate) {
    throw Exception(
      'Give the eCash fee rate as a whole number of ${Ticker.ecash.feeRate} from 1 to $maxTypedFeeRate, or leave it empty.',
    );
  }
  return rate;
}

/// The text under the fee field of a buy or a cash-out: what an empty field pays, and why the wallet has no
/// estimate.
String feeRateHelp({required bool buy, required int? suggested, required String? estimateError}) {
  final counts = buy ? 'A buy counts only if an eCash block takes it before the clock runs out. ' : '';
  if (suggested != null) {
    return '${counts}Left empty, it pays $entryFeeMultiple times the next-block estimate.';
  }
  if (estimateError != null) {
    return '${counts}The wallet gave no fee estimate ($estimateError). Left empty, the wallet sets the rate.';
  }
  return '${counts}The wallet has no fee estimate yet. Left empty, the wallet sets the rate.';
}
