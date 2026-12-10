import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/providers/sidechain/withdrawal_history_provider.dart';

Map<String, dynamic> _regular(String txid, int vout) => {
  'Regular': {'txid': txid, 'vout': vout},
};

Map<String, dynamic> _withdrawal(int value, int fee, String mainAddress) => {
  'Withdrawal': {'value_sats': value, 'main_fee_sats': fee, 'main_address': mainAddress},
};

void main() {
  group('unpaidWithdrawals', () {
    test('keeps the withdrawal outputs of the wallet', () {
      final utxos = [
        {
          'outpoint': _regular('aa', 0),
          'output': {'address': 'mine', 'content': _withdrawal(5000, 300, 'bc1qa')},
        },
        {
          'outpoint': _regular('bb', 1),
          'output': {
            'address': 'mine',
            'content': {'Value': 1000},
          },
        },
        {
          'outpoint': _regular('cc', 2),
          'output': {
            'address': 'mine',
            'content': {
              'BitcoinWithdrawal': {'value': 9000, 'main_fee': 100, 'main_address': 'bc1qc'},
            },
          },
        },
      ];

      expect(unpaidWithdrawals(utxos), const [
        MyWithdrawal(outpoint: 'aa:0', mainAddress: 'bc1qa', valueSats: 5000, mainFeeSats: 300),
        MyWithdrawal(outpoint: 'cc:2', mainAddress: 'bc1qc', valueSats: 9000, mainFeeSats: 100),
      ]);
    });

    test('throws when the node does not send a list', () {
      expect(() => unpaidWithdrawals(null), throwsFormatException);
      expect(
        () => unpaidWithdrawals([
          {'output': {}},
        ]),
        throwsFormatException,
      );
    });
  });

  group('paidWithdrawals', () {
    test('keeps the withdrawal outputs a bundle spent, with the bundle', () {
      final stxos = [
        {
          'outpoint': _regular('aa', 0),
          'output': {
            'output': {'address': 'mine', 'content': _withdrawal(5000, 300, 'bc1qa')},
            'inpoint': {
              'Withdrawal': {'m6id': 'b1'},
            },
          },
        },
        {
          'outpoint': _regular('bb', 0),
          'output': {
            'output': {
              'address': 'mine',
              'content': {'Value': 1000},
            },
            'inpoint': {
              'Regular': {'txid': 'dd', 'vin': 0},
            },
          },
        },
      ];

      expect(paidWithdrawals(stxos), const [
        MyWithdrawal(outpoint: 'aa:0', mainAddress: 'bc1qa', valueSats: 5000, mainFeeSats: 300, paidIn: 'b1'),
      ]);
    });

    test('throws on a spent output with no output', () {
      expect(
        () => paidWithdrawals([
          {'outpoint': _regular('aa', 0), 'output': <String, dynamic>{}},
        ]),
        throwsFormatException,
      );
    });
  });

  group('bundleOutpoints', () {
    test('lists the outpoint of each output in the bundle', () {
      final bundle = {
        'spend_utxos': [
          [
            _regular('aa', 0),
            {'address': 'mine', 'content': _withdrawal(5000, 300, 'bc1qa')},
          ],
          [
            _regular('bb', 3),
            {'address': 'theirs', 'content': _withdrawal(7000, 400, 'bc1qb')},
          ],
        ],
      };

      expect(bundleOutpoints(bundle), {'aa:0', 'bb:3'});
    });

    test('no bundle has no outpoints', () {
      expect(bundleOutpoints(null), isEmpty);
    });

    test('throws on a bundle with no spend_utxos', () {
      expect(() => bundleOutpoints({'tx': {}}), throwsFormatException);
    });
  });
}
