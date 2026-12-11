import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/bitcoin.dart';

void main() {
  test('a formatted address parses back to its slot and address', () {
    final formatted = formatDepositAddress('bc1qxyz', 9);
    expect(parseDepositAddress(formatted), (slot: 9, address: 'bc1qxyz'));
  });

  test('a wrong checksum does not parse', () {
    final formatted = formatDepositAddress('bc1qxyz', 9);
    final broken = '${formatted.substring(0, formatted.length - 1)}${formatted.endsWith('0') ? '1' : '0'}';
    expect(parseDepositAddress(broken), isNull);
  });

  test('another slot in the prefix breaks the checksum', () {
    final formatted = formatDepositAddress('bc1qxyz', 9);
    expect(parseDepositAddress(formatted.replaceFirst('s9_', 's2_')), isNull);
  });

  test('a bare address passes through without a slot', () {
    expect(parseDepositAddress('bc1qxyz'), (slot: null, address: 'bc1qxyz'));
  });

  test('a slot prefix without a checksum parses', () {
    expect(parseDepositAddress('s4_bc1qxyz'), (slot: 4, address: 'bc1qxyz'));
  });

  test('malformed prefixes do not parse', () {
    expect(parseDepositAddress(''), isNull);
    expect(parseDepositAddress('x4_bc1qxyz'), isNull);
    expect(parseDepositAddress('s256_bc1qxyz'), isNull);
    expect(parseDepositAddress('s04_bc1qxyz'), isNull);
    expect(parseDepositAddress('s4__abcdef'), isNull);
    expect(parseDepositAddress('s4_a_b_c'), isNull);
  });
}
