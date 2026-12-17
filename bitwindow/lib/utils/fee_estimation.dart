import 'dart:math';

import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' show CoinOrder, PreviewSendResponse;
import 'package:sail_ui/sail_ui.dart';

/// Fee rate in ${activeTicker.feeRate} for a confirmation target in blocks, from the backend of [walletId]: its
/// Bitcoin Core node, or the chain source of an electrum wallet. Null when that backend has no estimate.
Future<double?> feeRateForTarget(int confTarget, {required String? walletId}) =>
    GetIt.I<OrchestratorRPC>().wallet.estimateFee(confTarget, walletId: walletId);

/// The rate of [estimate] for [confTarget] blocks in a fee dialog, or the error the dialog shows instead.
Future<({double? rate, String? error})> dialogFeeRate(
  int confTarget,
  Future<double?> Function(int confTarget) estimate,
) async {
  try {
    final rate = await estimate(confTarget);
    if (rate == null) {
      return (rate: null, error: 'No fee estimate for $confTarget blocks. Type a rate instead.');
    }
    return (rate: rate, error: null);
  } catch (error) {
    return (rate: null, error: 'Could not estimate the fee for $confTarget blocks: $error');
  }
}

/// The rate typed in a fee dialog field. An empty field gives no rate and no
/// error: the dialog then asks the backend for its own rate, the hint.
({int? rate, String? error}) typedFeeRate(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return (rate: null, error: null);
  }
  final rate = int.tryParse(trimmed);
  if (rate == null || rate <= 0) {
    return (rate: null, error: 'Type a fee rate of 1 ${activeTicker.feeRate} or more.');
  }
  return (rate: rate, error: null);
}

/// Estimate a transaction's virtual size in vbytes.
int estimateTxVBytes({required int numInputs, required int numOutputs}) {
  return 10 + (numInputs * 148) + (numOutputs * 34);
}

/// Total fee in sats for a given fee rate (${activeTicker.feeRate}) and tx size (vbytes).
int feeSatsForRate({required double satPerVByte, required int txVBytes}) {
  return (satPerVByte * txVBytes).ceil();
}

/// The fee fields of a send request. An estimated rate goes to the backend as
/// a rate, so the fee fits the inputs it picks. A typed fee goes as a fixed fee.
({double? feeRateSatPerVbyte, int? fixedFeeSats}) sendFee({
  required double? estimatedSatPerVByte,
  required int typedFeeSats,
}) {
  if (estimatedSatPerVByte != null) {
    return (feeRateSatPerVbyte: estimatedSatPerVByte, fixedFeeSats: null);
  }
  return (feeRateSatPerVbyte: null, fixedFeeSats: typedFeeSats);
}

/// The destinations of a send, with the sats of each address summed. Null
/// while a recipient has no address or no amount.
Map<String, int>? sendDestinations(Iterable<({String address, int sats})> recipients) {
  final destinations = <String, int>{};
  for (final r in recipients) {
    if (r.address.isEmpty || r.sats <= 0) {
      return null;
    }
    destinations[r.address] = (destinations[r.address] ?? 0) + r.sats;
  }
  return destinations.isEmpty ? null : destinations;
}

/// Identifies the send a fee preview prices, so a form change that keeps the
/// send the same asks for no new preview.
/// A failed wallet read gives another key, so the form gets a new preview once a read works again.
String feePreviewKey({
  required String walletId,
  required Map<String, int> destinations,
  required double? feeRateSatPerVbyte,
  required int? fixedFeeSats,
  required bool subtractFeeFromAmount,
  String subtractFeeFrom = '',
  required Iterable<String> requiredOutpoints,
  required Iterable<String> frozenOutpoints,
  required Iterable<String> walletCoins,
  required bool walletRead,
  required CoinOrder coinOrder,
}) {
  String sorted(Iterable<String> items) => (items.toList()..sort()).join(',');
  return [
    walletId,
    coinOrder.value,
    feeRateSatPerVbyte,
    fixedFeeSats,
    subtractFeeFromAmount,
    subtractFeeFrom,
    sorted(destinations.entries.map((e) => '${e.key}=${e.value}')),
    sorted(requiredOutpoints),
    sorted(frozenOutpoints),
    sorted(walletCoins),
    walletRead,
  ].join('|');
}

/// The coins a send spends. Core picks coins at random, so a send without a
/// coin selection pins the coins of the preview that priced the current form.
List<T> sendInputs<T>({
  required List<T> selected,
  required String? currentKey,
  required String? pricedKey,
  required List<T> pricedInputs,
}) {
  if (selected.isNotEmpty || currentKey == null || currentKey != pricedKey) {
    return selected;
  }
  return pricedInputs;
}

/// The coins a send spends, for display. The matching preview holds every
/// coin, also the coins the backend adds to a selection that cannot pay.
List<T> graphInputs<T>({
  required List<T> selected,
  required String? currentKey,
  required String? pricedKey,
  required List<T> pricedInputs,
}) {
  if (currentKey == null || currentKey != pricedKey || pricedInputs.isEmpty) {
    return selected;
  }
  return pricedInputs;
}

/// What a first BIP47 payment pays for its notification: the fee and the dust
/// output. 0 when the send has none.
int previewNotificationCostSats(PreviewSendResponse preview) {
  final feeSats = preview.notificationFeeSats.toInt();
  return feeSats > 0 ? feeSats + dustSats : 0;
}

/// What a previewed send takes from the wallet: the payments, the fee and the
/// BIP47 notification. An estimate has no outputs, so [amountSats] stands for
/// its payments.
int previewTotalSats(PreviewSendResponse preview, {required int amountSats, required bool subtractFee}) {
  final feeSats = preview.feeSats.toInt();
  final paidSats = preview.outputs.isEmpty
      ? (subtractFee ? amountSats : amountSats + feeSats)
      : preview.outputs.where((o) => !o.isChange).fold(0, (sum, o) => sum + o.amountSats.toInt()) + feeSats;
  return paidSats + previewNotificationCostSats(preview);
}

/// The mark before an estimated fee, in the style of the other cost estimates.
String? approximateFeePrefix(bool feeIsEstimate) => feeIsEstimate ? '≈ ' : null;

/// The sats MAX keeps back for the BIP47 notification of a first payment. A
/// payment with pinned coins cannot spend the notification coin. A one-coin
/// payment spends the notification change, after its fee and dust. Selected
/// coins never fund the notification.
int notificationKeepBack(PreviewSendResponse probe, {required bool coinsSelected}) {
  if (probe.feeIsEstimate) {
    return probe.notificationFeeSats.toInt() + dustSats;
  }
  if (probe.hasNotificationInput() && !coinsSelected) {
    return probe.notificationInput.amountSats.toInt();
  }
  return 0;
}

/// The amount MAX puts in a recipient: what is left after the other
/// recipients and the notification keep-back. The recipient pays the fee out
/// of it, because Core cannot fund an amount that keeps back a fee on top.
int maxSendAmountSats({
  required int availableSats,
  required int otherRecipientsSats,
  required int notificationKeepBackSats,
}) => max(availableSats - otherRecipientsSats - notificationKeepBackSats, 0);

/// The smallest payment the backend sends to an address.
const dustSats = 546;

/// Time a form must stay the same before the send page shows a failed fee preview.
const feePreviewErrorDelay = Duration(milliseconds: 400);

/// The rest of [feePreviewErrorDelay] after a form change at [changedAt].
Duration feePreviewErrorWait(DateTime changedAt) => feePreviewErrorDelay - DateTime.now().difference(changedAt);

/// Runs [run] at once for the key [newest] returns, one run at a time. A key
/// that changes during a run runs next. The keys in between never run.
Future<void> runNewest<K extends Object>(K? Function() newest, Future<void> Function(K key) run) async {
  K? last;
  for (var key = newest(); key != null && key != last; key = newest()) {
    last = key;
    await run(key);
  }
}
