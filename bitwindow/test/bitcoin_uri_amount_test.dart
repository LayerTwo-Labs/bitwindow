import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/sidechain_core.dart';

const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';

void main() {
  group('BitcoinURI amount', () {
    final cases = {
      '0.001': 100000,
      '1': 100000000,
      '0.57': 57000000,
      '0.00000001': 1,
    };
    cases.forEach((text, sats) {
      test('amount=$text gives $sats sats', () {
        final uri = BitcoinURI.parse('bitcoin:$_address?amount=$text');
        expect(uri.amountSats, sats);
      });
    });

    test('no amount gives null', () {
      expect(BitcoinURI.parse('bitcoin:$_address').amountSats, isNull);
    });

    test('a question mark in the message keeps the amount', () {
      final uri = BitcoinURI.parse('bitcoin:$_address?message=Invoice?&amount=0.00000001');
      expect(uri.message, 'Invoice?');
      expect(uri.amountSats, 1);
    });

    for (final text in ['-1', 'NaN', 'Infinity', '1e5', '0.123456789', '1=2', '1?2', '']) {
      test('amount="$text" is refused', () {
        expect(() => BitcoinURI.parse('bitcoin:$_address?amount=$text'), throwsFormatException);
      });
    }
  });

  group('BitcoinURI address', () {
    test('white space around a pasted URI is ignored', () {
      final uri = BitcoinURI.parse('  bitcoin:$_address?amount=1 \n');
      expect(uri.address, _address);
      expect(uri.amountSats, 100000000);
    });

    test('a web link form gives the bare address', () {
      expect(BitcoinURI.parse('bitcoin://$_address?amount=1').address, _address);
    });

    for (final address in [' $_address', '$_address#pay', '/$_address', 'bc1q ar0s']) {
      test('address "$address" is refused', () {
        expect(
          () => BitcoinURI.parse('bitcoin:$address'),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Invalid address')),
        );
      });
    }

    test('a broken percent escape is a format error', () {
      expect(
        () => BitcoinURI.parse('bitcoin:$_address?label=%zz'),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'Invalid percent encoding')),
      );
    });
  });

  group('BitcoinURI.parseFor', () {
    test('an address of the network parses', () {
      final uri = BitcoinURI.parseFor('bitcoin:$_address?amount=0.001', BitcoinNetwork.BITCOIN_NETWORK_MAINNET);
      expect(uri.address, _address);
      expect(uri.amountSats, 100000);
    });

    test('an address of another network is a format error', () {
      expect(
        () => BitcoinURI.parseFor('bitcoin:$_address', BitcoinNetwork.BITCOIN_NETWORK_REGTEST),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', '$_address is not a Regtest address')),
      );
    });
  });

  group('RecipientModel.openRequest', () {
    const regtest = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    const own = 'bcrt1qwsfaudajafgmp476ycwz0cnyrjaa9cdkypz999';

    test('a pasted request splits into the address and the amount', () {
      final r = RecipientModel(address: 'bitcoin:$own?amount=0.00054321&label=QA%20request&message=Invoice%207');
      final uri = r.openRequest(regtest, BitcoinUnit.btc);
      expect(uri?.label, 'QA request');
      expect(r.addressController.text, own);
      expect(r.amountController.text, '0.00054321');
      expect(r.address, own);
      expect(r.requestError, isNull);
    });

    test('an upper case request opens, in the sats unit', () {
      final r = RecipientModel(address: 'BITCOIN:${own.toUpperCase()}?amount=0.002');
      r.openRequest(regtest, BitcoinUnit.sats);
      expect(r.addressController.text, own.toUpperCase());
      expect(r.amountController.text, '200000');
    });

    test('a request with no amount keeps the typed amount', () {
      final r = RecipientModel(address: 'bitcoin:$own', amount: '0.1');
      r.openRequest(regtest, BitcoinUnit.btc);
      expect(r.addressController.text, own);
      expect(r.amountController.text, '0.1');
    });

    for (final (text, error) in [
      ('bitcoin:$own?amount=1,5', 'Invalid amount format'),
      ('bitcoin:$_address?amount=0.001', '$_address is not a Regtest address'),
      ('bitcoin:$own?req-pop=x', 'Required parameter not understood: req-pop'),
      ('bitcoin:$own?amount=1&req%2Dpop=x', 'Required parameter not understood: req-pop'),
    ]) {
      test('"$text" stays in the field with an error and pays no address', () {
        final r = RecipientModel(address: text);
        expect(r.openRequest(regtest, BitcoinUnit.btc), isNull);
        expect(r.addressController.text, text);
        expect(r.requestError, error);
        expect(r.address, isEmpty);
      });
    }

    test('a request typed one character at a time opens only when it is whole', () {
      final r = RecipientModel();
      const request = 'bitcoin:$own?amount=0.002';
      for (var i = 1; i <= request.length; i++) {
        r.addressController.text = request.substring(0, i);
        expect(r.openRequest(regtest, BitcoinUnit.btc), isNull);
        expect(r.requestError, isNull);
      }
      expect(r.address, isEmpty);
      r.completeRequest();
      expect(r.openRequest(regtest, BitcoinUnit.btc)?.amountSats, 200000);
      expect(r.addressController.text, own);
      expect(r.amountController.text, '0.00200000');
    });

    test('an edit of a bad request waits until the request is whole again', () {
      final r = RecipientModel(address: 'bitcoin:$own?amount=1,5');
      r.openRequest(regtest, BitcoinUnit.btc);
      r.addressController.text = 'bitcoin:$own?amount=15';
      expect(r.openRequest(regtest, BitcoinUnit.btc), isNull);
      r.addressController.text = 'bitcoin:$own?amount=1.5';
      expect(r.openRequest(regtest, BitcoinUnit.btc), isNull);
      r.completeRequest();
      expect(r.openRequest(regtest, BitcoinUnit.btc)?.amountSats, 150000000);
    });

    test('a paste over a longer text opens the request', () {
      final r = RecipientModel(address: 'bitcoin:$own?amount=1,5&label=a-long-label');
      r.openRequest(regtest, BitcoinUnit.btc);
      r.addressController.text = 'bitcoin:$own?amount=0.5';
      expect(r.openRequest(regtest, BitcoinUnit.btc)?.amountSats, 50000000);
    });

    test('a plain address clears the error of an earlier request', () {
      final r = RecipientModel(address: 'bitcoin:$own?amount=1,5');
      r.openRequest(regtest, BitcoinUnit.btc);
      r.addressController.text = own;
      expect(r.openRequest(regtest, BitcoinUnit.btc), isNull);
      expect(r.requestError, isNull);
      expect(r.address, own);
    });
  });

  group('insertedLength', () {
    test('counts the characters an edit puts in', () {
      expect(insertedLength('abc', 'abxc'), 1);
      expect(insertedLength('abc', 'ab'), 0);
      expect(insertedLength('abcdef', 'xyz'), 3);
      expect(insertedLength('', 'bitcoin:'), 8);
      expect(insertedLength('aaa', 'aaaa'), 1);
    });
  });

  group('amountTextInUnit', () {
    test('sats unit writes whole sats', () {
      expect(amountTextInUnit(100000, BitcoinUnit.sats), '100000');
    });

    test('btc unit writes 8 decimals', () {
      expect(amountTextInUnit(100000, BitcoinUnit.btc), '0.00100000');
      expect(amountTextInUnit(10, BitcoinUnit.btc), '0.00000010');
    });
  });
}
