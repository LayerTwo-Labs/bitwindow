import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

const String _unknown = 'Unknown';

bool _isCoinbase(DecodedTransaction decoded) => decoded.details.inputs.any((input) => input.isCoinbase);

/// The fee of [decoded]. A coinbase pays none.
String feeText(DecodedTransaction decoded) {
  if (_isCoinbase(decoded)) {
    return '-';
  }
  return decoded.hasFee ? GetIt.I<FormatterProvider>().formatSats(decoded.details.feeSats.toInt()) : _unknown;
}

/// The fee rate of [decoded], or 'Unknown' when its fee or size is unknown.
String feeRateText(DecodedTransaction decoded) {
  if (_isCoinbase(decoded)) {
    return '-';
  }
  if (!decoded.hasFee || decoded.details.vsizeVbytes <= 0) {
    return _unknown;
  }
  return '${decoded.details.feeRateSatVb.toStringAsFixed(2)} ${activeTicker.feeRate}';
}

/// The sum of the inputs of [decoded]. A coinbase spends none.
String totalInputText(DecodedTransaction decoded) {
  if (_isCoinbase(decoded)) {
    return '-';
  }
  return decoded.hasTotalInput
      ? GetIt.I<FormatterProvider>().formatSats(decoded.details.totalInputSats.toInt())
      : _unknown;
}

/// The value of one input, or 'Unknown' when the wallet could not read the output it spends.
String inputValueText(TransactionInput input) =>
    input.hasKnownValue ? GetIt.I<FormatterProvider>().formatSats(input.valueSats.toInt()) : _unknown;
