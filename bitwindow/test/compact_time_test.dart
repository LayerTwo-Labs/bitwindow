import 'package:bitwindow/pages/overview_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';

void main() {
  final now = DateTime(2026, 12, 15, 22, 10);
  String at(DateTime time) => compactTime(Timestamp.fromDateTime(time), now: now);

  test('a time of today reads Today', () {
    expect(at(DateTime(2026, 12, 15, 0, 5)), 'Today 0:05');
    expect(at(DateTime(2026, 12, 15, 21, 37)), 'Today 21:37');
  });

  test('a time of yesterday reads Yesterday', () {
    expect(at(DateTime(2026, 12, 14, 23, 59)), 'Yesterday 23:59');
    expect(at(DateTime(2026, 12, 14, 0, 0)), 'Yesterday 0:00');
  });

  test('an older time reads the full date', () {
    expect(at(DateTime(2026, 12, 13, 21, 37)), '13-Dec-26 21:37');
  });

  test('the first day of a month knows the last day of the month before', () {
    final march = DateTime(2026, 3, 1, 9, 0);
    expect(compactTime(Timestamp.fromDateTime(DateTime(2026, 2, 28, 18, 0)), now: march), 'Yesterday 18:00');
  });
}
