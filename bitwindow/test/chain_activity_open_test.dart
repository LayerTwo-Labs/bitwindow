import 'dart:io';

import 'package:bitwindow/main.dart' show SubWindowTypes;
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/widgets/chain_activity.dart';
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
  late List<(String, Map<String, dynamic>)> opened;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
    opened = [];
    final windows = await WindowProvider.newInstance(File('/data/bitwindow.log'), Directory('/data'))
      ..desktopWindows = false
      ..openInApp = (window, arguments) async => opened.add((window.identifier, arguments));
    GetIt.I.registerSingleton<WindowProvider>(windows);
  });

  tearDown(() => GetIt.I.reset());

  final blockHash = '00' * 4 + '1c' * 28;
  final block = Block(
    height: 102,
    hash: blockHash,
    txCount: 2,
    blockTime: Timestamp.fromDateTime(DateTime.utc(2026, 12, 16)),
  );
  final confirmed = RecentTransaction(
    txid: 'ab' * 32,
    feeSats: Int64(423),
    virtualSize: 141,
    time: Timestamp.fromDateTime(DateTime.utc(2026, 12, 16)),
    confirmedInBlock: 102,
    blockHash: blockHash,
  );
  final pending = RecentTransaction(
    txid: 'ef' * 32,
    feeSats: Int64(5055),
    virtualSize: 141,
    time: Timestamp.fromDateTime(DateTime.utc(2026, 12, 16, 1)),
  );

  Future<void> pumpTable(WidgetTester tester) async {
    SailStyleValues.phoneLayoutOverride = false;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await tester.pumpSailPage(
      SizedBox(
        width: 700,
        height: 400,
        child: ChainActivityTable(entries: chainActivity([block], [pending, confirmed])),
      ),
    );
    await tester.pumpAndSettle();
  }

  LoadTransactionDialog openDialog(WidgetTester tester) =>
      tester.widget<LoadTransactionDialog>(find.byType(LoadTransactionDialog));

  Future<void> doubleTap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pump(kDoubleTapMinTime);
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a double click on a confirmed transaction opens it from its block', (tester) async {
    await pumpTable(tester);

    await doubleTap(tester, find.text('Transaction'));

    expect(openDialog(tester).txid, confirmed.txid);
    expect(openDialog(tester).blockHash, blockHash);
  });

  testWidgets('Show Transaction on a mempool transaction opens it with no block', (tester) async {
    await pumpTable(tester);

    await tester.tap(find.text('Mempool tx'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('View on Block Explorer'), findsNothing);
    await tester.tap(find.text('Show Transaction'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(openDialog(tester).txid, pending.txid);
    expect(openDialog(tester).blockHash, isEmpty);
  });

  testWidgets('a block row opens the block explorer from its menu', (tester) async {
    await pumpTable(tester);

    await tester.tap(find.text('Block 102'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Show Transaction'), findsNothing);
    await tester.tap(find.text('View on Block Explorer'));
    await tester.pumpAndSettle();

    expect(opened.single.$1, SubWindowTypes.blockExplorerId);
    expect(opened.single.$2, {'block_hash': blockHash});
    expect(find.byType(LoadTransactionDialog), findsNothing);
  });
}
