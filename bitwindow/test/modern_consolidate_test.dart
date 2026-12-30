import 'package:bitwindow/pages/wallet/wallet_consolidate.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/utils/consolidation.dart';
import 'package:bitwindow/widgets/modern_consolidate.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

class _Selection extends FakeCoinSelection {
  String? marksError;

  @override
  String? get error => marksError;

  @override
  bool isFrozen(String outpoint) => frozenOutpoints.contains(outpoint);
}

class _Consolidation extends ChangeNotifier implements ConsolidationProvider {
  @override
  List<ConsolidationRun> runs = [];
  @override
  bool running = false;
  @override
  String? startBlockReason;
  String? failure;
  final dropped = <ConsolidationRun>{};
  final calls = <String>[];
  ConsolidationPlan? started;

  @override
  int get sentCount => runs.where((run) => run.txid != null).length;
  @override
  int get confirmedCount => runs.where((run) => run.status == ConsolidationRunStatus.confirmed).length;
  @override
  Set<String> get reservedOutpoints => {};
  @override
  bool isDropped(ConsolidationRun run) => dropped.contains(run);

  @override
  Future<void> start({required String walletId, required ConsolidationPlan plan}) async {
    if (failure case final failure?) {
      throw Exception(failure);
    }
    started = plan;
  }

  @override
  void requestStop() => calls.add('stop');
  @override
  Future<void> clear() async => calls.add('clear');
  @override
  Future<void> sendAgain(ConsolidationRun run) async => calls.add('again ${run.index}');
  @override
  Future<void> unfreeze(ConsolidationRun run) async => calls.add('unfreeze ${run.index}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UnspentOutput _coin(String id, int sats) => UnspentOutput(
  output: '${id * 32}:0',
  address: ownAddress,
  valueSats: Int64(sats),
  confirmations: 9,
  safe: true,
  receivedAt: Timestamp.fromDateTime(DateTime(2026, 12, 12)),
);

ConsolidationRun _run(int index, ConsolidationRunStatus status, {String? error, bool frozen = false}) =>
    ConsolidationRun(
      index: index,
      outpoints: const [],
      coinCount: index == 0 ? 40 : 12,
      vbytes: 2600,
      outputSats: index == 0 ? 12000000 : 3000000,
      status: status,
      txid: 'cd' * 32,
      error: error,
      coinsFrozen: frozen,
    );

void main() {
  late WalletFakes fakes;
  late _Consolidation consolidation;
  late _Selection selection;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final base = await registerModernFakes();
    addTearDown(base.sync.dispose);
    fakes = registerWalletFakes();
    consolidation = _Consolidation();
    selection = _Selection()..frozenOutpoints = {'${'5e' * 32}:0'};
    GetIt.I
      ..unregister<CoinSelectionProvider>()
      ..registerSingleton<CoinSelectionProvider>(selection)
      ..registerSingleton<ConsolidationProvider>(consolidation);
    fakes.transactions.utxos = [
      _coin('1a', 40000),
      _coin('2b', 60000),
      _coin('3c', 90000),
      _coin('4d', 41000000),
      _coin('5e', 30000),
    ];
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      QtPageInsets(
        insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
        child: ModernBack(
          onBack: () async {},
          child: const QtPage(child: ConsolidateView()),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await settle(tester);
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder coin(String id) => key('coin_${id * 32}:0');
  Finder main(String label) => find.widgetWithText(ModernButton, label);
  VoidCallback? press(WidgetTester tester) => tester.widget<ModernButton>(find.byType(ModernButton)).onPressed;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('the limit and the ticks select the coins of the plan', (tester) async {
    await show(tester);
    expect(find.text('3 of 5 selected'), findsOneWidget);
    await modernShot('consolidate');

    await tap(tester, coin('3c'));
    expect(main('Consolidate 2 Coins'), findsOneWidget);
    await tap(tester, coin('5e'));
    expect(find.text('2 of 5 selected'), findsOneWidget);
    await tap(tester, key('coins_select'));
    expect(find.text('4 of 5 selected'), findsOneWidget);
    await tap(tester, key('coins_select'));
    expect(find.text('0 of 5 selected'), findsOneWidget);
    expect(press(tester), isNull);
  });

  testWidgets('the start takes the plan with the fee rate, and shows a failure', (tester) async {
    await show(tester);
    await tap(tester, key('plan_fee_rate'));
    await tap(tester, find.text('5 ${activeTicker.feeRate}'));
    consolidation.failure = 'no peers';
    await tap(tester, main('Consolidate 3 Coins'));
    expect(find.textContaining('No peers'), findsOneWidget);
    consolidation.failure = null;
    await tap(tester, main('Consolidate 3 Coins'));
    expect(consolidation.started!.coinCount, 3);
    expect(consolidation.started!.feeRateSatPerVbyte, 5);
    expect(find.textContaining('No peers'), findsNothing);
  });

  testWidgets('the plan tells why it waits, and how it works', (tester) async {
    consolidation.startBlockReason = 'The last consolidation still waits.';
    await show(tester);
    expect(find.text('The last consolidation still waits.'), findsOneWidget);
    expect(press(tester), isNull);
    await tap(tester, key('modern_panel_menu'));
    await tap(tester, find.text('About This Plan'));
    expect(find.textContaining('A new address for each transaction'), findsOneWidget);
    await modernShot('consolidate_about');
  });

  testWidgets('a closed plan opens again from its card', (tester) async {
    await show(tester);
    await tap(tester, key('modern_panel_close'));
    expect(key('plan_panel'), findsNothing);
    await modernShot('consolidate_closed');
    await tap(tester, key('plan_open'));
    expect(key('plan_panel'), findsOneWidget);
    expect(key('plan_open'), findsNothing);
  });

  testWidgets('the plan card opens the plan over an open run', (tester) async {
    consolidation.runs = [_run(0, ConsolidationRunStatus.confirmed)];
    await show(tester, size: const Size(1256, 1200));
    await tap(tester, key('modern_panel_close'));
    await tap(tester, key('run_0'));
    expect(key('run_panel'), findsOneWidget);
    await tap(tester, key('plan_open'));
    expect(key('run_panel'), findsNothing);
    expect(key('plan_panel'), findsOneWidget);
  });

  testWidgets('the runs show their state and actions', (tester) async {
    final failed = _run(1, ConsolidationRunStatus.failed, error: 'fee too low', frozen: true);
    final waits = _run(2, ConsolidationRunStatus.pending, frozen: true);
    consolidation
      ..runs = [_run(0, ConsolidationRunStatus.confirmed), failed, waits]
      ..dropped.add(waits);
    await show(tester, size: const Size(1256, 1200));
    expect(key('runs_clear'), findsNothing);
    final error = tester.getRect(find.text('Transaction 2: fee too low'));
    final failedRow = tester.getRect(key('run_1'));
    final nextRow = tester.getRect(key('run_2'));
    expect(error.top - failedRow.bottom, lessThan(nextRow.top - error.bottom));
    expect(error.left, tester.getRect(find.text('2 of 3 · 12 coins')).left);
    await tap(tester, key('run_2'));
    await modernShot('consolidate_runs');
    await tap(tester, main('Send Again'));
    await tap(tester, key('run_unfreeze'));
    expect(consolidation.calls, ['again 2', 'unfreeze 2']);
    await tap(tester, key('modern_panel_close'));
    expect(key('plan_panel'), findsOneWidget);
  });

  testWidgets('a consolidation that runs can stop, and a settled one clears', (tester) async {
    consolidation
      ..runs = [_run(0, ConsolidationRunStatus.sending)]
      ..running = true;
    await show(tester);
    await tap(tester, find.text('Stop'));
    consolidation
      ..runs = [_run(0, ConsolidationRunStatus.confirmed)]
      ..running = false
      ..notifyListeners();
    await settle(tester);
    await tap(tester, key('runs_clear'));
    expect(consolidation.calls, ['stop', 'clear']);
  });

  testWidgets('Clear closes the panel of a run', (tester) async {
    consolidation.runs = [_run(0, ConsolidationRunStatus.confirmed)];
    await show(tester, size: const Size(1256, 1200));
    await tap(tester, key('run_0'));
    expect(key('run_panel'), findsOneWidget);
    await tap(tester, key('runs_clear'));
    expect(key('run_panel'), findsNothing);
  });

  testWidgets('the menu hides the frozen coins', (tester) async {
    await show(tester);
    expect(coin('5e'), findsOneWidget);
    await tap(tester, key('tool_filter'));
    await tap(tester, find.text('Hide Frozen (1)'));
    expect(coin('5e'), findsNothing);
    await tap(tester, key('filter_No Frozen'));
    expect(coin('5e'), findsOneWidget);
  });

  testWidgets('the list shows a load, an error and no coins', (tester) async {
    fakes.transactions
      ..utxos = []
      ..coinsRead = false;
    await show(tester);
    expect(find.byType(ModernSkeletonRows), findsOneWidget);
    fakes.transactions
      ..coinsRead = true
      ..notifyListeners();
    selection
      ..marksError = 'no marks'
      ..notifyListeners();
    await settle(tester);
    expect(find.text('This wallet holds no coins'), findsNothing);
    expect(find.text('No marks'), findsOneWidget);
  });

  testWidgets('a multisig wallet shows why it cannot consolidate', (tester) async {
    fakes.wallets.open(multisig: wmpb.MultisigInfo(m: 2, n: 3));
    await show(tester);
    expect(find.text(consolidationBlockReason(fakes.wallets.activeWallet)!), findsOneWidget);
    expect(key('plan_panel'), findsNothing);
    await modernShot('consolidate_blocked');
  });

  for (final (name, size, dark) in [
    ('consolidate_wide', const Size(1920, 1080), false),
    ('consolidate_narrow_dark', const Size(760, 900), true),
  ]) {
    testWidgets('$name fits', (tester) async {
      await show(tester, size: size, dark: dark);
      if (size.width < modernTwoColumnWindow) {
        await tap(tester, key('plan_open'));
      }
      await modernShot(name);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a phone opens the plan as a sheet', (tester) async {
    await show(tester, size: const Size(390, 844), phone: true);
    await modernShot('consolidate_phone');
    await tap(tester, key('plan_open'));
    await modernShot('plan_phone');
    await tap(tester, main('Consolidate 3 Coins'));
    expect(consolidation.started, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
