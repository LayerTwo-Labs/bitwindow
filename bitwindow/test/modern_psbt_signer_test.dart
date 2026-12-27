import 'dart:async';
import 'dart:io';

import 'package:bitwindow/widgets/modern_psbt_signer.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as walletpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'fake_file_picker.dart';
import 'modern_harness.dart';
import 'modern_panel_host.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

const _psbt =
    'cHNidP8BAHECAAAAAfrxs4O1d0Fw5EbFFqHZ9aOjCXx5s2pPYl5wL9QcF2u6AAAAAAD9////AoCWmAAAAAAAFgAUdBPeN7LqUbDX2iYcJ+JkHLvS4bbYxdQXAAAAABYAFM8A+FQwFOsNOo+uKP0jlUk25DxZAAAAAAAAAAA=';
const _paid = 'bc1qmx0hrtdrmsx54zqmkl4hs8mpc4lqyw76vme2vd';
const _change = 'bc1q7v4k2hrtdrmsx54zqmkl4hs8mpc4lqyw7q9ttj';

class _Wallet implements OrchestratorWalletRPC {
  final decodes = <(String, String)>[];
  final combined = <List<String>>[];
  final broadcasts = <(String, String)>[];
  Completer<String>? sending;
  Completer<void>? decoding;
  Object? error;
  String warning = '';
  int payments = 1;

  @override
  Future<DecodedTransaction> decodeTransaction({
    required String input,
    String walletId = '',
    String blockHash = '',
    bool checkOwnership = false,
  }) async {
    decodes.add((input, walletId));
    await decoding?.future;
    if (error case final error?) {
      throw error;
    }
    return DecodedTransaction(
      form: wmpb.DecodedForm.DECODED_FORM_PSBT,
      isPsbt: true,
      signedInputs: 1,
      hasFee: true,
      hasTotalInput: true,
      changeOutputIndexes: {0},
      details: walletpb.GetTransactionDetailsResponse(
        warningMessage: warning,
        inputs: [for (var i = 0; i < 2; i++) walletpb.TransactionInput(index: i, prevTxid: 'aa' * 32)],
        outputs: [
          walletpb.TransactionOutput(index: 0, valueSats: Int64(12000000), address: _change),
          for (var i = 1; i <= payments; i++)
            walletpb.TransactionOutput(index: i, valueSats: Int64(25000000), address: _paid),
        ],
        feeSats: Int64(410),
        vsizeVbytes: 137,
        feeRateSatVb: 3,
      ),
    );
  }

  @override
  Future<String> combinePsbt({required List<String> psbtsBase64}) async {
    combined.add(psbtsBase64);
    return 'combined';
  }

  @override
  Future<String> finalizePsbt({required String psbtBase64}) async => 'raw';

  @override
  Future<String> broadcastTransaction({required String walletId, required String txHex}) {
    broadcasts.add((walletId, txHex));
    return (sending = Completer()).future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  _Orchestrator(this.wallet);

  @override
  final OrchestratorWalletRPC wallet;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Wallet wallet;
  late FakeFilePicker picker;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    registerWalletFakes();
    wallet = _Wallet();
    GetIt.I
      ..unregister<OrchestratorRPC>()
      ..registerSingleton<OrchestratorRPC>(_Orchestrator(wallet));
    picker = FakeFilePicker.install();
  });

  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> show(WidgetTester tester, {String at = ''}) => pumpModernPanel(tester, showPsbtSigner, at: at);

  Future<void> toImport(WidgetTester tester) async {
    await show(tester);
    await typeModern(tester, 'psbt_signer_text', _psbt);
    await tapModern(tester, modernButton('Sign with External Signer'));
    await tapModern(tester, modernButton('Next: Import Signed'));
  }

  for (final at in panelSizes.keys) {
    testWidgets('a pasted PSBT shows what it pays$at', (tester) async {
      await show(tester, at: at);
      await modernShot('psbt_empty$at');
      await typeModern(tester, 'psbt_signer_text', '  ${_psbt.substring(0, 40)}\n${_psbt.substring(40)}');

      expect(wallet.decodes, [(_psbt, GetIt.I.get<WalletReaderProvider>().activeWalletId)]);
      expect(find.text('1 of 2 inputs signed'), findsOneWidget);
      expect(find.text(_paid), findsOneWidget, reason: 'the user reads the full address before a signature');
      expect(find.textContaining('3.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('psbt_review$at');
    });
  }

  testWidgets('more than one payment shows the amount of each, and the warning shows', (tester) async {
    wallet
      ..payments = 2
      ..warning = 'This transaction pays a high fee';
    await show(tester);
    await typeModern(tester, 'psbt_signer_text', _psbt);

    expect(find.text('Pays'), findsNWidgets(2));
    expect(find.textContaining(_paid), findsNWidgets(2));
    expect(find.text('This transaction pays a high fee'), findsOneWidget);
    await modernShot('psbt_payments');
  });

  testWidgets('text that is no PSBT, and a PSBT that does not decode, start no signer', (tester) async {
    await show(tester);
    await tapModern(tester, modernButton('Sign with External Signer'));
    expect(find.text('Paste an unsigned PSBT first'), findsOneWidget);

    await typeModern(tester, 'psbt_signer_text', 'aGVsbG8gd29ybGQ=');
    await tapModern(tester, modernButton('Sign with External Signer'));
    expect(find.text('Not a valid base64 PSBT'), findsOneWidget);

    wallet.error = Exception('bad bytes');
    await typeModern(tester, 'psbt_signer_text', _psbt);
    await tapModern(tester, modernButton('Sign with External Signer'));
    expect(find.textContaining('Could not read the PSBT'), findsOneWidget);
    expect(key('psbt_export_panel'), findsNothing);
  });

  testWidgets('another wallet reads the same PSBT again', (tester) async {
    await show(tester);
    await typeModern(tester, 'psbt_signer_text', _psbt);
    final reader = GetIt.I.get<WalletReaderProvider>() as FakeWallets;
    reader
      ..activeWalletId = 'w9'
      ..notifyListeners();
    await settleModern(tester);

    expect(wallet.decodes.last, (_psbt, 'w9'));
    expect(key('psbt_signer_panel'), findsOneWidget);
  });

  testWidgets('a second tap during the check starts one signer', (tester) async {
    await show(tester);
    wallet.decoding = Completer();
    await typeModern(tester, 'psbt_signer_text', _psbt);
    final typed = wallet.decodes.length;
    await tester.tap(modernButton('Sign with External Signer'));
    await tester.pump();
    await tester.tap(modernButton('Sign with External Signer'), warnIfMissed: false);
    await tester.pump();
    wallet.decoding!.complete();
    await tester.pumpAndSettle();
    expect(wallet.decodes, hasLength(typed + 1));
    await tapModern(tester, key('modern_panel_back'));
    expect(find.text('Sign with External Signer'), findsOneWidget, reason: 'one export step');
  });

  testWidgets('the export step copies and saves the PSBT, and Back keeps it', (tester) async {
    await show(tester);
    await typeModern(tester, 'psbt_signer_text', _psbt);
    await tapModern(tester, modernButton('Sign with External Signer'));
    await modernShot('psbt_export');

    await tapModern(tester, find.text('Save .psbt'));
    expect(picker.saved.keys.single, endsWith('.psbt'));
    expect(picker.saved.values.single, startsWith('psbt'));
    expect(find.text('Copy Base64'), findsOneWidget);

    await tapModern(tester, key('modern_panel_back'));
    expect(find.text('1 of 2 inputs signed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a signed PSBT broadcasts for the wallet of the start, and holds the panel', (tester) async {
    await toImport(tester);
    await modernShot('psbt_import');
    await tapModern(tester, modernButton('Confirm Signed'));
    expect(find.text('Provide the signed PSBT first'), findsOneWidget);
    await typeModern(tester, 'psbt_signed_text', 'nope');
    await tapModern(tester, modernButton('Confirm Signed'));
    expect(find.text('Not a valid base64 PSBT'), findsOneWidget);
    expect(wallet.broadcasts, isEmpty);

    final walletId = GetIt.I.get<WalletReaderProvider>().activeWalletId;
    await typeModern(tester, 'psbt_signed_text', _psbt);
    await tapModern(tester, modernButton('Confirm Signed'));
    expect(wallet.broadcasts, [(walletId, 'raw')]);
    expect(tester.widget<ModernPanel>(key('psbt_import_panel')).busy, isTrue);
    await tester.tap(key('modern_panel_back').last);
    await settleModern(tester);
    expect(key('psbt_import_panel'), findsOneWidget);

    wallet.sending!.complete('77d0${'0' * 56}a9e4');
    await settleModern(tester);
    expect(key('psbt_import_panel'), findsNothing);
    expect(find.text('Broadcast'), findsOneWidget);
    expect(find.text('TXID'), findsOneWidget);
    expect(find.text('1 of 2 inputs signed'), findsNothing);
    await modernShot('psbt_broadcast');
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a failed broadcast shows the error and keeps the signed PSBT', (tester) async {
    await toImport(tester);
    await typeModern(tester, 'psbt_signed_text', _psbt);
    await tapModern(tester, modernButton('Confirm Signed'));
    wallet.sending!.completeError(Exception('min relay fee not met'));
    await settleModern(tester);

    expect(find.textContaining('Failed to broadcast'), findsOneWidget);
    expect(modernButtonOn(tester, 'Confirm Signed'), isTrue);
    expect(find.text(_psbt), findsOneWidget);
  });

  testWidgets('a signed file fills the field, and a broken file shows its error', (tester) async {
    final dir = Directory.systemTemp.createTempSync('psbt');
    addTearDown(() => dir.deleteSync(recursive: true));
    picker.pick = File('${dir.path}/signed.psbt')..writeAsStringSync('$_psbt\n');
    await toImport(tester);
    await tapFile(tester, find.text('Load from File'), find.text(_psbt));

    picker.pick = File('${dir.path}/none.psbt');
    await tapFile(tester, find.text('Load from File'), find.textContaining('Could not read file'));
    expect(find.text(_psbt), findsOneWidget);
  });
}
