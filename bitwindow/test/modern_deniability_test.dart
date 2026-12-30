import 'dart:async';

import 'package:bitwindow/main.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/widgets/modern_deniability.dart';
import 'package:bitwindow/widgets/modern_utxos.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

class _Bitwindowd extends MockBitwindowdAPI {
  final calls = <String>[];
  String? failure;
  Completer<void>? hold;

  Future<void> _call(String call) async {
    await hold?.future;
    calls.add(call);
    if (failure case final failure?) {
      throw Exception(failure);
    }
  }

  @override
  Future<void> createDenial({
    required String txid,
    required int vout,
    required int numHops,
    required int delaySeconds,
    List<int>? targetUtxoSizes,
  }) => _call(
    'deny ${txid.substring(0, 2)}:$vout hops $numHops delay $delaySeconds'
    '${targetUtxoSizes == null ? '' : ' sizes ${[...targetUtxoSizes]..sort()}'}',
  );

  @override
  Future<void> pauseDenial(Int64 id) => _call('pause $id');

  @override
  Future<void> resumeDenial(Int64 id) => _call('resume $id');

  @override
  Future<void> cancelDenial(Int64 id) => _call('cancel $id');
}

class _Bitwindow extends FakeBitwindow {
  @override
  final _Bitwindowd bitwindowd = _Bitwindowd();
}

class _Consolidation extends ChangeNotifier implements ConsolidationProvider {
  @override
  Set<String> get reservedOutpoints => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Selection extends FakeCoinSelection {
  @override
  String? get error => null;

  @override
  bool isFrozen(String outpoint) => false;
}

UnspentOutput _coin(String id, int sats, {DenialInfo? denial}) => UnspentOutput(
  output: '${id * 32}:0',
  address: ownAddress,
  valueSats: Int64(sats),
  confirmations: 9,
  receivedAt: Timestamp.fromDateTime(DateTime(2026, 12, 14)),
  denialInfo: denial,
);

DenialInfo _denial(int id, {int done = 1, int hops = 3, bool paused = false, bool runs = true}) => DenialInfo(
  id: Int64(id),
  hopsCompleted: done,
  numHops: hops,
  executions: [for (var i = 0; i < done; i++) ExecutedDenial(toTxid: '$id${i}bb' * 16)],
  nextExecutionTime: runs ? Timestamp.fromDateTime(DateTime.now().add(const Duration(hours: 3, minutes: 5))) : null,
  pausedAt: paused ? Timestamp.fromDateTime(DateTime(2026, 12, 15)) : null,
);

void main() {
  late WalletFakes fakes;
  late _Bitwindow node;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final base = await registerModernFakes();
    addTearDown(base.sync.dispose);
    fakes = registerWalletFakes();
    node = _Bitwindow();
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(node)
      ..unregister<CoinSelectionProvider>()
      ..registerSingleton<CoinSelectionProvider>(_Selection())
      ..registerSingleton<ConsolidationProvider>(_Consolidation());
    fakes.transactions.utxos = [
      _coin('1a', 41000000, denial: _denial(7)),
      _coin('2b', 3000000, denial: _denial(8, done: 2, hops: 6, paused: true)),
      _coin('3c', 100000000),
      _coin('4d', 5000000),
      _coin('5e', 1000000, denial: _denial(9, done: 3, runs: false)),
    ];
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Widget page = const DeniabilityView(newWindow: null),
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
          child: QtPage(child: page),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await settle(tester);
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder row(String id) => key('denial_${id * 32}:0');
  Finder main(String label) => find.widgetWithText(ModernButton, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    await tester.enterText(find.descendant(of: field, matching: find.byType(TextField)), text);
    await settle(tester);
  }

  testWidgets('a plain coin starts with the values of the panel', (tester) async {
    await show(tester);
    expect(find.text('1 of 3 hops · Next in 3h04m'), findsOneWidget);
    expect(find.text('2 hops left'), findsOneWidget);
    await tap(tester, row('3c'));
    await modernShot('deniability');

    await tap(tester, key('deny_paranoid'));
    expect(find.text('6 hops'), findsOneWidget);
    await tap(tester, key('deny_delay'));
    await type(tester, key('deny_Hours'), '5');
    await modernShot('deny_delay');
    await tap(tester, main('Done'));
    expect(find.text('2 days 5 hr'), findsOneWidget);
    await tap(tester, key('deny_hops'));
    await type(tester, key('deny_Hops'), '2');
    await tap(tester, main('Done'));
    await tap(tester, key('deny_sizes'));
    await tap(tester, key('deny_add_size'));
    await tap(tester, key('deny_add_size'));
    expect(key('deny_add_size'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '0.1');
    await settle(tester);
    await modernShot('deny_sizes');
    await tap(tester, find.byType(ModernFieldButton).last);
    await tap(tester, main('Done'));
    expect(find.text('0.1000,0000 ECX'), findsOneWidget);

    await tap(tester, main('Start'));
    expect(node.bitwindowd.calls, ['deny 3c:0 hops 2 delay 190800 sizes [0, 10000000]']);
    expect(key('deny_panel'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the panel shows a wrong input and a failed start', (tester) async {
    await show(tester);
    await tap(tester, row('4d'));
    await tap(tester, key('deny_hops'));
    await type(tester, key('deny_Hops'), '0');
    await tap(tester, main('Done'));
    await tap(tester, main('Start'));
    expect(find.text('Enter 1 hop or more.'), findsOneWidget);
    expect(node.bitwindowd.calls, isEmpty);

    await tap(tester, key('deny_normal'));
    node.bitwindowd.failure = 'no peers';
    await tap(tester, main('Start'));
    expect(find.textContaining('no peers'), findsOneWidget);
    expect(key('deny_panel'), findsOneWidget);
  });

  testWidgets('deny all starts each coin with no active denial', (tester) async {
    await show(tester);
    await tap(tester, key('deny_all'));
    expect(find.text('Starting deniability on 3 UTXOs'), findsOneWidget);
    await modernShot('deny_all');
    node.bitwindowd.hold = Completer();
    await tap(tester, main('Deny All'));
    expect(find.text('Processing (0/3)...'), findsOneWidget);
    await tap(tester, key('modern_panel_close'));
    expect(key('deny_panel'), findsOneWidget);
    node.bitwindowd.hold!.complete();
    await settle(tester);
    expect(node.bitwindowd.calls, hasLength(3));
    expect(key('deny_panel'), findsNothing);
  });

  testWidgets('a coin with a denial pauses, resumes and cancels', (tester) async {
    await show(tester);
    await tap(tester, row('1a'));
    expect(find.text('Deniability Transactions'), findsOneWidget);
    await modernShot('denial');
    await tap(tester, main('Pause'));
    await tap(tester, key('denial_cancel'));
    await tap(tester, row('2b'));
    node.bitwindowd.failure = 'old row';
    await tap(tester, main('Resume'));
    expect(node.bitwindowd.calls, ['pause 7', 'cancel 7', 'resume 8']);
    expect(find.textContaining('Old row'), findsOneWidget);
  });

  testWidgets('a completed coin can start again from its panel', (tester) async {
    await show(tester);
    await tap(tester, row('5e'));
    await tap(tester, main('Deny'));
    await tap(tester, main('Start'));
    expect(node.bitwindowd.calls, ['deny 5e:0 hops 3 delay 900']);
    expect(key('denial_panel'), findsOneWidget);
  });

  testWidgets('the menu sorts, and the search filters', (tester) async {
    await show(tester);
    await tap(tester, key('tool_filter'));
    await tap(tester, find.text('Sort by Amount'));
    await tap(tester, key('tool_search'));
    await tester.enterText(find.byType(TextField), 'paused');
    await settle(tester);
    expect(row('2b'), findsOneWidget);
    expect(row('1a'), findsNothing);
    expect(find.text('No UTXOs match'), findsOneWidget);
  });

  testWidgets('the list shows a load, an error and no coins', (tester) async {
    fakes.transactions
      ..utxos = []
      ..coinsRead = false;
    await show(tester);
    expect(find.byType(ModernSkeletonRows), findsOneWidget);
    fakes.transactions
      ..coinsRead = true
      ..error = 'no server'
      ..notifyListeners();
    await settle(tester);
    expect(find.text('No server'), findsOneWidget);
    expect(find.text('No UTXOs available'), findsNothing);
    expect(tester.widget<ModernLink>(key('deny_all')).onTap, isNull);
  });

  testWidgets('the panel of a coin opens Deny as a step', (tester) async {
    await show(tester, page: const UtxosView());
    await tap(tester, key('utxo_${'3c' * 32}:0'));
    await tap(tester, key('utxo_deny'));
    expect(key('deny_panel'), findsOneWidget);
    await tap(tester, main('Start'));
    expect(node.bitwindowd.calls, ['deny 3c:0 hops 3 delay 900']);
    expect(key('utxo_panel'), findsOneWidget);
    expect(key('deny_panel'), findsNothing);
  });

  testWidgets('a denial that starts holds its panel over the coin', (tester) async {
    await show(tester, page: const UtxosView());
    await tap(tester, key('utxo_${'3c' * 32}:0'));
    await tap(tester, key('utxo_deny'));
    node.bitwindowd.hold = Completer();
    await tap(tester, main('Start'));
    await tap(tester, key('modern_panel_back'));
    await tap(tester, key('utxo_${'4d' * 32}:0'));
    expect(key('deny_panel'), findsOneWidget);

    node.bitwindowd.hold!.complete();
    await settle(tester);
    expect(key('deny_panel'), findsNothing);
  });

  testWidgets('the Home card shows the coins that move first', (tester) async {
    await show(tester, page: const SingleChildScrollView(child: DeniabilityCard()));
    expect(find.byType(ModernRow), findsNWidgets(DeniabilityCard.maxRows));
    expect(row('1a'), findsOneWidget);
    await modernShot('deniability_home');
  });

  testWidgets('its own window shows the page with a margin', (tester) async {
    await pumpModern(
      tester,
      SailWindowScaffold(
        title: SubWindowTypes.deniability.name,
        child: const ModernPushedPage(child: DeniabilityWindow()),
      ),
      size: SubWindowTypes.deniability.defaultSize!,
    );
    await settle(tester);
    expect(find.byType(DeniabilityView), findsOneWidget);
    expect(key('modern_page_back'), findsNothing);
    await modernShot('deniability_window');
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, dark) in [
    ('deniability_wide', const Size(1920, 1080), false),
    ('deniability_narrow_dark', const Size(760, 900), true),
  ]) {
    testWidgets('$name fits', (tester) async {
      await show(tester, size: size, dark: dark);
      await tap(tester, row('3c'));
      await modernShot(name);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a phone opens the panels over the whole screen', (tester) async {
    await show(tester, size: const Size(390, 844), phone: true);
    await modernShot('deniability_phone');
    await tap(tester, row('3c'));
    await modernShot('deny_phone');
    expect(tester.takeException(), isNull);
  });
}
