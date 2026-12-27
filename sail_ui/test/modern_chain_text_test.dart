import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  test('an amount has its sign, and zero has none', () {
    String format(int sats) => '$sats';
    expect(signedAmount(5, format), '+5');
    expect(signedAmount(-5, format), '-5');
    expect(signedAmount(0, format), '0');
  });
}
