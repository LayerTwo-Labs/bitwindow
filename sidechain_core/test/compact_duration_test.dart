import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/utils/compact_duration.dart';

void main() {
  String c(Duration d) => compactDuration(d);

  test('compactDuration keeps the two largest units, zero-padded', () {
    expect(c(Duration.zero), '0s');
    expect(c(const Duration(seconds: -5)), '0s');
    expect(c(const Duration(milliseconds: 900)), '0s');
    expect(c(const Duration(seconds: 45)), '45s');
    expect(c(const Duration(minutes: 14, seconds: 14)), '14m14s');
    expect(c(const Duration(minutes: 1, seconds: 5)), '1m05s');
    expect(c(const Duration(minutes: 15)), '15m');
    expect(c(const Duration(hours: 3, minutes: 5, seconds: 59)), '3h05m');
    expect(c(const Duration(days: 2, hours: 3, minutes: 30)), '2d03h');
    expect(c(const Duration(days: 35)), '5w');
    expect(c(const Duration(days: 10)), '1w3d');
    expect(c(const Duration(days: 365 + 14)), '1y02w');
    expect(c(const Duration(days: 365 * 2042)), '2042y');
  });
}
