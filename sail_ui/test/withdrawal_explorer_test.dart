import 'dart:io';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

import 'modern_harness.dart';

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

/// The M6IDs in txid order, as the chain's node and the status bar name them.
const _pendingTxid = '33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc33cc';
const _newerTxid = '44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd44dd';
const _paidTxid = '11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa';

class _History extends WithdrawalHistoryProvider {
  final Map<String, int> votes;

  @override
  String? current;

  final List<String> attackIds;
  final List<String> abandonedIds;

  @override
  final bool unjudged;

  _History({
    this.votes = const {_pending: 1506, _newer: 0},
    this.current = _pendingTxid,
    this.attackIds = const [],
    this.abandonedIds = const [],
    this.unjudged = false,
    pb.GetWithdrawalsResponse? own,
  }) {
    this.own = own ?? pb.GetWithdrawalsResponse();
  }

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
  int? votesOf(String m6id) => votes[m6id] ?? votes[otherOrder(m6id)];

  @override
  List<String> get attacks => attackIds;

  @override
  List<String> get abandoned => abandonedIds;

  @override
  int get voteThreshold => 6048;

  @override
  Future<void> fetch() async {}
}

class _Rpc extends MockThunderRPC {
  bool paidOut = false;
  bool noHistory = false;
  bool historyDown = false;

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
      'list_withdrawal_bundles' when historyDown => throw Exception('connection refused'),
      'list_withdrawal_bundles' when noHistory => throw Exception('rpc error -32601: Method not found'),
      'list_withdrawal_bundles' => [
        {
          'm6id': _paidTxid,
          'bundle': {
            'spend_utxos': [
              [
                {'Regular': {}},
                spend('mine', 'bc1qpaid', 20000, 700),
              ],
              [
                {'Regular': {}},
                spend('theirs', 'bc1qtoo', 5000, 300),
              ],
            ],
          },
          'height_created': 700,
          'status': 'Confirmed',
          'status_height': 720,
        },
        {
          'm6id': _pendingTxid,
          'bundle': {
            'spend_utxos': [
              [
                {'Regular': {}},
                spend('mine', 'bc1qvoted', 20000, 700),
              ],
            ],
          },
          'height_created': 790,
          'status': 'Submitted',
          'status_height': 795,
        },
      ],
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
          heightCreated: 790,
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
          SailThemeStyle.classic,
        ),
        child: child!,
      ),
      home: const Scaffold(body: WithdrawalExplorerPage()),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _stat(String label, String value) =>
    find.byWidgetPredicate((w) => w is SailStat && w.label == label && w.value == value);

WalletData _wallet(String id, {bool seedless = false}) => WalletData(
  version: 1,
  master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
  l1: L1Wallet(mnemonic: ''),
  sidechains: const [],
  id: id,
  name: id,
  gradient: WalletGradient.fromWalletId(id),
  createdAt: DateTime(2026),
  walletType: BinaryType.BINARY_TYPE_ENFORCER,
  isSeedless: seedless,
);

class _Wallets extends WalletReaderProvider {
  _Wallets() : super(Directory.systemTemp);

  void select(String id) {
    activeWalletId = id;
    notifyListeners();
  }
}

void main() {
  setUpAll(loadModernFonts);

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

  Future<void> pumpBar(WidgetTester tester, Widget bar) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.classic,
          ),
          child: child!,
        ),
        home: Scaffold(body: bar),
      ),
    );
    await tester.pumpAndSettle();
  }

  void useHistory(_History history) {
    GetIt.I.unregister<WithdrawalHistoryProvider>();
    GetIt.I.registerSingleton<WithdrawalHistoryProvider>(history);
  }

  testWidgets('Bundle Explorer shows the chain\'s own bundle, and no list of mainchain candidates', (tester) async {
    await _pump(tester);

    expect(find.text('Bundle Explorer'), findsOneWidget);
    expect(find.text('Next Bundle'), findsOneWidget);
    expect(find.text('Current Bundle'), findsOneWidget);
    expect(find.text(_pendingTxid), findsOneWidget);
    expect(_stat('Height Created', '790'), findsOneWidget, reason: 'the sidechain height, from the node');
    expect(_stat('Mainchain Status', '1 506 of 6 048 ACKs'), findsOneWidget);
    expect(find.text('bc1qvoted'), findsOneWidget);
    expect(find.text('424 wBytes'), findsOneWidget);
    expect(explorer.asked, contains(_pending), reason: 'the node is asked in the enforcer byte order');
    expect(find.text('Enter a withdrawal bundle hash and press enter'), findsOneWidget);
    for (final gone in ['Bundles', 'Leading bundle', 'Filter bundles by hash', _newerTxid]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.byKey(const ValueKey('bundle_attack_card')), findsNothing);
  });

  testWidgets('the withdrawals of a bundle start at the left edge of each column', (tester) async {
    await _pump(tester);

    final card = find.ancestor(of: find.text('Withdrawals Bundled'), matching: find.byType(SailCard));
    final headers = tester.widgetList<SailTableHeaderCell>(
      find.descendant(of: card, matching: find.byType(SailTableHeaderCell)),
    );
    final cells = tester.widgetList<SailTableCell>(find.descendant(of: card, matching: find.byType(SailTableCell)));
    expect(headers.map((h) => h.name), ['Amount', 'Mainchain Fee', 'Destination']);
    expect(cells, isNotEmpty);
    expect([...headers.map((h) => h.alignment), ...cells.map((c) => c.alignment)], everyElement(Alignment.centerLeft));
  });

  testWidgets('a chain with no bundle shows none, whatever the mainchain votes on', (tester) async {
    useHistory(_History(current: null));
    await _pump(tester);

    expect(find.text('No Bundle'), findsOneWidget);
    expect(find.text('None yet. Waiting for withdrawals.'), findsOneWidget);
    expect(find.text(_pendingTxid), findsNothing);
    expect(find.text(_newerTxid), findsNothing);
  });

  testWidgets('the bundle the node builds shows before the mainchain sees it', (tester) async {
    final own = pb.GetWithdrawalsResponse(
      bundle: pb.WithdrawalBundle(
        present: true,
        m6id: 'ee' * 32,
        heightCreated: 812,
        totalValueSats: Int64(30000),
        withdrawals: [pb.Withdrawal(mainAddress: 'bc1qmine', valueSats: Int64(30000))],
      ),
    );
    useHistory(_History(current: 'ee' * 32, own: own, votes: const {}));
    await _pump(tester);

    expect(_stat('Height Created', '812'), findsOneWidget);
    expect(_stat('Mainchain Status', 'Pending proposal'), findsOneWidget);
    expect(find.text('bc1qmine'), findsOneWidget);
    expect(explorer.asked.whereType<String>(), isEmpty, reason: 'the node already gave its own bundle');
  });

  testWidgets('an attack shows in red with its hash and ACKs, and a click shows it', (tester) async {
    useHistory(_History(attackIds: const [_newerTxid], votes: const {_pending: 1506, _newer: 40}));
    await _pump(tester);

    final card = find.byKey(const ValueKey('bundle_attack_card'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text(attackWarning)), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('40 of 6 048 ACKs')), findsOneWidget);
    expect(
      tester.getTopLeft(card).dy,
      lessThan(tester.getTopLeft(find.text('Current Bundle')).dy),
      reason: 'the attack shows first',
    );

    await tester.tap(find.descendant(of: card, matching: find.text(_newerTxid)));
    await tester.pumpAndSettle();
    expect(find.text('Selected Bundle'), findsOneWidget);
    expect(_stat('Mainchain Status', '40 of 6 048 ACKs'), findsOneWidget);
  });

  testWidgets('a hash entered shows that bundle, and an empty field the chain\'s own again', (tester) async {
    await _pump(tester);

    await tester.enterText(find.byType(TextField), _paidTxid);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Selected Bundle'), findsOneWidget);
    expect(_stat('Withdrawals', '2'), findsOneWidget, reason: 'read from the M6 transaction');
    expect(_stat('Mainchain Status', 'Paid out'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Current Bundle'), findsOneWidget);
  });

  testWidgets('a bundle the bottom bar reveals shows in the explorer', (tester) async {
    await _pump(tester);

    GetIt.I.get<WithdrawalHistoryProvider>().reveal(_failed);
    await tester.pumpAndSettle();

    expect(find.text('Selected Bundle'), findsOneWidget);
    expect(_stat('Mainchain Status', 'Failed'), findsOneWidget);
  });

  testWidgets('a bundle the node cannot read names the reason', (tester) async {
    explorer.lookupError = 'thunder did not build it';
    await _pump(tester);

    expect(find.textContaining('thunder did not build it'), findsWidgets);
    expect(find.text(_pendingTxid), findsOneWidget);
  });

  testWidgets('the bottom bar shows the chain\'s own bundle, and a click opens the explorer on it', (tester) async {
    var opened = false;
    await pumpBar(tester, ChainBundleStatus(onOpen: () => opened = true));

    final label = 'Bundle: ${shortenId(_pendingTxid)}';
    expect(find.text(label), findsOneWidget);
    expect(find.byKey(const ValueKey('bundle_attack_alert')), findsNothing);
    await tester.tap(find.text(label));
    expect(opened, isTrue);
    expect(GetIt.I.get<WithdrawalHistoryProvider>().takeRevealed(), _pendingTxid);
  });

  testWidgets('the bottom bar shows the history it gets, also when GetIt holds none', (tester) async {
    GetIt.I.unregister<WithdrawalHistoryProvider>();
    final history = _History();
    await pumpBar(tester, ChainBundleStatus(history: history, onOpen: () {}));

    await tester.tap(find.text('Bundle: ${shortenId(_pendingTxid)}'));
    expect(history.takeRevealed(), _pendingTxid);
  });

  testWidgets('the bottom bar never names a mainchain bundle the chain does not hold', (tester) async {
    useHistory(_History(current: null));
    await pumpBar(tester, ChainBundleStatus(onOpen: () {}));
    expect(find.text('Bundle: None yet. Waiting for withdrawals.'), findsOneWidget);

    useHistory(_History(current: null)..own = null);
    await pumpBar(tester, ChainBundleStatus(onOpen: () {}));
    expect(find.textContaining('Bundle'), findsNothing, reason: 'nothing before the node answers');
  });

  testWidgets('the bottom bar glows red while the mainchain votes on an attack', (tester) async {
    var opened = false;
    useHistory(_History(attackIds: const [_newerTxid]));
    await pumpBar(tester, ChainBundleStatus(onOpen: () => opened = true));

    final alert = find.byKey(const ValueKey('bundle_attack_alert'));
    expect(alert, findsOneWidget);
    expect(find.text("ATTACK: bundle ${_newerTxid.substring(0, 16)}… is not this chain's"), findsOneWidget);
    expect(find.text('Bundle: ${shortenId(_pendingTxid)}'), findsOneWidget, reason: 'the real bundle still shows');
    await tester.tap(alert);
    expect(opened, isTrue);
  });

  Future<void> openHistory(WidgetTester tester) async {
    await tester.tap(find.text('Bundle History'));
    await tester.pumpAndSettle();
  }

  testWidgets('Bundle History lists the bundles the chain built, from its own node', (tester) async {
    await _pump(tester);
    await openHistory(tester);

    final table = find.byKey(const ValueKey('bundle_history'));
    expect(find.text('Sidechain Withdrawal History'), findsOneWidget);
    expect(find.text('Double click to show on Withdrawal Bundle explorer'), findsOneWidget);
    expect(
      [
        for (final h in tester.widgetList<SailTableHeaderCell>(
          find.descendant(of: table, matching: find.byType(SailTableHeaderCell)),
        ))
          h.name,
      ],
      ['Sidechain Block #', 'Hash', 'Amount', 'Status'],
    );
    for (final text in ['700', _paidTxid, 'Spent', '790', _pendingTxid, 'Submitted']) {
      expect(
        find.descendant(of: table, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
    expect(
      find.descendant(of: table, matching: find.text(_newerTxid)),
      findsNothing,
      reason: 'not built by the chain',
    );
  });

  testWidgets('a double click in Bundle History shows that bundle in the explorer', (tester) async {
    await _pump(tester);
    await openHistory(tester);

    final row = find.descendant(of: find.byKey(const ValueKey('bundle_history')), matching: find.text(_paidTxid));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.text('Sidechain Withdrawal History'), findsNothing);
    expect(find.text('Selected Bundle'), findsOneWidget);
    expect(_stat('Mainchain Status', 'Paid out'), findsOneWidget);
  });

  testWidgets('a node with no bundle list shows the bundles the mainchain saw', (tester) async {
    rpc.noHistory = true;
    useHistory(_History(attackIds: const [_newerTxid]));
    await _pump(tester);
    await openHistory(tester);

    final table = find.byKey(const ValueKey('mainchain_bundle_history'));
    expect(
      find.text('This node cannot list its own bundles. These are the bundles the mainchain saw.'),
      findsOneWidget,
    );
    expect(find.textContaining('-32601'), findsNothing);
    for (final text in ['974100', _paidTxid, 'Paid out', 'Failed', '1 506 of 6 048 ACKs']) {
      expect(
        find.descendant(of: table, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
    expect(
      tester.getTopLeft(find.text('974600')).dy,
      lessThan(tester.getTopLeft(find.text('974100')).dy),
      reason: 'newest first',
    );
    final cells = tester.widgetList<SailTableCell>(find.descendant(of: table, matching: find.byType(SailTableCell)));
    final red = SailTheme.of(tester.element(table)).colors.error;
    expect(cells.firstWhere((c) => c.value == _newerTxid).textColor, red);
    expect(cells.firstWhere((c) => c.value == _paidTxid).textColor, isNull);

    final row = find.descendant(of: table, matching: find.text(_paidTxid));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Sidechain Withdrawal History'), findsNothing);
    expect(_stat('Mainchain Status', 'Paid out'), findsOneWidget);
  });

  testWidgets('a node that does not answer shows the reason in Bundle History', (tester) async {
    rpc.historyDown = true;
    await _pump(tester);
    await openHistory(tester);

    expect(find.textContaining('connection refused'), findsWidgets);
    expect(find.byKey(const ValueKey('mainchain_bundle_history')), findsNothing);
  });

  testWidgets('a bundle the chain gave up shows its own warning, not an attack', (tester) async {
    useHistory(_History(abandonedIds: const [_newerTxid], votes: const {_pending: 1506, _newer: 40}));
    await _pump(tester);

    final card = find.byKey(const ValueKey('bundle_abandoned_card'));
    expect(find.byKey(const ValueKey('bundle_attack_card')), findsNothing);
    expect(find.descendant(of: card, matching: find.text(abandonedWarning)), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('40 of 6 048 ACKs')), findsOneWidget);

    await pumpBar(tester, ChainBundleStatus(onOpen: () {}));
    expect(find.text("DROPPED: bundle ${_newerTxid.substring(0, 16)}… is no longer this chain's"), findsOneWidget);
    expect(find.textContaining('ATTACK'), findsNothing);
  });

  testWidgets('a node that cannot judge the bundles shows the reason, not None yet', (tester) async {
    useHistory(_History(current: null, unjudged: true)..nodeError = 'rpc error -32601: Method not found');
    await _pump(tester);
    expect(find.text('rpc error -32601: Method not found'), findsOneWidget);
    expect(find.textContaining('None yet'), findsNothing);

    await pumpBar(tester, ChainBundleStatus(onOpen: () {}));
    expect(find.text('Bundle: Unknown'), findsOneWidget);
  });

  testWidgets('a failed first read shows the reason in the explorer', (tester) async {
    useHistory(
      _History(current: null)
        ..own = null
        ..nodeError = 'connection refused',
    );
    await _pump(tester);
    expect(find.text('connection refused'), findsOneWidget);
    expect(find.text('Reading the bundle from the node'), findsNothing);
  });

  testWidgets('Next Bundle lists the candidate withdrawals by mainchain fee', (tester) async {
    await _pump(tester);
    await nextBundle(tester);

    expect(find.text('Sorted by mainchain fee. Each withdrawal uses 136 mainchain wBytes.'), findsOneWidget);
    expect(find.text('Bundle Weight'), findsOneWidget);
    expect(find.text('424 / 50000'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('bc1qmine')).dy,
      lessThan(tester.getTopLeft(find.text('bc1qtheirs')).dy),
    );
  });

  testWidgets('Mine only keeps the withdrawals this wallet made', (tester) async {
    await _pump(tester);
    await nextBundle(tester);

    await tester.tap(find.text('Mine Only'));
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
    final toggle = tester.getRect(find.text('Mine Only'));
    expect(toggle.right, lessThanOrEqualTo(402));
  });

  group('Modern', () {
    Finder key(String key) => find.byKey(ValueKey(key));

    Future<void> pump(WidgetTester tester, {String window = 'desktop'}) async {
      final (:size, :phone, :dark) = modernWindows[window]!;
      withdrawalExplorerView.value = 0;
      addTearDown(() => withdrawalExplorerView.value = 0);
      await pumpModern(tester, const WithdrawalExplorerPage(), size: size, phone: phone, dark: dark, shell: true);
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    for (final window in modernWindows.keys) {
      testWidgets('the withdrawal explorer fits \$window', (tester) async {
        useHistory(_History(attackIds: const [_newerTxid], votes: const {_pending: 1506, _newer: 40}));
        await pump(tester, window: window);
        expect(find.text('Current Bundle'), findsOneWidget);
        expect(find.text('1 506 of 6 048 ACKs'), findsOneWidget);
        expect(find.text(attackWarning), findsOneWidget);
        expect(tester.takeException(), isNull);
        await modernShot('withdrawals_$window');

        await tap(tester, find.text('Next Bundle'));
        expect(find.text('Candidate Withdrawals'), findsOneWidget);
        expect(find.text('424 / 50 000'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await modernShot('withdrawals_next_$window');

        await tap(tester, key('withdrawal_bc1qmine'));
        expect(find.text('Bundle Weight'), findsOneWidget);
        await modernShot('withdrawals_row_$window');
      });
    }

    testWidgets('an attack shows its bundle, and the menu returns to the bundle of the chain', (tester) async {
      useHistory(_History(attackIds: const [_newerTxid], votes: const {_pending: 1506, _newer: 40}));
      await pump(tester);
      await tap(tester, find.text(shortId(_newerTxid)));
      expect(find.text('Selected Bundle'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is ModernValueRow && w.label == 'Mainchain Status' && w.value == '40 of 6 048 ACKs',
        ),
        findsOneWidget,
      );

      await tap(tester, key('withdrawals_menu'));
      await tap(tester, find.text('Current Bundle'));
      expect(find.text('1 506 of 6 048 ACKs'), findsOneWidget);
    });

    testWidgets('a bundle the chain gave up shows its own warning', (tester) async {
      useHistory(_History(abandonedIds: const [_newerTxid]));
      await pump(tester);
      expect(key('bundle_abandoned_card'), findsOneWidget);
      expect(find.text(abandonedWarning), findsOneWidget);
      expect(key('bundle_attack_card'), findsNothing);
    });

    testWidgets('a node that cannot judge the bundles shows the reason', (tester) async {
      useHistory(_History(current: null, unjudged: true)..nodeError = 'Method not found');
      await pump(tester);
      expect(find.text('Method not found'), findsOneWidget);
      expect(find.textContaining('None yet'), findsNothing);
    });

    testWidgets('the search shows the bundle of a hash', (tester) async {
      await pump(tester);
      await tap(tester, key('tool_search'));
      await tester.enterText(find.byType(EditableText), _paidTxid);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Selected Bundle'), findsOneWidget);
      expect(find.text('Paid out'), findsOneWidget);
    });

    testWidgets('a chain with no bundle says so', (tester) async {
      useHistory(_History(current: null));
      await pump(tester);
      expect(find.text('No Bundle'), findsOneWidget);
      expect(find.text('None yet. Waiting for withdrawals.'), findsOneWidget);
    });

    testWidgets('a bundle that the node cannot read names the reason', (tester) async {
      explorer.lookupError = 'thunder did not build it';
      await pump(tester);
      expect(find.textContaining('Thunder did not build it'), findsOneWidget);
    });

    testWidgets('a tap in the history shows that bundle', (tester) async {
      await pump(tester);
      await tap(tester, key('withdrawals_menu'));
      await tap(tester, find.text('Bundle History'));
      expect(find.text('Sidechain block 700'), findsOneWidget);
      expect(find.text('Submitted'), findsOneWidget);
      await modernShot('withdrawals_history');

      await tap(tester, key('bundle_$_paidTxid'));
      expect(key('bundle_history_panel'), findsNothing);
      expect(find.text('Selected Bundle'), findsOneWidget);
    });

    testWidgets('a node with no bundle list shows the bundles the mainchain saw', (tester) async {
      rpc.noHistory = true;
      await pump(tester);
      await tap(tester, key('withdrawals_menu'));
      await tap(tester, find.text('Bundle History'));
      expect(find.text(mainchainBundlesNote), findsOneWidget);
      expect(find.text('Mainchain block 974 100'), findsOneWidget);
      await tap(tester, key('bundle_$_paidTxid'));
      expect(key('bundle_history_panel'), findsNothing);
      expect(find.text('Selected Bundle'), findsOneWidget);
    });

    testWidgets('Mine only keeps the withdrawals of this wallet, and its pill shows all again', (tester) async {
      await pump(tester);
      await tap(tester, find.text('Next Bundle'));
      await tap(tester, key('withdrawals_menu'));
      await tap(tester, find.text('Mine Only'));
      expect(key('withdrawal_bc1qmine'), findsOneWidget);
      expect(key('withdrawal_bc1qtheirs'), findsNothing);

      await tap(tester, find.text('Mine Only'));
      expect(key('withdrawal_bc1qtheirs'), findsOneWidget);
    });

    testWidgets('a switch to a wallet with no seed drops Mine only at once', (tester) async {
      final wallets = _Wallets()
        ..wallets = [_wallet('w1'), _wallet('w5', seedless: true)]
        ..activeWalletId = 'w1';
      GetIt.I.registerSingleton<WalletReaderProvider>(wallets);
      await pump(tester);
      await tap(tester, find.text('Next Bundle'));
      await tap(tester, key('withdrawals_menu'));
      await tap(tester, find.text('Mine Only'));
      expect(key('withdrawal_bc1qtheirs'), findsNothing);

      wallets.select('w5');
      await tester.pumpAndSettle();
      expect(find.text('Mine Only'), findsNothing);
      expect(key('withdrawal_bc1qtheirs'), findsOneWidget);
    });

    testWidgets('a wallet with no seed has no Mine only, for the node holds another wallet', (tester) async {
      GetIt.I.registerSingleton<WalletReaderProvider>(
        WalletReaderProvider(Directory.systemTemp)
          ..wallets = [_wallet('w5', seedless: true)]
          ..activeWalletId = 'w5',
      );
      await pump(tester);
      await tap(tester, find.text('Next Bundle'));
      await tap(tester, key('withdrawals_menu'));
      expect(find.text('Bundle History'), findsOneWidget);
      expect(find.text('Mine Only'), findsNothing);
      expect(key('withdrawal_bc1qtheirs'), findsOneWidget);
    });
  });
}
