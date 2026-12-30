import 'package:flutter_test/flutter_test.dart';
import 'package:zside/pages/tabs/zside/zside_bill_page.dart';

void main() {
  test('a bill below 1 BTC shows in sats', () {
    expect(billAmountLabel(1), '1');
    expect(billAmountLabel(1024), '1 024');
    expect(billAmountLabel(1 << 17), '131 072');
    expect(billAmountLabel(1 << 26), '67 108 864');
  });

  test('a bill from 1 BTC up shows in the app amount format', () {
    expect(billAmountLabel(1 << 27), '1.3421,7728');
    expect(billAmountLabel(1 << 30), '10.7374,1824');
    expect(billAmountLabel(1 << 41), '21990.2325,5552');
  });
}
