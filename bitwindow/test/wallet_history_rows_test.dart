import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart' show middleEllipsis;
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/utils/csv.dart';
import 'package:bitwindow/utils/wallet_amount.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

WalletTransaction _tx(String address, {String label = '', int confirmations = 2, int height = 102}) =>
    WalletTransaction(
      txid: 'a' * 64,
      address: address,
      addressLabel: label,
      receivedSatoshi: Int64(40000000),
      confirmations: confirmations,
      confirmationTime: Confirmation(
        height: confirmations == 0 ? 0 : height,
        timestamp: Timestamp(seconds: Int64(1)),
      ),
    );

AddressBookEntry _book(String label, String address, Direction direction) =>
    AddressBookEntry(id: Int64(1), label: label, address: address, direction: direction);

void main() {
  test('a history row shows the address book label of its address', () {
    final labels = labelsByAddress([
      _book('salary', 'bcrt1qown', Direction.DIRECTION_RECEIVE),
      _book('exchange', 'bcrt1qext', Direction.DIRECTION_SEND),
    ]);

    final rows = withBookLabels([_tx('bcrt1qown'), _tx('bcrt1qext'), _tx('bcrt1qnone', label: 'core')], labels);

    expect(rows.map((tx) => tx.addressLabel), ['salary', 'exchange', 'core']);
  });

  test('the first label of an address wins, and an empty label is no label', () {
    final labels = labelsByAddress([
      _book('', 'bcrt1qown', Direction.DIRECTION_RECEIVE),
      _book('salary', 'bcrt1qown', Direction.DIRECTION_RECEIVE),
      _book('other', 'bcrt1qown', Direction.DIRECTION_SEND),
    ]);

    expect(labels, {'bcrt1qown': 'salary'});
  });

  test('the CSV gives the block height, not the confirmations', () {
    final csv = transactionsCsv([_tx('bcrt1qown'), _tx('bcrt1qown', confirmations: 0)]).split('\r\n');

    expect(csv.first.split(',')[10], 'Block Height');
    expect(csv[1].split(',')[10], '102');
    expect(csv[2].split(',')[10], '');
  });

  test('the status reads the confirmations, not the block height', () {
    final maturing = _tx('bcrt1qown', confirmations: 7, height: 300)
      ..immature = true
      ..maturityConfirmations = 100;

    expect(transactionStatus(maturing), 'Maturing (7/100)');
    expect(transactionStatus(_tx('bcrt1qown', confirmations: 0)), 'Unconfirmed');
    expect(canBumpFee(_tx('bcrt1qown', confirmations: 0), walletSigns: true), isFalse, reason: 'an incoming payment');
    expect(canBumpFee(_tx('bcrt1qown'), walletSigns: true), isFalse);
  });

  test('a coinbase that Core cannot spend has a block left', () {
    final maturing = _tx('bcrt1qown', confirmations: 100)
      ..immature = true
      ..maturityConfirmations = 101;

    expect(transactionStatus(maturing), 'Maturing (100/101)');
    expect(transactionStatusDetail(maturing), '1 block left');
  });

  test('an abandoned transaction says so, and has no fee bump', () {
    final sent = _tx('bcrt1qext', confirmations: 0)
      ..receivedSatoshi = Int64.ZERO
      ..sentSatoshi = Int64(300000000)
      ..abandoned = true;
    final received = _tx('bcrt1qown', confirmations: 0)..abandoned = true;
    final lostBid = _tx('bcrt1qown', confirmations: 0)
      ..bmmBid = BmmBid(slot: 9, lost: true)
      ..abandoned = true;

    for (final tx in [sent, received, lostBid]) {
      expect(transactionStatus(tx), 'Abandoned');
      expect(canBumpFee(tx, walletSigns: true), isFalse);
      expect(canCancelBid(tx), isFalse);
      expect(canAccelerate(tx, walletSigns: true), isFalse);
    }
    expect(canAccelerate(_tx('bcrt1qown', confirmations: 0), walletSigns: true), isTrue);
    expect(canAccelerate(_tx('bcrt1qown'), walletSigns: true), isFalse);
  });

  test('a tx the node dropped says so, and can go to the node again or get a higher fee', () {
    final dropped = _tx('bcrt1qext', confirmations: 0)
      ..receivedSatoshi = Int64.ZERO
      ..sentSatoshi = Int64(100000141)
      ..notInMempool = true;
    final droppedIncoming = _tx('bcrt1qown', confirmations: 0)..notInMempool = true;

    for (final tx in [dropped, droppedIncoming]) {
      expect(transactionStatus(tx), 'Not in mempool');
      expect(transactionStatusDetail(tx), 'Not in balance');
      expect(transactionTone(tx), SailStatusTone.error);
      expect(transactionHint(tx), notInMempoolHint);
      expect(canBumpFee(tx, walletSigns: true), tx == dropped);
      expect(canAccelerate(tx, walletSigns: true), isFalse);
      expect(transactionPrimary(tx, walletSigns: true), TransactionPrimary.sendAgain);
    }
    expect(canSendAgain(dropped..abandoned = true), isFalse);
    expect(
      transactionPrimary(
        _tx('bcrt1qext', confirmations: 0)
          ..receivedSatoshi = Int64.ZERO
          ..sentSatoshi = Int64(5),
        walletSigns: true,
      ),
      TransactionPrimary.bumpFee,
    );
  });

  test('the CSV gives the status that the history shows', () {
    final droppedSend = _tx('bcrt1qext', confirmations: 0)
      ..receivedSatoshi = Int64.ZERO
      ..sentSatoshi = Int64(100000000)
      ..feeSats = Int64(141)
      ..notInMempool = true;
    final maturing = _tx('bcrt1qown', confirmations: 7)
      ..immature = true
      ..maturityConfirmations = 101;
    final csv = transactionsCsv([
      droppedSend,
      _tx('bcrt1qown', confirmations: 0)..notInMempool = true,
      _tx('bcrt1qown', confirmations: 0)..abandoned = true,
      _tx('bcrt1qown', confirmations: 0),
      maturing,
      _tx('bcrt1qown'),
    ]).split('\r\n').map((line) => line.split(',')).toList();

    expect(csv.first.sublist(2, 4), ['Type', 'Status']);
    expect(csv.skip(1).map((row) => row.sublist(2, 4)).toList(), [
      ['Sent', 'Not in mempool'],
      ['Received', 'Not in mempool'],
      ['Received', 'Abandoned'],
      ['Received', 'Unconfirmed'],
      ['Received', 'Maturing (7/101)'],
      ['Received', 'Confirmed'],
    ]);
    expect(csv[1].sublist(7, 9), ['-100000141', '141']);
  });

  test('the address cell keeps 10 characters at each end, and the label', () {
    const address = 'bcrt1qhd4cfqjafyun28mpktu3te85pf9njwpu4v5jr5';

    expect(historyAddressText(_tx(address)), middleEllipsis(displayAddress(address), keep: 10));
    expect(
      historyAddressText(_tx(address, label: 'salary')),
      '${middleEllipsis(displayAddress(address), keep: 10)} (salary)',
    );
    expect(historyAddressText(_tx('short')), 'short');
  });

  test('the address cell counts the other addresses of the transaction', () {
    final tx = _tx('second', label: 'rent')
      ..payments.addAll([
        TransactionPayment(address: 'second', amountSats: Int64(2000)),
        TransactionPayment(address: 'first', amountSats: Int64(1000)),
        TransactionPayment(address: 'third', amountSats: Int64(500)),
      ]);

    expect(historyAddressText(tx), 'second (rent) +2');
    expect(historyAddressText(_tx('one')..payments.add(TransactionPayment(address: 'one'))), 'one');
    expect(
      historyAddressText(
        _tx('one')..payments.addAll([TransactionPayment(address: 'one'), TransactionPayment(address: 'one')]),
      ),
      'one',
    );
  });

  test('an empty history names the filter when one hides the rows', () {
    expect(historyEmptyText(filtered: false), 'No transactions yet');
    expect(historyEmptyText(filtered: true), 'No transactions match');
  });

  test('the CSV gives every address of a transaction', () {
    final tx = _tx('second')
      ..payments.addAll([TransactionPayment(address: 'second'), TransactionPayment(address: 'first')]);

    expect(transactionsCsv([tx]).split('\r\n')[1].split(',')[4], 'second; first');
  });

  test('the detail rows and the CSV give an address in the form the cell shows', () {
    const address = 'bcrt1qhd4cfqjafyun28mpktu3te85pf9njwpu4v5jr5';
    final shown = displayAddress(address);
    expect(shown, isNot(address));

    expect(transactionsCsv([_tx(address)]).split('\r\n')[1].split(',')[4], shown);
    expect(shownTransactionAddresses(_tx(address)), [shown]);
  });

  test('a row with no address shows its OP_RETURN text in the cell and the CSV', () {
    final news = _tx('')..opReturnText = 'QA headline';
    final payment = _tx('bcrt1qpaid')..opReturnText = 'qa memo';

    expect(historyAddressText(news), 'OP_RETURN \u00b7 QA headline');
    expect(historyAddressText(payment), 'bcrt1qpaid');
    final csv = transactionsCsv([news, _tx('bcrt1qplain')]).split('\r\n').map((line) => line.split(',')).toList();
    expect(csv[0].last, 'OP_RETURN');
    expect(csv[1].last, 'QA headline');
    expect(csv[2].last, '');
  });

  test('the CSV keeps an OP_RETURN text that starts like a formula as text', () {
    final tx = _tx('')..opReturnText = '=HYPERLINK("x")';

    expect(transactionsCsv([tx]).split('\r\n')[1], endsWith(',"\'=HYPERLINK(""x"")"'));
    expect(csvLiteral('-1'), "'-1");
    expect(csvLiteral('qa memo'), 'qa memo');
  });
}
