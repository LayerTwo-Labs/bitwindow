import 'package:bitwindow/pages/cusf2/quantum_tab.dart';
import 'package:bitwindow/providers/bip360p_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/bip360.connect.spec.dart';
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/bip360.pb.dart' as b360;
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/validator.connect.spec.dart' as b360spec;
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/validator.pb.dart' as b360v;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/mocks/mocks.dart';
import 'test_utils.dart';

const _defaultKey = 'tb1pdefault';

class _FakeWalletRPC implements OrchestratorWalletRPC {
  wmpb.GetP2qhStatusResponse status = wmpb.GetP2qhStatusResponse();
  final List<(String, int)> savedVaults = [];

  @override
  Future<wmpb.GetP2qhStatusResponse> getP2qhStatus() async => status;

  @override
  Future<wmpb.GetVaultDefaultsResponse> getVaultDefaults() async =>
      wmpb.GetVaultDefaultsResponse(recoveryAddress: _defaultKey, delays: [144, 1008, 2016, 4032]);

  @override
  Future<void> setVaultConfig(String recoveryKey, int spendDelayBlocks) async {
    savedVaults.add((recoveryKey, spendDelayBlocks));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator extends ChangeNotifier implements OrchestratorRPC {
  @override
  final _FakeWalletRPC wallet = _FakeWalletRPC();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  List<UnspentOutput> utxos = [];

  @override
  List<UnspentOutput> get standardUtxos => utxos.where((u) => u.kind == UtxoKind.UTXO_KIND_STANDARD).toList();

  @override
  List<UnspentOutput> get p2qhUtxos => utxos.where((u) => u.kind == UtxoKind.UTXO_KIND_P2QH).toList();

  int fetches = 0;

  @override
  Future<void> fetch() async {
    fetches++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSync extends ChangeNotifier implements SyncProvider {
  @override
  SyncInfo? bip360pSyncInfo;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBip360pProvider extends ChangeNotifier implements Bip360pProvider {
  _FakeBip360pProvider(this.rpc);

  @override
  final Bip360pEnforcerRPC rpc;

  @override
  String? error;

  @override
  bool recovering = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockBip360pEnforcerRPC enforcer;
  late _FakeOrchestrator orchestrator;
  late _FakeTransactions transactions;

  setUp(() {
    enforcer = MockBip360pEnforcerRPC();
    enforcer.transport.on(b360spec.ValidatorService.name, 'GetChainTip', (_) => b360v.GetChainTipResponse());
    enforcer.transport.on(Bip360Service.name, 'GetVaultInfo', (_) => b360.GetVaultInfoResponse());
    orchestrator = _FakeOrchestrator();
    transactions = _FakeTransactions();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<Bip360pEnforcerRPC>(enforcer);
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());
    GetIt.I.registerSingleton<TransactionProvider>(transactions);
    GetIt.I.registerSingleton<SyncProvider>(_FakeSync());
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  test('fetch reads the recovery status and the vault defaults', () async {
    orchestrator.wallet.status = wmpb.GetP2qhStatusResponse(
      enforcerRunning: true,
      rootInstalled: true,
      recovering: true,
      recoveredOutputs: 3,
      pendingSpends: 1,
    );
    final provider = Bip360pProvider();
    await provider.fetch();

    expect(provider.recovering, isTrue);
    expect(provider.recoveredOutputs, 3);
    expect(provider.pendingSpends, 1);
    expect(provider.vaultDefaults?.recoveryAddress, _defaultKey);
    expect(provider.error, isNull);

    orchestrator.wallet.status = wmpb.GetP2qhStatusResponse(enforcerRunning: true, rootInstalled: true);
    await provider.fetch();
    expect(provider.recovering, isFalse);
    provider.dispose();
  });

  test('rescan asks the enforcer and refreshes the coins', () async {
    enforcer.transport.on(Bip360Service.name, 'RescanP2qh', (_) => b360.RescanP2qhResponse(recoveredOutputs: 2));
    final provider = Bip360pProvider();
    await provider.fetch();
    transactions.fetches = 0;

    expect(await provider.rescan(), 2);
    expect(enforcer.transport.calls.map((c) => c.$1), contains('/${Bip360Service.name}/RescanP2qh'));
    expect(transactions.fetches, 1);
    provider.dispose();
  });

  test('configureVault records the vault in the wallet file', () async {
    b360.ConfigureVaultRequest? seen;
    enforcer.transport.on(Bip360Service.name, 'ConfigureVault', (input) {
      seen = input as b360.ConfigureVaultRequest;
      return b360.ConfigureVaultResponse();
    });
    final provider = Bip360pProvider();

    await provider.configureVault('tb1pcustom', 1008);
    expect(seen?.recoveryKey, 'tb1pcustom');
    expect(seen?.spendDelayBlocks, 1008);
    expect(seen?.probe, isFalse);
    expect(orchestrator.wallet.savedVaults, [('tb1pcustom', 1008)]);
    provider.dispose();
  });

  testWidgets('a P2QH coin with a queued spend shows as waiting and cannot be sent again', (tester) async {
    GetIt.I.registerSingleton<Bip360pProvider>(_FakeBip360pProvider(enforcer));
    transactions.utxos = [
      UnspentOutput(
        output: 'aa' * 32 + ':0',
        address: 'tb1pqueued',
        valueSats: Int64(50000),
        kind: UtxoKind.UTXO_KIND_P2QH,
        pendingSpendTxid: 'bb' * 32,
      ),
      UnspentOutput(
        output: 'cc' * 32 + ':1',
        address: 'tb1pfree',
        valueSats: Int64(60000),
        kind: UtxoKind.UTXO_KIND_P2QH,
      ),
    ];
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

    await tester.pumpSailPage(const QuantumTab());

    expect(find.text(queuedSpendLabel), findsOneWidget);
    expect(find.text('Quantum-resistant'), findsOneWidget);
    final buttons = tester.widgetList<SailButton>(find.byType(SailButton)).where((b) => b.label == 'send').toList();
    expect(buttons, hasLength(2));
    expect(buttons.where((b) => b.onPressed == null), hasLength(1));
    expect(find.text('Rescan'), findsWidgets);
  });
}
