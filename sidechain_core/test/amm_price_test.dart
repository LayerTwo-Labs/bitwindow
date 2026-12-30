import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/rpcs/bitassets_rpc.dart';

void main() {
  test('reads the fraction that get_amm_price returns', () {
    expect(ammPriceFromJson('{"Rational":["Plus",[1,2000]]}'), 1 / 2000);
  });

  test('a pair with no pool has no price', () {
    expect(ammPriceFromJson('null'), isNull);
    expect(ammPriceFromJson(''), isNull);
  });
}
