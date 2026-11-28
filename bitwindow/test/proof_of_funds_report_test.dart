import 'package:bitwindow/models/proof_of_funds_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const entry = ProofOfFundsEntry(
    txid: 'aa',
    vout: 1,
    address: 'bcrt1qours',
    message: 'I own these coins, "really"\r\nline two æøå 🙂',
    signature: 'sig+/=',
    amountSats: 1,
    publicKey: '02ab',
  );

  test('a message with commas, quotes and line breaks reads back the same', () {
    final text = ProofOfFundsReport.encode([entry, entry]);
    final entries = ProofOfFundsReport.decode(text);

    expect(entries, hasLength(2));
    for (final e in entries) {
      expect(e.txid, 'aa');
      expect(e.vout, 1);
      expect(e.address, 'bcrt1qours');
      expect(e.message, entry.message);
      expect(e.signature, 'sig+/=');
      expect(e.amountSats, 1);
      expect(e.publicKey, '02ab');
    }
  });

  test('writes the amount as BTC with 8 decimals', () {
    final lines = ProofOfFundsReport.encode([
      const ProofOfFundsEntry(
        txid: 'aa',
        vout: 0,
        address: 'a',
        message: 'm',
        signature: 's',
        amountSats: 2100000000000001,
        publicKey: 'p',
      ),
    ]).split('\r\n');

    expect(lines[1], 'BTC,aa,0,a,m,s,21000000.00000001,p');
  });

  test('reads amounts to the satoshi', () {
    String row(String amount) =>
        'blockchain,txid,vout,address,message,signature,amount,publicKey\nBTC,aa,0,a,m,s,$amount,p';

    expect(ProofOfFundsReport.decode(row('50')).single.amountSats, 5000000000);
    expect(ProofOfFundsReport.decode(row('0.1')).single.amountSats, 10000000);
    expect(ProofOfFundsReport.decode(row('48.49999718')).single.amountSats, 4849999718);
    expect(ProofOfFundsReport.decode(row('21000000')).single.amountSats, 2100000000000000);
    for (final bad in ['-1', '1e-8', '0.000000001', 'abc', '', '21000000.00000001', '92233720368.54775808']) {
      expect(
        () => ProofOfFundsReport.decode(row(bad)),
        throwsA(
          isA<ProofOfFundsException>().having((e) => e.message, 'message', 'Line 2 has an invalid amount "$bad"'),
        ),
      );
    }
  });

  test('names the line of a broken row after a quoted line break', () {
    const text =
        'blockchain,txid,vout,address,message,signature,amount,publicKey\n'
        'BTC,aa,0,a,"one\ntwo",s,1,p\n'
        'BTC,bb,x,a,m,s,1,p\n';

    expect(
      () => ProofOfFundsReport.decode(text),
      throwsA(
        isA<ProofOfFundsException>().having((e) => e.message, 'message', 'Line 4 has an invalid output index "x"'),
      ),
    );
  });

  test('refuses a quote with no end', () {
    expect(
      () => ProofOfFundsReport.decode('blockchain,txid,vout,address,message,signature,amount,publicKey\nBTC,aa,0,a,"m'),
      throwsA(isA<ProofOfFundsException>().having((e) => e.message, 'message', 'Line 2 has a quote with no end')),
    );
  });
}
