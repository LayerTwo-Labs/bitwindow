import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

WalletTransaction _received(int i, {int confirmations = 5}) => WalletTransaction(
  txid: i.toRadixString(16).padLeft(64, '0'),
  address: 'bcrt1qsame',
  receivedSatoshi: Int64(5000000000),
  confirmations: confirmations,
  confirmationTime: Confirmation(
    height: 100 + i,
    timestamp: Timestamp(seconds: Int64(1700000000 + i * 600)),
  ),
);

void main() {
  // More rows than the insertion sort of List.sort takes, so a tie can move.
  final rows = [for (var i = 0; i < 60; i++) _received(i)]..shuffle();
  final newestFirst = [for (var i = 59; i >= 0; i--) i.toRadixString(16).padLeft(64, '0')];

  for (final column in ['title', 'status', 'address', 'amount', 'note']) {
    for (final ascending in [true, false]) {
      test('rows with the same $column keep the date order, newest first (ascending: $ascending)', () {
        final sorted = sortTransactions(rows, column: column, ascending: ascending);

        expect(sorted.map((tx) => tx.txid), newestFirst);
      });
    }
  }

  test('a sort by status puts fewer confirmations first, and keeps the date order in each group', () {
    final mixed = [
      _received(1, confirmations: 3),
      _received(2, confirmations: 0),
      _received(3, confirmations: 3),
      _received(4, confirmations: 0),
    ];

    final sorted = sortTransactions(mixed, column: 'status', ascending: true);

    expect(sorted.map((tx) => int.parse(tx.txid, radix: 16)), [4, 2, 3, 1]);
  });

  test('a sort by date gives the oldest first when ascending', () {
    final sorted = sortTransactions(rows, column: 'date', ascending: true);

    expect(sorted.map((tx) => tx.txid), newestFirst.reversed);
  });
}
