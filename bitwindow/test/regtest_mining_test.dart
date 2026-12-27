import 'dart:async';

import 'package:bitwindow/pages/mining/regtest_mining_tab.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/widgets/accounts_status_balance.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'test_utils.dart';

class _FakeConf extends ChangeNotifier implements BitcoinConfProvider {
  _FakeConf(this.network);

  @override
  BitcoinNetwork network;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mines {
  final List<(String, int)> calls = [];
  Completer<void>? hold;
  int failures = 0;

  Future<void> call(String address, int blocks) async {
    calls.add((address, blocks));
    await hold?.future;
    if (failures > 0) {
      failures--;
      throw Exception('http2: timeout awaiting response headers');
    }
  }
}

MockEnforcerRPC _register({bool connected = true}) {
  GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
  GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf(BitcoinNetwork.BITCOIN_NETWORK_REGTEST));
  final enforcer = MockEnforcerRPC()..setConnected(connected);
  GetIt.I.registerSingleton<EnforcerRPC>(enforcer);
  return enforcer;
}

RegtestMiningProvider _miner(_Mines mines, {int height = 500, String known = 'bcrt1qme'}) => RegtestMiningProvider(
  mine: mines.call,
  chainHeight: () async => height,
  address: () async => 'bcrt1qme',
  knownAddress: () => known,
);

void main() {
  setUp(() => GetIt.I.reset());

  test('mineOne mines one block to the wallet and drops a second call while busy', () async {
    _register();
    final mines = _Mines()..hold = Completer();
    final miner = _miner(mines);

    final first = miner.mineOne();
    await miner.mineOne();
    expect(miner.mining, isTrue);
    mines.hold!.complete();
    await first;

    expect(mines.calls, [('bcrt1qme', 1)]);
    expect(miner.blocksFound, 1);
    expect(miner.mining, isFalse);
  });

  test('a failed mine shows an error', () async {
    _register();
    final miner = RegtestMiningProvider(mine: (_, _) async => throw Exception('boom'), address: () async => 'a');

    await miner.mineOne();

    expect(miner.error, contains('boom'));
    expect(miner.blocksFound, 0);
  });

  test('auto mining finds a block every interval until switched off', () {
    fakeAsync((async) {
      _register();
      final mines = _Mines();
      final miner = _miner(mines);

      miner.setAutoMine(true);
      async.elapse(const Duration(seconds: 59));
      expect(mines.calls, isEmpty);
      async.elapse(const Duration(seconds: 1));
      expect(mines.calls, hasLength(1));

      miner.setInterval(0);
      expect(miner.intervalSeconds, 1);
      async.elapse(const Duration(seconds: 3));
      expect(mines.calls, hasLength(4));

      miner.setAutoMine(false);
      async.elapse(const Duration(seconds: 10));
      expect(mines.calls, hasLength(4));
    });
  });

  test('auto mining stops on a network change', () {
    fakeAsync((async) {
      _register();
      final mines = _Mines();
      final miner = _miner(mines);

      miner.setAutoMine(true);
      unawaited(miner.onNetworkChanged());
      async.elapse(const Duration(minutes: 5));

      expect(miner.autoMine, isFalse);
      expect(mines.calls, isEmpty);
    });
  });

  test('bootstrap mines up to coinbase maturity once, in chunks', () async {
    final enforcer = _register(connected: false);
    final mines = _Mines();
    final miner = _miner(mines, height: 3)..start();
    await pumpEventQueue();
    expect(mines.calls, isEmpty);

    enforcer.setConnected(true);
    await pumpEventQueue();
    enforcer.setConnected(false);
    enforcer.setConnected(true);
    await pumpEventQueue();

    expect(mines.calls, [
      for (final n in [20, 20, 20, 20, 18]) ('bcrt1qme', n),
    ]);
    miner.dispose();
  });

  test('a failed bootstrap chunk stops, and the next trigger tries again', () async {
    final enforcer = _register(connected: false);
    final mines = _Mines()..failures = 1;
    final miner = _miner(mines, height: 90)..start();

    enforcer.setConnected(true);
    await pumpEventQueue();
    expect(mines.calls, [('bcrt1qme', 11)]);
    expect(miner.error, contains('timeout'));

    enforcer.setConnected(false);
    enforcer.setConnected(true);
    await pumpEventQueue();

    expect(mines.calls, [('bcrt1qme', 11), ('bcrt1qme', 11)]);
    expect(miner.error, isNull);
    miner.dispose();
  });

  test('a rearmed bootstrap waits for the hold, then mines the new chain to maturity', () async {
    _register();
    final mines = _Mines();
    var height = 150;
    final miner = RegtestMiningProvider(
      mine: mines.call,
      chainHeight: () async => height,
      address: () async => 'bcrt1qme',
      knownAddress: () => 'bcrt1qme',
    )..start();
    await pumpEventQueue();
    expect(mines.calls, isEmpty);

    await miner.hold();
    height = 0;
    miner.rearmBootstrap();
    GetIt.I.get<EnforcerRPC>().notifyListeners();
    await pumpEventQueue();
    expect(mines.calls, isEmpty);

    miner.release();
    await pumpEventQueue();
    expect(mines.calls, [
      for (final n in [20, 20, 20, 20, 20, 1]) ('bcrt1qme', n),
    ]);
    miner.dispose();
  });

  test('a sub-window follows the enforcer but never bootstraps', () async {
    final enforcer = _register(connected: false);
    final mines = _Mines();
    final miner = _miner(mines, height: 3)..start(bootstrap: false);
    var notified = 0;
    miner.addListener(() => notified++);

    enforcer.setConnected(true);
    await pumpEventQueue();

    expect(miner.ready, isTrue);
    expect(notified, greaterThan(0));
    expect(mines.calls, isEmpty);
    miner.dispose();
  });

  test('bootstrap waits for a wallet address and skips a mature chain', () async {
    _register();
    final mines = _Mines();
    var known = '';
    final miner = RegtestMiningProvider(
      mine: mines.call,
      chainHeight: () async => 150,
      address: () async => 'bcrt1qme',
      knownAddress: () => known,
    )..start();
    await pumpEventQueue();
    known = 'bcrt1qme';
    GetIt.I.get<EnforcerRPC>().notifyListeners();
    await pumpEventQueue();

    expect(mines.calls, isEmpty);
    miner.dispose();
  });

  testWidgets('the regtest tab says the user is the only miner and mines on demand', (tester) async {
    _register();
    final mines = _Mines();
    final miner = _miner(mines);
    GetIt.I.registerSingleton<RegtestMiningProvider>(miner);
    await tester.pumpSailPage(const RegtestMiningTab());

    expect(find.text('You are in regtest mode, so you are the only miner.'), findsOneWidget);
    expect(find.text('Automatically Find a New Block Every'), findsOneWidget);

    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Find Next Block'));
    await tester.pump();
    expect(mines.calls, [('bcrt1qme', 1)]);

    await tester.enterText(find.byType(EditableText), '5');
    await tester.pump(const Duration(seconds: 1));
    expect(miner.intervalSeconds, 5);

    await tester.tap(find.byType(SailCheckbox));
    await tester.pump();
    expect(miner.autoMine, isTrue);
    await tester.pump(const Duration(seconds: 5));
    expect(mines.calls, hasLength(2));

    miner.setAutoMine(false);
  });

  test('maturing coins read compactly in the status bar', () {
    expect(compactMaturing(250, BitcoinUnit.btc), '250');
    expect(compactMaturing(0.5, BitcoinUnit.btc), formatBitcoinWithUnit(0.5, BitcoinUnit.btc));
    expect(compactMaturing(250, BitcoinUnit.sats), formatBitcoinWithUnit(250, BitcoinUnit.sats));
  });

  testWidgets('a point at auto-mine fills in its interval and flashes the box once', (tester) async {
    _register();
    final miner = _miner(_Mines());
    GetIt.I.registerSingleton<RegtestMiningProvider>(miner);
    await tester.pumpSailPage(const RegtestMiningTab());
    // The flash box is the bordered box around the checkbox row.
    Color? flash() => tester
        .widgetList<DecoratedBox>(find.ancestor(of: find.byType(SailCheckbox), matching: find.byType(DecoratedBox)))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.border != null && d.color != null)
        .color;
    expect(flash()!.a, 0);

    miner.pointAtAutoMine(20);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('20'), findsOneWidget);
    expect(flash()!.a, greaterThan(0));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(flash()!.a, 0, reason: 'the flash ends');
    expect(miner.autoMine, isFalse);
  });
}
