import 'dart:async';
import 'dart:io';

import 'package:bitwindow/widgets/modern_proof_of_funds.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as walletpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'fake_file_picker.dart';
import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_panel_host.dart';
import 'test_utils.dart';

const _good = 'bc1qmx0hrtdrmsx54zqmkl4hs8mpc4lqyw76vme2vd';
const _bad = 'bc1q7v4k2hrtdrmsx54zqmkl4hs8mpc4lqyw7q9ttj';

class _Signer extends MockWalletAPI {
  final messages = <String>[];
  Completer<void>? gate;

  @override
  Future<walletpb.SignMessageResponse> signMessage(String walletId, String message, String address) async {
    messages.add(message);
    await gate?.future;
    return walletpb.SignMessageResponse(signature: 'sig-$address', publicKey: 'pub-$address');
  }

  @override
  Future<bool> verifyMessage(
    String walletId,
    String message,
    String signature,
    String address, {
    String signerPublicKey = '',
  }) async => address == _good;
}

class _Bitwindow extends FakeBitwindow {
  @override
  final _Signer wallet = _Signer();
}

class _Coins implements OrchestratorWalletRPC {
  List<wmpb.UnspentOutput> utxos = [
    wmpb.UnspentOutput(txid: 'aa' * 32, vout: 0, address: _good, amountSats: Int64(150000000)),
    wmpb.UnspentOutput(txid: 'bb' * 32, vout: 1, address: _bad, amountSats: Int64(25000000)),
  ];

  @override
  Future<wmpb.ListUnspentResponse> listUnspent(String walletId) async => wmpb.ListUnspentResponse(utxos: utxos);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Coins wallet = _Coins();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Signer signer;
  late _Coins coins;
  late FakeFilePicker picker;
  late Directory dir;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final bitwindow = _Bitwindow();
    final orchestrator = _Orchestrator();
    signer = bitwindow.wallet;
    coins = orchestrator.wallet;
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(bitwindow)
      ..registerSingleton<OrchestratorRPC>(orchestrator);
    dir = Directory.systemTemp.createTempSync('proof');
    addTearDown(() => dir.deleteSync(recursive: true));
    picker = FakeFilePicker.install()..directory = dir;
  });

  Finder file(String label) => find.byKey(ValueKey('proof_file_$label'));

  for (final at in panelSizes.keys) {
    testWidgets('a report saves, then verifies$at', (tester) async {
      await pumpModernPanel(tester, showProofOfFunds, at: at);
      await modernShot('proof_start$at');
      await tapFile(tester, file('Save To'), find.textContaining('.csv'));
      await tapFile(tester, modernButton('Generate Report'), find.text('Report Saved'));

      final report = dir.listSync().single as File;
      expect(signer.messages, hasLength(2));
      expect(signer.messages.toSet().single, matches(RegExp(r'^[0-9A-F]{16}$')));
      expect(find.text('Report Saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('proof_generated$at');

      picker.pick = report;
      await tapModern(tester, find.byKey(const ValueKey('pill_Verify')));
      await tapFile(tester, file('Report'), find.textContaining('.csv'));
      await tapFile(tester, modernButton('Verify Report'), find.text('Some Signatures Failed'));
      expect(find.text('Some Signatures Failed'), findsOneWidget);
      expect(find.text('1 of 2 signatures verified'), findsOneWidget);
      expect(find.text('Valid'), findsOneWidget);
      expect(find.text('Invalid'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('proof_verified$at');
    });
  }

  testWidgets('the coin rows of a report fit large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpModernPanel(tester, showProofOfFunds, at: '');
    await tapFile(tester, file('Save To'), find.textContaining('.csv'));
    await tapFile(tester, modernButton('Generate Report'), find.text('Report Saved'));
    picker.pick = dir.listSync().single as File;
    await tapModern(tester, find.byKey(const ValueKey('pill_Verify')));
    await tapFile(tester, file('Report'), find.textContaining('.csv'));
    await tapFile(tester, modernButton('Verify Report'), find.text('Some Signatures Failed'));
    expect(find.text('Valid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no file and a long message stop the report', (tester) async {
    await pumpModernPanel(tester, showProofOfFunds);
    await tapModern(tester, modernButton('Generate Report'));
    expect(find.text('Please select a file location'), findsOneWidget);

    await tapFile(tester, file('Save To'), find.textContaining('.csv'));
    await tapModern(tester, find.byKey(const ValueKey('proof_random')));
    await typeModern(tester, 'proof_message', 'a' * 1001);
    expect(find.text('1001/1000'), findsOneWidget);
    await tapModern(tester, modernButton('Generate Report'));
    expect(find.text('Message must be 1000 characters or fewer'), findsOneWidget);
    expect(signer.messages, isEmpty);
    await modernShot('proof_message');

    await tapModern(tester, find.byKey(const ValueKey('pill_Verify')));
    await tapModern(tester, modernButton('Verify Report'));
    expect(find.text('Please select a file to verify'), findsOneWidget);
  });

  testWidgets('the progress shows, and the button waits', (tester) async {
    signer.gate = Completer();
    await pumpModernPanel(tester, showProofOfFunds);
    await tapFile(tester, file('Save To'), find.textContaining('.csv'));
    await tapFile(tester, modernButton('Generate Report'), find.text('Signing UTXO 1 of 2...'));
    expect(find.text('Signing UTXO 1 of 2...'), findsOneWidget);
    expect(modernButtonOn(tester, 'Generate Report'), isFalse);
    await modernShot('proof_progress');
    signer.gate!.complete();
    await waitFor(tester, find.text('Report Saved'));
    expect(find.text('Report Saved'), findsOneWidget);
  });

  testWidgets('a wallet with no coins shows the error', (tester) async {
    coins.utxos = [];
    await pumpModernPanel(tester, showProofOfFunds);
    await tapFile(tester, file('Save To'), find.textContaining('.csv'));
    await tapFile(tester, modernButton('Generate Report'), find.textContaining('no coins to sign'));
    expect(find.textContaining('The wallet has no coins to sign'), findsOneWidget);
    expect(dir.listSync(), isEmpty);
  });
}
