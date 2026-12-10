import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/rpcs/truthcoin_rpc.dart';

void main() {
  test('node units read as a fraction of the supply', () {
    expect(votecoinFromUnits(250000), 0.25);
    expect(votecoinFromUnits(1000000), 1.0);
  });

  test('a fraction of the supply sends as node units', () {
    expect(votecoinToUnits(0.005), 5000);
    expect(votecoinToUnits(0.1), 100000);
  });
}
