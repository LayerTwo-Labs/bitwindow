import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

const _paid = 'aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11';
const _failed = 'bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22';
const _pending = 'cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33';

final _m6tx = [
  '02000000',
  '01',
  '00' * 36,
  '00',
  'ffffffff',
  '03',
  'e803000000000000',
  '03b45151',
  '50c3000000000000',
  '160014${'11' * 20}',
  'a861000000000000',
  '160014${'22' * 20}',
  '00000000',
].join();

class _History extends WithdrawalHistoryProvider {
  @override
  List<BundleRecord> bundles = [
    BundleRecord(m6id: _paid, height: 974100, status: BundleStatus.paidOut, transactionHex: _m6tx),
    const BundleRecord(m6id: _failed, height: 974300, status: BundleStatus.failed),
    const BundleRecord(m6id: _pending, height: 974500, status: BundleStatus.pending),
  ];

  @override
  bool get loaded => true;

  @override
  int? votesOf(String m6id) => m6id == _pending ? 1506 : null;

  @override
  int get voteThreshold => 6048;

  @override
  Future<void> fetch() async {}
}

class _Rpc extends MockThunderRPC {
  bool paidOut = false;

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    Map<String, dynamic> spend(String owner, String to, int value, int fee) => {
      'address': owner,
      'content': {
        'Withdrawal': {'value_sats': value, 'main_fee_sats': fee, 'main_address': to},
      },
    };
    return switch (method) {
      'pending_withdrawal_bundle' when paidOut => <String, dynamic>{},
      'pending_withdrawal_bundle' => {
        'spend_utxos': [
          [
            {'Regular': {}},
            spend('mine', 'bc1qmine', 30000, 900),
          ],
          [
            {'Regular': {}},
            spend('theirs', 'bc1qtheirs', 50000, 400),
          ],
        ],
      },
      'get_withdrawal_bundle' when (params as List).single == txidOrder(_pending) => {
        'info': {
          'Known': {
            'spend_utxos': [
              [
                {'Regular': {}},
                spend('mine', 'bc1qvoted', 20000, 700),
              ],
            ],
          },
        },
        'status': 'Submitted',
      },
      'get_wallet_addresses' => ['mine'],
      _ => null,
    };
  }
}

class _Explorer extends Fake implements OrchestratorExplorerRPC {
  int heightCreated = 812;

  /// True makes the chain propose no bundle, as after the mainchain took it.
  bool submitted = false;
  String? lookupError;
  final asked = <String?>[];

  @override
  Future<pb.GetWithdrawalsResponse> getWithdrawals(String chain, {String? m6id}) async {
    asked.add(m6id);
    if (m6id != null) {
      if (lookupError != null) {
        throw Exception(lookupError);
      }
      return pb.GetWithdrawalsResponse(
        bundle: pb.WithdrawalBundle(
          present: true,
          m6id: txidOrder(m6id),
          totalValueSats: Int64(20000),
          totalMainFeesSats: Int64(700),
          totalWeight: 424,
          maxWeight: 50000,
          withdrawals: [
            pb.Withdrawal(
              mainAddress: 'bc1qvoted',
              valueSats: Int64(20000),
              mainFeeSats: Int64(700),
              cumulativeWeight: 424,
            ),
          ],
        ),
      );
    }
    if (submitted) {
      return pb.GetWithdrawalsResponse(bundle: pb.WithdrawalBundle(maxWeight: 50000));
    }
    return pb.GetWithdrawalsResponse(
      bundle: pb.WithdrawalBundle(
        present: true,
        heightCreated: heightCreated,
        totalValueSats: Int64(80000),
        totalMainFeesSats: Int64(1300),
        totalWeight: 560,
        maxWeight: 50000,
        withdrawals: [
          pb.Withdrawal(
            mainAddress: 'bc1qmine',
            valueSats: Int64(30000),
            mainFeeSats: Int64(900),
            cumulativeWeight: 424,
          ),
          pb.Withdrawal(
            mainAddress: 'bc1qtheirs',
            valueSats: Int64(50000),
            mainFeeSats: Int64(400),
            cumulativeWeight: 560,
          ),
        ],
      ),
    );
  }
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final OrchestratorExplorerRPC explorer;

  _Orchestrator(this.explorer);
}

class _Store implements KeyValueStore {
  final _values = <String, String>{};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<void> update(String key, String Function(String? current) change) async {
    await setString(key, change(await getString(key)));
  }
}

Future<void> _pump(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1416, 860));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => SailTheme(
        data: SailThemeData.lightTheme(
          SailColorScheme.orange,
          true,
          SailFontValues.inter,
          SailThemeStyle.bitwindowV2,
        ),
        child: child!,
      ),
      home: const Scaffold(body: WithdrawalExplorerPage()),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _button(String label) => find.byWidgetPredicate((w) => w is SailButton && w.label == label);

void main() {
  setUpAll(() async {
    final loader = FontLoader(SailFonts.specialGothic);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/SpecialGothic-$weight.ttf'));
    }
    await loader.load();
  });

  late _Explorer explorer;
  late _Rpc rpc;

  setUp(() async {
    await GetIt.I.reset();
    explorer = _Explorer();
    rpc = _Rpc();
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    GetIt.I.registerSingleton<SidechainRPC>(rpc);
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(explorer));
    GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History());
  });

  tearDown(() => GetIt.I.reset());

  Future<void> openHash(WidgetTester tester, String hash) async {
    await tester.enterText(find.byType(TextField), hash);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> nextBundle(WidgetTester tester) async {
    await tester.tap(find.text('Next Bundle'));
    await tester.pumpAndSettle();
  }

  Finder inDialog(Finder finder) => find.descendant(of: find.byType(BundleHistoryDialog), matching: finder);

  testWidgets('Bundle Explorer has the Qt controls, and follow is on', (tester) async {
    await _pump(tester);

    expect(find.text('Bundle Explorer'), findsOneWidget);
    expect(find.text('Next Bundle'), findsOneWidget);
    expect(find.text('Enter a withdrawal bundle hash and press enter'), findsOneWidget);
    expect(tester.widget<SailCheckbox>(find.byType(SailCheckbox)).value, isTrue);
    expect(_button('Bundle History'), findsOneWidget);
  });

  // A reader could not tell which bundle the page showed.
  testWidgets('the hash field names the newest bundle the page shows', (tester) async {
    await _pump(tester);

    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, txidOrder(_pending));
    expect(find.text('974500'), findsOneWidget);
    expect(find.text('1506 / 6048 votes'), findsOneWidget);
    expect(find.text('bc1qvoted'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('424 wBytes'), findsOneWidget);
  });

  testWidgets('enter on a known hash opens that bundle and stops the update', (tester) async {
    await _pump(tester);

    await openHash(tester, txidOrder(_failed));

    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('974300'), findsOneWidget);
    expect(tester.widget<SailCheckbox>(find.byType(SailCheckbox)).value, isFalse);
    expect(explorer.asked, contains(_failed));

    await tester.tap(find.byType(SailCheckbox));
    await tester.pumpAndSettle();
    expect(find.text('974500'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, txidOrder(_pending));
  });

  testWidgets('the hash the enforcer sends opens the same bundle', (tester) async {
    await _pump(tester);

    await openHash(tester, _failed);

    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('974300'), findsOneWidget);
  });

  testWidgets('enter on an unknown hash says no bundle has it', (tester) async {
    await _pump(tester);

    await openHash(tester, 'ffff');

    expect(find.text('No bundle in the history has this hash'), findsOneWidget);
  });

  testWidgets('a bundle the node cannot read names the reason', (tester) async {
    explorer.lookupError = 'thunder did not build it';
    await _pump(tester);

    expect(find.textContaining('thunder did not build it'), findsOneWidget);
    expect(find.text('974500'), findsOneWidget);
  });

  testWidgets('the history dialog lists every bundle with its status, newest first', (tester) async {
    await _pump(tester);

    await tester.tap(_button('Bundle History'));
    await tester.pumpAndSettle();

    expect(find.text('Withdrawal Bundle History'), findsOneWidget);
    for (final column in ['Mainchain block #', 'Hash', 'Amount', 'Status']) {
      expect(inDialog(find.text(column)), findsOneWidget);
    }
    expect(inDialog(find.text('Paid out')), findsOneWidget);
    expect(inDialog(find.text('Failed')), findsOneWidget);
    expect(inDialog(find.text('1506 / 6048 votes')), findsOneWidget);
    expect(find.byType(SailStatusDot), findsNWidgets(3));
    expect(
      tester.getTopLeft(find.text(shortenId(txidOrder(_pending)))).dy,
      lessThan(tester.getTopLeft(find.text(shortenId(txidOrder(_paid)))).dy),
    );
  });

  // The amount of a bundle with no M6 transaction showed only after a reader opened that bundle.
  testWidgets('the history dialog shows each amount before a reader opens the bundle', (tester) async {
    await _pump(tester);

    await tester.tap(_button('Bundle History'));
    await tester.pumpAndSettle();

    expect(explorer.asked, containsAll([_failed, _pending]));
    expect(inDialog(find.text('—')), findsNothing);
  });

  testWidgets('a click on a history row closes the dialog and opens that bundle', (tester) async {
    await _pump(tester);

    await tester.tap(_button('Bundle History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(shortenId(txidOrder(_paid))));
    await tester.pumpAndSettle();

    expect(find.text('Withdrawal Bundle History'), findsNothing);
    expect(tester.widget<SailCheckbox>(find.byType(SailCheckbox)).value, isFalse);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, txidOrder(_paid));
    expect(find.text('Paid out'), findsOneWidget);
    expect(find.text('974100'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('Next Bundle lists the candidate withdrawals by mainchain fee', (tester) async {
    await _pump(tester);
    await nextBundle(tester);

    expect(find.text('Sorted by mainchain fee. Each withdrawal uses 136 mainchain wBytes.'), findsOneWidget);
    expect(find.text('Bundle weight'), findsOneWidget);
    expect(find.text('424 / 50000'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('bc1qmine')).dy,
      lessThan(tester.getTopLeft(find.text('bc1qtheirs')).dy),
    );
  });

  testWidgets('Mine only keeps the withdrawals this wallet made', (tester) async {
    await _pump(tester);
    await nextBundle(tester);

    await tester.tap(find.text('Mine only'));
    await tester.pumpAndSettle();

    expect(find.text('bc1qmine'), findsOneWidget);
    expect(find.text('bc1qtheirs'), findsNothing);
  });

  testWidgets('Next Bundle waits for withdrawals while the chain collects none', (tester) async {
    explorer.submitted = true;
    await _pump(tester);
    await nextBundle(tester);

    expect(find.text('Waiting for withdrawals.'), findsOneWidget);
  });

  testWidgets('a phone keeps Mine only on the screen', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await _pump(tester);
    await tester.binding.setSurfaceSize(const Size(402, 874));
    await tester.pumpAndSettle();
    await nextBundle(tester);

    expect(tester.takeException(), isNull);
    final toggle = tester.getRect(find.text('Mine only'));
    expect(toggle.right, lessThanOrEqualTo(402));
  });
}
