import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

WalletTransaction _tx({int confirmations = 0, BmmBid? bid, DepositRequest? deposit}) {
  return WalletTransaction(
    txid: 'abc',
    confirmations: confirmations,
    bmmBid: bid,
    depositRequest: deposit,
  );
}

BmmBid _bid({required bool lost, int slot = 9}) {
  return BmmBid(slot: slot, criticalHash: 'aa', prevMainHash: 'bb', lost: lost);
}

void main() {
  group('transactionStatus', () {
    test('a plain transaction keeps the two words it always had', () {
      expect(transactionStatus(_tx()), 'Unconfirmed');
      expect(transactionStatus(_tx(confirmations: 3)), 'Confirmed');
    });

    test('a live bid names the slot it bids for', () {
      expect(transactionStatus(_tx(bid: _bid(lost: false, slot: 4))), 'BMM bid · slot 4');
    });

    test('a stranded bid says it lost', () {
      expect(transactionStatus(_tx(bid: _bid(lost: true))), 'BMM bid · lost');
    });

    test('a deposit request names its slot, and the second line says whether it confirmed', () {
      final deposit = DepositRequest(slot: 9, destination: 'addr');
      expect(transactionStatus(_tx(deposit: deposit)), 'Deposit · slot 9');
      expect(transactionStatusDetail(_tx(deposit: deposit)), 'unconfirmed');
      expect(transactionStatus(_tx(confirmations: 2, deposit: deposit)), 'Deposit · slot 9');
      expect(transactionStatusDetail(_tx(confirmations: 2, deposit: deposit)), 'confirmed');
    });

    test('the CSV and the row list keep the deposit state on one line', () {
      final deposit = DepositRequest(slot: 9, destination: 'addr');
      final csv = transactionsCsv([_tx(deposit: deposit), _tx(confirmations: 2, deposit: deposit)]).split('\r\n');
      expect(csv[1].split(',')[3], 'Deposit · slot 9 · unconfirmed');
      expect(csv[2].split(',')[3], 'Deposit · slot 9 · confirmed');
      expect(transactionStatusLine(_tx(confirmations: 2)), 'Confirmed');
    });
  });

  group('canCancelBid', () {
    test('only a lost bid offers the cancel', () {
      expect(canCancelBid(_tx(bid: _bid(lost: true))), isTrue);
      expect(canCancelBid(_tx(bid: _bid(lost: false))), isFalse);
      expect(canCancelBid(_tx()), isFalse);
    });
  });

  group('canBumpFee', () {
    // A raise rebuilds the M8 for a live round. A lost bid has no round left,
    // so the row offers the cancel in its place.
    test('a lost bid offers the cancel rather than the bump', () {
      expect(canBumpFee(_tx(bid: _bid(lost: true)), walletSigns: true), isFalse);
      expect(canBumpFee(_tx(bid: _bid(lost: false)), walletSigns: true), isTrue);
    });
  });
}
