import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/gen/bbc/v1/bbc.pb.dart' as pb;
import 'package:sidechain_core/rpcs/bbc_rpc.dart';

pb.Transaction _entry(String txid, int sats, {int fee = 0, int confirmations = 1}) => pb.Transaction(
  txid: txid,
  amountSats: Int64(sats),
  feeSats: Int64(fee),
  confirmations: Int64(confirmations),
  time: Int64(1700000000),
  address: 'address of $txid',
);

void main() {
  test('each transaction is one row in satoshis with its fee', () {
    final [sent, received, self, fresh] = BbcLive.toCoreTransactions([
      _entry('sent', -30000000, fee: 1000),
      _entry('sent', -20000000, fee: 1000),
      _entry('received', 270000000),
      _entry('self', -5000, fee: 200),
      _entry('self', 5000),
      _entry('fresh', 7, confirmations: 0),
    ]);
    expect((sent.amount, sent.fee, sent.category), (-50001000.0, 0.00001, 'send'));
    expect((received.amount, received.fee, received.category), (270000000.0, 0.0, 'receive'));
    expect((self.amount, self.fee, self.category), (-200.0, 0.000002, 'send'));
    expect(received.blocktime, 1700000000);
    expect(fresh.blocktime, 0);
    expect(fresh.confirmations, 0);
  });
}
