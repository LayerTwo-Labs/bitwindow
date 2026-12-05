import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/pages/wallet/wallet_multisig_lounge.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as multisigpb;
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _FakeMultisigAPI extends MockMultisigAPI {
  final groups = <String, multisigpb.MultisigGroup>{};
  final rows = <String, multisigpb.MultisigTransaction>{};

  @override
  Future<List<multisigpb.MultisigGroup>> listGroups() async => groups.values.toList();

  @override
  Future<multisigpb.MultisigGroup> saveGroup(multisigpb.MultisigGroup group) async => groups[group.id] = group;

  @override
  Future<List<multisigpb.MultisigTransaction>> listTransactions({String? groupId}) async =>
      rows.values.where((t) => groupId == null || t.groupId == groupId).toList();

  @override
  Future<multisigpb.MultisigTransaction> getTransaction(String transactionId) async {
    final tx = rows[transactionId];
    if (tx == null) {
      throw ConnectException(Code.notFound, 'transaction not found');
    }
    return tx;
  }

  @override
  Future<multisigpb.MultisigTransaction> saveTransaction(multisigpb.MultisigTransaction transaction) async =>
      rows[transaction.id] = transaction;
}

class _FakeLounge implements OrchestratorMultisigLoungeRPC {
  @override
  Future<mlpb.SyncGroupResponse> syncGroup({required mlpb.GroupData group, required String walletId}) async =>
      mlpb.SyncGroupResponse(confirmedSats: Int64(25000000), pendingSats: Int64(100000000), utxoCount: 1);

  @override
  Future<mlpb.RestoreHistoryResponse> restoreHistory({required mlpb.GroupData group, required String walletId}) async =>
      mlpb.RestoreHistoryResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  final OrchestratorMultisigLoungeRPC multisigLounge = _FakeLounge();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBitwindow extends MockAPI {
  _FakeBitwindow(this._multisig) : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final MultisigAPI _multisig;

  @override
  MultisigAPI get multisig => _multisig;
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? get activeWalletId => 'w1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _group = MultisigGroup(
  id: 'g1',
  name: 'Cold storage',
  n: 3,
  m: 2,
  keys: [
    for (final x in ['a', 'b', 'c'])
      MultisigKey(owner: x, xpub: 'xpub-$x', derivationPath: "m/48'/1'/0'/2'", isWallet: x == 'a'),
  ],
  created: 0,
);

MultisigTransaction _tx(String id, TxStatus status, {String? txid, int signed = 0}) => MultisigTransaction(
  id: id,
  groupId: _group.id,
  initialPSBT: 'cHNidP8',
  keyPSBTs: [
    for (final (i, x) in ['a', 'b', 'c'].indexed)
      KeyPSBTStatus(keyId: 'xpub-$x', psbt: 'cHNidP8', isSigned: i < signed),
  ],
  type: TxType.withdrawal,
  created: DateTime(2026, 12, 5),
  amount: 0.3,
  destination: 'bcrt1qdest',
  fee: 0.00000019,
  inputs: const [],
  txid: txid,
  status: status,
  requiredSignatures: 2,
);

void main() {
  late _FakeMultisigAPI api;

  setUpAll(loadBundledFonts);

  setUp(() async {
    await GetIt.I.reset();
    api = _FakeMultisigAPI();
    GetIt.I.registerSingleton<BitwindowRPC>(_FakeBitwindow(api));
    await registerTestDependencies();
    GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator());
    if (GetIt.I.isRegistered<WalletReaderProvider>()) {
      GetIt.I.unregister<WalletReaderProvider>();
    }
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
  });

  tearDown(() => GetIt.I.reset());

  test('a group keeps the pending balance of its watch wallet', () async {
    await MultisigStorage.saveGroups([_group]);

    await MultisigStateManager().refreshData();

    final group = MultisigStateManager().groups.single;
    expect(MultisigStateManager().errorMessage, isNull);
    expect(group.balance, 0.25);
    expect(group.pendingBalance, 1.0);
  });

  test('a draft is a withdrawal that is not broadcast and not voided', () {
    expect(_tx('d', TxStatus.needsSignatures).isDraft, isTrue);
    expect(_tx('d', TxStatus.readyToCombine, signed: 2).isDraft, isTrue);
    expect(_tx('d', TxStatus.broadcasted, txid: 'aa').isDraft, isFalse);
    expect(_tx('d', TxStatus.readyToCombine, txid: 'aa').isDraft, isFalse);
    expect(_tx('d', TxStatus.voided).isDraft, isFalse);
  });

  test('signature progress counts at most m signatures', () {
    expect(_tx('d', TxStatus.needsSignatures, signed: 1).signatureProgress(2), '1/2');
    expect(_tx('d', TxStatus.readyToCombine, signed: 3).signatureProgress(2), '2/2');
  });

  testWidgets('the groups table shows the pending balance', (tester) async {
    await tester.pumpSailPage(
      SizedBox(
        width: 1400,
        height: 400,
        child: MultisigGroupsTable(
          groups: [_group.copyWith(balance: 0.25, pendingBalance: 1.0)],
          selectedGroup: null,
          onSelectGroup: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending (BTC)'), findsOneWidget);
    expect(find.text('1.00000000'), findsOneWidget);
    expect(find.text('0.25000000'), findsOneWidget);
  });

  testWidgets('Void Draft sets a draft to Voided and shows only for a draft', (tester) async {
    await MultisigStorage.saveGroups([_group]);
    final draft = _tx('d1', TxStatus.needsSignatures);
    final sent = _tx('s1', TxStatus.broadcasted, txid: 'aa', signed: 2);
    await TransactionStorage.saveTransaction(draft);
    await TransactionStorage.saveTransaction(sent);

    final model = MultisigLoungeViewModel();
    final context = _FakeContext();
    Future<void> showMenu(MultisigTransaction tx) => tester.pumpSailPage(
      Column(
        children: [
          for (final item
              in model
                  .transactionRowMenu(
                    context,
                    TransactionRow(transaction: tx, hasWalletKeys: true, walletHasSigned: true),
                    _group,
                  )
                  .whereType<SailMenuItem>())
            item.child,
        ],
      ),
    );

    await showMenu(draft);
    expect(find.text('Void Draft'), findsOneWidget);
    await showMenu(sent);
    expect(find.text('Void Draft'), findsNothing);

    await tester.runAsync(() => model.voidDraft(draft));

    expect(model.transactionsError, isNull);
    expect(api.rows['d1']!.status, multisigpb.TxStatus.TX_STATUS_VOIDED);
    expect(api.rows['s1']!.status, multisigpb.TxStatus.TX_STATUS_BROADCASTED);
  });

  test('an imported PSBT does not open a voided draft again', () async {
    await MultisigStorage.saveGroups([_group]);
    await TransactionStorage.saveTransaction(_tx('d1', TxStatus.voided));

    await expectLater(
      TransactionStorage.addOrUpdateKeyPSBT('d1', 'xpub-b', 'cHNidP8', true),
      throwsA(isA<Exception>().having((e) => '$e', 'message', contains('voided'))),
    );
    await expectLater(
      TransactionStorage.updateKeyPSBT('d1', 'xpub-a', 'cHNidP8', isOwnedKey: true),
      throwsA(isA<Exception>().having((e) => '$e', 'message', contains('voided'))),
    );
    expect(api.rows['d1']!.status, multisigpb.TxStatus.TX_STATUS_VOIDED);
  });
}

class _FakeContext extends Fake implements BuildContext {}
