import 'dart:async';
import 'dart:io';

import 'package:bitnames/bitnames_module.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/modern_activity.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/fast_withdrawal_provider.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:bitwindow/widgets/modern_chain_home.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:thunder/thunder_module.dart';
import 'package:truthcoin/truthcoin_module.dart';
import 'package:zside/zside_module.dart';

import 'account_fixtures.dart';
import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'test_utils.dart';

class _ZSide extends ChangeNotifier with FakeNode implements ZSideRPC {
  final private = <(String, double, double)>[];
  final transparent = <(String, double, double)>[];
  int transparentSats = 20000000;
  String wallet = 'A';

  /// Fails each read of the balances.
  String? poolError;

  /// Holds the balances until the test completes it.
  Completer<void>? hold;

  /// Fails each read of the coins and the history, also while the node runs.
  String? readError;

  @override
  Future<List<SidechainUTXO>> listUTXOs() async {
    if (readError case final error?) {
      throw Exception(error);
    }
    return super.listUTXOs();
  }

  @override
  Future<List<CoreTransaction>> listTransactions() async {
    if (readError case final error?) {
      throw Exception(error);
    }
    return super.listTransactions();
  }

  void run(bool value) {
    connected = value;
    notifyListeners();
  }

  @override
  Sidechain get chain => ZSide();
  @override
  Future<ZSideBalanceBreakdown> getBalanceBreakdown() async {
    await hold?.future;
    if (poolError case final error?) {
      throw Exception(error);
    }
    return ZSideBalanceBreakdown(
      availableShieldedSats: 30000000,
      availableTransparentSats: transparentSats,
      totalShieldedSats: 31000000,
      totalTransparentSats: transparentSats,
    );
  }

  /// Holds a transparent send until the test completes it.
  Completer<void>? holdSend;

  /// Holds a new private address until the test completes it.
  Completer<void>? holdAddress;

  /// Fails each read of a new private address.
  String? addressError;

  @override
  Future<String> getNewShieldedAddress() async {
    await holdAddress?.future;
    if (addressError case final error?) {
      throw Exception(error);
    }
    return 'shld1q0fshr0ng2vyr5hk6eqtn8u4x3z7$wallet';
  }

  @override
  Future<String> sendShielded(String dest, double valueSats, double feeSats) async {
    private.add((dest, valueSats, feeSats));
    return 'a' * 64;
  }

  @override
  Future<String> sendTransparent(String dest, double valueSats, double feeSats) async {
    await holdSend?.future;
    transparent.add((dest, valueSats, feeSats));
    return 'b' * 64;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A node with one withdrawal output.
class _BusyThunder extends FakeThunder {
  String? failure;

  @override
  Future<List<CoreTransaction>> listTransactions() async {
    if (failure case final failure?) {
      throw Exception(failure);
    }
    return super.listTransactions();
  }
}

class _LockedNames extends FakeBitnames {
  bool confirmed = false;
  bool gone = false;
  String? failure;

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [
    if (!connected) throw Exception('node is stopped'),
    if (failure case final failure?) throw Exception(failure),
    if (!gone)
      BitnamesUTXO.fromJson({
        'outpoint': {
          'Regular': {'txid': '5' * 64, 'vout': 0},
        },
        'output': {
          'address': '3xWk7dEoLfqPbR9h',
          'content': {
            'Withdrawal': {'value': 7000, 'main_fee': 1000, 'main_address': 'bc1q'},
          },
        },
        'confirmed': confirmed,
      }),
  ];
}

class _ListlessNames extends _LockedNames {
  @override
  bool get listsTransactions => false;
  @override
  Future<List<CoreTransaction>> listTransactions() => throw UnimplementedError();
}

class _NoIndexNames extends _LockedNames {
  @override
  bool get listsTransactions => true;
  @override
  Future<List<CoreTransaction>> listTransactions() => throw Exception('HTTP 503');
}

/// A node with one deposit in a block that the wallet cannot spend yet.
class _MaturingThunder extends FakeThunder {
  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [
    SidechainUTXO(
      outpoint: '${'6' * 64}:0',
      address: 'addr',
      valueSats: 1000000,
      type: OutpointType.deposit,
      spendable: false,
    ),
  ];
}

/// A node with two deposits that mature after the given L1 blocks, and one that it lets spend.
class _TimedThunder extends FakeThunder {
  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [
    for (final (i, blocks) in [46, 1].indexed)
      SidechainUTXO(
        outpoint: '${'${7 + i}' * 64}:0',
        address: 'addr',
        valueSats: 1000000 * (i + 1),
        type: OutpointType.deposit,
        spendable: false,
        l1BlocksLeft: blocks,
      ),
    SidechainUTXO(outpoint: '${'9' * 64}:0', address: 'addr', valueSats: 5000, type: OutpointType.deposit),
  ];
}

double pending = 0;

/// A node that has no wallet history.
class _HistorylessBitnames extends FakeBitnames {
  @override
  bool get listsTransactions => false;
}

/// A wallet with two received coins around its change.
class _MixedThunder extends FakeThunder {
  @override
  Future<List<SidechainUTXO>> listUTXOs() async {
    final sent = (await listTransactions()).firstWhere((tx) => tx.amount < 0).txid;
    return [
      for (final (i, outpoint) in ['${'1' * 64}:0', '$sent:1', '${'2' * 64}:0'].indexed)
        SidechainUTXO(outpoint: outpoint, address: '', valueSats: 3000 - i, type: OutpointType.regular),
    ];
  }
}

class _Tokens extends FakeThunder {
  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [
    for (final amount in [1, 1200])
      SidechainUTXO(outpoint: '$amount:0', address: '', valueSats: amount, type: OutpointType.bitAsset),
  ];
}

class _Balance extends ChangeNotifier implements SidechainBalanceProvider {
  @override
  double balance = 0.5;
  @override
  double pendingBalance = pending;
  @override
  bool initialized = true;
  @override
  String? error;
  @override
  Future<void> fetch() async {}

  void notify() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Names extends ChangeNotifier implements BitnamesProvider {
  @override
  List<BitnameEntry> entries = [
    BitnameEntry(
      hash: '7c1e${'0' * 56}9f03',
      details: BitnameDetails(seqId: '1', paymailFeeSats: 1000),
    ),
    BitnameEntry(
      hash: 'b20a${'0' * 56}41dd',
      details: BitnameDetails(seqId: '2', paymailFeeSats: 200),
    ),
    BitnameEntry(
      hash: 'dead${'0' * 56}beef',
      details: BitnameDetails(seqId: '3'),
    ),
  ];
  @override
  Set<String> ownedHashes = {'7c1e${'0' * 56}9f03', 'b20a${'0' * 56}41dd'};
  @override
  String? error;
  @override
  bool get isLoading => false;
  @override
  String? getFriendlyName(String hash) => {'7c1e': 'alice', 'b20a': 'coffeeshop'}[hash.substring(0, 4)];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DrivechainEvent _event(int slot, String name, DrivechainEventKind kind) => DrivechainEvent(
  kind: kind,
  slot: slot,
  sidechainName: name,
  blockHeight: 902118,
  blockHash: 'b' * 64,
  blockTime: Int64(DateTime.now().subtract(const Duration(minutes: 4)).millisecondsSinceEpoch ~/ 1000),
  bmmCommitment: '2c8839be91b1fc45' * 4,
  bmmFeeSats: Int64(8000),
  amountSatoshi: Int64(75000000),
  payoutCount: 22,
  m6id: 'd' * 64,
  txid: '$slot${kind.value}' * 16,
);

void main() {
  late _Balance balance;
  late SidechainTransactionsProvider transactions;
  final opened = <int>[];

  setUpAll(loadBundledFonts);

  setUp(() async {
    opened.clear();
    pending = 0;
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    final api = MockAPI(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);
    (api.drivechain as MockDrivechainAPI).activity = ListDrivechainActivityResponse(
      events: [
        _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK),
        _event(2, 'BitNames', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK),
        _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT),
        _event(9, 'Thunder', DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID),
      ],
    );
    balance = _Balance();
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(api)
      ..registerSingleton<SidechainBalanceProvider>(balance)
      ..registerSingleton<FastWithdrawalProvider>(FastWithdrawalProvider());
  });

  tearDown(GetIt.I.reset);

  Future<void> pumpChain(
    WidgetTester tester,
    SidechainModule module,
    SidechainRPC rpc, {
    Size size = const Size(1208, 900),
    bool phone = false,
    bool dark = false,
    bool ownApp = false,
  }) async {
    transactions = SidechainTransactionsProvider(rpc: rpc);
    GetIt.I
      ..registerSingleton<SidechainRPC>(rpc)
      ..registerSingleton<SidechainTransactionsProvider>(transactions)
      ..registerSingleton<AddressProvider>(AddressProvider(rpc: rpc))
      ..registerSingleton<BitnamesProvider>(_Names());
    if (rpc is ZSideRPC) {
      GetIt.I.registerSingleton<ZSideRPC>(rpc);
    }
    final homepage = SidechainHomepageProvider(module);
    GetIt.I.registerSingleton<SidechainHomepageProvider>(homepage);
    final model = HostedChainViewModel(module);
    addTearDown(model.dispose);
    await pumpModern(
      tester,
      Padding(
        padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: ModernColumns.maxContentWidth),
            child: ownApp
                ? ModernSidechainHome(provider: homepage, select: opened.add)
                : ModernChainHome(model: model, provider: homepage, openTab: opened.add),
          ),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  final tall = Platform.environment.containsKey('MODERN_SHOT_DIR');

  for (final dark in [false, true]) {
    for (final (width, phone) in [
      (390.0, true),
      (768.0, false),
      (968.0, false),
      (1208.0, false),
      (1688.0, false),
      (2328.0, false),
    ]) {
      testWidgets('a chain Home fits $width px, ${dark ? 'dark' : 'light'}', (tester) async {
        for (final (name, module, rpc) in <(String, SidechainModule, SidechainRPC)>[
          ('thunder', ThunderModule(), FakeThunder()),
          ('bitnames', BitnamesModule(), FakeBitnames()),
          ('zside', ZSideModule(), _ZSide()),
        ]) {
          await pumpChain(tester, module, rpc, size: Size(width, tall ? 1500 : 800), phone: phone, dark: dark);
          expect(tester.takeException(), isNull, reason: name);
          expect(key('home_drivechain'), findsOneWidget);
          expect(key('home_activity'), width >= ModernColumns.twoColumnWidth ? findsOneWidget : findsNothing);
          final tops = {
            for (final e in find.byType(ModernAction).evaluate()) tester.getTopLeft(find.byWidget(e.widget)).dy,
          };
          expect(tops, hasLength(1), reason: 'the round buttons stay on one line');
          await modernShot('chain-$name-${width.toInt()}${dark ? '-dark' : ''}');
          await tester.pumpWidget(const SizedBox());
          await GetIt.I.unregister<SidechainRPC>();
          await GetIt.I.unregister<SidechainTransactionsProvider>();
          await GetIt.I.unregister<AddressProvider>();
          await GetIt.I.unregister<BitnamesProvider>();
          await GetIt.I.unregister<SidechainHomepageProvider>();
        }
      });
    }
  }

  group('the app of one chain', () {
    for (final (width, phone, dark) in [
      (390.0, true, false),
      (390.0, true, true),
      (768.0, false, false),
      (1208.0, false, false),
      (1208.0, false, true),
      (2328.0, false, false),
    ]) {
      testWidgets('Home fits $width px, ${dark ? 'dark' : 'light'}', (tester) async {
        for (final (name, module, rpc) in <(String, SidechainModule, SidechainRPC)>[
          ('thunder', ThunderModule(), FakeThunder()),
          ('bitnames', BitnamesModule(), _HistorylessBitnames()),
          ('zside', ZSideModule(), _ZSide()),
        ]) {
          await pumpChain(
            tester,
            module,
            rpc,
            size: Size(width, tall ? 1500 : 800),
            phone: phone,
            dark: dark,
            ownApp: true,
          );
          expect(tester.takeException(), isNull, reason: name);
          expect(find.byType(SailCard), findsNothing);
          expect(key('home_utxos'), findsOneWidget);
          expect(key('home_history'), rpc.listsTransactions ? findsOneWidget : findsNothing);
          await modernShot('own-$name-${width.toInt()}${dark ? '-dark' : ''}');
          await tester.pumpWidget(const SizedBox());
          await GetIt.I.unregister<SidechainRPC>();
          await GetIt.I.unregister<SidechainTransactionsProvider>();
          await GetIt.I.unregister<AddressProvider>();
          await GetIt.I.unregister<BitnamesProvider>();
          await GetIt.I.unregister<SidechainHomepageProvider>();
        }
      });
    }

    testWidgets('the round actions open the panels and the tabs', (tester) async {
      await pumpChain(tester, BitnamesModule(), FakeBitnames(), ownApp: true);
      final index = ShellTabIndex.of(BitnamesModule());
      Finder action(String label) => find.byWidgetPredicate((w) => w is ModernAction && w.label == label);

      await tester.tap(action('Move'));
      await tester.tap(action('Messaging'));
      expect(opened, [index.parentChain, index.chainTab(1)]);
      await tester.tap(action('Send'));
      await tester.pumpAndSettle();
      expect(find.byType(ChainSendPanel), findsOneWidget);
    });

    testWidgets('the history searches and sorts, and a row opens its receipt', (tester) async {
      await pumpChain(tester, ThunderModule(), FakeThunder(), ownApp: true);
      final all = transactions.sidechainTransactions;
      await tester.tap(find.descendant(of: key('home_history'), matching: find.text('See All ›')));
      await tester.pumpAndSettle();
      expect(find.byType(ChainTransactionRow), findsNWidgets(all.length));

      final wanted = all.last;
      await tester.enterText(
        find.descendant(of: find.byType(ChainHistoryPanel), matching: find.byType(EditableText)),
        wanted.txid,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ChainTransactionRow), findsOneWidget);
      await modernShot('own-thunder-history');

      await tester.tap(find.byType(ChainTransactionRow));
      await tester.pumpAndSettle();
      expect(find.byType(ChainTransactionReceipt), findsOneWidget);
      await modernShot('own-thunder-receipt');
      await tester.tap(find.text('View in Explorer'));
      await tester.pumpAndSettle();
      expect(opened, [ShellTabIndex.of(ThunderModule()).explorer]);
      expect(explorerTransaction.value?.txid, wanted.txid);
      explorerTransaction.value = null;
    });

    testWidgets('the history panel shows a failed refresh over its rows', (tester) async {
      final rpc = _BusyThunder();
      await pumpChain(tester, ThunderModule(), rpc, ownApp: true);
      await tester.tap(find.descendant(of: key('home_history'), matching: find.text('See All ›')));
      await tester.pumpAndSettle();
      rpc.failure = 'node is busy';
      await transactions.fetch();
      await tester.pumpAndSettle();
      final panel = find.byType(ChainHistoryPanel);
      expect(find.descendant(of: panel, matching: find.textContaining('node is busy')), findsOneWidget);
      expect(find.descendant(of: panel, matching: find.byType(ChainTransactionRow)), findsWidgets);
    });

    testWidgets('only a chain with more widgets has Edit homepage', (tester) async {
      await pumpChain(tester, ThunderModule(), FakeThunder(), ownApp: true);
      expect(find.text('Edit Homepage'), findsNothing);
    });
  });

  testWidgets('Home shows only the events and the coins of its chain', (tester) async {
    await pumpChain(tester, ThunderModule(), FakeThunder());

    expect(find.text('0.5000,0000 ECX'), findsOneWidget);
    expect(find.text('BMM Block'), findsOneWidget, reason: 'the BitNames block stays out');
    expect(find.text('Deposit from eCash'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget, reason: 'this wallet sent that transaction');
    expect(find.text('Received'), findsOneWidget);
    expect(find.text('77d0…a9e4:1'), findsOneWidget);
  });

  testWidgets('the features of a chain open its tabs', (tester) async {
    await pumpChain(tester, BitnamesModule(), FakeBitnames());
    final index = ShellTabIndex.of(BitnamesModule());

    await tester.tap(find.byWidgetPredicate((w) => w is ModernAction && w.label == 'Messaging'));
    await tester.tap(find.text('alice'));
    expect(opened, [index.chainTab(1), index.chainTab(0)]);
    expect(find.text('coffeeshop'), findsOneWidget);
    expect(find.text('dead…beef'), findsNothing, reason: 'another wallet owns it');
  });

  test('every feature names a tab of its chain, and only chains with optional widgets have an editor', () {
    for (final module in [BitnamesModule(), ZSideModule(), TruthcoinModule(), ThunderModule()]) {
      expect(module.homeActions.length, lessThanOrEqualTo(2));
      for (final action in module.homeActions) {
        expect(action.chainTab, lessThan(module.tabs.length), reason: '${module.appName} ${action.label}');
      }
    }
    expect(modernChainEditable(TruthcoinModule()), isTrue);
    expect(modernChainEditable(ThunderModule()), isFalse);
  });

  group('Send', () {
    Future<void> openSend(WidgetTester tester) async {
      await tester.tap(find.byWidgetPredicate((w) => w is ModernAction && w.label == 'Send'));
      await tester.pumpAndSettle();
    }

    Finder button(String label) => find.byWidgetPredicate((w) => w is ModernButton && w.label == label);
    bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;

    testWidgets('sends the amount to the address, and shows the txid', (tester) async {
      final rpc = FakeThunder();
      await pumpChain(tester, ThunderModule(), rpc);
      await openSend(tester);
      expect(enabled(tester, 'Send'), isFalse);

      await tester.enterText(key('amount_field'), '0.2');
      await tester.enterText(find.descendant(of: key('send_to'), matching: find.byType(TextField)), 'addr1');
      await tester.pumpAndSettle();
      expect(find.text('0.2999,9000 ECX'), findsOneWidget, reason: 'the balance after the payment and its fee');
      await modernShot('chain-send');
      await tester.tap(button('Send'));
      await tester.pumpAndSettle();

      expect(rpc.sends, [('addr1', 0.2)]);
      expect(key('form_done'), findsOneWidget);
      expect(find.text('ffff…ffff'), findsOneWidget);
    });

    testWidgets('a payment to an address of the wallet costs only the fee', (tester) async {
      await pumpChain(tester, ThunderModule(), FakeThunder());
      await openSend(tester);
      const own = '3xUnusedOwnAddress';
      await tester.enterText(key('amount_field'), '0.2');
      await tester.enterText(find.descendant(of: key('send_to'), matching: find.byType(TextField)), own);
      await tester.pumpAndSettle();
      expect(find.text('0.4999,9000 ECX'), findsOneWidget);
    });

    testWidgets('an address that the wallet makes while Send is open is its own', (tester) async {
      final rpc = FakeThunder();
      await pumpChain(tester, ThunderModule(), rpc);
      await openSend(tester);
      rpc.made.add('3xNewAddress');
      await tester.enterText(key('amount_field'), '0.2');
      await tester.enterText(find.descendant(of: key('send_to'), matching: find.byType(TextField)), '3xNewAddress');
      await tester.pumpAndSettle();
      expect(find.text('0.4999,9000 ECX'), findsOneWidget);
    });

    testWidgets('Max leaves the fee, and more than Max does not go out', (tester) async {
      final rpc = FakeThunder();
      await pumpChain(tester, ThunderModule(), rpc);
      await openSend(tester);
      await tester.enterText(find.descendant(of: key('send_to'), matching: find.byType(TextField)), 'addr1');
      await tester.enterText(key('amount_field'), '0.5');
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Send'), isFalse);
      expect(find.textContaining('0.4999,9000 ECX at most'), findsOneWidget);

      await tester.tap(key('amount_max'));
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Send'), isTrue);
      await tester.tap(button('Send'));
      await tester.pumpAndSettle();
      expect(rpc.sends, [('addr1', 0.49999)]);
    });

    testWidgets('a failed send keeps the form and shows why', (tester) async {
      await pumpChain(tester, ThunderModule(), FakeThunder()..sendError = 'no coins');
      await openSend(tester);
      await tester.enterText(find.descendant(of: key('send_to'), matching: find.byType(TextField)), 'addr1');
      await tester.enterText(key('amount_field'), '0.1');
      await tester.pumpAndSettle();
      await tester.tap(button('Send'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No coins'), findsOneWidget);
      expect(enabled(tester, 'Send'), isTrue);
    });

    testWidgets('ZSide pays each address only from the pool of its kind', (tester) async {
      final rpc = _ZSide();
      await pumpChain(tester, ZSideModule(), rpc);
      await openSend(tester);
      final to = find.descendant(of: key('send_to'), matching: find.byType(TextField));
      await tester.enterText(to, 'tAddress');
      await tester.enterText(key('amount_field'), '0.3');
      await tester.pumpAndSettle();
      expect(find.text('Transparent'), findsWidgets);
      expect(enabled(tester, 'Send'), isFalse, reason: 'the transparent pool holds 0.2');

      rpc.transparentSats = 40000000;
      GetIt.I.get<SidechainBalanceProvider>().notifyListeners();
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Send'), isTrue, reason: 'new transparent coins arrived');

      await tester.enterText(to, 'shld1qqq');
      await tester.pumpAndSettle();
      expect(enabled(tester, 'Send'), isFalse, reason: 'the private pool holds 0.3 and pays the fee too');
      await tester.tap(key('amount_shown'));
      await tester.pumpAndSettle();
      await tester.enterText(key('amount_field'), '0.29');
      await tester.pumpAndSettle();
      await tester.tap(button('Send'));
      await tester.pumpAndSettle();
      expect(rpc.private, [('shld1qqq', 29000000.0, 1000.0)]);
      expect(rpc.transparent, isEmpty);
    });
  });

  testWidgets('a send that fails after the panel closed says so in a notification', (tester) async {
    final rpc = _ZSide();
    await pumpChain(tester, ZSideModule(), rpc);
    final model = ChainSendModel()
      ..address.text = 'tAddress'
      ..amount.sats = 1000;
    await tester.pump();
    rpc.holdSend = Completer<void>();
    final sending = model.send();
    model.dispose();
    rpc.holdSend!.completeError('offline');
    await sending;
    expect(GetIt.I.get<NotificationProvider>().history.first.title, 'Could not send the coins');
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a pool read that ends after Send closed changes nothing', (tester) async {
    final rpc = _ZSide();
    await pumpChain(tester, ZSideModule(), rpc);
    final model = ChainSendModel();
    await tester.pump();
    await model.fillMax();
    rpc
      ..hold = Completer<void>()
      ..transparentSats = 10000000;
    balance
      ..balance = 0.4
      ..notify();
    model.dispose();
    rpc.hold!.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('ZSide has no Max until the pools are known', (tester) async {
    final rpc = _ZSide()..hold = Completer<void>();
    await pumpChain(tester, ZSideModule(), rpc);
    final model = ChainSendModel()
      ..address.text = 'tAddress'
      ..amount.sats = 1000;
    await tester.pump();
    expect((model.maxSats, model.canSend), (null, false));
    await tester.tap(find.byWidgetPredicate((w) => w is ModernAction && w.label == 'Send'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Max'), findsNothing);
    rpc.hold!.complete();
    await tester.pump();
    expect((model.maxSats, model.canSend), (20000000 - 1000, true));
    model.dispose();
  });

  testWidgets('the balance after a ZSide payment counts the coins that the pools have', (tester) async {
    await pumpChain(tester, ZSideModule(), _ZSide());
    (GetIt.I.get<SidechainBalanceProvider>() as _Balance).balance = 0;
    final model = ChainSendModel();
    await tester.pump();
    await model.fillMax();
    model.address.text = 'tAddress';
    expect(model.balanceAfter, 30000000);
    model.dispose();
  });

  testWidgets('ZSide names what its history leaves out, in BitWindow and in its own app', (tester) async {
    const note = 'Shielded transfers do not show here.';
    for (final own in [false, true]) {
      await pumpChain(tester, ZSideModule(), _ZSide(), ownApp: own);
      expect(find.text(note), findsOneWidget);
      if (own) {
        await tester.tap(find.descendant(of: key('home_history'), matching: find.text('See All ›')));
        await tester.pumpAndSettle();
        expect(find.descendant(of: find.byType(ChainHistoryPanel), matching: find.text(note)), findsOneWidget);
      }
      await modernShot('zside-note${own ? '-own' : ''}');
      await tester.pumpWidget(const SizedBox());
      await GetIt.I.unregister<SidechainRPC>();
      await GetIt.I.unregister<ZSideRPC>();
      await GetIt.I.unregister<SidechainTransactionsProvider>();
      await GetIt.I.unregister<AddressProvider>();
      await GetIt.I.unregister<BitnamesProvider>();
      await GetIt.I.unregister<SidechainHomepageProvider>();
    }
  });

  testWidgets('the pools of ZSide show no read error while the node starts', (tester) async {
    final rpc = _ZSide()
      ..poolError = 'node is busy'
      ..connected = false;
    await pumpChain(tester, ZSideModule(), rpc, ownApp: true);
    expect(find.textContaining('Node is busy'), findsNothing);
    rpc.run(true);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Node is busy'), findsOneWidget);
    rpc
      ..poolError = null
      ..run(true);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Node is busy'), findsNothing);
    expect(find.text('0.2000,0000'), findsWidgets);
  });

  testWidgets('the coins panel drops its read error once the node stops', (tester) async {
    final rpc = _ZSide();
    await pumpChain(tester, ZSideModule(), rpc);
    await pumpModern(
      tester,
      UtxosPanel(transactions: transactions, close: () async {}),
      size: const Size(500, 900),
    );
    final panel = find.byType(UtxosPanel);
    expect(panel, findsOneWidget);

    rpc.readError = 'connection refused';
    await transactions.fetch();
    await tester.pump();
    expect(find.descendant(of: panel, matching: find.textContaining('connection refused')), findsOneWidget);

    rpc.run(false);
    await tester.pump();
    await tester.pump();
    expect(find.descendant(of: panel, matching: find.textContaining('connection refused')), findsNothing);
  });

  testWidgets('the error of a read goes when the same read succeeds', (tester) async {
    final rpc = _ZSide()..poolError = 'node is busy';
    await pumpChain(tester, ZSideModule(), rpc);
    final model = ChainSendModel();
    await tester.pump();
    expect((model.readError, model.sendError), ('Exception: node is busy', null));
    rpc.poolError = null;
    GetIt.I.get<SidechainBalanceProvider>().notifyListeners();
    await tester.pump();
    expect(model.readError, isNull);
    model.dispose();
  });

  testWidgets('Max of ZSide follows the pool of the address, and a typed amount stays', (tester) async {
    await pumpChain(tester, ZSideModule(), _ZSide());
    final model = ChainSendModel();
    await tester.pump();
    await model.fillMax();
    expect(model.amount.sats, 20000000 - 1000);
    model.address.text = 'shld1qqq';
    expect(model.amount.sats, 30000000 - 1000);

    model.amount.sats = 5000;
    model.address.text = 'tAddress';
    expect(model.amount.sats, 5000);
    model.dispose();
  });

  testWidgets('the coins sort by the type that their rows show', (tester) async {
    await pumpChain(tester, ThunderModule(), _MixedThunder());
    await pumpModern(
      tester,
      UtxosPanel(transactions: transactions, close: () async {}),
      size: const Size(500, 900),
    );
    await tester.tap(key('modern_panel_menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort by type'));
    await tester.pumpAndSettle();
    final titles = [for (final row in tester.widgetList<ModernRow>(find.byType(ModernRow))) row.title];
    expect(titles, ['Change', 'Received', 'Received']);
  });

  testWidgets('the coin with the most tokens stands first', (tester) async {
    await pumpChain(tester, ThunderModule(), _Tokens());
    expect(tester.getTopLeft(find.text('1 200')).dy, lessThan(tester.getTopLeft(find.text('1')).dy));
  });

  testWidgets('Receive shows the address, and New address asks the node for one', (tester) async {
    await pumpChain(tester, ThunderModule(), FakeThunder());
    await tester.tap(find.byWidgetPredicate((w) => w is ModernAction && w.label == 'Receive'));
    await tester.pumpAndSettle();
    await modernShot('chain-receive');
    String shown() => tester.widget<ModernAddress>(find.byType(ModernAddress)).address;
    final first = shown();
    await tester.tap(find.byWidgetPredicate((w) => w is ModernButton && w.label == 'New Address'));
    await tester.pumpAndSettle();
    expect(shown(), isNot(first));
  });

  testWidgets('a ZSide stop during an address read leaves New address free', (tester) async {
    final node = _ZSide();
    await pumpChain(tester, ZSideModule(), node);
    node.holdAddress = Completer<void>();
    await tester.tap(find.byWidgetPredicate((w) => w is ModernAction && w.label == 'Receive'));
    await tester.pump(const Duration(seconds: 1));
    ModernButton button() =>
        tester.widget<ModernButton>(find.byWidgetPredicate((w) => w is ModernButton && w.label == 'New Address'));
    expect(button().loading, isTrue);
    node.run(false);
    await tester.pump();
    expect(button().loading, isFalse);
    node.holdAddress!.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(button().loading, isFalse);
  });

  testWidgets('a ZSide private address that failed reads again on a return to Private', (tester) async {
    final node = _ZSide()..addressError = 'wallet is locked';
    await pumpChain(tester, ZSideModule(), node);
    await tester.tap(find.byWidgetPredicate((w) => w is ModernAction && w.label == 'Receive'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Wallet is locked'), findsOneWidget);

    node.addressError = null;
    final tabs = find.byType(ModernPillTabs);
    await tester.tap(find.descendant(of: tabs, matching: find.text('Transparent')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: tabs, matching: find.text('Private')));
    await tester.pumpAndSettle();
    expect(tester.widget<ModernAddress>(find.byType(ModernAddress)).address, startsWith('shld1'));
  });

  testWidgets('ZSide receives to a private and to a transparent address', (tester) async {
    await pumpChain(tester, ZSideModule(), _ZSide());
    expect(find.text('Private (Shielded)'), findsOneWidget);
    expect(find.text('0.0100,0000 ECX pending'), findsOneWidget);
    expect(find.text('0.3000,0000'), findsWidgets);
    await tester.tap(find.byWidgetPredicate((w) => w is ModernAction && w.label == 'Receive'));
    await tester.pumpAndSettle();
    expect(tester.widget<ModernAddress>(find.byType(ModernAddress)).address, startsWith('shld1'));
    final node = (GetIt.I.get<ZSideRPC>() as _ZSide)..run(false);
    await tester.pump();
    expect(find.byType(ModernAddress), findsNothing);
    node
      ..wallet = 'B'
      ..run(true);
    await tester.pumpAndSettle();
    expect(tester.widget<ModernAddress>(find.byType(ModernAddress)).address, endsWith('B'));

    await tester.tap(key('pill_Transparent'));
    await tester.pumpAndSettle();
    expect(tester.widget<ModernAddress>(find.byType(ModernAddress)).address, startsWith('3x'));
  });

  testWidgets('a coin opens its details', (tester) async {
    await pumpChain(tester, ThunderModule(), FakeThunder());
    await tester.ensureVisible(find.text('77d0…a9e4:1'));
    await tester.tap(find.text('77d0…a9e4:1'));
    await tester.pumpAndSettle();
    expect(find.text('0.3000,0000 ECX'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
  });

  testWidgets('an open coin follows its confirmation', (tester) async {
    final rpc = _LockedNames();
    await pumpChain(tester, BitnamesModule(), rpc);
    expect(find.text('0.0000,8000 ECX on the way out'), findsOneWidget);
    expect(find.textContaining('pending'), findsNothing);
    await tester.ensureVisible(find.textContaining('Unconfirmed'));
    await tester.tap(find.textContaining('Unconfirmed'));
    await tester.pumpAndSettle();
    expect(find.text('Withdrawal'), findsWidgets);
    expect(find.text('0.0000,8000 ECX'), findsWidgets);
    rpc.confirmed = true;
    await transactions.fetch();
    await tester.pumpAndSettle();
    expect(find.text('Unconfirmed'), findsNothing);
    expect(find.text('In a Withdrawal'), findsOneWidget);
  });

  testWidgets('a withdrawal in a bundle and one that waits for a block are both on the way out', (tester) async {
    await pumpChain(tester, BitnamesModule(), _LockedNames());
    final accounts = GetIt.I.get<AccountsProvider>();
    final slot = BitnamesModule().chain.slot;
    accounts
      ..activity = mergeActivity(
        bitcoin: const [],
        sidechains: [
          SidechainHistory(
            key: 'bitnames',
            name: 'BitNames',
            slot: slot,
            withdrawals: [
              for (final (txid, sats) in [('5', 7000), ('6', 20000)])
                WithdrawalFacts(
                  outpoint: '${txid * 64}:0',
                  mainAddress: 'bc1q',
                  valueSats: sats,
                  mainFeeSats: 1000,
                  bundleId: txid == '6' ? '7' * 64 : null,
                  bundleStatus: txid == '6' ? BundleStatus.pending : null,
                ),
            ],
          ),
        ],
      )
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('0.0002,9000 ECX on the way out'), findsOneWidget);
    accounts
      ..activity = [accounts.activity.firstWhere((move) => move.amountSats == 20000)]
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('0.0002,9000 ECX on the way out'), findsOneWidget, reason: 'the coin list has the other one');
  });

  testWidgets('a coin that a failed bundle gave back counts one time', (tester) async {
    await pumpChain(tester, BitnamesModule(), _LockedNames());
    final accounts = GetIt.I.get<AccountsProvider>();
    accounts
      ..activity = mergeActivity(
        bitcoin: const [],
        sidechains: [
          SidechainHistory(
            key: 'bitnames',
            name: 'BitNames',
            slot: BitnamesModule().chain.slot,
            withdrawals: [
              WithdrawalFacts(
                outpoint: '${'6' * 64}:0',
                mainAddress: 'bc1q',
                valueSats: 7000,
                mainFeeSats: 1000,
                bundleId: '5' * 64,
                bundleStatus: BundleStatus.failed,
              ),
              WithdrawalFacts(outpoint: '${'5' * 64}:0', mainAddress: 'bc1q', valueSats: 7000, mainFeeSats: 1000),
            ],
          ),
        ],
      )
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('0.0000,8000 ECX on the way out'), findsOneWidget);
  });

  testWidgets('a coin that confirms while its panel is open and then leaves is spent', (tester) async {
    final rpc = _LockedNames();
    await pumpChain(tester, BitnamesModule(), rpc);
    await tester.ensureVisible(find.textContaining('Unconfirmed'));
    await tester.tap(find.textContaining('Unconfirmed'));
    await tester.pumpAndSettle();
    rpc.confirmed = true;
    await transactions.fetch();
    await tester.pumpAndSettle();
    rpc.gone = true;
    await transactions.fetch();
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsOneWidget);
  });

  testWidgets('a coin that leaves the wallet is spent', (tester) async {
    final rpc = _LockedNames()..confirmed = true;
    await pumpChain(tester, BitnamesModule(), rpc);
    await tester.ensureVisible(find.textContaining('In a Withdrawal'));
    await tester.tap(find.textContaining('In a Withdrawal'));
    await tester.pumpAndSettle();
    rpc.gone = true;
    await transactions.fetch();
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsOneWidget);
  });

  testWidgets('an unconfirmed coin that the mempool drops is not spent', (tester) async {
    final rpc = _LockedNames();
    await pumpChain(tester, BitnamesModule(), rpc);
    await tester.ensureVisible(find.textContaining('Unconfirmed'));
    await tester.tap(find.textContaining('Unconfirmed'));
    await tester.pumpAndSettle();
    rpc.gone = true;
    await transactions.fetch();
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsNothing);
    expect(find.text('No Longer in This Wallet'), findsOneWidget);
  });

  testWidgets('a chain that lists no transactions shows its coins', (tester) async {
    await pumpChain(tester, BitnamesModule(), _ListlessNames());
    expect(find.text('No UTXOs yet'), findsNothing);
    expect(find.byType(UtxoRow), findsOneWidget);
  });

  testWidgets('the history of a stopped node does not show under another wallet', (tester) async {
    final rpc = FakeThunder();
    await pumpChain(tester, ThunderModule(), rpc);
    final source = ActivitySource.chain(slot: 9, transactions: transactions, openTransaction: (_) async {});
    expect(source.read(), isNotEmpty);
    rpc.connected = false;
    (GetIt.I.get<WalletReaderProvider>() as FakeWallet).open(testWalletData('w2', 'Savings'));
    await tester.pumpAndSettle();
    expect(source.read(), isEmpty);
    expect(find.text('No UTXOs yet'), findsOneWidget);
  });

  testWidgets('a failed transaction list does not hide the coins, and its error shows', (tester) async {
    await pumpChain(tester, BitnamesModule(), _NoIndexNames());
    expect(find.byType(UtxoRow), findsOneWidget);
    final source = ActivitySource.chain(slot: 2, transactions: transactions, openTransaction: (_) async {});
    expect(source.error(), contains('HTTP 503'));
    expect(source.loading(), isFalse);
  });

  testWidgets('a failed refresh keeps the coins and shows its error', (tester) async {
    final rpc = _LockedNames();
    await pumpChain(tester, BitnamesModule(), rpc);
    rpc.failure = 'node is busy';
    await transactions.fetch();
    await tester.pumpAndSettle();
    expect(find.byType(UtxoRow), findsOneWidget);
    expect(find.textContaining('node is busy'), findsOneWidget);
    await pumpModern(
      tester,
      UtxosPanel(transactions: transactions, close: () async {}),
      size: const Size(500, 900),
    );
    expect(find.textContaining('node is busy'), findsOneWidget, reason: 'the list of all coins is old too');
  });

  testWidgets('the coins of the wallet before do not show on the way out', (tester) async {
    final rpc = _LockedNames();
    await pumpChain(tester, BitnamesModule(), rpc);
    expect(find.textContaining('on the way out'), findsOneWidget);
    rpc.connected = false;
    (GetIt.I.get<WalletReaderProvider>() as FakeWallet).open(testWalletData('w2', 'Savings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('on the way out'), findsNothing);
  });

  testWidgets('the history of a stopped node keeps its withdrawals', (tester) async {
    final rpc = FakeThunder();
    await pumpChain(tester, ThunderModule(), rpc);
    final accounts = GetIt.I.get<AccountsProvider>();
    final sent = transactions.sidechainTransactions.firstWhere((tx) => tx.amount < 0);
    final moves = [
      ActivityItem(
        id: 'w:1',
        kind: ActivityKind.withdrawal,
        txid: sent.txid,
        account: Thunder().registryKey,
        accountName: 'Thunder',
        amountSats: 20000000,
        time: DateTime(2026, 11, 2),
        pending: false,
        status: 'Paid out',
        tone: SailStatusTone.success,
        slot: 9,
      ),
    ];
    accounts.activity = moves;
    final source = ActivitySource.chain(slot: 9, transactions: transactions, openTransaction: (_) async {});
    final before = [for (final entry in source.read()) (entry.id, entry.type, entry.sats)];
    expect(before.map((entry) => entry.$2), contains(ActivityEntryType.withdrawal));
    rpc.connected = false;
    accounts
      ..activity = const []
      ..stoppedActivity = {9: moves};
    expect([for (final entry in source.read()) (entry.id, entry.type, entry.sats)], before);
  });

  testWidgets('the history of a stopped node keeps its payments in a new session', (tester) async {
    await pumpChain(tester, ThunderModule(), FakeThunder());
    final payments = transactions.sidechainTransactions;
    final fresh = SidechainTransactionsProvider(rpc: FakeThunder()..connected = false);
    addTearDown(fresh.dispose);
    final source = ActivitySource.chain(slot: 9, transactions: fresh, openTransaction: (_) async {});
    expect(source.read(), isEmpty);
    GetIt.I.get<AccountsProvider>().stoppedTransactions = {9: payments};
    expect(source.read(), hasLength(payments.length));
  });

  testWidgets('a payment of only its fee names the fee one time', (tester) async {
    await pumpModern(
      tester,
      ChainTransactionReceipt(
        tx: sideTx('a' * 64, -1000, fee: 1000),
        slot: 9,
        close: () async {},
        openTransaction: null,
      ),
      size: const Size(400, 900),
    );
    expect(find.textContaining('in fees'), findsOneWidget);
    expect(find.text('Fee'), findsNothing);
  });

  testWidgets('a name with no postage shows no postage', (tester) async {
    await pumpChain(tester, BitnamesModule(), FakeBitnames());
    expect(find.text('postage'), findsNWidgets(2));
    final names = GetIt.I.get<BitnamesProvider>() as _Names;
    names.ownedHashes = {...names.ownedHashes, 'dead${'0' * 56}beef'};
    names.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('bitname_dead${'0' * 56}beef')), findsOneWidget);
    expect(find.text('postage'), findsNWidgets(2));
  });

  for (final (size, phone) in [(const Size(1440, 900), false), (const Size(390, 900), true)]) {
    testWidgets('the balance says what is on the way in at ${size.width}', (tester) async {
      GetIt.I
        ..unregister<AccountsProvider>()
        ..registerSingleton<AccountsProvider>(
          AccountsProvider.fixed(
            accounts: [AccountInfo(key: Thunder().registryKey, name: 'Thunder', slot: 9, balanceSats: 50000000)],
            activity: [
              for (final (slot, sats, dropped) in [(9, 6000000, false), (2, 1000000, false), (9, 500000, true)])
                ActivityItem(
                  id: 'a$slot$dropped',
                  dropped: dropped,
                  account: 'bitcoin',
                  status: 'Waits',
                  time: null,
                  tone: SailStatusTone.warning,
                  kind: ActivityKind.deposit,
                  txid: 'a$slot',
                  slot: slot,
                  accountName: 'x',
                  amountSats: sats,
                  pending: true,
                ),
            ],
          ),
        );
      pending = 0.06;
      await pumpChain(tester, ThunderModule(), FakeThunder(), size: size, phone: phone);
      expect(find.text('0.0600,0000 ECX on the way in'), findsOneWidget);
      expect(find.textContaining('pending'), findsNothing, reason: 'the deposit counts one time');
    });
  }

  testWidgets('the change of a withdrawal is change at each output', (tester) async {
    await pumpChain(tester, ThunderModule(), FakeThunder());
    final utxo = SidechainUTXO(outpoint: 'aa:0', address: '', valueSats: 30000, type: OutpointType.regular);
    for (final (withdrawals, title) in [
      (const <String>{}, 'Received'),
      (const {'aa'}, 'Change'),
    ]) {
      await tester.pumpWidget(
        SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: MaterialApp(
            home: Scaffold(
              body: UtxoRow(utxo: utxo, sent: (all: const {'aa'}, withdrawals: withdrawals)),
            ),
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
    }
  });

  test('a coin says what it is on a chain that lists no transactions', () {
    SidechainUTXO coin(UtxoKind kind, {int vout = 1}) =>
        SidechainUTXO(outpoint: 'a:$vout', address: '', valueSats: 1, type: OutpointType.regular, kind: kind);
    expect(utxoTitle(coin(UtxoKind.value), null), 'Coin');
    expect(utxoTitle(coin(UtxoKind.value), const {}), 'Received');
    expect(utxoTitle(coin(UtxoKind.value), const {'a'}), 'Change');
    expect(utxoTitle(coin(UtxoKind.value, vout: 0), const {'a'}), 'Received', reason: 'a payment to the same wallet');
    expect(utxoTitle(coin(UtxoKind.value, vout: 0), const {'a'}, changeFirst: true), 'Change');
    expect(utxoTitle(coin(UtxoKind.swapOffer), null), 'Swap');
  });

  test('a BitAsset reservation and an auction receipt have a name and no amount', () {
    SidechainUTXO coin(Map<String, dynamic> content) => BitAssetsUTXO.fromJson({
      'outpoint': {
        'Regular': {'txid': 'a' * 64, 'vout': 0},
      },
      'output': {'address': 'mine', 'content': content},
    });
    final reservation = coin({
      'BitAssetReservation': ['b' * 64, 'c' * 64],
    });
    expect(utxoTitle(reservation, const {}), 'BitAsset Reservation');
    expect(utxoAmount(reservation), ('', ''));
    final receipt = coin({'DutchAuctionReceipt': 'd' * 64});
    expect(utxoTitle(receipt, const {}), 'Auction Receipt');
    expect(utxoAmount(receipt), ('', ''));
    expect(utxoTitle(coin({'BitcoinSats': 5}), const {}), 'Received');
  });

  testWidgets('a deposit that the wallet cannot spend yet matures', (tester) async {
    pending = 0.01;
    await pumpChain(tester, ThunderModule(), _MaturingThunder());
    expect(find.text('0.0100,0000 ECX maturing'), findsOneWidget);
    expect(find.textContaining('pending'), findsNothing);
    expect(find.textContaining('· Maturing'), findsOneWidget);
  });

  test('a coin of an asset counts tokens, and a name has no amount', () {
    SidechainUTXO coin(OutpointType type, int value) =>
        SidechainUTXO(outpoint: 'a:0', address: '', valueSats: value, type: type, confirmed: true);
    expect(utxoAmount(coin(OutpointType.bitAsset, 1200)), ('1 200', 'tokens'));
    expect(utxoAmount(coin(OutpointType.ammLpToken, 1)), ('1', 'token'));
    expect(utxoAmount(coin(OutpointType.bitname, 1)), ('', ''));
    expect(utxoAmount(coin(OutpointType.regular, 30000000)), ('0.3000,0000', 'ECX'));
  });

  testWidgets('each maturing deposit shows the L1 blocks until it is ready, the first first', (tester) async {
    pending = 0.03;
    await pumpChain(tester, ThunderModule(), _TimedThunder());
    expect(find.text('Deposit maturing'), findsNWidgets(2));
    final soon = tester.getTopLeft(find.text('0.0200,0000 ECX ready in 1 block (about 10 min)'));
    final later = tester.getTopLeft(find.text('0.0100,0000 ECX ready in 46 blocks (about 8 h)'));
    expect(soon.dy, lessThan(later.dy));
    expect(find.textContaining('maturing'), findsNWidgets(2));
  });

  testWidgets('a maturing deposit opens its receipt, or its coin without one', (tester) async {
    pending = 0.03;
    GetIt.I.get<AccountsProvider>().activity = [
      ActivityItem(
        id: 'd:1',
        kind: ActivityKind.deposit,
        txid: '7' * 64,
        account: bitcoinAccountKey,
        accountName: 'eCash',
        toAccountName: 'Thunder',
        amountSats: 1000000,
        time: null,
        pending: true,
        status: 'Maturing',
        tone: SailStatusTone.warning,
        slot: 9,
      ),
    ];
    await pumpChain(tester, ThunderModule(), _TimedThunder());
    await tester.tap(find.textContaining('ready in 46 blocks'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Deposit of'), findsOneWidget);

    await tester.tap(find.textContaining('ready in 1 block'));
    await tester.pumpAndSettle();
    expect(find.text('Copy Output'), findsOneWidget);
  });

  test('the time of L1 blocks uses the mean block time, else 10 minutes', () {
    expect(aboutTime(4, null), 'about 40 min');
    expect(aboutTime(6, null), 'about 1 h');
    expect(aboutTime(46, 60), 'about 46 min');
    expect(averageBlockSeconds([(height: 10, time: 1000)]), isNull);
    expect(
      averageBlockSeconds([
        for (var h = 0; h <= 30; h++) (height: h, time: h >= 10 ? h * 300 : h * 900 - 6000),
      ]),
      300,
    );
    expect(maturingText('1 ECX', 1, null), '1 ECX ready in 1 block (about 10 min)');
  });
}
