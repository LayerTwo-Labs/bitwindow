import 'dart:async';

import 'package:bitwindow/providers/check_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'mocks/api_mock.dart';

const _txid = 'aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11';

Cheque _check({
  bool funded = false,
  int? actual,
  List<String> txids = const [],
  String? swept,
  int cashed = 0,
  int? onCheck,
  bool sweepConfirmed = false,
}) => Cheque(
  id: Int64(1),
  address: 'bcrt1qcheck',
  expectedAmountSats: Int64(1000),
  funded: funded,
  actualAmountSats: actual == null ? null : Int64(actual),
  fundedTxids: txids,
  privateKeyWif: funded ? 'cWif' : null,
  sweptTxid: swept,
  cashedSats: Int64(cashed),
  onCheckSats: Int64(onCheck ?? (swept == null ? (actual ?? 0) - cashed : 0)),
  sweepConfirmed: sweepConfirmed,
);

class _WalletAPI extends MockWalletAPI {
  List<Cheque> cheques = [];
  int listCalls = 0;
  Cheque? chain;
  Object? chainError;
  List<Cheque>? afterChainRead;
  final chainReads = <int>[];
  final pendingLists = <String, Completer<List<Cheque>>>{};
  final pendingKeys = <String, Completer<void>>{};
  Object? deleteError;
  Object? sweepError;
  String? previewDestination;
  (String, String, int)? sweep;

  @override
  Future<SweepPreview> previewSweep(
    String privateKeyWif, {
    int feeSatPerVbyte = 0,
    String destinationAddress = '',
  }) async {
    previewDestination = destinationAddress;
    return SweepPreview(
      address: 'bcrt1qcheck',
      addressKind: SweepAddressKind.SWEEP_ADDRESS_KIND_P2WPKH,
      amountSats: 1000,
      outputCount: 1,
      feeSatPerVbyte: 3,
      feeSats: 330,
      receiveSats: 670,
    );
  }

  @override
  Future<SweepChequeResult> sweepCheque(
    String walletId,
    String privateKeyWif,
    String destinationAddress,
    int feeSatPerVbyte,
  ) async {
    sweep = (privateKeyWif, destinationAddress, feeSatPerVbyte);
    if (sweepError != null) {
      throw sweepError!;
    }
    return SweepChequeResult(txid: 'sweep', amountSats: 1000, receiveSats: 780);
  }

  @override
  Future<ListChequesResponse> listCheques(String walletId) async {
    listCalls++;
    final pending = pendingLists[walletId];
    return ListChequesResponse(cheques: pending == null ? cheques : await pending.future);
  }

  @override
  Future<CreateChequeResponse> createCheque(String walletId, int expectedAmountSats) async {
    await pendingKeys[walletId]?.future;
    return CreateChequeResponse(id: Int64(9));
  }

  @override
  Future<Cheque> getCheque(String walletId, int id) async => Cheque(id: Int64(id));

  @override
  Future<void> deleteCheque(String walletId, int id) async {
    if (deleteError != null) {
      throw deleteError!;
    }
  }

  @override
  Future<CheckChequeFundingResponse> checkChequeFunding(String walletId, int id) async {
    chainReads.add(id);
    if (chainError != null) {
      throw chainError!;
    }
    cheques = afterChainRead ?? cheques;
    return CheckChequeFundingResponse(cheque: chain ?? cheques.firstWhere((check) => check.id.toInt() == id));
  }
}

class _OrchestratorWallet implements OrchestratorWalletRPC {
  int addresses = 0;
  double? estimate;
  final estimateTargets = <int>[];
  ({Map<String, int> destinations, double? rate})? previewed;
  ({Map<String, int> destinations, double? rate, int? fixedFee, List<String> inputs})? sent;

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) async {
    estimateTargets.add(confTarget);
    return estimate;
  }

  @override
  Future<wmpb.PreviewSendResponse> previewSend({
    required String walletId,
    required Map<String, int> destinations,
    double? feeRateSatPerVbyte,
    int? fixedFeeSats,
    bool subtractFeeFromAmount = false,
    String subtractFeeFromAddress = '',
    bool notificationOnly = false,
    List<UnspentOutput>? requiredInputs,
    wmpb.CoinOrder coinOrder = wmpb.CoinOrder.COIN_ORDER_UNSPECIFIED,
  }) async {
    previewed = (destinations: destinations, rate: feeRateSatPerVbyte);
    return wmpb.PreviewSendResponse(
      feeSats: Int64(((feeRateSatPerVbyte ?? 0) * 141).ceil()),
      vsizeVbytes: Int64(141),
      inputs: [wmpb.UnspentOutput(txid: 'cc' * 32, vout: 1, amountSats: Int64(5000))],
    );
  }

  @override
  Future<wmpb.SendTransactionResponse> sendTransaction({
    required String walletId,
    required Map<String, int> destinations,
    double? feeRateSatPerVbyte,
    int? fixedFeeSats,
    bool subtractFeeFromAmount = false,
    String subtractFeeFromAddress = '',
    String? opReturnMessage,
    String? opReturnHex,
    List<UnspentOutput>? requiredInputs,
    UnspentOutput? notificationInput,
    bool allowReplay = false,
  }) async {
    sent = (
      destinations: destinations,
      rate: feeRateSatPerVbyte,
      fixedFee: fixedFeeSats,
      inputs: [for (final input in requiredInputs ?? <UnspentOutput>[]) input.output],
    );
    return wmpb.SendTransactionResponse(txid: 'fund');
  }

  @override
  Future<wmpb.GetNewAddressResponse> getNewAddress(String walletId, {wmpb.AddressType? addressType}) async =>
      wmpb.GetNewAddressResponse(address: 'bcrt1qnew${++addresses}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _OrchestratorWallet wallet = _OrchestratorWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BitwindowRPC implements BitwindowRPC {
  @override
  final _WalletAPI wallet = _WalletAPI();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  void switchTo(String id) {
    activeWalletId = id;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SyncProvider extends ChangeNotifier implements SyncProvider {
  @override
  bool get isSynced => false;

  @override
  SyncInfo? chainSourceSyncInfo;

  void showChainTip(double height) {
    chainSourceSyncInfo = SyncInfo(progressCurrent: height, progressGoal: height, lastBlockAt: null);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LightNodeMode implements NodeModeProvider {
  @override
  bool get needsChoice => false;

  @override
  bool get isFull => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _WalletAPI wallet;
  late _SyncProvider sync;
  late _WalletReader reader;

  setUp(() async {
    await GetIt.I.reset();
    final rpc = _BitwindowRPC();
    wallet = rpc.wallet;
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    reader = _WalletReader();
    GetIt.I.registerSingleton<WalletReaderProvider>(reader);
    sync = _SyncProvider();
    GetIt.I.registerSingleton<SyncProvider>(sync);
  });

  tearDown(() => GetIt.I.reset());

  test('the poll shows the check that the chain read returns', () {
    fakeAsync((async) {
      wallet.cheques = [
        _check(actual: 600, txids: [_txid]),
      ];
      final provider = CheckProvider();
      async.flushMicrotasks();
      final lists = wallet.listCalls;

      wallet.chain = _check(funded: true, actual: 1000, txids: [_txid, 'bb22'], cashed: 400);
      async.elapse(const Duration(seconds: 6));

      final check = provider.checks.single;
      expect(check.actualAmountSats, Int64(1000));
      expect(check.cashedSats, Int64(400));
      expect(check.onCheckSats, Int64(600));
      expect(wallet.listCalls, lists);
      provider.dispose();
    });
  });

  test('a new chain tip in light mode refreshes a swept check', () {
    fakeAsync((async) {
      GetIt.I.registerSingleton<NodeModeProvider>(_LightNodeMode());
      wallet.cheques = [
        _check(actual: 800, txids: [_txid], swept: 'swept'),
      ];
      final provider = CheckProvider();
      async.flushMicrotasks();
      sync.showChainTip(100);
      async.flushMicrotasks();
      expect(provider.checks.single.sweptTxid, 'swept');

      wallet.afterChainRead = [
        _check(actual: 700, txids: ['new-payment']),
      ];
      sync.showChainTip(101);
      async.flushMicrotasks();

      expect(provider.checks.single.sweptTxid, isEmpty);
      expect(provider.checks.single.actualAmountSats, Int64(700));
      final reads = wallet.chainReads.length;

      sync.showChainTip(101);
      async.flushMicrotasks();
      expect(wallet.chainReads, hasLength(reads));
      provider.dispose();
    });
  });

  test('a late check list of the last wallet does not show in the next wallet', () {
    fakeAsync((async) {
      final late = wallet.pendingLists['wallet-1'] = Completer();
      final provider = CheckProvider();
      async.flushMicrotasks();

      wallet.cheques = [Cheque(id: Int64(2), address: 'bcrt1qsecond')];
      reader.switchTo('wallet-2');
      async.flushMicrotasks();
      expect(provider.checks.single.id, Int64(2));

      late.complete([_check()]);
      async.flushMicrotasks();
      expect(provider.checks.single.id, Int64(2));
      provider.dispose();
    });
  });

  test('a failed read of the last wallet shows no error in the next wallet', () {
    fakeAsync((async) {
      final late = wallet.pendingLists['wallet-1'] = Completer();
      final provider = CheckProvider();
      async.flushMicrotasks();
      reader.switchTo('wallet-2');
      async.flushMicrotasks();

      late.completeError(WalletException('wallet-1 failed'));
      async.flushMicrotasks();
      expect(provider.modelError, isNull);
      provider.dispose();
    });
  });

  test('a check made in the last wallet does not show in the next wallet', () {
    fakeAsync((async) {
      final provider = CheckProvider();
      async.flushMicrotasks();
      final late = wallet.pendingKeys['wallet-1'] = Completer();
      unawaited(provider.createCheck(1000));
      async.flushMicrotasks();
      reader.switchTo('wallet-2');
      async.flushMicrotasks();

      late.complete();
      async.flushMicrotasks();
      expect(provider.checks, isEmpty);
      provider.dispose();
    });
  });

  test('a refused delete throws and reads the new coins of the check', () async {
    wallet.cheques = [_check()];
    final provider = CheckProvider();
    addTearDown(provider.dispose);
    await provider.fetch();
    wallet.deleteError = WalletException('cannot delete funded cheque');
    wallet.cheques = [
      _check(funded: true, actual: 1000, txids: [_txid]),
    ];

    await expectLater(provider.deleteCheck(1), throwsA(isA<WalletException>()));
    expect(provider.checks.single.funded, isTrue);

    wallet.deleteError = null;
    await provider.deleteCheck(1);
    expect(provider.checks, isEmpty);
  });

  test('a funded check that another wallet cashed shows as swept', () async {
    wallet.cheques = [
      _check(funded: true, actual: 1000, txids: [_txid]),
    ];
    wallet.afterChainRead = [
      _check(funded: true, actual: 1000, txids: [_txid], swept: 'swept_externally'),
    ];
    final provider = CheckProvider();
    addTearDown(provider.dispose);

    await provider.fetch();

    expect(wallet.chainReads, contains(1));
    expect(provider.checks.single.sweptTxid, 'swept_externally');
  });

  test('a check that gets its coins keeps the private key from the server', () async {
    wallet.cheques = [_check()];
    wallet.afterChainRead = [
      _check(funded: true, actual: 1000, txids: [_txid]),
    ];
    final provider = CheckProvider();
    addTearDown(provider.dispose);

    await provider.fetch();

    expect(provider.checks.single.funded, isTrue);
    expect(provider.checks.single.privateKeyWif, 'cWif');
  });

  test('a failed chain read shows as an error, and a good read clears it', () async {
    wallet.cheques = [_check()];
    wallet.chainError = WalletException('query UTXOs of bcrt1qcheck: no wallet chain source');
    final provider = CheckProvider();
    addTearDown(provider.dispose);

    await provider.fetch();
    expect(provider.modelError, contains('no wallet chain source'));
    expect(provider.checks, hasLength(1));

    wallet.chainError = null;
    await provider.fetch();
    expect(provider.modelError, isNull);
  });

  test('the poll of an unfunded check shows a failed chain read', () {
    fakeAsync((async) {
      wallet.cheques = [_check()];
      final provider = CheckProvider();
      async.flushMicrotasks();
      expect(provider.modelError, isNull);

      wallet.chainError = WalletException('chain source is down');
      var notified = 0;
      provider.addListener(() => notified++);
      async.elapse(const Duration(seconds: 11));

      expect(provider.modelError, contains('chain source is down'));
      expect(notified, 1);
      provider.dispose();
    });
  });

  test('the poll reads a funded check until a block holds its sweep', () {
    fakeAsync((async) {
      wallet.cheques = [
        _check(funded: true, actual: 1000, txids: [_txid]),
      ];
      final provider = CheckProvider();
      async.flushMicrotasks();
      wallet.chainReads.clear();

      wallet.afterChainRead = [
        _check(funded: true, actual: 1000, txids: [_txid], swept: 'swept_externally', cashed: 1000),
      ];
      async.elapse(const Duration(seconds: 6));

      expect(wallet.chainReads, [1]);
      expect(provider.checks.single.sweptTxid, 'swept_externally');
      expect(provider.checks.single.onCheckSats, Int64.ZERO);

      wallet.afterChainRead = [
        _check(
          funded: true,
          actual: 1000,
          txids: [_txid],
          swept: 'swept_externally',
          cashed: 1000,
          sweepConfirmed: true,
        ),
      ];
      wallet.chainReads.clear();
      async.elapse(const Duration(seconds: 5));
      expect(wallet.chainReads, [1]);

      wallet.chainReads.clear();
      async.elapse(const Duration(seconds: 11));

      expect(wallet.chainReads, isEmpty);
      provider.dispose();
    });
  });

  test('a sweep that finds no coins shows the check as the chain holds it', () {
    fakeAsync((async) {
      wallet.cheques = [
        _check(funded: true, actual: 1000, txids: [_txid]),
      ];
      final provider = CheckProvider();
      async.flushMicrotasks();
      expect(provider.checks.single.onCheckSats, Int64(1000));

      wallet.sweepError = WalletException('no funds found at this address');
      wallet.afterChainRead = [
        _check(funded: true, actual: 1000, txids: [_txid], swept: 'swept_externally', cashed: 1000),
      ];
      Object? error;
      final quote = SweepQuote(
        privateKeyWif: 'cWif',
        destinationAddress: 'bcrt1qdest',
        preview: SweepPreview(
          address: 'bcrt1qcheck',
          addressKind: SweepAddressKind.SWEEP_ADDRESS_KIND_P2WPKH,
          amountSats: 1000,
          outputCount: 1,
          feeSatPerVbyte: 1,
          feeSats: 110,
          receiveSats: 890,
        ),
      );
      provider.sweepCheck(quote).catchError((Object e) {
        error = e;
        return SweepChequeResult(txid: '', amountSats: 0, receiveSats: 0);
      });
      async.flushMicrotasks();

      expect(error, isA<WalletException>());
      final check = provider.checks.single;
      expect(check.sweptTxid, 'swept_externally');
      expect(check.onCheckSats, Int64.ZERO);
      provider.dispose();
    });
  });

  test('a sweep pays the fee of its quote to the new address of the quote', () {
    fakeAsync((async) {
      final orchestrator = _Orchestrator();
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      final provider = CheckProvider();
      async.flushMicrotasks();

      SweepQuote? quote;
      provider.quoteSweep('cWif').then((q) => quote = q);
      async.flushMicrotasks();
      expect(quote!.destinationAddress, 'bcrt1qnew1');
      expect(wallet.previewDestination, 'bcrt1qnew1');
      expect(quote!.canSweep, isTrue);

      provider.sweepCheck(quote!);
      async.flushMicrotasks();
      expect(wallet.sweep, ('cWif', 'bcrt1qnew1', 3));
      provider.dispose();
    });
  });

  test('a payment to a check pays the sats it still needs at the 6-block estimate', () {
    fakeAsync((async) {
      final orchestrator = _Orchestrator();
      orchestrator.wallet.estimate = 4;
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      final provider = CheckProvider();
      async.flushMicrotasks();

      FundQuote? quote;
      provider.quoteFunding(_check(actual: 300, txids: [_txid])).then((q) => quote = q);
      async.flushMicrotasks();

      expect(orchestrator.wallet.estimateTargets, [6]);
      expect(orchestrator.wallet.previewed!.destinations, {'bcrt1qcheck': 700});
      expect(orchestrator.wallet.previewed!.rate, 4.0);
      expect(quote!.amountSats, 700);
      expect(quote!.feeSats, 564);
      expect(quote!.totalSats, 1264);
      provider.dispose();
    });
  });

  test('a payment to a check with no fee estimate pays the minimum rate', () {
    fakeAsync((async) {
      final orchestrator = _Orchestrator();
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      final provider = CheckProvider();
      async.flushMicrotasks();

      FundQuote? quote;
      provider.quoteFunding(_check()).then((q) => quote = q);
      async.flushMicrotasks();

      expect(quote!.feeRateSatPerVbyte, 1);
      expect(quote!.feeSats, 141);
      provider.dispose();
    });
  });

  test('a payment to a check sends the coins and the rate of its quote, then reads the checks', () {
    fakeAsync((async) {
      final orchestrator = _Orchestrator();
      orchestrator.wallet.estimate = 4;
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      final provider = CheckProvider();
      async.flushMicrotasks();

      FundQuote? quote;
      provider.quoteFunding(_check()).then((q) => quote = q);
      async.flushMicrotasks();
      final lists = wallet.listCalls;

      String? txid;
      provider.fundCheck(quote!).then((t) => txid = t);
      async.flushMicrotasks();

      expect(txid, 'fund');
      final sent = orchestrator.wallet.sent!;
      expect(sent.destinations, {'bcrt1qcheck': 1000});
      expect(sent.rate, 4.0);
      expect(sent.fixedFee, isNull);
      expect(sent.inputs, ['${'cc' * 32}:1']);
      expect(wallet.listCalls, lists + 1);
      provider.dispose();
    });
  });

  test('a payment quoted in one wallet does not send from the next wallet', () {
    fakeAsync((async) {
      final orchestrator = _Orchestrator();
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      final provider = CheckProvider();
      async.flushMicrotasks();

      FundQuote? quote;
      provider.quoteFunding(_check()).then((q) => quote = q);
      async.flushMicrotasks();
      reader.switchTo('wallet-2');
      async.flushMicrotasks();

      Object? error;
      provider.fundCheck(quote!).then<void>((_) {}, onError: (Object e) => error = e);
      async.flushMicrotasks();

      expect(error, isNotNull);
      expect(orchestrator.wallet.sent, isNull);
      provider.dispose();
    });
  });

  test('a check that needs less than the dust minimum gets no payment', () {
    fakeAsync((async) {
      final orchestrator = _Orchestrator();
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      final provider = CheckProvider();
      async.flushMicrotasks();

      Object? error;
      provider.quoteFunding(_check(actual: 600, txids: [_txid])).then<void>((_) {}, onError: (Object e) => error = e);
      async.flushMicrotasks();

      expect(error.toString(), 'the check needs 400 sats, less than the 546 sat minimum of a payment');
      expect(orchestrator.wallet.previewed, isNull);
      provider.dispose();
    });
  });
}
