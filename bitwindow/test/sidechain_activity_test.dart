import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/sidechains/activity_tab.dart';
import 'package:bitwindow/pages/sidechains/activity_table.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'account_fixtures.dart';
import 'test_utils.dart';

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'qa';

  @override
  WalletData? get activeWallet => null;

  @override
  bool get hasNoWallet => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = List.filled(256, null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Router implements AppRouter {
  final navigated = <String>[];

  @override
  Future<void> navigate(PageRouteInfo route, {OnNavigationFailure? onFailure}) async => navigated.add(route.routeName);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The fixture activity plus a deposit to BitNames, which does not run.
List<ActivityItem> _activity() => [
  ...fixtureActivity(),
  ...mergeActivity(
    bitcoin: [l1Tx('b17a${'0' * 60}', sent: 2000000, fee: 1000, depositSlot: 2, time: DateTime(2026, 12, 3, 9))],
    sidechains: const [],
  ),
];

void main() {
  late _Router router;

  setUp(() async {
    await GetIt.I.reset();
    selectedSidechainSlot.value = null;
    sidechainSubtab.value = 0;
    highlightedWithdrawal.value = null;
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    final sidechains = _Sidechains();
    for (final (slot, title) in [(2, 'BitNames'), (9, 'Thunder')]) {
      sidechains.sidechains[slot] = SidechainOverview(
        ListSidechainsResponse_Sidechain(title: title, slot: slot),
        [],
        [],
      );
    }
    GetIt.I.registerSingleton<SidechainProvider>(sidechains);
    router = _Router();
    GetIt.I.registerSingleton<AppRouter>(router);
    GetIt.I.registerSingleton<AccountsProvider>(
      AccountsProvider.fixed(accounts: fixtureAccounts, activity: _activity()),
    );
    SidechainActivityTab.clock = () => fixtureNow;
    await loadBundledFonts();
  });

  tearDown(() async {
    SidechainActivityTab.clock = DateTime.now;
    await GetIt.I.reset();
  });

  Future<void> pumpTab(WidgetTester tester, {Widget child = const SidechainActivityTab()}) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.binding.setSurfaceSize(const Size(1416, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpSailPage(Padding(padding: const EdgeInsets.all(12), child: child));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, Key filter, String label) async {
    await tester.tap(find.byKey(filter));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  test('filterActivity keeps deposits and withdrawals of the slot', () {
    final items = _activity();
    expect({for (final i in filterActivity(items)) i.kind}, {ActivityKind.deposit, ActivityKind.withdrawal});
    expect([for (final i in filterActivity(items, slot: 2)) i.title], ['Deposit to ${BitNames().name}']);
    expect(
      [for (final i in filterActivity(items, slot: 9, kind: ActivityKind.withdrawal)) i.kind],
      [ActivityKind.withdrawal],
    );
  });

  test('filterActivity keeps the rows of the date range and the search', () {
    final items = _activity();
    final day = DateTime(2026, 12, 3);
    expect(
      [for (final i in filterActivity(items, range: (start: day, end: day))) i.title],
      [
        'Deposit to ${BitNames().name}',
      ],
    );
    expect([for (final i in filterActivity(items, query: 'B17A')) i.title], ['Deposit to ${BitNames().name}']);
    expect(filterActivity(items, query: 'nothing like this'), isEmpty);
  });

  testWidgets('the search field filters the rows, and Export CSV says when nothing is left', (tester) async {
    await pumpTab(tester);
    await tester.enterText(find.byType(TextField).first, 'b17a');
    await tester.pumpAndSettle();

    expect(find.text('Deposit to ${BitNames().name}'), findsOneWidget);
    expect(find.text('Deposit to Thunder'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('No activity matches'), findsOneWidget);
    await tester.tap(find.text('Export CSV'));
    await tester.pump();
    expect(find.text('No activity to export'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('the chain filter names a slot that is no longer active', (tester) async {
    await pumpTab(tester);
    await pick(tester, const Key('activity_chain_filter'), 'BitNames');
    final sidechains = GetIt.I<SidechainProvider>() as _Sidechains;
    sidechains.sidechains = List.of(sidechains.sidechains)..[2] = null;
    sidechains.notifyListeners();
    await tester.pumpAndSettle();

    expect(find.text('Slot 2'), findsOneWidget);
    expect(find.text('Deposit to ${BitNames().name}'), findsOneWidget);
  });

  testWidgets('the tab lists only the deposits and withdrawals of the sidechains', (tester) async {
    await pumpTab(tester);

    expect(find.text('Deposit to Thunder'), findsOneWidget);
    expect(find.text('Deposit to ${BitNames().name}'), findsOneWidget);
    expect(find.text('Withdrawal to Bitcoin'), findsOneWidget);
    for (final gone in ['Received', 'Sent', 'Mining reward']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the chain filter keeps a deposit to a chain that does not run', (tester) async {
    await pumpTab(tester);
    await pick(tester, const Key('activity_chain_filter'), 'BitNames');

    expect(find.text('Deposit to ${BitNames().name}'), findsOneWidget);
    expect(find.text('Deposit to Thunder'), findsNothing);
    expect(find.text('Withdrawal to Bitcoin'), findsNothing);
  });

  testWidgets('the type filter keeps only the rows of that type', (tester) async {
    await pumpTab(tester);
    await pick(tester, const Key('activity_type_filter'), 'Withdrawals');

    expect(find.text('Withdrawal to Bitcoin'), findsOneWidget);
    expect(find.text('Deposit to Thunder'), findsNothing);
  });

  testWidgets('a row opens its receipt, and the TXID line copies the txid', (tester) async {
    await pumpTab(tester);
    await tester.tap(find.text('Withdrawal to Bitcoin'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.byType(ActivityReceiptPanel), findsOneWidget);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.text('1 506 / 6 048 votes'), findsWidgets);
    expect(
      find.text('You cannot cancel a withdrawal. A click on the bundle opens it in See Withdrawals.'),
      findsOneWidget,
    );

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.descendant(of: find.byType(ActivityReceiptPanel), matching: find.text('TXID')));
    await tester.pump();
    expect(copied, fixtureWithdrawalTxid);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('the Bundle line opens the bundle in See Withdrawals of its slot', (tester) async {
    await pumpTab(tester);
    await tester.tap(find.text('Withdrawal to Bitcoin'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(ActivityReceiptPanel), matching: find.text('Bundle')));
    await tester.pumpAndSettle();

    expect(selectedSidechainSlot.value, 9);
    expect(sidechainSubtabs[sidechainSubtab.value], 'See Withdrawals');
    expect(highlightedWithdrawal.value, fixtureLeadingBundle);
    expect(router.navigated, [SidechainsRoute.name]);
  });
}
