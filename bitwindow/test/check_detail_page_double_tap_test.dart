import 'dart:async';

import 'package:bitwindow/pages/wallet/check_detail_page.dart';
import 'package:bitwindow/providers/check_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as bwpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

const _address = 'bcrt1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';

class _FakeCheckProvider extends ChangeNotifier implements CheckProvider {
  @override
  String? modelError;

  _FakeCheckProvider({this.funded = false});

  final bool funded;
  int sweepCalls = 0;
  int fundCalls = 0;
  final fundCompleter = Completer<String>();

  @override
  List<bwpb.Cheque> checks = [];
  Completer<SweepChequeResult> sweepCompleter = Completer<SweepChequeResult>();

  @override
  Future<bwpb.Cheque> getCheck(int id) async => bwpb.Cheque(
    id: Int64(1),
    derivationIndex: 1,
    address: _address,
    expectedAmountSats: Int64(210000000),
    funded: funded,
    fundedTxids: funded ? ['ab' * 32] : [],
    onCheckSats: Int64(funded ? 210000000 : 0),
    privateKeyWif: funded ? 'cVt4o7BGAig1UXywgGSmARhxMdzP5qvQsxKkSsc1XEkw3tDTQFpy' : null,
  );

  @override
  Future<SweepQuote> quoteSweep(String privateKeyWif) async => SweepQuote(
    privateKeyWif: privateKeyWif,
    destinationAddress: _address,
    preview: SweepPreview(
      address: _address,
      addressKind: bwpb.SweepAddressKind.SWEEP_ADDRESS_KIND_P2WPKH,
      amountSats: 210000000,
      outputCount: 1,
      feeSatPerVbyte: 1,
      feeSats: 110,
      receiveSats: 209999890,
    ),
  );

  @override
  Future<FundQuote> quoteFunding(bwpb.Cheque check) async => FundQuote(
    walletId: 'wallet-1',
    address: check.address,
    amountSats: checkMissingSats(check),
    feeRateSatPerVbyte: 1,
    preview: wmpb.PreviewSendResponse(feeSats: Int64(141)),
  );

  @override
  Future<String> fundCheck(FundQuote quote) {
    fundCalls++;
    return fundCompleter.future;
  }

  @override
  Future<SweepChequeResult> sweepCheck(SweepQuote quote) {
    sweepCalls++;
    return sweepCompleter.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  String address = _address;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestratorWallet implements OrchestratorWalletRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  OrchestratorWalletRPC wallet = _FakeOrchestratorWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  testWidgets('the page shows the fee before Fund with Wallet', (tester) async {
    GetIt.I.registerSingleton<CheckProvider>(_FakeCheckProvider());
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());
    GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator());

    await tester.pumpSailPage(const CheckDetailPage(checkId: 1));
    await tester.pump();
    await tester.pump();

    expect(find.text('To the check'), findsOneWidget);
    expect(find.text('2.10000000 ${activeTicker.symbol}'), findsWidgets);
    expect(find.text('0.00000141 ${activeTicker.symbol}'), findsOneWidget);
    expect(find.text('2.10000141 ${activeTicker.symbol}'), findsOneWidget);
  });

  testWidgets('tapping Fund with Wallet twice sends one transaction', (tester) async {
    GetIt.I.registerSingleton<CheckProvider>(_FakeCheckProvider());
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());
    GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator());

    await tester.pumpSailPage(const CheckDetailPage(checkId: 1));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Fund with Wallet'));
    await tester.tap(find.text('Fund with Wallet'));

    final checks = GetIt.I.get<CheckProvider>() as _FakeCheckProvider;
    expect(checks.fundCalls, 1);
  });

  testWidgets('sweep a cheque once on a double click', (tester) async {
    final checks = _FakeCheckProvider(funded: true);
    GetIt.I.registerSingleton<CheckProvider>(checks);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());
    GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator());

    await tester.pumpSailPage(const CheckDetailPage(checkId: 1));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Sweep Check to Wallet'));
    await tester.tap(find.text('Sweep Check to Wallet'));
    checks.sweepCompleter.completeError(Exception('stop'));
    await tester.pump();

    expect(checks.sweepCalls, 1);
  });

  testWidgets('sweep a cheque again after a sweep error and a new read', (tester) async {
    final checks = _FakeCheckProvider(funded: true);
    GetIt.I.registerSingleton<CheckProvider>(checks);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());
    GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator());

    await tester.pumpSailPage(const CheckDetailPage(checkId: 1));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Sweep Check to Wallet'));
    checks.sweepCompleter.completeError(Exception('electrum down'));
    await tester.pump();
    expect(find.textContaining('Failed to sweep check'), findsOneWidget);

    checks.sweepCompleter = Completer<SweepChequeResult>();
    await tester.tap(find.text('Sweep Check to Wallet'));
    await tester.pump();
    expect(checks.sweepCalls, 1);
    await tester.tap(find.text('Sweep Check to Wallet'));
    checks.sweepCompleter.completeError(Exception('stop'));
    await tester.pump();

    expect(checks.sweepCalls, 2);
  });
}
