import 'dart:async';

import 'package:bitwindow/sidechains/sidepot/sidepot_game_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show UnspentOutput;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';
import 'test_utils.dart';

/// A window that shows the whole page.
const tall = Size(1256, 1300);

const _account = 'spot:9d2c41e07ab35f6618c0de4472b9f1a35e80';

class _Node extends ChangeNotifier implements SidepotRPC {
  final calls = <(String, dynamic)>[];
  Object? fault;
  int fork = 0;
  int held = 250000000;
  int nonce = 4;

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    if (fault case final fault?) {
      throw fault;
    }
    switch (method) {
      case 'game_state':
        return {
          'fork_height': fork,
          'round': 3,
          'pot_sats': 1240000000,
          'price_sats': 2100000,
          'left': 42,
          'keys': 118,
          'next_step_ppm': 25000,
          'l1_height': 902118,
          'clock': 100,
        };
      case 'game_my_account':
        return {
          'address': _account,
          'balance_sats': 300000000,
          'nonce': 4,
          'preview': {'balance_sats': held, 'nonce': nonce, 'keys': 7},
        };
      case 'list_mempool':
        return [
          {'txid': 'b' * 64},
        ];
    }
    calls.add((method, params));
    return switch (method) {
      'game_fund' => 'b' * 64,
      _ => {'entry': 'beef', 'nonce': nonce + calls.length, 'expires': 200, 'max_price_sats': 2500000},
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet implements OrchestratorWalletRPC {
  final sent = <(String?, double?)>[];
  Object? fault;
  Completer<void>? hold;

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) async => 4;

  @override
  Future<wmpb.ListTransactionsResponse> listTransactions({required String walletId, int count = 0}) async =>
      wmpb.ListTransactionsResponse();

  @override
  Future<wmpb.SendTransactionResponse> sendTransaction({
    required String walletId,
    required Map<String, int> destinations,
    double? feeRateSatPerVbyte,
    int? fixedFeeSats,
    UnspentOutput? notificationInput,
    String? opReturnHex,
    String? opReturnMessage,
    List<UnspentOutput>? requiredInputs,
    String subtractFeeFromAddress = '',
    bool subtractFeeFromAmount = false,
    bool allowReplay = false,
  }) async {
    await hold?.future;
    if (fault case final fault?) {
      throw fault;
    }
    sent.add((opReturnHex, feeRateSatPerVbyte));
    return wmpb.SendTransactionResponse(txid: 'a' * 64);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Wallet wallet = _Wallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Node node;
  late _Wallet wallet;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    node = _Node();
    final orchestrator = _Orchestrator();
    wallet = orchestrator.wallet;
    GetIt.I
      ..registerSingleton<SidepotRPC>(node)
      ..registerSingleton<OrchestratorRPC>(orchestrator);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      Scaffold(
        backgroundColor: Colors.transparent,
        body: QtPageInsets(
          insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
          child: ModernBack(onBack: () async {}, child: const SidepotGamePage()),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Finder button(String label) => find.widgetWithText(ModernButton, label);
  Finder action(String label) => find.widgetWithText(ModernAction, label);
  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));

  testWidgets('the page shows the pot, the clock, the price and the account', (tester) async {
    await open(tester);
    expect(find.text('Round 3'), findsOneWidget);
    expect(find.text('12.4 ECX'), findsOneWidget);
    expect(find.text('The last buyer wins 9.3 ECX when the clock runs out.'), findsOneWidget);
    expect(find.text('42 blocks left'), findsOneWidget);
    expect(find.text('eCash block 902 118'), findsOneWidget);
    expect(find.text('0.021 ECX'), findsOneWidget);
    expect(find.text('118 keys bought this round'), findsOneWidget);
    expect(find.textContaining('The price rises 2.5%'), findsOneWidget);
    expect(find.text('2.5 ECX'), findsOneWidget);
    expect(find.textContaining('7 keys this round'), findsOneWidget);
    expect(find.textContaining('3 ECX as of the last Sidepot block'), findsOneWidget);
    expect(find.text('Getting ECX Into the Game'), findsOneWidget);
    expect(find.text('Your Pending Moves'), findsNothing);
  });

  testWidgets('the account row copies the full address', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add('${(call.arguments as Map)['text']}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester);
    await tap(tester, find.text('Account'));
    expect(copied, [_account]);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a buy signs the keys, pays three times the estimate, and waits as a pending move', (tester) async {
    await open(tester, size: tall);
    await tap(tester, action('Buy Keys'));
    await tester.enterText(field('sidepot_keys'), '3');
    await settle(tester);
    expect(find.textContaining('Costs 0.063 ECX from the game account'), findsOneWidget);
    expect(find.textContaining('it pays 3 times the next-block estimate'), findsOneWidget);
    await modernShot('sidepot_buy');
    await tap(tester, button('Buy'));
    expect(node.calls.single.$1, 'game_sign_buy');
    expect(node.calls.single.$2, [3, null]);
    expect(wallet.sent, [('beef', 12.0)]);
    expect(find.textContaining('Buy sent in eCash transaction ${'a' * 64}'), findsOneWidget);
    expect(find.textContaining('Buy 3 keys: about 0.063 ECX, at most 0.075 ECX'), findsOneWidget);
    expect(find.text('Waiting for an eCash block.'), findsOneWidget);
    expect(find.textContaining('once your pending move has counted'), findsOneWidget);
    await modernShot('sidepot_buy_done');
    await tap(tester, button('Done'));
    expect(find.textContaining('Buy sent in'), findsNothing);
  });

  testWidgets('a game panel closes when the wallet changes', (tester) async {
    await open(tester, size: tall);
    await tap(tester, action('Buy Keys'));
    expect(field('sidepot_keys'), findsOneWidget);
    (GetIt.I.get<WalletReaderProvider>() as FakeWallet).open(testWalletData('w2', 'Savings'));
    await settle(tester);
    expect(field('sidepot_keys'), findsNothing);
  });

  testWidgets('a buy above the balance says so and cannot run', (tester) async {
    node.held = 100000;
    await open(tester);
    await tap(tester, action('Buy Keys'));
    expect(find.text('The game account holds 0.001 ECX. Put ECX in it first.'), findsOneWidget);
    expect(tester.widget<ModernButton>(button('Buy')).onPressed, isNull);
    await modernShot('sidepot_buy_short');
  });

  testWidgets('a wrong fee rate stops the buy before the node signs it', (tester) async {
    await open(tester);
    await tap(tester, action('Buy Keys'));
    await tester.enterText(field('sidepot_fee'), '5000');
    await tap(tester, button('Buy'));
    expect(find.textContaining('Give the eCash fee rate as a whole number'), findsOneWidget);
    expect(node.calls, isEmpty);
    expect(wallet.sent, isEmpty);
  });

  testWidgets('a cash-out with an empty field takes everything', (tester) async {
    await open(tester, size: tall);
    await tap(tester, action('Cash Out'));
    await modernShot('sidepot_cash_out');
    expect(find.textContaining('A buy counts'), findsNothing);
    await tap(tester, button('Cash Out to This Wallet'));
    expect(node.calls.single.$1, 'game_sign_cashout');
    expect(node.calls.single.$2, [0, null]);
    expect(find.text('Cash out everything'), findsOneWidget);
    await tap(tester, action('Cash Out'));
    await tap(tester, action('Cash Out'));
    await tester.enterText(field('sidepot_cashout'), 'x');
    await tap(tester, button('Cash Out to This Wallet'));
    expect(find.text('Give the amount in ECX, or leave it empty for everything.'), findsOneWidget);
    await tester.enterText(field('sidepot_cashout'), '0.0');
    await tap(tester, button('Cash Out to This Wallet'));
    expect(node.calls, hasLength(1), reason: 'a typed 0 is not everything');
    expect(find.text('Give the amount in ECX, or leave it empty for everything.'), findsOneWidget);
  });

  testWidgets('a move into the game sends the amount in sats', (tester) async {
    await open(tester, size: tall);
    await tap(tester, action('Move to Game'));
    await tap(tester, button('Move to Game'));
    expect(find.text('Give the amount in ECX.'), findsOneWidget);
    await tester.enterText(field('sidepot_move'), '0.5');
    await tap(tester, button('Move to Game'));
    expect(node.calls.single.$1, 'game_fund');
    expect(node.calls.single.$2, [50000000, null, null]);
    expect(find.text('Move 0.5 ECX into the game'), findsOneWidget);
    expect(find.text('Waiting for the next Sidepot block.'), findsOneWidget);
  });

  testWidgets('a move into the game is closed before the fork', (tester) async {
    node.fork = 902200;
    await open(tester);
    expect(find.text('The rules change at eCash block 902 200, in 82 blocks.'), findsOneWidget);
    await tap(tester, action('Move to Game'));
    expect(find.text('Opens at eCash block 902 200, when the rules change.'), findsOneWidget);
    expect(tester.widget<ModernButton>(button('Move to Game')).onPressed, isNull);
  });

  testWidgets('a failed send shows in the panel, or on the page when the panel is closed', (tester) async {
    wallet.fault = Exception('no coins');
    await open(tester);
    await tap(tester, action('Buy Keys'));
    await tap(tester, button('Buy'));
    expect(find.text('No coins'), findsOneWidget);
    expect(find.text('Your Pending Moves'), findsNothing);

    wallet.hold = Completer<void>();
    await tap(tester, button('Buy'));
    await tap(tester, find.byKey(const ValueKey('modern_panel_close')));
    wallet.hold!.complete();
    await settle(tester);
    expect(find.text('That Did Not Go Through'), findsOneWidget);
    expect(find.text('No coins'), findsOneWidget);
  });

  testWidgets('a panel opens on its form after a move that went out while it was closed', (tester) async {
    await open(tester, size: tall);
    await tap(tester, action('Buy Keys'));
    wallet.hold = Completer<void>();
    await tap(tester, button('Buy'));
    await tap(tester, find.byKey(const ValueKey('modern_panel_close')));
    wallet.hold!.complete();
    await settle(tester);
    expect(find.textContaining('Buy sent in'), findsOneWidget);

    await tap(tester, action('Buy Keys'));
    expect(field('sidepot_keys'), findsOneWidget);
    expect(button('Done'), findsNothing);
  });

  testWidgets('a move that a later one replaced goes away with Dismiss', (tester) async {
    await open(tester, size: tall);
    await tap(tester, action('Buy Keys'));
    await tap(tester, button('Buy'));
    await tap(tester, button('Done'));
    node.nonce = 9;
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.textContaining('Settled: a later move of yours has counted'), findsOneWidget);
    await modernShot('sidepot_pending');
    await tap(tester, find.byKey(ValueKey('dismiss_${'a' * 64}')));
    expect(find.text('Your Pending Moves'), findsNothing);
  });

  testWidgets('a node that does not answer shows what to do and the error', (tester) async {
    node.fault = Exception('refused');
    await open(tester);
    expect(find.text('The Sidepot node is not answering'), findsOneWidget);
    expect(find.textContaining('Stop Sidepot and start it again'), findsOneWidget);
    expect(find.textContaining('Refused'), findsOneWidget);
    await modernShot('sidepot_error');
  });

  for (final (name, size, phone, dark) in [
    ('desktop', const Size(1256, 900), false, false),
    ('wide', const Size(1920, 1080), false, false),
    ('narrow_dark', const Size(760, 900), false, true),
    ('phone', const Size(390, 844), true, false),
  ]) {
    testWidgets('the game and its buy panel fit the $name window', (tester) async {
      await open(tester, size: size, phone: phone, dark: dark);
      expect(tester.takeException(), isNull);
      await modernShot('sidepot_$name');
      await tap(tester, action('Buy Keys'));
      expect(tester.takeException(), isNull);
      await modernShot('sidepot_buy_$name');
    });
  }

  testWidgets('the Classic look keeps its cards', (tester) async {
    tester.view.physicalSize = const Size(1256, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpSailPage(const SidepotGamePage());
    await settle(tester);
    for (final text in [
      'Pot',
      'Clock',
      'Key Price',
      'Buy Keys',
      'Your Game Account',
      'Move Sidepot Coins Into the Game',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('12'), findsOneWidget, reason: 'the fee hint');
    await tester.tap(find.text('Buy'));
    await settle(tester);
    expect(node.calls.single.$1, 'game_sign_buy');
    expect(find.text('Sent'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
