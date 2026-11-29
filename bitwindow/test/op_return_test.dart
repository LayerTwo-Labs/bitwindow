import 'dart:convert';

import 'package:bitwindow/utils/op_return.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

void main() {
  group('opReturnText', () {
    test('reads UTF-8', () {
      final data = utf8.encode('Blåbær 🫐 på øya');
      expect(opReturnText(_hex([0x6a, data.length, ...data])), 'Blåbær 🫐 på øya');
    });

    test('reads a push of one and of two length bytes', () {
      final short = utf8.encode('ø' * 60);
      expect(opReturnText(_hex([0x6a, 0x4c, short.length, ...short])), 'ø' * 60);
      final long = utf8.encode('ø' * 200);
      expect(opReturnText(_hex([0x6a, 0x4d, long.length & 0xff, long.length >> 8, ...long])), 'ø' * 200);
    });

    test('joins more than one push', () {
      expect(opReturnText(_hex([0x6a, 1, 0x61, 1, 0x62])), 'ab');
    });

    test('shows the hex of data that is not text', () {
      expect(opReturnText(_hex([0x6a, 2, 0xff, 0xfe])), 'fffe');
      expect(opReturnText(_hex([0x6a, 2, 0x00, 0x01])), '0001');
    });

    test('shows the hex of a script that is cut off or holds an opcode', () {
      expect(opReturnText('6a05616263'), '05616263');
      expect(opReturnText('6a51'), '51');
    });

    test('keeps line breaks', () {
      expect(opReturnText(_hex([0x6a, 3, 0x61, 0x0a, 0x62])), 'a\nb');
    });
  });
}
