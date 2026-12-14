import 'dart:async';

import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/consolidation.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/consolidation/v1/consolidation.pb.dart' as consolidationpb;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'mocks/api_mock.dart';

UnspentOutput coin(String id, int sats) => UnspentOutput(
  output: '$id:0',
  valueSats: Int64(sats),
  address: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
  safe: true,
);

/// Stores the runs and records every change of a freeze mark, so a test can
/// read the order of events.
class _RecordingRuns extends MockConsolidationAPI {
  final List<String> frozen = [];
  final List<String> unfrozen = [];
  final Set<String> held = {};
  Future<void> Function()? onFreeze;
  Future<void> Function()? onUnfreeze;
  bool failReplace = false;
  bool failUnfreeze = false;
  bool failList = false;
  bool failSave = false;

  /// One store per chain, as bitwindowd has one database per network.
  final Map<String, Map<String, List<consolidationpb.Run>>> _chains = {};

  @override
  Map<String, List<consolidationpb.Run>> get runs {
    final conf = GetIt.I.get<BitcoinConfProvider>();
    return _chains.putIfAbsent('${conf.network}/${conf.ecashNetworkId}', () => {});
  }

  @override
  Future<List<consolidationpb.Run>> listRuns(String walletId) async {
    if (failList) {
      throw Exception('bitwindowd is down');
    }
    return super.listRuns(walletId);
  }

  @override
  Future<List<String>> replaceRuns(String walletId, List<consolidationpb.Run> replacement) async {
    if (failReplace) {
      throw Exception('the database refused the runs');
    }
    final ids = await super.replaceRuns(walletId, replacement);
    for (final run in replacement.where((r) => r.coinsFrozen)) {
      frozen.addAll(run.outpoints);
      held.addAll(run.outpoints);
    }
    if (replacement.isNotEmpty) {
      await onFreeze?.call();
    }
    return ids;
  }

  @override
  Future<void> saveRun(consolidationpb.Run run) async {
    if (failSave) {
      throw Exception('drivechaind is down');
    }
    final stored = runs.values.expand((r) => r).firstWhere((r) => r.id == run.id);
    final changed = stored.coinsFrozen != run.coinsFrozen;
    final outpoints = stored.outpoints.toList();
    if (changed && !run.coinsFrozen && failUnfreeze) {
      throw Exception('the database refused the unfreeze');
    }
    await super.saveRun(run);
    if (!changed) {
      return;
    }
    (run.coinsFrozen ? frozen : unfrozen).addAll(outpoints);
    run.coinsFrozen ? held.addAll(outpoints) : held.removeAll(outpoints);
    await (run.coinsFrozen ? onFreeze : onUnfreeze)?.call();
  }
}

class _FakeBitwindow extends MockAPI {
  final _RecordingRuns recordingRuns = _RecordingRuns();

  _FakeBitwindow() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  @override
  ConsolidationAPI get consolidation => recordingRuns;
}

class _FakeWalletRPC implements OrchestratorWalletRPC {
  _FakeWalletRPC(this.held);

  /// The coins the backend holds frozen. A send refuses each of them.
  final Set<String> held;
  bool failSend = false;
  bool failAddress = false;
  bool failDetails = false;
  List<TransactionOutput> detailOutputs = [
    TransactionOutput(address: 'tb1qfresh', valueSats: Int64(99823), isMine: true),
  ];
  List<TransactionInput> detailInputs = [];
  Map<String, List<TransactionInput>> inputsOf = {};
  int detailConfirmations = 0;
  Future<void> Function()? onDetails;
  Future<void> Function()? onSend;
  Future<void> Function()? onGetNewAddress;
  final List<int> sentAmounts = [];
  final List<bool> subtractFlags = [];
  final List<int> inputCounts = [];
  final List<wmpb.AddressType?> addressTypes = [];
  final List<(String, String)> detailRequests = [];
  final List<(String, String)> sentAgain = [];
  bool failSendAgain = false;
  Object? sendError;

  @override
  Future<void> sendAgain({required String walletId, required String txid}) async {
    if (failSendAgain) {
      throw Exception('min relay fee not met');
    }
    sentAgain.add((walletId, txid));
  }

  @override
  Future<wmpb.GetNewAddressResponse> getNewAddress(String walletId, {wmpb.AddressType? addressType}) async {
    addressTypes.add(addressType);
    await onGetNewAddress?.call();
    if (failAddress) {
      throw Exception('the wallet gave no address');
    }
    return wmpb.GetNewAddressResponse(address: 'tb1qfresh');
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
    if (sendError case final error?) {
      throw error;
    }
    if (failSend) {
      throw Exception('node refused the transaction');
    }
    for (final input in requiredInputs ?? const <UnspentOutput>[]) {
      if (held.contains(input.output)) {
        throw Exception('the output ${input.output} is frozen; unfreeze it to spend it');
      }
    }
    await onSend?.call();
    sentAmounts.add(destinations.values.first);
    subtractFlags.add(subtractFeeFromAmount);
    inputCounts.add(requiredInputs?.length ?? 0);
    return wmpb.SendTransactionResponse(txid: 'txid${sentAmounts.length}');
  }

  @override
  Future<DecodedTransaction> getTransactionDetails({
    required String walletId,
    required String txid,
  }) async {
    detailRequests.add((walletId, txid));
    await onDetails?.call();
    if (failDetails) {
      throw StateError('Core did not return the transaction');
    }
    return DecodedTransaction(
      form: wmpb.DecodedForm.DECODED_FORM_TXID,
      isPsbt: false,
      signedInputs: 0,
      hasFee: true,
      hasTotalInput: true,
      details: GetTransactionDetailsResponse(
        vsizeVbytes: 177,
        totalOutputSats: Int64(99823),
        confirmations: detailConfirmations,
        inputs: inputsOf[txid] ?? detailInputs,
        outputs: detailOutputs,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  _FakeOrchestrator(Set<String> held) : wallet = _FakeWalletRPC(held);

  @override
  final _FakeWalletRPC wallet;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCoinSelection extends ChangeNotifier implements CoinSelectionProvider {
  int fetchCount = 0;

  @override
  Future<void> fetch() async => fetchCount++;

  @override
  Future<void> refresh() async => fetchCount++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  String ecashNetworkId = 'betanet';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet';

  void switchTo(String id) {
    activeWalletId = id;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  List<WalletTransaction> walletTransactions = [];

  @override
  Map<String, String> replacements = {};

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeBitwindow bitwindow;
  late _FakeOrchestrator orchestrator;
  late _FakeTransactions transactions;
  late _FakeCoinSelection coinSelection;
  late _FakeWalletReader walletReader;
  late _FakeConf conf;
  late ConsolidationProvider provider;

  ConsolidationPlan planOf(List<UnspentOutput> coins, {int feeRate = 1}) =>
      planConsolidation(coins: coins, feeRateSatPerVbyte: feeRate);

  setUp(() async {
    await GetIt.I.reset();
    bitwindow = _FakeBitwindow();
    orchestrator = _FakeOrchestrator(bitwindow.recordingRuns.held);
    transactions = _FakeTransactions();
    GetIt.I.registerSingleton<Logger>(Logger());
    GetIt.I.registerSingleton<BitwindowRPC>(bitwindow);
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    coinSelection = _FakeCoinSelection();
    GetIt.I.registerSingleton<CoinSelectionProvider>(coinSelection);
    GetIt.I.registerSingleton<TransactionProvider>(transactions);
    walletReader = _FakeWalletReader();
    GetIt.I.registerSingleton<WalletReaderProvider>(walletReader);
    conf = _FakeConf();
    GetIt.I.registerSingleton<BitcoinConfProvider>(conf);
    provider = ConsolidationProvider();
    await pumpEventQueue();
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  test('releases the coins of a run for its own send and freezes them again after it', () async {
    final coins = [coin('a', 50000), coin('b', 50000), coin('c', 50000)];

    await provider.start(walletId: 'wallet', plan: planOf(coins));

    expect(bitwindow.recordingRuns.frozen, ['a:0', 'b:0', 'c:0', 'a:0', 'b:0', 'c:0']);
    expect(bitwindow.recordingRuns.unfrozen, ['a:0', 'b:0', 'c:0']);
    expect(provider.runs.single.status, ConsolidationRunStatus.pending);
    expect(provider.runs.single.txid, 'txid1');
    expect(provider.runs.single.coinsFrozen, isTrue);
  });

  // A queued transaction's coins are already committed. The Send tab must not
  // offer them while an earlier transaction goes out.
  test('freezes the coins of every queued transaction before the first send', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final plan = planOf(List.generate(perTransaction * 2, (i) => coin('tx$i', 50000)));
    expect(plan.transactionCount, 2);

    var frozenAtFirstSend = 0;
    orchestrator.wallet.onSend = () async {
      frozenAtFirstSend = frozenAtFirstSend == 0 ? bitwindow.recordingRuns.frozen.length : frozenAtFirstSend;
    };

    await provider.start(walletId: 'wallet', plan: plan);

    expect(frozenAtFirstSend, plan.coinCount, reason: 'the second transaction holds its coins already');
  });

  test('gives back the coins of a transaction the user stopped', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final plan = planOf(List.generate(perTransaction * 2, (i) => coin('tx$i', 50000)));

    orchestrator.wallet.onSend = () async => provider.requestStop();

    await provider.start(walletId: 'wallet', plan: plan);

    expect(provider.runs.first.status, ConsolidationRunStatus.pending);
    expect(provider.runs.last.status, ConsolidationRunStatus.stopped);
    expect(provider.runs.last.coinsFrozen, isFalse);
    expect(
      bitwindow.recordingRuns.unfrozen,
      hasLength(plan.batches.first.inputs.length + plan.batches.last.inputs.length),
    );
  });

  test('subtracts the fee from the one output and adds no other coin', () async {
    final coins = [coin('a', 50000), coin('b', 50000)];
    final plan = planOf(coins);

    await provider.start(walletId: 'wallet', plan: plan);

    expect(orchestrator.wallet.subtractFlags, [true]);
    expect(orchestrator.wallet.sentAmounts, [plan.batches.single.inputSats]);
    expect(orchestrator.wallet.inputCounts, [2]);
  });

  test('shows the output and size of the broadcast transaction', () async {
    final plan = planOf([coin('a', 50000), coin('b', 50000)]);

    await provider.start(walletId: 'wallet', plan: plan);

    expect(provider.runs.single.outputSats, 99823);
    expect(provider.runs.single.vbytes, 177);
    expect(orchestrator.wallet.detailRequests, [('wallet', 'txid1')]);
  });

  test('keeps a broadcast pending when Core cannot return its details', () async {
    orchestrator.wallet.failDetails = true;

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    final run = provider.runs.single;
    expect(run.status, ConsolidationRunStatus.pending);
    expect(run.txid, 'txid1');
    expect(run.error, contains('Core did not return the transaction'));
  });

  // A lost reply does not mean a lost transaction. Unfreezing here would let
  // the Send tab spend inputs of a transaction the node already holds.
  test('keeps the coins frozen when the send fails', () async {
    orchestrator.wallet.failSend = true;

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(bitwindow.recordingRuns.frozen, ['a:0', 'b:0', 'a:0', 'b:0']);
    expect(bitwindow.recordingRuns.held, {'a:0', 'b:0'});
    expect(provider.runs.single.status, ConsolidationRunStatus.failed);
    expect(provider.runs.single.error, contains('node refused'));
    expect(provider.runs.single.canUnfreeze, isTrue, reason: 'the user can release them');
  });

  test('shows the reason of a failed send with no RPC code', () async {
    orchestrator.wallet.sendError = ConnectException(
      Code.unavailable,
      'Bitcoin Core does not answer. Make sure it runs, then try again.',
    );

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(
      provider.runs.single.error,
      startsWith('Bitcoin Core does not answer. Make sure it runs, then try again.\nThe coins stay frozen'),
    );
  });

  test('gives the coins back when the address request fails', () async {
    orchestrator.wallet.failAddress = true;

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(bitwindow.recordingRuns.unfrozen, ['a:0', 'b:0']);
    expect(provider.runs.single.status, ConsolidationRunStatus.failed);
    expect(provider.runs.single.canUnfreeze, isFalse, reason: 'nothing stays frozen');
  });

  // A wallet switch between the address request and the broadcast must stop
  // the send, or it spends the coins of the wallet the user left.
  test('does not broadcast when the wallet changes during the address request', () async {
    orchestrator.wallet.onGetNewAddress = () async => walletReader.switchTo('another wallet');

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(orchestrator.wallet.sentAmounts, isEmpty);
    expect(provider.runs, isEmpty);
    // The same database still holds these outpoints, and the run record is
    // gone, so the coins must not stay frozen with no way to release them.
    expect(bitwindow.recordingRuns.unfrozen, ['a:0', 'b:0']);
  });

  test('asks for the address type the plan sized', () async {
    final plan = planConsolidation(
      coins: [coin('a', 50000), coin('b', 50000)],
      feeRateSatPerVbyte: 1,
      destinationKind: CoinScriptKind.p2wpkh,
    );

    await provider.start(walletId: 'wallet', plan: plan);

    expect(orchestrator.wallet.addressTypes, [wmpb.AddressType.ADDRESS_TYPE_SEGWIT]);
  });

  test('splits a wallet that holds more coins than one transaction takes', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final coins = List.generate(perTransaction + 10, (i) => coin('tx$i', 50000));

    await provider.start(walletId: 'wallet', plan: planOf(coins));

    expect(provider.runs, hasLength(2));
    expect(provider.runs.first.coinCount, perTransaction);
    expect(provider.runs.last.coinCount, 10);
    expect(orchestrator.wallet.inputCounts, [perTransaction, 10]);
  });

  test('marks a run confirmed when a block holds its transaction', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    expect(provider.runs.single.status, ConsolidationRunStatus.pending);

    transactions.walletTransactions = [
      WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
    ];
    transactions.notifyListeners();

    expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
    // The coins are spent, so there is nothing left to unfreeze.
    expect(provider.runs.single.canUnfreeze, isFalse);
  });

  // A network change moves the backend and the metadata database. A run loop
  // from the old network must not send against the new one.
  test('drops the runs and stops the loop when the network changes', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final many = List.generate(perTransaction * 2, (i) => coin('tx$i', 50000));
    final plan = planOf(many);
    expect(plan.transactionCount, greaterThan(1));

    orchestrator.wallet.onSend = () async {
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
      await provider.onNetworkChanged();
    };

    await provider.start(walletId: 'wallet', plan: plan);

    expect(orchestrator.wallet.sentAmounts, hasLength(1), reason: 'the loop stops after the first send');
    expect(provider.runs, isEmpty);
    expect(provider.running, isFalse);
  });

  // The Send tab filters coins through the metadata cache. A stale cache
  // offers a frozen coin for a second spend while this run still broadcasts.
  test('refreshes the frozen coin cache before it broadcasts', () async {
    var fetchesAtSend = -1;
    orchestrator.wallet.onSend = () async => fetchesAtSend = coinSelection.fetchCount;

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(fetchesAtSend, greaterThanOrEqualTo(1), reason: 'the freeze refreshes the cache before the send');
  });

  // A network change moves the metadata database. Cleanup must not write the
  // old network's outpoints into the new network's database.
  test('does not freeze again against the network that replaced the old one', () async {
    orchestrator.wallet.onSend = () async {
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
      await provider.onNetworkChanged();
      throw Exception('node refused the transaction');
    };

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(bitwindow.recordingRuns.frozen, ['a:0', 'b:0']);
    expect(bitwindow.recordingRuns.unfrozen, ['a:0', 'b:0'], reason: 'the release for the send ran on the old chain');
    expect(provider.runs, isEmpty);
  });

  // A run holds one wallet's coins. Another wallet must not see those runs,
  // and the loop must not keep sending from the old wallet.
  test('drops the runs and stops the loop when the active wallet changes', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final plan = planOf(List.generate(perTransaction * 2, (i) => coin('tx$i', 50000)));
    expect(plan.transactionCount, greaterThan(1));

    orchestrator.wallet.onSend = () async => walletReader.switchTo('another wallet');

    await provider.start(walletId: 'wallet', plan: plan);

    expect(orchestrator.wallet.sentAmounts, hasLength(1), reason: 'the loop stops after the first send');
    expect(provider.runs, isEmpty);
    expect(provider.running, isFalse);
  });

  // A run that still sends may broadcast after an unfreeze, so the action
  // must not appear until the send settles.
  test('offers no unfreeze while the send is in flight', () async {
    ConsolidationRunStatus? statusAtSend;
    bool? frozenAtSend;
    bool? unfreezableAtSend;
    orchestrator.wallet.onSend = () async {
      final run = provider.runs.single;
      statusAtSend = run.status;
      frozenAtSend = run.coinsFrozen;
      unfreezableAtSend = run.canUnfreeze;
    };

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(statusAtSend, ConsolidationRunStatus.sending);
    expect(frozenAtSend, isFalse, reason: 'the run releases its coins for its own send');
    expect(unfreezableAtSend, isFalse, reason: 'the broadcast can still follow');
  });

  // An Unfreeze click must never fail with no trace on the run.
  test('a failed unfreeze keeps the coins marked and shows the error on the run', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    final run = provider.runs.single;
    expect(run.status, ConsolidationRunStatus.pending);
    bitwindow.recordingRuns.failUnfreeze = true;

    await provider.unfreeze(run);
    await provider.unfreeze(run);

    expect(run.coinsFrozen, isTrue);
    expect(run.canUnfreeze, isTrue);
    expect(run.status, ConsolidationRunStatus.pending);
    expect(
      'BitWindow could not unfreeze the coins'.allMatches(run.error!).length,
      1,
      reason: 'one line per failure kind',
    );

    bitwindow.recordingRuns.failUnfreeze = false;
    await provider.unfreeze(run);

    expect(run.coinsFrozen, isFalse);
    expect(run.error, isNot(contains('could not unfreeze')));
  });

  // Every queued run holds frozen coins already. The loop broadcasts it later
  // without a new freeze, so releasing it early leaves the send unreserved.
  test('offers no unfreeze on a transaction that has not sent', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final plan = planOf(List.generate(perTransaction * 2, (i) => coin('tx$i', 50000)));

    ConsolidationRunStatus? queuedStatus;
    bool? queuedUnfreezable;
    orchestrator.wallet.onSend = () async {
      if (orchestrator.wallet.sentAmounts.isEmpty) {
        final queued = provider.runs.last;
        queuedStatus = queued.status;
        queuedUnfreezable = queued.canUnfreeze;
      }
    };

    await provider.start(walletId: 'wallet', plan: plan);

    expect(queuedStatus, ConsolidationRunStatus.queued);
    expect(queuedUnfreezable, isFalse);
  });

  // A reset hands the shared state to a replacement run. A loop that ends
  // late must not take it back and free the new run's tracking.
  test('a stale loop leaves the replacement run alone', () async {
    final gate = Completer<void>();
    bitwindow.recordingRuns.onFreeze = () async {
      if (bitwindow.recordingRuns.frozen.length == 1) {
        await gate.future;
      }
    };

    final stale = provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    await Future<void>.delayed(Duration.zero);

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    await provider.onNetworkChanged();
    bitwindow.recordingRuns.onFreeze = null;

    final replacement = provider.start(walletId: 'wallet', plan: planOf([coin('c', 50000), coin('d', 50000)]));
    gate.complete();
    await Future.wait([stale, replacement]);

    expect(provider.runs, hasLength(1));
    expect(provider.runs.single.txid, isNotNull, reason: 'the replacement run keeps its record');
  });

  // The old runs carry the transaction ids and the Unfreeze actions. A new
  // plan replaces that list, so the old one must settle first.
  test('refuses a second plan while the first still waits', () async {
    expect(provider.startBlockReason, isNull);
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    expect(provider.runs.single.status, ConsolidationRunStatus.pending);
    expect(provider.startBlockReason, startsWith('The last consolidation still waits.'));

    expect(
      () => provider.start(walletId: 'wallet', plan: planOf([coin('c', 50000), coin('d', 50000)])),
      throwsA(isA<StateError>().having((e) => e.message, 'message', provider.startBlockReason)),
    );
    expect(provider.runs.single.txid, 'txid1', reason: 'the first run keeps its record');
  });

  test('a confirmed run blocks no new plan', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    transactions.walletTransactions = [
      WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
    ];
    transactions.notifyListeners();

    expect(provider.startBlockReason, isNull);
  });

  test('refuses to clear runs that still hold frozen coins', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    await expectLater(provider.clear(), throwsStateError);
    expect(provider.runs, hasLength(1));
  });

  test('starts another plan once the first confirms', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    transactions.walletTransactions = [
      WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
    ];
    transactions.notifyListeners();
    await provider.clear();

    await provider.start(walletId: 'wallet', plan: planOf([coin('c', 50000), coin('d', 50000)]));

    expect(provider.runs.single.txid, 'txid2');
  });

  // A stopped run releases on its own. It keeps the flag only when that
  // release failed, and those coins must still have a way back.
  test('offers unfreeze on a stopped run whose release failed', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final plan = planOf(List.generate(perTransaction * 2, (i) => coin('tx$i', 50000)));

    orchestrator.wallet.onSend = () async {
      provider.requestStop();
      bitwindow.recordingRuns.failUnfreeze = true;
    };

    await provider.start(walletId: 'wallet', plan: plan);

    final stopped = provider.runs.last;
    expect(stopped.status, ConsolidationRunStatus.stopped);
    expect(stopped.coinsFrozen, isTrue);
    expect(stopped.canUnfreeze, isTrue, reason: 'the coins must have a way back');
    expect(stopped.error, contains('could not unfreeze'));
  });

  // A network switch cannot reach the old chain's database, so its unsent
  // coins stay frozen there. The records must come back with the chain.
  test('gives the runs back when the user returns to the chain', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    expect(provider.runs.single.txid, 'txid1');

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    await provider.onNetworkChanged();
    expect(provider.runs, isEmpty, reason: 'the other chain has no runs');

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
    await provider.onNetworkChanged();

    expect(provider.runs, hasLength(1));
    expect(provider.runs.single.txid, 'txid1');
    expect(provider.runs.single.canUnfreeze, isTrue);
  });

  test("keeps each wallet's runs apart", () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    walletReader.switchTo('other');
    expect(provider.runs, isEmpty);

    walletReader.switchTo('wallet');
    expect(provider.runs.single.txid, 'txid1');
  });

  // A reorganisation can put a confirmed transaction back in the mempool.
  // The run must follow it, or its coins lose their record.
  test('reverts a confirmed run when the transaction leaves the chain', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    transactions.walletTransactions = [
      WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
    ];
    transactions.notifyListeners();
    expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);

    transactions.walletTransactions = [WalletTransaction(txid: 'txid1')];
    transactions.notifyListeners();

    expect(provider.runs.single.status, ConsolidationRunStatus.pending);
    expect(provider.runs.single.canUnfreeze, isTrue, reason: 'the coins may carry a mark again');
  });

  test('shows a run whose transaction the node dropped from its mempool', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    final run = provider.runs.single;
    expect(provider.isDropped(run), isFalse);

    transactions.walletTransactions = [WalletTransaction(txid: 'txid1', notInMempool: true)];
    transactions.notifyListeners();

    expect(provider.isDropped(run), isTrue);
    expect(run.status, ConsolidationRunStatus.pending);
    expect(run.canUnfreeze, isTrue, reason: 'the transaction can still go out');

    transactions.walletTransactions = [WalletTransaction(txid: 'txid1')];
    transactions.notifyListeners();

    expect(provider.isDropped(run), isFalse);
  });

  test('gives a dropped transaction to the node again', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    transactions.walletTransactions = [WalletTransaction(txid: 'txid1', notInMempool: true)];
    transactions.notifyListeners();

    await provider.sendAgain(provider.runs.single);

    expect(orchestrator.wallet.sentAgain, [('wallet', 'txid1')]);
    expect(provider.runs.single.error, isNull);
  });

  test('shows why the node refused a dropped transaction again', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    transactions.walletTransactions = [WalletTransaction(txid: 'txid1', notInMempool: true)];
    transactions.notifyListeners();
    final run = provider.runs.single;

    orchestrator.wallet.failSendAgain = true;
    await provider.sendAgain(run);
    await provider.sendAgain(run);

    expect(run.error, 'BitWindow could not send the transaction again: Exception: min relay fee not met');
    expect(provider.isDropped(run), isTrue);

    orchestrator.wallet.failSendAgain = false;
    await provider.sendAgain(run);

    expect(run.error, isNull);
  });

  test('reads an empty transaction list as no information', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    transactions.walletTransactions = [
      WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
    ];
    transactions.notifyListeners();

    transactions.walletTransactions = [];
    transactions.notifyListeners();

    expect(provider.runs.single.status, ConsolidationRunStatus.confirmed, reason: 'a refetch reverts nothing');
  });

  // A transaction may confirm while the unfreeze writes run. Nothing promotes
  // a failed run back, so the confirmation must survive.
  test('keeps a confirmation that lands during an unfreeze', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    final run = provider.runs.single;

    bitwindow.recordingRuns.onUnfreeze = () async {
      transactions.walletTransactions = [
        WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
      ];
      transactions.notifyListeners();
    };

    await provider.unfreeze(run);

    expect(run.status, ConsolidationRunStatus.confirmed);
    expect(run.coinsFrozen, isFalse);
  });

  // A run parked as sending has no action at all, so a broadcast that
  // happened must show on it.
  test('records a broadcast that lands after the chain moves', () async {
    orchestrator.wallet.onSend = () async {
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
      await provider.onNetworkChanged();
    };

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
    await provider.onNetworkChanged();

    final parked = provider.runs.single;
    expect(parked.status, ConsolidationRunStatus.pending);
    expect(parked.txid, 'txid1');
    expect(parked.coinsFrozen, isFalse, reason: 'the new chain database must not get the old outpoints');
    expect(parked.error, contains('chain changed'));
  });

  // The history is bounded. An old consolidation ages out of it, and that is
  // not evidence of a reorganisation.
  test('leaves a confirmed run alone when it ages out of the history', () async {
    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    transactions.walletTransactions = [
      WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
    ];
    transactions.notifyListeners();
    expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);

    transactions.walletTransactions = [WalletTransaction(txid: 'someone else')];
    transactions.notifyListeners();

    expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
    expect(provider.runs.single.canUnfreeze, isFalse);
  });

  // A run parked as sending has no action at all. A cancellation before the
  // broadcast must record itself, or the coins are stuck on return.
  test('records a chain change that cancels before the broadcast', () async {
    orchestrator.wallet.onGetNewAddress = () async {
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
      await provider.onNetworkChanged();
    };

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
    await provider.onNetworkChanged();

    final parked = provider.runs.single;
    expect(parked.status, ConsolidationRunStatus.failed);
    expect(parked.coinsFrozen, isTrue, reason: 'no write reached the old chain');
    expect(parked.canUnfreeze, isTrue, reason: 'the coins have a way back');
    expect(orchestrator.wallet.sentAmounts, isEmpty);
  });

  test('marks a wallet change that cancels before the broadcast', () async {
    orchestrator.wallet.onGetNewAddress = () async => walletReader.switchTo('other');

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    walletReader.switchTo('wallet');

    final parked = provider.runs.single;
    expect(parked.status, ConsolidationRunStatus.stopped);
    expect(parked.coinsFrozen, isFalse, reason: 'the same database gave them back');
  });

  // The loop broadcasts a queued transaction without freezing again, so its
  // coins must not be released anywhere else.
  test('reports the coins a queued transaction still waits to spend', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final plan = planOf(List.generate(perTransaction * 2, (i) => coin('tx$i', 50000)));

    Set<String> reservedAtFirstSend = {};
    orchestrator.wallet.onSend = () async {
      reservedAtFirstSend = reservedAtFirstSend.isEmpty ? provider.reservedOutpoints : reservedAtFirstSend;
    };

    await provider.start(walletId: 'wallet', plan: plan);

    expect(reservedAtFirstSend, containsAll(plan.batches.last.outpoints), reason: 'the queued coins are held');
    expect(provider.reservedOutpoints, isEmpty, reason: 'a broadcast run holds none');
  });

  // A guard protects a database write, never the run's own record. A run with
  // no record has no action, and its coins no way out.
  test('records a queued run the chain change left behind', () async {
    final perTransaction = planOf(List.generate(6000, (i) => coin('tx$i', 50000))).batches.first.inputs.length;
    final plan = planOf(List.generate(perTransaction * 2, (i) => coin('tx$i', 50000)));

    orchestrator.wallet.onSend = () async {
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
      await provider.onNetworkChanged();
    };

    await provider.start(walletId: 'wallet', plan: plan);

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
    await provider.onNetworkChanged();

    final queued = provider.runs.last;
    expect(queued.status, ConsolidationRunStatus.failed, reason: 'a queued run has no action of its own');
    expect(queued.coinsFrozen, isTrue);
    expect(queued.canUnfreeze, isTrue);
    expect(
      bitwindow.recordingRuns.unfrozen,
      hasLength(plan.batches.first.inputs.length),
      reason: 'only the release for the first send, on the old chain',
    );
  });

  test('records an address failure the chain change left behind', () async {
    orchestrator.wallet.failAddress = true;
    orchestrator.wallet.onGetNewAddress = () async {
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
      await provider.onNetworkChanged();
    };

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
    await provider.onNetworkChanged();

    final parked = provider.runs.single;
    expect(parked.status, ConsolidationRunStatus.failed);
    expect(parked.canUnfreeze, isTrue, reason: 'the coins have a way back');
    expect(bitwindow.recordingRuns.unfrozen, isEmpty);
  });

  test('refuses an empty plan', () async {
    expect(
      () => provider.start(walletId: 'wallet', plan: planOf([coin('only', 50000)])),
      throwsArgumentError,
    );
  });

  test('does not broadcast when the wallet changes during the release for the send', () async {
    bitwindow.recordingRuns.onUnfreeze = () async => walletReader.switchTo('other');

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(orchestrator.wallet.sentAmounts, isEmpty);
    expect(bitwindow.recordingRuns.held, isEmpty, reason: 'the coins go back to the wallet');
  });

  test('does not broadcast when the chain changes during the release for the send', () async {
    bitwindow.recordingRuns.onUnfreeze = () async {
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
    };

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

    expect(orchestrator.wallet.sentAmounts, isEmpty);
  });

  group('a plan that does not start', () {
    test('holds no coin when bitwindowd refuses the runs', () async {
      bitwindow.recordingRuns.failReplace = true;

      await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

      final run = provider.runs.single;
      expect(run.status, ConsolidationRunStatus.failed);
      expect(run.error, contains('refused the runs'));
      expect(run.canUnfreeze, isFalse);
      expect(orchestrator.wallet.sentAmounts, isEmpty);
      expect(provider.startBlockReason, isNull);
    });

    for (final (name, change) in [
      ('network', () => conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST),
      ('eCash fork', () => conf.ecashNetworkId = 'drynet2'),
    ]) {
      test('broadcasts nothing when the $name changes during the freeze', () async {
        bitwindow.recordingRuns.onFreeze = () async => change();

        await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

        expect(orchestrator.wallet.sentAmounts, isEmpty);
        expect(bitwindow.recordingRuns.unfrozen, isEmpty, reason: 'no write reaches the new database');
        expect(provider.runs.single.canUnfreeze, isTrue);
      });
    }
  });

  group('after a restart', () {
    consolidationpb.Run stored(
      String outpoint,
      consolidationpb.RunStatus status, {
      String txid = '',
      bool coinsFrozen = true,
    }) => consolidationpb.Run(
      outpoints: [outpoint],
      status: status,
      vbytes: Int64(200),
      outputSats: Int64(4000),
      txid: txid,
      coinsFrozen: coinsFrozen,
    );

    Future<ConsolidationProvider> restart() async {
      provider.dispose();
      provider = ConsolidationProvider();
      await pumpEventQueue();
      return provider;
    }

    test('a sent run still follows its transaction', () async {
      await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));

      final restarted = await restart();

      final run = restarted.runs.single;
      expect(run.status, ConsolidationRunStatus.pending);
      expect(run.txid, 'txid1');
      expect(run.outpoints, ['a:0', 'b:0']);
      expect(run.coinCount, 2);
      expect(run.vbytes, 177);
      expect(run.outputSats, 99823);
      expect(run.canUnfreeze, isTrue);
      expect(restarted.startBlockReason, startsWith('The last consolidation still waits.'));

      transactions.walletTransactions = [
        WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000)),
      ];
      transactions.notifyListeners();
      await pumpEventQueue();

      expect(run.status, ConsolidationRunStatus.confirmed);
      expect(bitwindow.recordingRuns.held, isEmpty, reason: 'the marks of spent coins go');
      expect((await restart()).runs.single.status, ConsolidationRunStatus.confirmed);
    });

    test('a run that waited gives its coins back', () async {
      await bitwindow.recordingRuns.replaceRuns('wallet', [
        stored('a:0', consolidationpb.RunStatus.RUN_STATUS_PENDING, txid: 'txid1'),
        stored('b:0', consolidationpb.RunStatus.RUN_STATUS_QUEUED),
      ]);

      final restarted = await restart();

      expect(restarted.runs.map((r) => r.status), [ConsolidationRunStatus.pending, ConsolidationRunStatus.stopped]);
      expect(bitwindow.recordingRuns.held, {'a:0'});
      expect(restarted.reservedOutpoints, isEmpty);
    });

    // The app closed between the broadcast call and its reply.
    test('a run that was in its send holds its coins until the user releases them', () async {
      await bitwindow.recordingRuns.replaceRuns('wallet', [
        stored('a:0', consolidationpb.RunStatus.RUN_STATUS_SENDING, coinsFrozen: false),
      ]);

      final restarted = await restart();

      final run = restarted.runs.single;
      expect(run.status, ConsolidationRunStatus.failed);
      expect(run.error, contains('BitWindow closed during this send.'));
      expect(bitwindow.recordingRuns.held, {'a:0'});

      await restarted.unfreeze(run);
      expect(run.error, 'BitWindow closed during this send.', reason: 'the coins are not frozen any more');
      expect(bitwindow.recordingRuns.held, isEmpty);
      expect(restarted.startBlockReason, isNull);
    });

    test('no plan starts before the stored runs read', () async {
      bitwindow.recordingRuns.failList = true;
      final restarted = await restart();
      expect(restarted.startBlockReason, contains('bitwindowd is down'));

      bitwindow.recordingRuns.failList = false;
      transactions.notifyListeners();
      await pumpEventQueue();
      expect(restarted.startBlockReason, isNull);
    });

    test('a run that could not save saves when the wallet answers', () async {
      await bitwindow.recordingRuns.replaceRuns('wallet', [
        stored('a:0', consolidationpb.RunStatus.RUN_STATUS_QUEUED),
      ]);
      bitwindow.recordingRuns.failSave = true;

      final run = (await restart()).runs.single;
      expect(run.error, contains('drivechaind is down'));
      expect(bitwindow.recordingRuns.held, {'a:0'});
      expect(run.canUnfreeze, isTrue, reason: 'the stored coins are still frozen');
      expect(provider.startBlockReason, isNotNull);

      bitwindow.recordingRuns.failSave = false;
      transactions.notifyListeners();
      await pumpEventQueue();

      expect(run.error, isNull);
      expect(run.status, ConsolidationRunStatus.stopped);
      expect(run.canUnfreeze, isFalse);
      expect(provider.startBlockReason, isNull);
      expect(bitwindow.recordingRuns.held, isEmpty);
    });

    test('a cleared list stays empty', () async {
      await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
      await provider.unfreeze(provider.runs.single);
      await provider.clear();

      expect((await restart()).runs, isEmpty);
    });

    test('the runs of another wallet load with that wallet', () async {
      await bitwindow.recordingRuns.replaceRuns('other', [
        stored('a:0', consolidationpb.RunStatus.RUN_STATUS_PENDING, txid: 'other1'),
      ]);
      expect(provider.runs, isEmpty);

      walletReader.switchTo('other');
      await pumpEventQueue();

      expect(provider.runs.single.txid, 'other1');
    });
  });

  test('follows a lost send that the list holds before the send returns', () async {
    orchestrator.wallet.failSend = true;
    orchestrator.wallet.detailInputs = [
      TransactionInput(prevTxid: 'a', prevVout: 0),
      TransactionInput(prevTxid: 'b', prevVout: 0),
    ];
    transactions.walletTransactions = [
      WalletTransaction(
        txid: 'lost1',
        payments: [TransactionPayment(address: 'tb1qfresh', amountSats: Int64(99823))],
        confirmationTime: Confirmation(height: 900000),
      ),
    ];

    await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
    await pumpEventQueue();

    expect(provider.runs.single.txid, 'lost1');
    expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
  });

  group('a send whose reply got lost', () {
    WalletTransaction payment(String txid, {String address = 'tb1qfresh', int height = 0}) => WalletTransaction(
      txid: txid,
      payments: [TransactionPayment(address: address, amountSats: Int64(99823))],
      confirmationTime: Confirmation(height: height),
    );

    Future<void> list(List<WalletTransaction> rows) async {
      transactions.walletTransactions = rows;
      transactions.notifyListeners();
      await pumpEventQueue();
    }

    setUp(() async {
      orchestrator.wallet.failSend = true;
      await provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)]));
      orchestrator.wallet.detailInputs = [
        TransactionInput(prevTxid: 'a', prevVout: 0),
        TransactionInput(prevTxid: 'b', prevVout: 0),
      ];
    });

    test('follows the transaction that pays its address and spends its coins', () async {
      final run = provider.runs.single;
      expect(run.status, ConsolidationRunStatus.failed);

      await list([payment('lost1')]);

      expect(run.txid, 'lost1');
      expect(run.status, ConsolidationRunStatus.pending);
      expect(run.error, isNull);
      expect(run.vbytes, 177);
      expect(run.outputSats, 99823);
      expect(bitwindow.recordingRuns.held, {'a:0', 'b:0'});

      await list([payment('lost1', height: 900000)]);

      expect(run.status, ConsolidationRunStatus.confirmed);
      expect(bitwindow.recordingRuns.held, isEmpty, reason: 'the marks of spent coins go');
      expect(provider.startBlockReason, isNull);
    });

    test('confirms at once when the transaction already has a block', () async {
      await list([payment('lost1', height: 900000)]);

      expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
      expect(bitwindow.recordingRuns.held, isEmpty);
    });

    test('ignores a payment to another address', () async {
      await list([payment('other', address: 'tb1qother', height: 900000)]);

      expect(provider.runs.single.status, ConsolidationRunStatus.failed);
      expect(orchestrator.wallet.detailRequests, isEmpty);
    });

    test('ignores a payment to its address that spends none of its coins', () async {
      orchestrator.wallet.detailInputs = [TransactionInput(prevTxid: 'c', prevVout: 0)];

      await list([payment('outside', height: 900000)]);

      final run = provider.runs.single;
      expect(run.status, ConsolidationRunStatus.failed);
      expect(run.txid, isNull);
      expect(bitwindow.recordingRuns.held, {'a:0', 'b:0'});
    });

    test('shows a failed read one time and reads again on the next list', () async {
      orchestrator.wallet.failDetails = true;
      await list([payment('lost1')]);
      await list([payment('lost1')]);

      final run = provider.runs.single;
      expect(run.status, ConsolidationRunStatus.failed);
      expect(run.error, endsWith('Core did not return the transaction'));
      expect('Core did not return the transaction'.allMatches(run.error!).length, 1);

      orchestrator.wallet.failDetails = false;
      await list([payment('lost1', height: 900000)]);

      expect(run.status, ConsolidationRunStatus.confirmed);
      expect(run.error, isNull);
    });

    test('skips a payment to its address that spends none of its coins', () async {
      orchestrator.wallet.inputsOf = {
        'outside': [TransactionInput(prevTxid: 'c', prevVout: 0)],
      };

      await list([payment('outside', height: 900001), payment('lost1', height: 900000)]);

      expect(provider.runs.single.txid, 'lost1');
      expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
    });

    test('takes only a transaction in a block after the user released the coins', () async {
      final run = provider.runs.single;
      await provider.unfreeze(run);
      expect(bitwindow.recordingRuns.held, isEmpty);

      await list([payment('lost1')]);
      expect(run.status, ConsolidationRunStatus.failed);
      expect(provider.startBlockReason, isNull);

      orchestrator.wallet.detailConfirmations = 1;
      await list([payment('lost1', height: 900000)]);
      expect(run.status, ConsolidationRunStatus.confirmed);
      expect(run.txid, 'lost1');
    });

    test('changes nothing when the network changes during the read', () async {
      final run = provider.runs.single;
      orchestrator.wallet.onDetails = () async {
        conf.network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
        await provider.onNetworkChanged();
      };

      await list([payment('lost1', height: 900000)]);

      expect(run.status, ConsolidationRunStatus.failed);
      expect(run.txid, isNull);
      expect(bitwindow.recordingRuns.held, {'a:0', 'b:0'}, reason: 'the old chain keeps its marks');
    });

    test('follows the transaction after a restart', () async {
      provider.dispose();
      provider = ConsolidationProvider();
      await pumpEventQueue();
      expect(provider.runs.single.status, ConsolidationRunStatus.failed);

      await list([payment('lost1', height: 900000)]);

      expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
      expect(provider.runs.single.txid, 'lost1');
      expect(bitwindow.recordingRuns.held, isEmpty);
    });
  });

  group('a replaced transaction', () {
    setUp(() => provider.start(walletId: 'wallet', plan: planOf([coin('a', 50000), coin('b', 50000)])));

    Future<void> replace(Map<String, String> replacements, {List<WalletTransaction> rows = const []}) async {
      transactions.replacements = replacements;
      transactions.walletTransactions = rows;
      transactions.notifyListeners();
      await pumpEventQueue();
    }

    test('moves its run to a bump from outside the app', () async {
      final detailsBefore = orchestrator.wallet.detailRequests.length;
      await replace({'txid1': 'bumped'});

      expect(provider.runs.single.txid, 'bumped');
      expect(provider.runs.single.status, ConsolidationRunStatus.pending);
      expect(orchestrator.wallet.detailRequests.skip(detailsBefore), [('wallet', 'bumped')]);
      expect(bitwindow.recordingRuns.runs['wallet']!.single.txid, 'bumped');

      await replace(
        {'txid1': 'bumped'},
        rows: [WalletTransaction(txid: 'bumped', confirmationTime: Confirmation(height: 900000))],
      );

      expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
      expect(bitwindow.recordingRuns.held, isEmpty);
      expect(provider.startBlockReason, isNull);
    });

    test('follows a bump of a bump', () async {
      await replace({'txid1': 'bumped', 'bumped': 'bumped again'});

      expect(provider.runs.single.txid, 'bumped again');
      expect(orchestrator.wallet.detailRequests.last, ('wallet', 'bumped again'));
    });

    test('ends its run and frees the coins when another payment spent a coin', () async {
      orchestrator.wallet.detailOutputs = [TransactionOutput(address: 'bcrt1qsomeoneelse', valueSats: Int64(7000))];
      await replace({'txid1': 'rival'});

      final run = provider.runs.single;
      expect(run.status, ConsolidationRunStatus.failed);
      expect(run.txid, 'rival');
      expect(run.error, contains('Another transaction spent a coin of this run'));
      expect(run.outputSats, 99823, reason: 'the run keeps its own output');
      expect(run.coinsFrozen, isFalse);
      expect(bitwindow.recordingRuns.held, isEmpty);
      expect(provider.startBlockReason, isNull);
    });

    test('of a cancel counts the coins it paid back', () async {
      orchestrator.wallet.detailOutputs = [
        TransactionOutput(address: 'tb1qcancel', valueSats: Int64(99500), isMine: true),
      ];
      await replace({'txid1': 'cancelled'});

      expect(provider.runs.single.status, ConsolidationRunStatus.pending);
      expect(provider.runs.single.outputSats, 99500);
    });

    test('leaves an added coin and its change out of the output', () async {
      orchestrator.wallet.detailOutputs = [
        TransactionOutput(address: 'tb1qchange', valueSats: Int64(5000000), isMine: true),
        TransactionOutput(address: 'tb1qfresh', valueSats: Int64(99000), isMine: true),
      ];
      await replace({'txid1': 'bumped'});

      expect(provider.runs.single.outputSats, 99000);
    });

    test('of a confirmed run after a reorganisation freezes its coins again', () async {
      await replace(
        {},
        rows: [WalletTransaction(txid: 'txid1', confirmationTime: Confirmation(height: 900000))],
      );
      expect(provider.runs.single.status, ConsolidationRunStatus.confirmed);
      expect(bitwindow.recordingRuns.held, isEmpty);

      await replace({'txid1': 'bumped'});

      expect(provider.runs.single.status, ConsolidationRunStatus.pending);
      expect(provider.runs.single.coinsFrozen, isTrue);
      expect(bitwindow.recordingRuns.held, {'a:0', 'b:0'});
    });

    test('in a circle changes nothing', () async {
      final detailsBefore = orchestrator.wallet.detailRequests.length;
      await replace({'txid1': 'other', 'other': 'txid1'});

      expect(provider.runs.single.txid, 'txid1');
      expect(orchestrator.wallet.detailRequests.length, detailsBefore);
    });

    test('from the bump dialog moves its run before the list has it', () async {
      await provider.followReplacement(walletId: 'wallet', oldTxid: 'txid1', newTxid: 'bumped');

      expect(provider.runs.single.txid, 'bumped');
      expect(orchestrator.wallet.detailRequests.last, ('wallet', 'bumped'));
    });

    test('of no run changes nothing', () async {
      await replace({'a plain send': 'bumped'});
      expect(provider.runs.single.txid, 'txid1');
    });
  });
}
