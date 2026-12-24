import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

final _deposit = 'd' * 64;
final _payment = 'e' * 64;

wmpb.TransactionEntry _entry(
  String txid,
  int vout,
  int amountSats, {
  double fee = 0,
  String address = '',
  int confirmations = 1,
}) => wmpb.TransactionEntry(
  txid: txid,
  vout: vout,
  address: address,
  category: amountSats < 0 ? 'send' : 'receive',
  amountSats: Int64(amountSats),
  fee: fee,
  confirmations: confirmations,
  blockTime: Int64(1700000000),
);

void main() {
  test('a replaced transaction names the one in its place, and drops its row', () {
    final entries = [
      _entry('a' * 64, 0, -50000, confirmations: -1)..replacementTxid = 'b' * 64,
      _entry('b' * 64, 0, -50000),
      _entry('c' * 64, 0, 20000),
    ];

    expect(replacementsFromEntries(entries), {'a' * 64: 'b' * 64});
    expect(walletTransactionsFromEntries(entries, {}).map((tx) => tx.txid), unorderedEquals(['b' * 64, 'c' * 64]));
  });

  test('a bump from outside the app keeps the note of the replaced send', () {
    final rows = walletTransactionsFromEntries(
      [
        _entry('a' * 64, 0, -50000, confirmations: 0)
          ..replacedByTxid = true
          ..replacementTxid = 'b' * 64,
        _entry('b' * 64, 0, -50000, confirmations: 0),
      ],
      {'a' * 64: 'Rent'},
    );

    expect(rows.single.txid, 'b' * 64);
    expect(rows.single.note, 'Rent');
  });

  test('the note follows a chain of replacements after the last one confirms', () {
    final rows = walletTransactionsFromEntries(
      [
        _entry('a' * 64, 0, -50000, confirmations: -1)..replacementTxid = 'c' * 64,
        _entry('b' * 64, 0, -50000, confirmations: -1)..replacementTxid = 'c' * 64,
        _entry('c' * 64, 0, -50000),
      ],
      {'a' * 64: 'Rent'},
    );

    expect(rows.single.note, 'Rent');
  });

  test('the note of a payment that its sender replaced stays after the replacement confirms', () {
    final rows = walletTransactionsFromEntries(
      [_entry('b' * 64, 0, 40000000)..replacedTxids.add('a' * 64)],
      {'a' * 64: 'Rent from Alice'},
    );

    expect(rows.single.note, 'Rent from Alice');
  });

  test('a replacement with a note of its own keeps it, also an empty one', () {
    final replaced = _entry('a' * 64, 0, -50000, confirmations: -1)..replacementTxid = 'b' * 64;
    final entries = [replaced, _entry('b' * 64, 0, -50000)];

    expect(
      walletTransactionsFromEntries(entries, {'a' * 64: 'Rent', 'b' * 64: 'Rent, faster'}).single.note,
      'Rent, faster',
    );
    expect(walletTransactionsFromEntries(entries, {'a' * 64: 'Rent', 'b' * 64: ''}).single.note, '');
  });

  test('the nearest note in a chain of replacements wins', () {
    final replacements = {'a': 'b', 'b': 'c'};

    expect(notesThroughReplacements({'a': 'Rent', 'b': 'Rent, more'}, replacements)['c'], 'Rent, more');
    expect(notesThroughReplacements({'b': 'Rent, more', 'a': 'Rent'}, replacements)['c'], 'Rent, more');
    expect(notesThroughReplacements({'a': 'Rent', 'b': ''}, replacements)['c'], '');
  });

  test('after the last bump confirms, the note of the newest replaced send wins', () {
    final replacements = {'a': 'c', 'b': 'c'};
    final times = {'a': Int64(100), 'b': Int64(200), 'c': Int64(300)};

    expect(
      notesThroughReplacements({'b': 'Rent, more', 'a': 'Rent'}, replacements, times: times)['c'],
      'Rent, more',
    );
    expect(notesThroughReplacements({'a': 'Rent', 'b': 'Rent, more'}, replacements, times: times)['c'], 'Rent, more');
    expect(notesThroughReplacements({'b': '', 'a': 'Rent'}, replacements, times: times)['c'], '');
  });

  test('replacements that run in a circle end', () {
    expect(notesThroughReplacements({'a': 'Rent'}, {'a': 'b', 'b': 'a'}), {'a': 'Rent', 'b': 'Rent'});
  });

  test('a deposit with two outputs gives one row', () {
    final deposit = wmpb.SidechainDeposit(txid: _deposit, slot: 9, destination: 'QAdeposit1');
    final rows = walletTransactionsFromEntries([
      _entry(_deposit, 0, -150000000, fee: -0.00000374)..sidechainDeposit = deposit,
      _entry(_deposit, 1, 0, fee: -0.00000374)..sidechainDeposit = deposit,
    ], {});

    expect(rows, hasLength(1));
    expect(rows.single.sentSatoshi, Int64(150000000));
    expect(rows.single.receivedSatoshi, Int64.ZERO);
    expect(rows.single.feeSats, Int64(374));
    expect(rows.single.address, 'QAdeposit1');
    expect(rows.single.depositRequest.slot, 9);
  });

  test('a payment to two addresses gives one row with the sum', () {
    final rows = walletTransactionsFromEntries(
      [
        _entry(_payment, 0, -1000, fee: -0.00000200, address: 'first'),
        _entry(_payment, 1, -2000, fee: -0.00000200, address: 'second'),
      ],
      {_payment: 'rent'},
    );

    expect(rows, hasLength(1));
    expect(rows.single.sentSatoshi, Int64(3000));
    expect(rows.single.feeSats, Int64(200));
    expect(rows.single.address, 'second');
    expect(rows.single.payments.map((p) => (p.address, p.amountSats.toInt())), [('second', 2000), ('first', 1000)]);
    expect(rows.single.note, 'rent');
  });

  test('a send names what it pays to others, not its own outputs', () {
    final rows = walletTransactionsFromEntries([
      _entry(_payment, 2, -20000, fee: -0.00000344, address: 'own'),
      _entry(_payment, 2, 20000, address: 'own')..label = 'savings',
      _entry(_payment, 1, -10000, fee: -0.00000344, address: 'shop'),
    ], {});

    expect(rows.single.address, 'shop');
    expect(rows.single.addressLabel, '');
    expect(rows.single.payments.map((p) => p.address), ['shop']);
    expect(rows.single.sentSatoshi - rows.single.receivedSatoshi, Int64(10000));
  });

  test('a transfer inside the wallet names its own output', () {
    final rows = walletTransactionsFromEntries([
      _entry(_payment, 1, -50000000, fee: -0.00000282, address: 'own'),
      _entry(_payment, 1, 50000000, address: 'own')..label = 'savings',
    ], {});

    expect(rows.single.address, 'own');
    expect(rows.single.addressLabel, 'savings');
    expect(rows.single.payments.single.amountSats, Int64(50000000));
  });

  test('a payment to two wallet addresses names both', () {
    final rows = walletTransactionsFromEntries([
      _entry(_payment, 0, 10000000, address: 'first'),
      _entry(_payment, 1, 20000000, address: 'second'),
    ], {});

    expect(rows.single.receivedSatoshi, Int64(30000000));
    expect(rows.single.payments.map((p) => p.address), ['second', 'first']);
  });

  test('an output with no address is no payment', () {
    final rows = walletTransactionsFromEntries([_entry(_payment, 0, 0, fee: -0.00000200)..category = 'send'], {});

    expect(rows.single.address, '');
    expect(rows.single.payments, isEmpty);
    expect(rows.single.feeSats, Int64(200));
  });

  test('a transaction the wallet abandoned gives an abandoned row', () {
    final rows = walletTransactionsFromEntries([
      _entry(_payment, 0, -1000, fee: -0.00000200, confirmations: 0),
      _entry(_payment, 1, -2000, fee: -0.00000200, confirmations: 0)..abandoned = true,
      _entry(_deposit, 0, 5000, confirmations: 0),
    ], {});

    expect({for (final tx in rows) tx.txid: tx.abandoned}, {_payment: true, _deposit: false});
  });

  test('a transaction the node dropped gives a row not in the mempool', () {
    final rows = walletTransactionsFromEntries([
      _entry(_payment, 0, -1000, fee: -0.00000200, confirmations: 0)..notInMempool = true,
      _entry(_payment, 1, 2000, confirmations: 0)..notInMempool = true,
      _entry(_deposit, 0, 5000, confirmations: 0),
    ], {});

    expect({for (final tx in rows) tx.txid: tx.notInMempool}, {_payment: true, _deposit: false});
  });

  test('a coinbase row stays a coinbase after it matures', () {
    final maturing = 'a' * 64;
    final mature = 'b' * 64;
    final rows = walletTransactionsFromEntries([
      _entry(maturing, 0, 5000, confirmations: 10)..category = 'immature',
      _entry(mature, 0, 5000, confirmations: 150)..category = 'generate',
      _entry(_deposit, 0, 5000),
    ], {});

    expect({for (final tx in rows) tx.txid: tx.coinbase}, {maturing: true, mature: true, _deposit: false});
    expect({for (final tx in rows) tx.txid: tx.immature}, {maturing: true, mature: false, _deposit: false});
  });

  test('each txid keeps its own row', () {
    final rows = walletTransactionsFromEntries([
      _entry(_deposit, 0, 5000),
      _entry(_payment, 0, -1000),
    ], {});

    expect(rows.map((tx) => tx.txid), unorderedEquals([_deposit, _payment]));
  });

  test('blocks of one second list the newest block first', () {
    final rows = walletTransactionsFromEntries([
      _entry('a' * 64, 0, 5000, confirmations: 3),
      _entry('b' * 64, 0, 5000, confirmations: 1),
      _entry('c' * 64, 0, 5000, confirmations: 2),
    ], {});

    expect(rows.map((tx) => tx.confirmations), [1, 2, 3]);
  });

  test('a row gives the block height and the confirmations apart', () {
    final rows = walletTransactionsFromEntries([_entry(_payment, 0, 5000, confirmations: 3)..blockHeight = 102], {});

    expect(rows.single.confirmationTime.height, 102);
    expect(rows.single.confirmations, 3);
  });

  test('a failed parallel read names the read that failed', () async {
    Object? caught;
    try {
      await (Future<int>.value(1), Future<int>.error(Exception('connection refused'))).wait;
    } catch (e) {
      caught = e;
    }

    expect(readFailure(caught!).toString(), 'Exception: connection refused');
    expect(readFailure(StateError('down')).toString(), 'Bad state: down');
  });

  test('every row but a BMM bid and a deposit asks for its OP_RETURN text', () {
    final news = 'c' * 64;
    final bid = 'f' * 64;
    final deposit = wmpb.SidechainDeposit(txid: _deposit, slot: 9, destination: 'QAdeposit1');
    final entries = [
      _entry(news, 0, 0, fee: -0.00003591)..category = 'send',
      _entry(news, 1, -3000, fee: -0.00003591, address: 'change'),
      _entry(bid, 0, 0)
        ..category = 'send'
        ..bmmBid = wmpb.BmmBid(slot: 9),
      _entry(_deposit, 1, 0)
        ..category = 'send'
        ..sidechainDeposit = deposit,
      _entry(_payment, 0, -1000, address: 'first'),
      _entry('a' * 64, 0, 5000, address: 'mine'),
    ];

    expect(opReturnTxids(entries), [news, _payment, 'a' * 64]);
  });

  test('a new frame keeps the OP_RETURN text of a row', () {
    final news = 'c' * 64;
    final entries = [_entry(news, 0, 0, fee: -0.00003591, confirmations: 0)..category = 'send'];
    final rows = walletTransactionsFromEntries(entries, {}, opReturnTexts: {news: 'QA headline'});
    expect(rows.single.opReturnText, 'QA headline');
    expect(rows.single.address, isEmpty);

    final mined = [_entry(news, 0, 0, fee: -0.00003591)..category = 'send'];
    final merged = mergeNewestTransactions(rows, mined)!;
    expect(merged.single.confirmations, 1);
    expect(merged.single.opReturnText, 'QA headline');
  });
}
