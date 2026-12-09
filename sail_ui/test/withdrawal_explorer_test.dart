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
const _newer = 'dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44';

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
  final Map<String, int> votes;

  _History({this.votes = const {_pending: 1506, _newer: 0}});

  @override
  List<BundleRecord> bundles = [
    BundleRecord(m6id: _paid, height: 974100, status: BundleStatus.paidOut, transactionHex: _m6tx),
    const BundleRecord(m6id: _failed, height: 974300, status: BundleStatus.failed),
    const BundleRecord(m6id: _pending, height: 974500, status: BundleStatus.pending),
    const BundleRecord(m6id: _newer, height: 974600, status: BundleStatus.pending),
  ];

  @override
  bool get loaded => true;

  @override
  int? votesOf(String m6id) => votes[m6id];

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

Finder _stat(String label, String value) =>
    find.byWidgetPredicate((w) => w is SailStat && w.label == label && w.value == value);

Finder _inList(Finder finder) => find.descendant(of: find.byType(BundleList), matching: finder);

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

  Future<void> nextBundle(WidgetTester tester) async {
    await tester.tap(find.text('Next Bundle'));
    await tester.pumpAndSettle();
  }

  testWidgets('Bundle Explorer lists the bundles, with no history button and no follow checkbox', (tester) async {
    await _pump(tester);

    expect(find.text('Bundle Explorer'), findsOneWidget);
    expect(find.text('Next Bundle'), findsOneWidget);
    expect(find.text('Bundles'), findsOneWidget);
    expect(find.text('Filter bundles by hash'), findsOneWidget);
    for (final column in ['Bundle hash', 'Mainchain block #', 'Withdrawals', 'Amount', 'Status']) {
      expect(_inList(find.text(column)), findsOneWidget);
    }
    expect(find.byType(SailCheckbox), findsNothing);
    expect(_button('Bundle History'), findsNothing);
  });

  testWidgets('the explorer shows the leading bundle first, not the newest', (tester) async {
    await _pump(tester);

    expect(_stat('Height created', '974500'), findsOneWidget);
    expect(_stat('Mainchain status', '1506 / 6048 votes'), findsOneWidget);
    expect(find.text('Leading bundle'), findsOneWidget);
    expect(find.text(txidOrder(_pending)), findsOneWidget);
    final star = _inList(find.byTooltip('Leading bundle'));
    expect(star, findsOneWidget);
    final hash = _inList(find.text(shortenId(txidOrder(_pending))));
    expect(tester.getCenter(star).dx, lessThan(tester.getTopLeft(hash).dx), reason: 'the star shows before the hash');
    expect(tester.getCenter(star).dy, closeTo(tester.getCenter(hash).dy, 1));
    expect(
      tester.getTopLeft(find.text('Leading bundle')).dy,
      lessThan(tester.getTopLeft(find.text('Bundles')).dy),
    );
    expect(find.text('bc1qvoted'), findsOneWidget);
    expect(find.text('424 wBytes'), findsOneWidget);
  });

  testWidgets('the withdrawals of a bundle start at the left edge of each column', (tester) async {
    await _pump(tester);

    final card = find.ancestor(of: find.text('Withdrawals bundled'), matching: find.byType(SailCard));
    final headers = tester.widgetList<SailTableHeaderCell>(
      find.descendant(of: card, matching: find.byType(SailTableHeaderCell)),
    );
    final cells = tester.widgetList<SailTableCell>(find.descendant(of: card, matching: find.byType(SailTableCell)));
    expect(headers.map((h) => h.name), ['Amount', 'Mainchain fee', 'Destination']);
    expect(cells, isNotEmpty);
    expect([...headers.map((h) => h.alignment), ...cells.map((c) => c.alignment)], everyElement(Alignment.centerLeft));
  });

  testWidgets('the explorer shows the newest bundle while no bundle has a vote', (tester) async {
    GetIt.I.unregister<WithdrawalHistoryProvider>();
    GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History(votes: const {}));
    await _pump(tester);

    expect(_stat('Height created', '974600'), findsOneWidget);
    expect(_inList(find.byTooltip('Leading bundle')), findsNothing);
    expect(find.text('Selected bundle'), findsOneWidget);
  });

  testWidgets('the list shows each bundle with its status, newest first', (tester) async {
    await _pump(tester);

    expect(_inList(find.text('Paid out')), findsOneWidget);
    expect(_inList(find.text('Failed')), findsOneWidget);
    expect(_inList(find.text('0 / 6048 votes')), findsOneWidget);
    double top(String m6id) => tester.getTopLeft(_inList(find.text(shortenId(txidOrder(m6id))))).dy;
    expect(top(_newer), lessThan(top(_pending)));
    expect(top(_pending), lessThan(top(_failed)));
    expect(top(_failed), lessThan(top(_paid)));
  });

  // The amount of a bundle with no M6 transaction showed only after a reader opened that bundle.
  testWidgets('the list shows each amount before a reader opens the bundle', (tester) async {
    await _pump(tester);

    expect(explorer.asked, containsAll([_failed, _pending, _newer]));
    expect(_inList(find.text('—')), findsNothing);
  });

  testWidgets('a click on a row shows that bundle', (tester) async {
    await _pump(tester);

    await tester.ensureVisible(_inList(find.text('974100')));
    await tester.pumpAndSettle();
    await tester.tap(_inList(find.text('974100')));
    await tester.pumpAndSettle();

    expect(_stat('Height created', '974100'), findsOneWidget);
    expect(_stat('Withdrawals', '2'), findsOneWidget);
    expect(_stat('Mainchain status', 'Paid out'), findsOneWidget);
    expect(find.text('Selected bundle'), findsOneWidget);
  });

  testWidgets('the hash field filters the list', (tester) async {
    await _pump(tester);

    await tester.enterText(find.byType(TextField), 'bb22');
    await tester.pumpAndSettle();

    expect(_inList(find.text(shortenId(txidOrder(_failed)))), findsOneWidget);
    expect(_inList(find.text(shortenId(txidOrder(_paid)))), findsNothing);

    await tester.enterText(find.byType(TextField), 'ffff');
    await tester.pumpAndSettle();
    expect(find.text('No bundle has this hash'), findsOneWidget);
  });

  testWidgets('a bundle the bottom bar reveals shows in the explorer', (tester) async {
    await _pump(tester);

    GetIt.I.get<WithdrawalHistoryProvider>().reveal(_failed);
    await tester.pumpAndSettle();

    expect(_stat('Height created', '974300'), findsOneWidget);
  });

  testWidgets('a bundle the node cannot read names the reason', (tester) async {
    explorer.lookupError = 'thunder did not build it';
    await _pump(tester);

    expect(find.textContaining('thunder did not build it'), findsWidgets);
    expect(_stat('Height created', '974500'), findsOneWidget);
  });

  testWidgets('the bottom bar shows the leading bundle, and a click opens the explorer on it', (tester) async {
    var opened = false;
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
        home: Scaffold(body: LeadingBundleStatus(onOpen: () => opened = true)),
      ),
    );
    await tester.pumpAndSettle();

    final label = 'Leading bundle ${shortenId(txidOrder(_pending))}: 1506 / 6048 votes';
    expect(find.text(label), findsOneWidget);
    await tester.tap(find.text(label));
    expect(opened, isTrue);
    expect(GetIt.I.get<WithdrawalHistoryProvider>().takeRevealed(), _pending);
  });

  testWidgets('the bottom bar shows the history it gets, also when GetIt holds none', (tester) async {
    GetIt.I.unregister<WithdrawalHistoryProvider>();
    final history = _History();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LeadingBundleStatus(history: history, onOpen: () {}),
        ),
      ),
    );

    final label = 'Leading bundle ${shortenId(txidOrder(_pending))}: 1506 / 6048 votes';
    await tester.tap(find.text(label));
    expect(history.takeRevealed(), _pending);
  });

  testWidgets('the bottom bar shows no bundle while no bundle has a vote', (tester) async {
    GetIt.I.unregister<WithdrawalHistoryProvider>();
    GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History(votes: const {}));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LeadingBundleStatus(onOpen: () {})),
      ),
    );

    expect(find.textContaining('Leading bundle'), findsNothing);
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
