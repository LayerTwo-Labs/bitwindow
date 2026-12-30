import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:zside/pages/tabs/zside/modern_zside_panels.dart';
import 'package:zside/pages/tabs/zside/zside_bill_page.dart';
import 'package:zside/pages/tabs/zside/zside_melt_cast_page.dart';
import 'package:zside/pages/tabs/zside/zside_transfer_page.dart';
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/transactions_provider.dart';
import 'package:zside/providers/zside_provider.dart';
import 'package:zside/widgets/zside_pools_card.dart';

import '../../sail_ui/test/modern_harness.dart';
import 'mocks/rpc_mock_zside.dart';
import 'test_utils.dart';

const _tAddress = 'tmQ4BJzuaHQ8KL9Wh4s925R6EopAGax9pk';
const _zAddress = 'zs1q9legOargk0q03ugkkjrhptermv7gnz62kc7u20cp5rtxm7v4k';

class _RPC extends MockZSideRPC {
  final calls = <(String, List<Object?>)>[];
  Object? fault;
  double coins = 123;
  List<UnshieldedUTXO> transparent = [];
  List<ShieldedUTXO> private = [];
  ZSideBalanceBreakdown? pools;
  int historyReads = 0;
  int privateReads = 0;

  Future<String> _do(String method, List<Object?> args) async {
    calls.add((method, args));
    if (fault case final fault?) {
      throw fault;
    }
    return '$method-id';
  }

  List<Object?>? call(String method) => calls.where((c) => c.$1 == method).lastOrNull?.$2;

  @override
  Future<(double, double)> balance() async => (coins, 0.0);

  /// Holds getBalanceBreakdown until it completes, then throws [poolsFault] if set.
  Completer<void>? poolsGate;
  Object? poolsFault;

  void disconnect() {
    connected = false;
    notifyListeners();
  }

  @override
  Future<ZSideBalanceBreakdown> getBalanceBreakdown() async {
    await poolsGate?.future;
    if (poolsFault case final fault?) {
      throw fault;
    }
    return pools ??
        ZSideBalanceBreakdown(
          availableShieldedSats: 30000000,
          availableTransparentSats: 25000000,
          totalShieldedSats: 30000000,
          totalTransparentSats: 25000000,
        );
  }

  @override
  Future<List<CoreTransaction>> listTransactions() async {
    historyReads++;
    return [];
  }

  @override
  Future<List<String>> getShieldedWalletAddresses() async => [_zAddress];

  @override
  Future<List<UnshieldedUTXO>> listUnshieldedUTXOs() async => transparent;

  @override
  Future<List<ShieldedUTXO>> listShieldedUTXOs() async {
    privateReads++;
    return private;
  }

  @override
  Future<String> getSideAddress() async {
    if (fault case final fault?) {
      throw fault;
    }
    return _tAddress;
  }

  @override
  Future<String> getNewShieldedAddress() async => 'zs1new';

  @override
  Future<String> getNewTransparentAddress() async => 'tmNew';

  @override
  Future<String> shield(UnshieldedUTXO utxo, double amount) => _do('shield', [utxo.txid, amount]);

  @override
  Future<String> deshield(ShieldedUTXO utxo, double amount) => _do('deshield', [utxo.txid, amount]);

  @override
  Future<String> sendTransparent(String address, double amount, double feeSats) =>
      _do('sendTransparent', [address, amount, feeSats]);

  @override
  Future<String> sendShielded(String dest, double valueSats, double feeSats) =>
      _do('sendShielded', [dest, valueSats, feeSats]);
}

UnshieldedUTXO _coin(String id, double amount, int confirmations, {bool generated = false}) => UnshieldedUTXO(
  txid: id,
  address: _tAddress,
  amount: amount,
  confirmations: confirmations,
  generated: generated,
  raw: 'raw_$id',
);

ShieldedUTXO _note(String id, double amount, int confirmations) => ShieldedUTXO(
  txid: id,
  pool: 'orchard',
  type: 'note',
  outindex: 0,
  confirmations: confirmations,
  spendable: true,
  address: _zAddress,
  amount: amount,
  amountZat: btcToSatoshi(amount).toDouble(),
  memo: '',
  change: false,
  raw: 'raw_$id',
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _pump(WidgetTester tester, Widget page, {String window = 'desktop'}) async {
  final w = modernWindows[window]!;
  await pumpModern(tester, page, size: w.size, phone: w.phone, dark: w.dark, shell: true, onBack: () async {});
  await _settle(tester);
}

ModernButton _button(WidgetTester tester, String label) =>
    tester.widget<ModernButton>(find.widgetWithText(ModernButton, label));

Future<void> _press(WidgetTester tester, String label) => _tap(tester, find.widgetWithText(ModernButton, label));

Future<void> _amount(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const ValueKey('amount_field')), amount);
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a run time in a sentence writes the day in lower case', () {
    final now = DateTime.now();
    expect(zsideRunTime(now, inSentence: true), startsWith('today '));
    expect(zsideRunTime(DateTime(now.year, now.month, now.day + 1, 12), inSentence: true), 'tomorrow 12:00');
    expect(zsideRunTime(now), startsWith('Today '));
  });

  late _RPC rpc;
  late ZSideProvider zside;
  late CastProvider casts;
  late FakeWalletReader wallets;
  final clipboard = <String>[];

  setUpAll(loadModernFonts);

  Future<void> register({List<UnshieldedUTXO>? transparent, List<ShieldedUTXO>? private, double coins = 123}) async {
    await GetIt.I.reset();
    rpc = _RPC()
      ..coins = coins
      ..transparent = transparent ?? [_coin('t1', 0.2, 6), _coin('t2', 0.05, 2)]
      ..private = private ?? [_note('p1', 0.3, 12)];
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    wallets = FakeWalletReader();
    GetIt.I.registerSingleton<WalletReaderProvider>(wallets);
    GetIt.I.registerSingleton<BitcoinConfProvider>(FakeEcashConf());
    GetIt.I.registerSingleton<ZSideRPC>(rpc);
    GetIt.I.registerSingleton<SidechainRPC>(rpc);
    GetIt.I.registerSingleton<BitcoindConnection>(MockBitcoindConnection());
    await registerTestDependencies();
    GetIt.I.registerSingleton<SidechainTransactionsProvider>(SidechainTransactionsProvider());
    GetIt.I.registerSingleton<TransactionsProvider>(TransactionsProvider());
    final balance = SidechainBalanceProvider(sidechain: rpc);
    GetIt.I.registerSingleton<SidechainBalanceProvider>(balance);
    zside = ZSideProvider();
    GetIt.I.registerSingleton<ZSideProvider>(zside);
    casts = CastProvider();
    GetIt.I.registerSingleton<CastProvider>(casts);
    await balance.fetch();
    await pumpEventQueue();
  }

  setUp(() async {
    clipboard.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await register();
  });

  tearDown(() => GetIt.I.reset());

  void schedule(int powerOf) {
    final note = _note('p2', 0.1, 3);
    casts.addPendingUTXO([PendingDeshield(pow: powerOf, fromUTXO: note)], utxo: note);
  }

  for (final window in modernWindows.keys) {
    testWidgets('the ZSide page, $window', (tester) async {
      zside.utxosToMelt.add(PendingShield(utxo: _coin('t3', 0.1, 4), maxMinutes: 40, executeAction: () {}));
      schedule(24);
      await _pump(tester, const ZSideTransferTabPage(), window: window);
      await modernShot('zside_$window');
      if (window != 'narrow_dark') {
        await _tap(tester, find.widgetWithText(ModernAction, 'Melt'));
        await modernShot('zside_melt_$window');
      }
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(minutes: 41));
    });
  }

  test('a cast time in the past reads as 0 minutes', () {
    expect(formatExecuteIn(const Duration(minutes: -1)), '0 minutes');
    expect(formatExecuteIn(const Duration(minutes: -61)), '0 minutes');
  });

  test('a cast time uses the singular for a count of 1', () {
    expect(formatExecuteIn(const Duration(minutes: 61)), '1 hour 1 minute');
    expect(formatExecuteIn(const Duration(hours: 25)), '1 day 1 hour');
    expect(formatExecuteIn(const Duration(hours: 26)), '1 day 2 hours');
    expect(formatExecuteIn(const Duration(hours: 2)), '2 hours');
    expect(formatExecuteIn(const Duration(minutes: 1)), '1 minute');
    expect(formatExecuteIn(const Duration(days: 3)), '3 days');
  });

  testWidgets('the page lists the coins, sorts them and finds one', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    expect(find.text('0.2000,0000 ECX'), findsOneWidget);
    expect(find.text('tmQ4…x9pk · 6 confirmations'), findsOneWidget);
    expect(find.text('No pending melts or casts'), findsOneWidget);
    double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
    expect(top('shield_raw_t2'), lessThan(top('shield_raw_t1')));

    await _tap(tester, find.byKey(const ValueKey('tool_filter')));
    await _tap(tester, find.text('Sort by amount ↑'));
    expect(top('shield_raw_t2'), greaterThan(top('shield_raw_t1')));

    await _tap(tester, find.byKey(const ValueKey('tool_search')));
    await tester.enterText(find.byType(EditableText), 't1');
    await _settle(tester);
    expect(find.byKey(const ValueKey('shield_raw_t1')), findsOneWidget);
    expect(find.byKey(const ValueKey('shield_raw_t2')), findsNothing);
    expect(find.text('No UTXO matches'), findsOneWidget);
  });

  testWidgets('a wallet with no coins offers a deposit', (tester) async {
    await tester.runAsync(() => register(transparent: [], private: [], coins: 0));
    await _pump(tester, const ZSideTransferTabPage());
    expect(find.byKey(const ValueKey('deposit_coins')), findsOneWidget);
    expect(find.text('No transparent UTXOs'), findsOneWidget);
    expect(find.text('No private UTXOs'), findsOneWidget);
    await modernShot('zside_empty');
    await _tap(tester, find.widgetWithText(ModernAction, 'Cast'));
    expect(_button(tester, 'Cast').onPressed, isNull);
    await _tap(tester, find.widgetWithText(ModernAction, 'Melt'));
    expect(_button(tester, 'Melt').onPressed, isNull);
  });

  testWidgets('a wallet that did not load shows the error', (tester) async {
    zside.error = 'Could not load the ZSide wallet: node is down';
    await _pump(tester, const ZSideTransferTabPage());
    expect(find.text('Could not load the ZSide wallet: node is down'), findsOneWidget);
  });

  testWidgets('a tap on a second coin of one transaction opens its own panel', (tester) async {
    UnshieldedUTXO coin(String raw, double amount) =>
        UnshieldedUTXO(txid: 'tx', address: _tAddress, amount: amount, confirmations: 3, generated: false, raw: raw);
    await tester.runAsync(() => register(transparent: [coin('tx:0', 0.2), coin('tx:1', 0.05)]));
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('shield_tx:0')));
    expect(find.byType(ShieldPanel), findsOneWidget);

    await _tap(tester, find.byKey(const ValueKey('shield_tx:1')));
    expect(tester.widget<ShieldPanel>(find.byType(ShieldPanel)).coin?.raw, 'tx:1');
  });

  testWidgets('a tap on a transparent coin shields a part of it', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('shield_raw_t1')));
    expect(_button(tester, 'Shield').onPressed, isNull);
    await _amount(tester, '0.5');
    expect(find.text('The most is 0.1999,9000 ECX'), findsOneWidget);
    expect(_button(tester, 'Shield').onPressed, isNull);
    await _amount(tester, '0.1');
    expect(find.text('0.1000,1000 ECX'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await _settle(tester);
    expect(
      find.descendant(of: find.byKey(const ValueKey('amount_shown')), matching: find.text('0.1000,0000 ECX')),
      findsOneWidget,
    );
    await modernShot('zside_shield');
    await _press(tester, 'Shield');
    expect(rpc.call('shield'), ['t1', 0.1]);
    expect(find.text('Initiated shield of 0.1000,0000 ECX to your Z\u2011address'), findsOneWidget);
    expect(find.text('OPID: shield-id'), findsOneWidget);
    await modernShot('zside_shield_done');
    await _press(tester, 'Done');
    expect(find.byType(ModernPanel), findsNothing);
  });

  testWidgets('Max shields a coin with room for the fee, and a failure shows', (tester) async {
    rpc.fault = Exception('no proof');
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('shield_raw_t2')));
    await _tap(tester, find.byKey(const ValueKey('amount_max')));
    await _press(tester, 'Shield');
    expect(rpc.call('shield'), ['t2', 0.04999]);
    expect(find.text('No proof'), findsOneWidget);
    expect(_button(tester, 'Shield').onPressed, isNotNull);

    await _tap(tester, find.byKey(const ValueKey('amount_shown')));
    await _amount(tester, '1');
    expect(find.textContaining('The most is'), findsOneWidget);
    expect(find.text('No proof'), findsNothing);
  });

  testWidgets('a coinbase coin moves as a whole', (tester) async {
    await tester.runAsync(() => register(transparent: [_coin('cb', 0.5, 100, generated: true)]));
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('shield_raw_cb')));
    expect(find.text('This is a coinbase output, and you must shield 100% of the amount'), findsOneWidget);
    expect(find.byKey(const ValueKey('amount_field')), findsNothing);
    await _press(tester, 'Shield');
    expect(rpc.call('shield'), ['cb', 0.49999]);
  });

  testWidgets('Deshield asks for the coin, then moves an amount to a transparent address', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Deshield'));
    expect(find.text('Select a coin'), findsOneWidget);
    await _tap(tester, find.descendant(of: find.byType(ModernPanel), matching: find.byType(ModernRow)));
    await _amount(tester, '0.25');
    expect(find.text('tmQ4BJ…Gax9pk'), findsOneWidget);
    await _press(tester, 'Deshield');
    expect(rpc.call('deshield'), ['p1', 0.25]);
    expect(find.textContaining('Initiated deshield of 0.2500,0000 ECX to '), findsOneWidget);
    expect(find.text('OPID: deshield-id'), findsOneWidget);
  });

  testWidgets('Melt lists every coin it spends', (tester) async {
    await tester.runAsync(() => register(transparent: [for (var i = 0; i < 8; i++) _coin('t$i', 0.1, 6)]));
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Melt'));
    final value = find.byWidgetPredicate((w) => w is ModernText && w.text.split('\n').length == 8);
    expect(tester.widget<ModernText>(value).maxLines, greaterThanOrEqualTo(8));
    expect(_fontSize(tester, find.text('Melt From')), _fontSize(tester, find.text('Melt Fee')));
    expect(_fontSize(tester, value), _fontSize(tester, find.text('Melt Fee')));
  });

  testWidgets('the coins a cast spends use the size of the other rows', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Cast'));
    expect(_fontSize(tester, find.text('Deshield from (TXID)')), _fontSize(tester, find.text('Cast Fee')));
  });

  testWidgets('Melt shields every coin in steps', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Melt'));
    expect(find.text('All Transparent Coins'), findsOneWidget);
    expect(find.text('2 UTXOs'), findsOneWidget);
    expect(find.text('Up to 6 seconds'), findsOneWidget);
    expect(find.text('0.2499,8000 ECX'), findsOneWidget);
    await _press(tester, 'Melt');
    expect(find.textContaining('You will shield 2 coins for a total of 0.2500,0000 ECX'), findsOneWidget);
    expect(find.byKey(const ValueKey('melt_raw_t1')), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await _settle(tester);
    expect(rpc.calls.where((c) => c.$1 == 'shield').map((c) => c.$2.first).toSet(), {'t1', 't2'});
    expect(casts.autoMeltUTXOsOfSize, 0);
  });

  testWidgets('Do everything for me melts, then waits to cast', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Melt'));
    await _tap(tester, find.text('Do Everything for Me'));
    expect(find.textContaining('The entire process can take up to 7 days'), findsOneWidget);
    expect(find.text('Up to 7 days'), findsOneWidget);
    await modernShot('zside_everything');
    await _press(tester, 'Melt, Then Cast');
    expect(casts.autoMeltUTXOsOfSize, closeTo(0.24998, 1e-9));
    await tester.pump(const Duration(seconds: 7));
    await _settle(tester);
  });

  testWidgets('Cast adds the private coins to the next bills', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Cast'));
    expect(find.text('All Private Coins'), findsOneWidget);
    await modernShot('zside_cast');
    await _press(tester, 'Cast');
    expect(casts.scheduled, hasLength(4));
    expect(find.textContaining('Will cast to 4 new unique UTXOs'), findsOneWidget);
    expect(find.textContaining('Dont close the application'), findsOneWidget);
    await _press(tester, 'Done');
    final (bill, _) = casts.scheduled.first;
    await _tap(tester, find.byKey(ValueKey('bill_${bill.powerOf}')));
    expect(find.text('Pending Cast'), findsOneWidget);
    expect(find.text('ETA'), findsOneWidget);
    await modernShot('zside_pending_cast');
  });

  testWidgets('both kinds of coins consolidate into one', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Melt'));
    await _tap(tester, find.text('Consolidate Transparent'));
    await modernShot('zside_consolidate');
    await _press(tester, 'Consolidate');
    expect(rpc.call('sendTransparent'), ['tmNew', 24990000.0, 10000.0]);
    expect(find.text('Consolidated 2 transparent UTXOs'), findsOneWidget);
    await _press(tester, 'Done');

    await _tap(tester, find.widgetWithText(ModernAction, 'Cast'));
    await _tap(tester, find.text('Consolidate Private'));
    await _press(tester, 'Consolidate');
    expect(rpc.call('sendShielded'), ['zs1new', 29990000.0, 10000.0]);
    expect(find.text('TXID: sendShielded-id'), findsOneWidget);
  });

  testWidgets('the card menus send from each kind of coin', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('transparent_menu')));
    await _tap(tester, find.text('Send Transparent Coins'));
    await _amount(tester, '0.1');
    expect(_button(tester, 'Send').onPressed, isNull);
    await tester.enterText(find.byType(EditableText).last, ' tmOther ');
    await _settle(tester);
    expect(tester.widget<EditableText>(find.byType(EditableText).last).controller.text, 'tmOther');
    await modernShot('zside_send');
    await _press(tester, 'Send');
    expect(rpc.call('sendTransparent'), ['tmOther', 10000000.0, 1000.0]);
    expect(find.text('You sent 0.1000,0000 ECX to tmOther'), findsOneWidget);
    await _press(tester, 'Done');

    await _tap(tester, find.byKey(const ValueKey('private_menu')));
    await _tap(tester, find.text('Send Private Coins'));
    await _tap(tester, find.byKey(const ValueKey('amount_max')));
    await tester.enterText(find.byType(EditableText).last, 'zsOther');
    await _settle(tester);
    rpc.fault = Exception('insufficient funds');
    await _press(tester, 'Send');
    expect(rpc.call('sendShielded'), ['zsOther', 29999000.0, 1000.0]);
    expect(find.text('Insufficient funds'), findsOneWidget);
  });

  testWidgets('a search that hides the transparent coins keeps the most a send can pay', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('tool_search')));
    await tester.enterText(find.byType(EditableText), 'nothing matches');
    await _settle(tester);
    await _tap(tester, find.byKey(const ValueKey('transparent_menu')));
    await _tap(tester, find.text('Send Transparent Coins'));
    expect(find.byKey(const ValueKey('amount_max')), findsOneWidget);
    await _amount(tester, '0.1');
    expect(find.textContaining('The most is'), findsNothing);
  });

  testWidgets('a send reads the coins and the history again', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('transparent_menu')));
    await _tap(tester, find.text('Send Transparent Coins'));
    await _amount(tester, '0.1');
    await tester.enterText(find.byType(EditableText).last, 'tmOther');
    await _settle(tester);
    final history = rpc.historyReads;
    final coins = rpc.privateReads;
    await _press(tester, 'Send');
    expect(rpc.historyReads, greaterThan(history));
    expect(rpc.privateReads, greaterThan(coins));
  });

  testWidgets('the pools card names the unit of a pending amount', (tester) async {
    rpc.pools = ZSideBalanceBreakdown(
      availableShieldedSats: 30000000,
      availableTransparentSats: 25000000,
      totalShieldedSats: 40000000,
      totalTransparentSats: 25000000,
    );
    rpc.connected = true;
    await _pump(tester, const ZSidePoolsCard());
    expect(find.text('0.1000,0000 ECX pending'), findsOneWidget);
  });

  testWidgets('the pools card drops a read error when the node stops', (tester) async {
    final gate = rpc.poolsGate = Completer<void>();
    rpc.connected = true;
    await _pump(tester, const ZSidePoolsCard());
    rpc.disconnect();
    rpc.poolsFault = Exception('connection refused');
    gate.complete();
    await _settle(tester);
    expect(find.byType(ModernCardError), findsNothing);
  });

  testWidgets('the card menus show and copy the addresses', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('private_menu')));
    await _tap(tester, find.text('Receive Private Coins'));
    expect(find.byType(ModernQr), findsOneWidget);
    await modernShot('zside_receive');
    await _press(tester, 'Generate New Address');
    expect(tester.widget<ModernQr>(find.byType(ModernQr)).data, 'zs1new');

    await _tap(tester, find.byKey(const ValueKey('private_menu')));
    await _tap(tester, find.text('Copy Address'));
    expect(clipboard.last, _zAddress);
    await _tap(tester, find.byKey(const ValueKey('transparent_menu')));
    await _tap(tester, find.text('Copy Address'));
    expect(clipboard.last, _tAddress);
    await tester.pump(const Duration(seconds: 6));
    rpc.fault = Exception('locked');
    await _tap(tester, find.byKey(const ValueKey('transparent_menu')));
    await _tap(tester, find.text('Copy Address'));
    expect(find.textContaining('Could not get a transparent address'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await _settle(tester);
  });

  testWidgets('Receive makes a private address when the wallet has none yet', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    zside.zsideAddress = '';
    await _tap(tester, find.byKey(const ValueKey('private_menu')));
    await _tap(tester, find.text('Receive Private Coins'));
    expect(tester.widget<ModernQr>(find.byType(ModernQr)).data, 'zs1new');
  });

  testWidgets('Copy address makes a private address when the wallet has none yet', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    zside.zsideAddress = '';
    await _tap(tester, find.byKey(const ValueKey('private_menu')));
    await _tap(tester, find.text('Copy Address'));
    expect(clipboard.last, 'zs1new');
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a panel of the wallet closes when the wallet changes', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.byKey(const ValueKey('private_menu')));
    await _tap(tester, find.text('Receive Private Coins'));
    expect(find.byType(ModernQr), findsOneWidget);
    wallets.select('w2');
    await _settle(tester);
    expect(find.byType(ModernQr), findsNothing);
  });

  testWidgets('on a phone, the most a send can pay follows the balance', (tester) async {
    ZSideBalanceBreakdown pools(int shielded) => ZSideBalanceBreakdown(
      availableShieldedSats: shielded,
      availableTransparentSats: 25000000,
      totalShieldedSats: shielded,
      totalTransparentSats: 25000000,
    );
    rpc.pools = pools(0);
    await zside.fetch();
    await _pump(tester, const ZSideTransferTabPage(), window: 'phone');
    await _tap(tester, find.byKey(const ValueKey('private_menu')));
    await _tap(tester, find.text('Send Private Coins'));
    await _amount(tester, '0.1');
    expect(find.textContaining('The most is'), findsOneWidget);

    rpc.pools = pools(30000000);
    await zside.fetch();
    await _settle(tester);
    expect(find.textContaining('The most is'), findsNothing);
  });

  testWidgets('the Melt/Cast tab leads with the work in progress and the Melt panel', (tester) async {
    zside.utxosToMelt.add(PendingShield(utxo: _coin('t3', 0.1, 4), maxMinutes: 40, executeAction: () {}));
    await _pump(tester, const ZSideMeltCastTabPage());
    expect(find.byType(ModernPanel), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('In Progress')).dy,
      lessThan(tester.getTopLeft(find.text('Transparent UTXOs')).dy),
    );
    await _tap(tester, find.byKey(const ValueKey('melt_raw_t3')));
    expect(find.text('Pending Melt'), findsOneWidget);
    expect(find.text('raw_t3'), findsOneWidget);
    double size(String text) => tester.widget<Text>(find.text(text)).style!.fontSize!;
    expect([size('From Address'), size('Raw Transaction')], [size('Confirmations'), size('Confirmations')]);
    await modernShot('zside_pending_melt');
    await tester.pump(const Duration(minutes: 41));
  });

  testWidgets('on a phone, the Melt/Cast tab opens no panel by itself', (tester) async {
    await _pump(tester, const ZSideMeltCastTabPage(), window: 'phone');
    expect(find.byType(ModernPanel), findsNothing);
    expect(find.text('Transparent UTXOs'), findsOneWidget);
  });

  testWidgets('the panels explain melts, casts and bills', (tester) async {
    await _pump(tester, const ZSideTransferTabPage());
    await _tap(tester, find.widgetWithText(ModernAction, 'Melt'));
    await _tap(tester, find.byKey(const ValueKey('modern_panel_menu')));
    await _tap(tester, find.text('Melt Help'));
    expect(find.text('What Is Melting?'), findsOneWidget);
    await _tap(tester, find.widgetWithText(ModernAction, 'Cast'));
    await _tap(tester, find.byKey(const ValueKey('modern_panel_menu')));
    await _tap(tester, find.text('Cast Help'));
    expect(find.text('What Is Casting?'), findsOneWidget);
    expect(find.textContaining('0.0000,0001 ECX, 0.0000,0002 ECX'), findsOneWidget);
    expect(find.textContaining('For example, 0.7500,0000 ECX will be withdrawn'), findsOneWidget);
    expect(find.textContaining(' BTC'), findsNothing);
    await modernShot('zside_help');
    await _tap(tester, find.byKey(const ValueKey('modern_panel_back')));
    await _tap(tester, find.text('Bill Amounts'));
    expect(find.text('Saturday'), findsOneWidget);
    await modernShot('zside_bills_panel');
  });

  for (final window in ['desktop', 'phone']) {
    testWidgets('the bill page, $window', (tester) async {
      await _pump(tester, const ZSideBillPage(), window: window);
      expect(find.text('Sunday'), findsOneWidget);
      expect(find.textContaining('67 108 864'), findsOneWidget);
      expect(find.textContaining('2.6843,5456'), findsOneWidget);
      expect(find.textContaining('Amounts below 1 ECX are in szats.'), findsOneWidget);
      await modernShot('zside_bills_$window');
      expect(tester.takeException(), isNull);
    });
  }
}

double? _fontSize(WidgetTester tester, Finder finder) => tester
    .renderObject<RenderParagraph>(find.descendant(of: finder, matching: find.byType(RichText), matchRoot: true).first)
    .text
    .style
    ?.fontSize;
