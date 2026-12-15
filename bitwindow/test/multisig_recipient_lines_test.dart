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
    expect(recipientLines(_sent()), [('Destination:', 'bc1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqgq0n2u')]);
    expect(
      recipientLines(
        _sent(payees: const [TxPayee(address: 'bcrt1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqq0ddxx', amountSats: 30000000)]),
      ),
      [('Destination:', 'bc1qj3g6uy4q2wwyyd0ngcyka64muq3kqhuqgq0n2u')],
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
      ('Pays bc1qj3g6…uqgq0n2u', '0.10000000 BTC'),
      ('Pays bc1qamsr…7z0jd7wk', '0.20000000 BTC'),
    ]);
  });
}
