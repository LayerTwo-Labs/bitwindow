import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

class _Orchestrator implements OrchestratorRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
  });

  tearDown(() => GetIt.I.reset());

  final confirmed = RecentTransaction(
    txid: 'ab' * 32,
    feeSats: Int64(423),
    virtualSize: 141,
    time: Timestamp.fromDateTime(DateTime.utc(2026, 12, 16)),
    confirmedInBlock: 102,
    blockHash: 'cd' * 32,
  );
  final pending = RecentTransaction(
    txid: 'ef' * 32,
    feeSats: Int64(5055),
    virtualSize: 141,
    time: Timestamp.fromDateTime(DateTime.utc(2026, 12, 16, 1)),
  );

  Future<void> pumpTable(WidgetTester tester) async {
    await tester.pumpSailPage(
      SizedBox(width: 1200, height: 400, child: LatestTransactionTable(entries: [pending, confirmed])),
    );
    await tester.pumpAndSettle();
  }

  LoadTransactionDialog openDialog(WidgetTester tester) =>
      tester.widget<LoadTransactionDialog>(find.byType(LoadTransactionDialog));

  testWidgets('a double click on a confirmed row opens the transaction from its block', (tester) async {
    await pumpTable(tester);

    await tester.tap(find.text('423'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('423'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(openDialog(tester).txid, confirmed.txid);
    expect(openDialog(tester).blockHash, confirmed.blockHash);
  });

  testWidgets('Show Transaction on a mempool row opens it with no block', (tester) async {
    await pumpTable(tester);

    await tester.tap(find.text('5055'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Show Transaction'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(openDialog(tester).txid, pending.txid);
    expect(openDialog(tester).blockHash, isEmpty);
  });
}
