import 'dart:io';

import 'package:bitwindow/models/proof_of_funds_report.dart';
import 'package:bitwindow/widgets/proof_of_funds_modal.dart';
import 'package:connectrpc/connect.dart' show Code;
import 'package:fixnum/fixnum.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/mocks/mocks.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _SignCall {
  _SignCall(this.walletId, this.message, this.address);

  final String walletId;
  final String message;
  final String address;
}

class _VerifyCall {
  _VerifyCall(this.address, this.signature, this.signerPublicKey);

  final String address;
  final String signature;
  final String signerPublicKey;
}

class _Wallet extends MockWalletAPI {
  final calls = <_SignCall>[];
  final verifyCalls = <_VerifyCall>[];
  WalletException? verifyError;

  @override
  Future<bool> verifyMessage(
    String walletId,
    String message,
    String signature,
    String address, {
    String signerPublicKey = '',
  }) async {
    verifyCalls.add(_VerifyCall(address, signature, signerPublicKey));
    if (signature == 'not-base64') {
      throw WalletException('decode signature: illegal base64 data', code: Code.invalidArgument);
    }
    if (verifyError != null) {
      throw verifyError!;
    }
    return signerPublicKey == 'pub-$address';
  }

  @override
  Future<SignMessageResponse> signMessage(String walletId, String message, String address) async {
    calls.add(_SignCall(walletId, message, address));
    if (address == 'tb1qnotours') {
      throw WalletException('address is not in the wallet');
    }
    return SignMessageResponse(signature: 'sig-$address', publicKey: 'pub-$address');
  }
}

class _Bitwindow extends MockAPI {
  _Bitwindow() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _wallet = _Wallet();

  @override
  _Wallet get wallet => _wallet;
}

class _OrchestratorWallet implements OrchestratorWalletRPC {
  var utxos = [
    wmpb.UnspentOutput(txid: 'aa', vout: 0, address: 'tb1qours', amountSats: Int64(150000000)),
    wmpb.UnspentOutput(txid: 'aa', vout: 1, address: 'tb1qalsoours', amountSats: Int64(1)),
  ];

  @override
  Future<wmpb.ListUnspentResponse> listUnspent(String walletId) async => wmpb.ListUnspentResponse(utxos: utxos);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _OrchestratorWallet wallet = _OrchestratorWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Bitwindow bitwindow;
  late _Orchestrator orchestrator;
  late Directory dir;

  setUp(() async {
    await GetIt.I.reset();
    dir = await Directory.systemTemp.createTemp('proof_of_funds_test');
    bitwindow = _Bitwindow();
    orchestrator = _Orchestrator();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<EnforcerRPC>(MockEnforcerRPC());
    GetIt.I.registerSingleton<BitcoindConnection>(MockBitcoindConnection());
    GetIt.I.registerSingleton<BitwindowRPC>(bitwindow);
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<WalletReaderProvider>(WalletReaderProvider(dir)..activeWalletId = 'w1');
  });

  tearDown(() async {
    await GetIt.I.reset();
    await dir.delete(recursive: true);
  });

  const header = 'blockchain,txid,vout,address,message,signature,amount,publicKey';

  test('signs each coin with the active wallet and reads the report back', () async {
    final file = '${dir.path}/proof.csv';
    const message = 'I own these coins, signed "today"\nsecond line';

    await ProofOfFundsViewModel().generateProofOfFunds(file, message);

    expect(bitwindow.wallet.calls.map((c) => c.address), ['tb1qours', 'tb1qalsoours']);
    expect(bitwindow.wallet.calls.map((c) => c.walletId).toSet(), {'w1'});
    expect(bitwindow.wallet.calls.map((c) => c.message).toSet(), {message});

    final result = await ProofOfFundsViewModel().verifyProofOfFunds(file);

    expect(bitwindow.wallet.verifyCalls.map((c) => (c.address, c.signature, c.signerPublicKey)), [
      ('tb1qours', 'sig-tb1qours', 'pub-tb1qours'),
      ('tb1qalsoours', 'sig-tb1qalsoours', 'pub-tb1qalsoours'),
    ]);
    expect(result.validCount, 2);
    expect(result.totalCount, 2);
    expect(result.totalBTC, 1.50000001);
  });

  test('stops and writes no file when a coin does not sign', () async {
    orchestrator.wallet.utxos = [
      ...orchestrator.wallet.utxos,
      wmpb.UnspentOutput(txid: 'bb', vout: 3, address: 'tb1qnotours', amountSats: Int64(2000)),
    ];
    final file = '${dir.path}/proof.csv';

    await expectLater(
      ProofOfFundsViewModel().generateProofOfFunds(file, 'hi'),
      throwsA(
        isA<ProofOfFundsException>().having(
          (e) => e.message,
          'message',
          'Could not sign coin bb:3 at tb1qnotours: address is not in the wallet',
        ),
      ),
    );
    expect(File(file).existsSync(), isFalse);
  });

  test('refuses a wallet with no coins', () async {
    orchestrator.wallet.utxos = [];

    await expectLater(
      ProofOfFundsViewModel().generateProofOfFunds('${dir.path}/proof.csv', 'hi'),
      throwsA(isA<ProofOfFundsException>().having((e) => e.message, 'message', 'The wallet has no coins to sign')),
    );
  });

  test('checks each row with the key from the row and counts only valid amounts', () async {
    final file = File('${dir.path}/proof.csv');
    await file.writeAsString(
      [
        header,
        'BTC,aa,0,tb1pours,hi,sig-a,1.5,pub-tb1pours',
        'BTC,bb,1,tb1qours,hi,sig-b,0.5,pub-someone-else',
        'BTC,cc,2,tb1qempty,hi,,0.25,',
        'BTC,dd,0,tb1qbad,hi,not-base64,0.125,pub-tb1qbad',
      ].join('\n'),
    );

    final result = await ProofOfFundsViewModel().verifyProofOfFunds(file.path);

    expect(bitwindow.wallet.verifyCalls.map((c) => (c.address, c.signature, c.signerPublicKey)), [
      ('tb1pours', 'sig-a', 'pub-tb1pours'),
      ('tb1qours', 'sig-b', 'pub-someone-else'),
      ('tb1qbad', 'not-base64', 'pub-tb1qbad'),
    ]);
    expect(result.totalCount, 4);
    expect(result.validCount, 1);
    expect(result.totalBTC, 1.5);
  });

  test('shows an RPC failure as an error, not as an invalid signature', () async {
    final file = File('${dir.path}/proof.csv');
    await file.writeAsString('$header\nBTC,aa,0,tb1pours,hi,sig-a,1.5,pub-tb1pours\n');
    bitwindow.wallet.verifyError = WalletException('connection refused', code: Code.unavailable);

    await expectLater(
      ProofOfFundsViewModel().verifyProofOfFunds(file.path),
      throwsA(
        isA<ProofOfFundsException>().having(
          (e) => e.message,
          'message',
          'Could not check coin aa:0: connection refused',
        ),
      ),
    );
  });

  test('refuses a report with no coins or a broken row', () async {
    final file = File('${dir.path}/proof.csv');
    for (final (text, error) in [
      ('$header\n', 'The report holds no coins'),
      ('$header\nBTC,aa,0,tb1q\n', 'Line 2 has 4 fields, but a row has 8'),
      ('blockchain,txid,address,message,signature,amount,publicKey\n', startsWith('Line 1 is not the header')),
    ]) {
      await file.writeAsString(text);
      await expectLater(
        ProofOfFundsViewModel().verifyProofOfFunds(file.path),
        throwsA(isA<ProofOfFundsException>().having((e) => e.message, 'message', error)),
      );
    }
  });

  testWidgets('shows the full cause when a coin does not sign', (tester) async {
    final txid = 'e46be68ad7e1b343e561fe5a00ae8f866a18341b51470b9902bacb9f39b6a791';
    orchestrator.wallet.utxos = [
      wmpb.UnspentOutput(txid: txid, vout: 0, address: 'tb1qnotours', amountSats: Int64(2000)),
    ];
    final file = '${dir.path}/proof.csv';

    await tester.pumpSailPage(const GenerateReportTab());
    tester.widget<SailTextField>(find.widgetWithText(SailTextField, 'Output File Location')).controller.text = file;
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Generate Proof of Funds Report'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    final error = find.textContaining('Could not sign coin $txid:0 at tb1qnotours: address is not in the wallet');
    expect(error, findsOneWidget);
    expect(
      tester
          .renderObject<RenderParagraph>(find.descendant(of: error, matching: find.byType(RichText)))
          .didExceedMaxLines,
      isFalse,
    );
    expect(File(file).existsSync(), isFalse);
  });
}
