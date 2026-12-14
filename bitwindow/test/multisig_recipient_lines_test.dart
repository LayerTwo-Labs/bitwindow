import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/pages/wallet/wallet_multisig_lounge.dart';
import 'package:flutter_test/flutter_test.dart';

MultisigTransaction _sent({List<TxPayee> payees = const []}) => MultisigTransaction(
  id: 't1',
  groupId: 'g1',
  initialPSBT: '',
  type: TxType.withdrawal,
  created: DateTime(2026),
  amount: 0.3,
  destination: 'bcrt1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqq0ddxx',
  fee: 0,
  inputs: const [],
  payees: payees,
  requiredSignatures: 2,
);

void main() {
  test('a spend to one address shows one Destination line', () {
    expect(recipientLines(_sent()), [('Destination:', 'bcrt1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqq0ddxx')]);
    expect(
      recipientLines(
        _sent(payees: const [TxPayee(address: 'bcrt1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqq0ddxx', amountSats: 30000000)]),
      ),
      [('Destination:', 'bcrt1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqq0ddxx')],
    );
  });

  test('a spend to two addresses shows each address with its amount', () {
    final lines = recipientLines(
      _sent(
        payees: const [
          TxPayee(address: 'bcrt1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqq0ddxx', amountSats: 10000000),
          TxPayee(address: 'bcrt1qamsrj6nyswlfcwsdfrnxp5g5xwxw7g7z8a0qzv', amountSats: 20000000),
        ],
      ),
    );

    expect(lines, [
      ('Pays bcrt1qj3…uqq0ddxx', '0.10000000 BTC'),
      ('Pays bcrt1qam…7z8a0qzv', '0.20000000 BTC'),
    ]);
  });
}
