import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/extensions/formatting.dart';

void main() {
  final now = DateTime(2026, 12, 15, 22, 10);

  test('a time of today reads Today', () {
    expect(formatTime(DateTime(2026, 12, 15, 0, 5), now: now), 'Today 00:05');
    expect(formatTime(DateTime(2026, 12, 15, 21, 37), now: now), 'Today 21:37');
  });

  test('a time of yesterday reads Yesterday', () {
    expect(formatTime(DateTime(2026, 12, 14, 23, 59), now: now), 'Yesterday 23:59');
  });

  test('an older time reads the month and the day, and the year when it is not this year', () {
    expect(formatTime(DateTime(2026, 12, 13, 21, 37), now: now), 'Dec 13 21:37');
    expect(formatTime(DateTime(2025, 1, 2, 9, 4), now: now), 'Jan 2 2025 09:04');
  });

  test('the first day of a month knows the last day of the month before', () {
    expect(formatDay(DateTime(2026, 2, 28, 18), now: DateTime(2026, 3, 1, 9)), 'Yesterday');
  });

  test('a day alone has no clock', () {
    expect(formatDay(DateTime(2026, 12, 15, 8), now: now), 'Today');
    expect(formatDay(DateTime(2026, 12, 1), now: now), 'Dec 1');
  });

  test('the clock has two digits for the hour', () {
    expect(formatClock(DateTime(2026, 12, 15, 7, 3)), '07:03');
  });
}
