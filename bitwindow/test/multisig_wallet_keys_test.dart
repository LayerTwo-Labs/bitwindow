import 'dart:async';

import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/pages/wallet/wallet_multisig_lounge.dart';
import 'package:bitwindow/providers/hd_wallet_provider.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:connectrpc/connect.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as multisigpb;
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;

import 'fake_wallet_reader.dart';
import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _FakeMultisigAPI extends MockMultisigAPI {
  final groups = <String, multisigpb.MultisigGroup>{};
  final rows = <String, multisigpb.MultisigTransaction>{};

  @override
  Future<List<multisigpb.MultisigGroup>> listGroups() async => groups.values.toList();

  @override
  Future<multisigpb.MultisigGroup> saveGroup(
    multisigpb.MultisigGroup group,
  ) async => groups[group.id] = group;

  @override
  Future<List<multisigpb.MultisigTransaction>> listTransactions({
    String? groupId,
  }) async => rows.values.where((t) => groupId == null || t.groupId == groupId).toList();

  @override
  Future<multisigpb.MultisigTransaction> getTransaction(
    String transactionId,
  ) async {
    final tx = rows[transactionId];
    if (tx == null) {
      throw ConnectException(Code.notFound, 'transaction not found');
    }
    return tx;
  }

  @override
  Future<multisigpb.MultisigTransaction> saveTransaction(
    multisigpb.MultisigTransaction transaction,
  ) async => rows[transaction.id] = transaction;
}

/// Wallet "alpha" owns key 0 of each group, and wallet "beta" owns key 1.
class _FakeLounge implements OrchestratorMultisigLoungeRPC {
  static const owned = {'alpha': 0, 'beta': 1};

  /// When set, the second and later lookups of "alpha" wait for it.
  Completer<void>? hold;
  int alphaLookups = 0;

  /// When set, the next lookup waits for it.
  Completer<void>? holdNext;

  @override
  Future<mlpb.FindWalletKeysResponse> findWalletKeys({
    required mlpb.GroupData group,
    required String walletId,
  }) async {
    if (walletId == 'alpha' && ++alphaLookups > 1) {
      await hold?.future;
    }
    final next = holdNext;
    holdNext = null;
    await next?.future;
    return mlpb.FindWalletKeysResponse(
      walletKeyIndices: [if (owned[walletId] != null) owned[walletId]!],
    );
  }

  @override
  Future<mlpb.SyncGroupResponse> syncGroup({
    required mlpb.GroupData group,
    required String walletId,
  }) async => mlpb.SyncGroupResponse(utxoCount: 1);

  @override
  Future<mlpb.RestoreHistoryResponse> restoreHistory({
    required mlpb.GroupData group,
    required String walletId,
  }) async => mlpb.RestoreHistoryResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  final _FakeLounge multisigLounge = _FakeLounge();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBitwindow extends MockAPI {
  _FakeBitwindow(this._multisig) : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final MultisigAPI _multisig;

  @override
  MultisigAPI get multisig => _multisig;
}

class _FakeHd extends ChangeNotifier implements HDWalletProvider {
  @override
  bool get isInitialized => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _group = MultisigGroup(
  id: 'g1',
  name: 'Shared',
  n: 2,
  m: 2,
  keys: [
    for (final (i, x) in ['a', 'b'].indexed)
      MultisigKey(
        owner: x,
        xpub: 'xpub-$x',
        derivationPath: "m/84'/1'/0'",
        isWallet: i == 0,
      ),
  ],
  created: 0,
);

final _draft = MultisigTransaction(
  id: 'd1',
  groupId: _group.id,
  initialPSBT: 'cHNidP8',
  keyPSBTs: [
    for (final x in ['a', 'b']) KeyPSBTStatus(keyId: 'xpub-$x', psbt: 'cHNidP8', isSigned: false),
  ],
  type: TxType.withdrawal,
  created: DateTime(2026, 12, 6),
  amount: 0.2,
  destination: 'bcrt1qdest',
  fee: 0.00000019,
  inputs: const [],
  status: TxStatus.needsSignatures,
  requiredSignatures: 2,
);

List<int> _walletKeys(MultisigGroup group) => [
  for (final (i, key) in group.keys.indexed)
    if (key.isWallet) i,
];

void main() {
  late _FakeMultisigAPI api;
  late FakeWalletReader reader;
  late _FakeOrchestrator orchestrator;

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await GetIt.I.reset();
    api = _FakeMultisigAPI();
    reader = FakeWalletReader('alpha');
    GetIt.I.registerSingleton<BitwindowRPC>(_FakeBitwindow(api));
    await registerTestDependencies();
    orchestrator = _FakeOrchestrator();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    if (GetIt.I.isRegistered<WalletReaderProvider>()) {
      GetIt.I.unregister<WalletReaderProvider>();
    }
    GetIt.I.registerSingleton<WalletReaderProvider>(reader);
    await MultisigStorage.saveGroups([_group]);
    await TransactionStorage.saveTransaction(_draft);
  });

  tearDown(() => GetIt.I.reset());

  test(
    'loadGroups marks the keys of the active wallet, not the saved marks',
    () async {
      expect(_walletKeys((await MultisigStorage.loadGroups()).single), [0]);

      reader.switchTo('beta');
      expect(_walletKeys((await MultisigStorage.loadGroups()).single), [1]);

      reader.switchTo('gamma');
      expect(_walletKeys((await MultisigStorage.loadGroups()).single), isEmpty);

      reader.switchTo(null);
      expect(_walletKeys((await MultisigStorage.loadGroups()).single), isEmpty);
    },
  );

  test('the lounge reads the keys again when the wallet changes', () async {
    final model = MultisigLoungeViewModel();
    await model.initialize();
    expect(_walletKeys(model.multisigGroups.single), [0]);

    reader.switchTo('beta');
    await pumpEventQueue();
    expect(_walletKeys(model.multisigGroups.single), [1]);
    expect(
      model.canSign(model.transactions.single, model.multisigGroups.single),
      isTrue,
    );

    reader.switchTo('gamma');
    await pumpEventQueue();
    expect(_walletKeys(model.multisigGroups.single), isEmpty);
    expect(
      model.canSign(model.transactions.single, model.multisigGroups.single),
      isFalse,
    );

    model.dispose();
  });

  test('a slow read for the old wallet does not replace the read for the new wallet', () async {
    final state = MultisigStateManager();
    final slow = Completer<void>();
    orchestrator.multisigLounge.hold = slow;

    final old = state.refreshData();
    await pumpEventQueue();
    expect(orchestrator.multisigLounge.alphaLookups, 2);
    reader.switchTo('beta');
    await state.refreshData();
    expect(_walletKeys(state.groups.single), [1]);

    slow.complete();
    await old;
    expect(_walletKeys(state.groups.single), [1]);
  });

  test('a group that a dialog saves shows in the lounge at once', () async {
    final model = MultisigLoungeViewModel();
    await model.initialize();
    expect(model.multisigGroups, hasLength(1));

    await MultisigStorage.saveGroups([_group.copyWith(id: 'g2', name: 'New')]);
    await pumpEventQueue();

    expect(model.multisigGroups.map((g) => g.name), containsAll(['Shared', 'New']));
    model.dispose();
  });

  testWidgets('a read that a newer read overtakes keeps the lounge on screen', (tester) async {
    GetIt.I.registerSingleton<HDWalletProvider>(_FakeHd());
    await tester.pumpSailPage(const MultisigLoungeTab());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Shared'), findsWidgets);

    final older = Completer<void>();
    final newer = Completer<void>();
    orchestrator.multisigLounge.holdNext = older;
    reader.switchTo('beta');
    await tester.pump();
    orchestrator.multisigLounge.holdNext = newer;
    reader.switchTo('alpha');
    await tester.pump();

    older.complete();
    await tester.pump();
    expect(find.text('Multisig Groups'), findsWidgets);

    newer.complete();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
  });
}
