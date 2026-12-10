import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/mocks/mocks.dart';

void main() {
  test('truthcoin pays a fee rate and no fixed fee', () async {
    final rpc = MockTruthcoinRPC();
    expect(rpc.feeRateSatPerByte, 1);
    expect(await rpc.sideEstimateFee(), 0);
    expect(rpc.feeRateReserve, 0.00001);
  });

  test('thunder pays a fixed fee and no fee rate', () async {
    final rpc = MockThunderRPC();
    expect(rpc.feeRateSatPerByte, isNull);
    expect(await rpc.sideEstimateFee(), 0.00001);
    expect(rpc.feeRateReserve, 0);
  });
}
