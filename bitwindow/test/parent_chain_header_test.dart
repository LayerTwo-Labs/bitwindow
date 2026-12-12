import 'package:bitwindow/pages/sidechains/parent_chain_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

ListSidechainDepositsResponse_SidechainDeposit _deposit(int confirmations, {bool dropped = false}) =>
    ListSidechainDepositsResponse_SidechainDeposit(confirmations: confirmations, dropped: dropped);

YourWithdrawalRow _withdrawal(int sats, String status, {String? paidIn}) => YourWithdrawalRow(
  withdrawal: MyWithdrawal(outpoint: 'o$sats', mainAddress: 'a', valueSats: sats, mainFeeSats: 0, paidIn: paidIn),
  bundle: null,
  status: status,
);

void main() {
  group('depositsOnTheWay', () {
    test('counts the deposits the chain has yet to read, and the blocks left for the nearest one', () {
      expect(depositsOnTheWay([_deposit(1), _deposit(0), _deposit(5)]), '2 · 1 block left');
      expect(depositsOnTheWay([_deposit(0)]), '1 · 2 blocks left');
    });

    test('a read or dropped deposit is not on the way', () {
      expect(depositsOnTheWay([_deposit(2), _deposit(0, dropped: true)]), isNull);
      expect(depositsOnTheWay(const []), isNull);
    });
  });

  group('withdrawalsOnTheWay', () {
    String format(int sats) => '$sats sats';

    test('adds the unpaid withdrawals and shows the status of the first one', () {
      final rows = [
        _withdrawal(300, 'Waiting for a bundle'),
        _withdrawal(200, 'In bundle ab12'),
        _withdrawal(1000, 'Paid out in bundle cd34', paidIn: 'cd34'),
      ];
      expect(withdrawalsOnTheWay(rows, format), '500 sats · Waiting for a bundle');
    });

    test('paid withdrawals alone are not on the way', () {
      expect(withdrawalsOnTheWay([_withdrawal(1000, 'Paid out', paidIn: 'cd34')], format), isNull);
      expect(withdrawalsOnTheWay(const [], format), isNull);
    });
  });
}
