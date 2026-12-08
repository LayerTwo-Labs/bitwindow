import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/providers/sidechain/withdrawal_history_provider.dart';

void main() {
  test('txidOrder reverses the bytes of an M6ID from the enforcer', () {
    expect(
      txidOrder('906a8f629f80d5b137f59dea7d916b0be201449349cb12841f72766e9a7f64c6'),
      'c6647f9a6e76721f8412cb49934401e20b6b917dea9df537b1d5809f628f6a90',
    );
    expect(() => txidOrder('abcd'), throwsFormatException);
    expect(() => txidOrder('zz' * 32), throwsFormatException);
  });

  test('awaitingVotes picks the newest bundle the mainchain still votes on', () {
    const paid = BundleRecord(m6id: 'a', height: 1, status: BundleStatus.paidOut);
    const old = BundleRecord(m6id: 'b', height: 2, status: BundleStatus.pending);
    const fresh = BundleRecord(m6id: 'c', height: 3, status: BundleStatus.pending);
    const failed = BundleRecord(m6id: 'd', height: 4, status: BundleStatus.failed);

    expect(awaitingVotes([paid, old, fresh, failed]), fresh);
    expect(awaitingVotes([paid, failed]), isNull);
    expect(awaitingVotes(const []), isNull);
  });

  test('knownBundle reads only a bundle the node built', () {
    final bundle = <String, dynamic>{'spend_utxos': <dynamic>[]};
    expect(
      knownBundle(<String, dynamic>{
        'info': {'Known': bundle},
        'status': 'Submitted',
      }),
      bundle,
    );
    expect(knownBundle(<String, dynamic>{'info': 'Unknown', 'status': 'Submitted'}), isNull);
    expect(
      knownBundle(<String, dynamic>{
        'info': {
          'UnknownConfirmed': {'spend_utxos': <dynamic>[]},
        },
        'status': 'Confirmed',
      }),
      isNull,
    );
    expect(knownBundle(null), isNull);
  });
}
