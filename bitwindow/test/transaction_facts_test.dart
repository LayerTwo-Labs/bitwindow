import 'package:bitwindow/utils/transaction_facts.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

DecodedTransaction _tx({required bool known, List<TransactionInput> inputs = const []}) => DecodedTransaction(
  form: wmpb.DecodedForm.DECODED_FORM_TXID,
  isPsbt: false,
  signedInputs: 0,
  hasFee: known,
  hasTotalInput: known,
  details: GetTransactionDetailsResponse(
    feeSats: Int64(known ? 705 : 0),
    feeRateSatVb: known ? 5 : 0,
    vsizeVbytes: 141,
    inputs: inputs,
  ),
);

void main() {
  setUpAll(registerTestDependencies);

  test('a fee with an unread input is unknown', () {
    final unknown = _tx(known: false, inputs: [TransactionInput(prevTxid: 'a' * 64)]);
    expect(feeText(unknown), 'Unknown');
    expect(feeRateText(unknown), 'Unknown');
    expect(totalInputText(unknown), 'Unknown');
    expect(inputValueText(unknown.details.inputs.single), 'Unknown');
  });

  test('a coinbase has no fee and no input', () {
    final coinbase = _tx(known: false, inputs: [TransactionInput(isCoinbase: true)]);
    expect(feeText(coinbase), '-');
    expect(feeRateText(coinbase), '-');
    expect(totalInputText(coinbase), '-');
  });

  test('a known fee shows its amount and rate', () {
    expect(feeText(_tx(known: true)), contains('705'));
    expect(feeRateText(_tx(known: true)), startsWith('5.00'));
  });
}
