import 'package:bitwindow/pages/transaction_censorship_page.dart';
import 'package:bitwindow/providers/mempool_watch_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

MempoolTransaction _tx(int i, {double feeRate = 4}) => MempoolTransaction(
  txid: '${i.toRadixString(16).padLeft(4, '0')}${'00' * 28}a9e4',
  feeRate: feeRate,
  feeSats: Int64(1680),
  vsize: 140,
  firstSeen: Timestamp.fromDateTime(DateTime(2026, 1, 2, 7, 40)),
);

class _Watch extends MempoolWatchProvider {
  final Map<String, double> scores = {};
  final List<bool> switches = [];
  int resets = 0;

  _Watch() {
    initialized = true;
    status = GetMempoolWatchStatusResponse(enabled: true, running: true, tipHeight: 902118, pendingCount: Int64(3));
    rows = [_tx(1, feeRate: 12), _tx(2, feeRate: 8), _tx(3)];
    total = 3;
    scores.addAll({rows[0].txid: 104.2, rows[1].txid: 6});
  }

  @override
  Future<void> fetch() async {}

  @override
  bool get truncated => total > 3;

  @override
  int get alarmCount => rows.where(alarmed).length;

  @override
  double? score(MempoolTransaction tx) => scores[tx.txid];

  @override
  bool alarmed(MempoolTransaction tx) => (score(tx) ?? 0) > 100;

  @override
  int waited(MempoolTransaction tx) => tx.feeRate == 12 ? 9 : 1;

  @override
  int eligible(MempoolTransaction tx) => 7;

  @override
  Future<void> setEnabled(bool enabled) async => switches.add(enabled);

  @override
  Future<void> reset() async => resets++;

  @override
  void setSort(MempoolWatchSort field, bool descending) {
    sortBy = field;
    sortDescending = descending;
    notifyListeners();
  }

  void changed() => notifyListeners();
}

class _Light extends ChangeNotifier implements NodeModeProvider {
  @override
  bool get isLight => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Watch watch;

  setUp(() async {
    await registerTestDependencies();
    watch = _Watch();
    if (GetIt.I.isRegistered<MempoolWatchProvider>()) {
      GetIt.I.unregister<MempoolWatchProvider>();
    }
    GetIt.I.registerSingleton<MempoolWatchProvider>(watch);
  });

  tearDown(() {
    if (GetIt.I.isRegistered<NodeModeProvider>()) {
      GetIt.I.unregister<NodeModeProvider>();
    }
  });

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder row(int i) => key('tx_${_tx(i).txid}');
  Future<void> open(WidgetTester tester) => pumpTool(tester, const TransactionCensorshipPage(), pushed: true);

  for (final MapEntry(key: name, value: (size, phone, dark)) in modernSizes.entries) {
    testWidgets('the list and the panel fit $name', (tester) async {
      await loadBundledFonts();
      await pumpTool(
        tester,
        const TransactionCensorshipPage(),
        size: size,
        phone: phone,
        dark: dark,
        pushed: true,
      );
      expect(tester.takeException(), isNull);
      await modernShot('censorship-$name');
      await tapTool(tester, row(1));
      expect(tester.takeException(), isNull);
      await modernShot('censorship-tx-$name');
    });
  }

  testWidgets('the rows and the panel show each value of the table', (tester) async {
    await open(tester);
    expect(find.text('Watching at Height 902 118'), findsOneWidget);
    expect(find.textContaining('3 in the mempool'), findsOneWidget);
    expect(find.text('Censorship alarm: 1 pending transaction scores above 100'), findsOneWidget);
    expect(find.text('12.0 sat/vB · 9 blocks waited'), findsOneWidget);
    expect(find.text('4.0 sat/vB · 1 block waited'), findsOneWidget);
    expect(find.text('…'), findsOneWidget);
    await tapTool(tester, row(1));
    for (final value in ['104.2', '12.0 sat/vB', '140 vB', '9', '7', 'Show Transaction']) {
      expect(
        find.descendant(of: key('tx_panel'), matching: find.text(value)),
        findsOneWidget,
        reason: value,
      );
    }
    watch.scores[_tx(1).txid] = 105;
    watch.changed();
    await tester.pump();
    expect(find.descendant(of: key('tx_panel'), matching: find.text('105.0')), findsOneWidget);
  });

  testWidgets('the watch stops and starts, and the tracker resets', (tester) async {
    await open(tester);
    await tapTool(tester, find.text('Stop Watching'));
    watch.status = GetMempoolWatchStatusResponse();
    watch.rows = [];
    watch.changed();
    await tester.pump();
    expect(find.text('Not watching'), findsOneWidget);
    expect(find.text('Start watching to record the mempool'), findsOneWidget);
    await tapTool(tester, find.text('Start Watching'));
    expect(watch.switches, [false, true]);
    await tapTool(tester, key('tool_filter'));
    await tapTool(tester, find.text('Reset Tracker'));
    expect(watch.resets, 1);
  });

  testWidgets('the list sorts by each column, both ways', (tester) async {
    await open(tester);
    await tapTool(tester, key('tool_filter'));
    for (final column in [
      'Fee Rate',
      'Fee',
      'vSize',
      'First Seen',
      'Blocks Waited',
      'Blocks Eligible',
      'Time Waited',
    ]) {
      expect(find.text('Sort by $column'), findsOneWidget);
    }
    await tapTool(tester, find.text('Sort by Fee'));
    expect((watch.sortBy, watch.sortDescending), (MempoolWatchSort.fee, true));
    await tapTool(tester, key('tool_filter'));
    await tapTool(tester, find.text('Sort by Fee ↓'));
    expect((watch.sortBy, watch.sortDescending), (MempoolWatchSort.fee, false));
  });

  testWidgets('a search goes to the provider after a pause, and closes with it', (tester) async {
    await open(tester);
    await tapTool(tester, key('tool_search'));
    await tester.enterText(toolField('tool_query'), 'ab');
    await tester.pump(const Duration(milliseconds: 100));
    expect(watch.txidSearch, '');
    await tester.pump(const Duration(milliseconds: 300));
    expect(watch.txidSearch, 'ab');
    expect(find.text('No transaction matches'), findsOneWidget);
    await tapTool(tester, key('tool_search'));
    expect(watch.txidSearch, '');
  });

  testWidgets('the score has its explanation', (tester) async {
    await open(tester);
    await tapTool(tester, key('tool_filter'));
    await tapTool(tester, find.text('About the Score'));
    expect(find.text(scoreFormula), findsOneWidget);
    expect(find.text(scoreHelp), findsOneWidget);
  });

  testWidgets('errors, the limit and the loading state show', (tester) async {
    watch
      ..total = 5000
      ..status = GetMempoolWatchStatusResponse(enabled: true, error: 'no node');
    await open(tester);
    expect(find.text('Error'), findsOneWidget);
    expect(find.text('No node'), findsOneWidget);
    expect(find.text('Showing the first 2000 of 5000 candidates'), findsOneWidget);
    watch.error = 'read failed';
    watch.changed();
    await tester.pump();
    expect(find.text('Read failed'), findsOneWidget);
    watch.initialized = false;
    watch.changed();
    await tester.pump();
    expect(find.byType(ModernSkeletonRows), findsOneWidget);
    await tapTool(tester, key('watch_toggle'));
    expect(watch.switches, isEmpty);
  });

  testWidgets('a long mempool builds only the rows in sight', (tester) async {
    watch.rows = [for (var i = 0; i < 2000; i++) _tx(i)];
    await open(tester);
    expect(find.byType(ModernRow).evaluate().length, lessThan(40));
  });

  testWidgets('a light node shows why there is no list', (tester) async {
    GetIt.I.registerSingleton<NodeModeProvider>(_Light());
    await open(tester);
    expect(find.text('Transaction Censorship needs a full node.'), findsOneWidget);
    expect(key('tool_filter'), findsNothing);
  });
}
