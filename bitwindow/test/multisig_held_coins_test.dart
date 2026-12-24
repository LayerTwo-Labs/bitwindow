import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/psbt_coordinator_modal.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as storage;
import 'package:sidechain_core/sidechain_core.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

const _regtestAddress = 'bcrt1qct8a8wlqkn3d5dq969h9pnsp6a4995pr4pevaz';

mlpb.MultisigUtxo _coin(String txid, int sats, {bool safe = true}) =>
    mlpb.MultisigUtxo(txid: txid, vout: 1, amountSats: Int64(sats), safe: safe);

MultisigTransaction _tx(String id, String coin, {TxStatus status = TxStatus.needsSignatures, String? txid}) =>
    MultisigTransaction(
      id: id,
      groupId: 'group',
      initialPSBT: 'psbt',
      type: TxType.withdrawal,
      created: DateTime(2026),
      amount: 0.2,
      destination: _regtestAddress,
      fee: 0,
      status: status,
      txid: txid,
      inputs: [UtxoInfo(txid: coin, vout: 1, amount: 0, confirmations: 0, address: '')],
      requiredSignatures: 2,
    );

MultisigGroup _group() => MultisigGroup(
  id: 'group',
  name: 'QA Duo',
  n: 3,
  m: 2,
  created: 0,
  keys: const [],
  balance: 1,
  utxos: 2,
);

final _coins = [_coin('aa', 50000000), _coin('bb', 50000000), _coin('cc', 7000, safe: false)];

class _RegtestConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Drafts extends MockMultisigAPI {
  final saved = <storage.MultisigTransaction>[];

  @override
  Future<storage.MultisigTransaction> saveTransaction(storage.MultisigTransaction transaction) async {
    saved.add(transaction);
    return transaction;
  }

  @override
  Future<List<storage.MultisigTransaction>> listTransactions({String? groupId}) async =>
      saved.where((tx) => groupId == null || tx.groupId == groupId).toList();
}

class _API extends MockAPI {
  _API() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _drafts = _Drafts();

  @override
  _Drafts get multisig => _drafts;
}

class _Lounge implements OrchestratorMultisigLoungeRPC {
  List<mlpb.MultisigHistoryInput>? held;

  @override
  Future<mlpb.CreateSpendPsbtResponse> createSpendPsbt({
    required mlpb.GroupData group,
    required String walletId,
    required List<mlpb.SpendDestination> destinations,
    double feeRateSatVb = 0,
    bool subtractFeeFromOutputs = false,
    List<mlpb.MultisigHistoryInput> heldInputs = const [],
  }) async {
    held = heldInputs;
    return mlpb.CreateSpendPsbtResponse(
      psbtBase64: 'cHNidP8=',
      feeSats: Int64(100),
      inputs: [mlpb.MultisigHistoryInput(txid: 'bb', vout: 1)],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Lounge multisigLounge = _Lounge();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? get activeWalletId => 'qa';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadBundledFonts);
  tearDown(() => GetIt.I.reset());

  group('spendableCoins', () {
    test('leaves out the coins of open drafts', () {
      final coins = spendableCoins(_coins, [_tx('a', 'aa'), _tx('b', 'aa')]);
      expect(coins.freeSats, 50000000);
      expect(coins.freeCount, 1);
      expect(coins.heldSats, 50000000);
      expect(coins.held.map((i) => '${i.txid}:${i.vout}'), ['aa:1']);
    });

    test('a voided or sent draft holds no coin', () {
      final coins = spendableCoins(_coins, [
        _tx('a', 'aa', status: TxStatus.voided),
        _tx('b', 'bb', status: TxStatus.broadcasted, txid: 'ff'),
      ]);
      expect(coins.freeSats, 100000000);
      expect(coins.freeCount, 2);
      expect(coins.heldSats, 0);
      expect(coins.held, isEmpty);
    });

    test('holds a spent coin of a draft for the server, with no amount', () {
      final coins = spendableCoins(_coins, [_tx('a', 'gone')]);
      expect(coins.freeSats, 100000000);
      expect(coins.heldSats, 0);
      expect(coins.held.single.txid, 'gone');
    });
  });

  group('CreateTransactionViewModel', () {
    CreateTransactionViewModel viewModel() => CreateTransactionViewModel(
      group: _group(),
      addressNetwork: BitcoinNetwork.BITCOIN_NETWORK_REGTEST,
      coins: spendableCoins(_coins, [_tx('a', 'aa')]),
    )..destinationController.text = _regtestAddress;

    test('refuses more than the free coins', () {
      final vm = viewModel()..amountController.text = '0.50000001';
      expect(vm.amountError, 'The amount is more than the available balance.');
      vm.amountController.text = '0.5';
      expect(vm.amountError, isNull);
    });

    test('MAX takes the free coins only', () async {
      final vm = viewModel();
      await vm.useMaxAmount();
      expect(vm.amountController.text, '0.50000000');
    });
  });

  testWidgets('shows the free balance and the amount that drafts hold', (tester) async {
    GetIt.I.registerSingleton<BitcoinConfProvider>(_RegtestConf());
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpSailPage(PSBTCoordinatorModal(group: _group(), coins: spendableCoins(_coins, [_tx('a', 'aa')])));
    await tester.binding.setSurfaceSize(const Size(1024, 700));
    await tester.pump();

    expect(find.textContaining('Available Balance: 0.50000000').hitTestable(), findsOneWidget);
    expect(find.textContaining('(1 UTXOs)'), findsOneWidget);
    expect(find.textContaining('Open drafts hold 0.50000000').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows no held line when no draft holds a coin', (tester) async {
    GetIt.I.registerSingleton<BitcoinConfProvider>(_RegtestConf());
    await tester.pumpSailPage(PSBTCoordinatorModal(group: _group(), coins: spendableCoins(_coins, const [])));

    expect(find.textContaining('Available Balance: 1.00000000'), findsOneWidget);
    expect(find.textContaining('Open drafts hold'), findsNothing);
  });

  testWidgets('a new draft holds the coins of the drafts in storage, also when the lounge did not reload', (
    tester,
  ) async {
    final api = _API();
    final orchestrator = _Orchestrator();
    GetIt.I.registerSingleton<BitwindowRPC>(api);
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    await TransactionStorage.saveTransaction(_tx('a', 'aa'));

    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    await tester.pumpWidget(const SizedBox());
    final vm =
        CreateTransactionViewModel(
            group: _group(),
            addressNetwork: BitcoinNetwork.BITCOIN_NETWORK_REGTEST,
            coins: spendableCoins(_coins, const []),
          )
          ..destinationController.text = _regtestAddress
          ..amountController.text = '0.2';
    addTearDown(vm.dispose);

    await tester.runAsync(() => vm.createTransaction(context));

    expect(vm.modalError, isNull);
    expect(orchestrator.multisigLounge.held?.map((i) => '${i.txid}:${i.vout}'), ['aa:1']);
    expect(api.multisig.saved, hasLength(2));
  });
}
