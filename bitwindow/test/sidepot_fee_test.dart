import 'package:bitwindow/sidechains/sidepot/sidepot_fee.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('entryFeeRate', () {
    test('pays three times the next-block estimate, rounded up', () {
      expect(entryFeeRate(1.57), 5);
      expect(entryFeeRate(2), 6);
    });

    test('pays at least 1 sat/vB', () {
      expect(entryFeeRate(0.1), 1);
    });

    test('pays at most the cap', () {
      expect(entryFeeRate(40), entryFeeCap);
    });
  });

  group('moveFeeRate', () {
    test('an empty field uses the suggested rate', () {
      expect(moveFeeRate('  ', 5), 5);
    });

    test('an empty field with no suggestion lets the wallet set the rate', () {
      expect(moveFeeRate('', null), isNull);
    });

    test('a typed rate wins over the suggested rate', () {
      expect(moveFeeRate(' 12 ', 5), 12);
      expect(moveFeeRate('$maxTypedFeeRate', 5), maxTypedFeeRate);
    });

    for (final typed in ['0', '-3', '1001', '2.5', 'abc']) {
      test('refuses "$typed"', () {
        expect(() => moveFeeRate(typed, 5), throwsException);
      });
    }
  });

  group('feeRateHelp', () {
    test('with an estimate, says what an empty field pays', () {
      expect(feeRateHelp(buy: true, suggested: 5, estimateError: null), contains('3 times the next-block estimate'));
    });

    test('with an error, shows the error and that the wallet sets the rate', () {
      final help = feeRateHelp(buy: true, suggested: null, estimateError: 'connection refused');
      expect(help, contains('connection refused'));
      expect(help, contains('the wallet sets the rate'));
      expect(help, isNot(contains('3 times')));
    });

    test('a cash-out does not say when a buy counts', () {
      expect(feeRateHelp(buy: false, suggested: 5, estimateError: null), isNot(contains('A buy counts')));
      expect(feeRateHelp(buy: true, suggested: 5, estimateError: null), contains('A buy counts'));
    });

    test('with no estimate yet, does not promise three times', () {
      expect(feeRateHelp(buy: true, suggested: null, estimateError: null), isNot(contains('3 times')));
    });
  });
}
