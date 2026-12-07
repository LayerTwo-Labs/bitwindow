import 'package:bitwindow/pages/wallet/bump_fee_dialog.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

class _Wallet implements OrchestratorWalletRPC {
  void Function()? onBump;

  @override
  Future<wmpb.PreviewBumpFeeResponse> previewBumpFee({
    required String walletId,
    required String txid,
    int? newFeeRate,
    int? feeFromVout,
  }) async => wmpb.PreviewBumpFeeResponse(
    canReplace: true,
    suggestedFeeRate: Int64(5),
    plan: wmpb.BumpFeePlan(newFeeSats: Int64(700)),
    cancel: wmpb.CancelPlan(recoveredSats: Int64(99000), feeSats: Int64(1000)),
  );

  @override
  Future<wmpb.CancelTransactionResponse> cancelTransaction({
    required String walletId,
    required String txid,
    required int maxFeeSats,
  }) async {
    onBump?.call();
    return wmpb.CancelTransactionResponse(replacementTxid: 'cancel');
  }

  @override
  Future<wmpb.BumpFeeResponse> bumpFee({
    required String walletId,
    required String txid,
    int? newFeeRate,
    int? feeFromVout,
  }) async {
    onBump?.call();
    return wmpb.BumpFeeResponse(newTxid: 'new');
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

class _Transactions extends ChangeNotifier implements TransactionProvider {
  final notes = {'old': 'Rent'};
  final saved = <(String?, String, String)>[];
  Object? saveError;

  @override
  String noteOf(String txid) => notes[txid] ?? '';

  @override
  Future<void> saveNote(String txid, String note, {String? walletId}) async {
    if (saveError case final error?) {
      throw error;
    }
    saved.add((walletId, txid, note));
  }

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Consolidation extends ChangeNotifier implements ConsolidationProvider {
  @override
  Future<void> followReplacement({
    required String walletId,
    required String oldTxid,
    required String newTxid,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Orchestrator orchestrator;
  late _Transactions transactions;

  setUp(() async {
    await GetIt.I.reset();
    orchestrator = _Orchestrator();
    transactions = _Transactions();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(transactions);
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    GetIt.I.registerSingleton<ConsolidationProvider>(_Consolidation());
    await registerTestDependencies();
  });

  tearDown(() => GetIt.I.reset());

  Future<void> replace(WidgetTester tester, {String txid = 'old'}) async {
    await tester.pumpSailPage(
      Builder(
        builder: (context) => SailButton(
          label: 'Open',
          onPressed: () async => showThemedDialog<void>(
            context: context,
            builder: (context) => BumpFeeDialog(txid: txid),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Replace transaction'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the replacement keeps the note', (tester) async {
    // The history drops the replaced row while the bump runs.
    orchestrator.wallet.onBump = transactions.notes.clear;
    await replace(tester);

    expect(transactions.saved, [('wallet-1', 'new', 'Rent')]);
    expect(find.text('Replaced. New txid: new'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a transaction with no note saves none', (tester) async {
    await replace(tester, txid: 'plain');

    expect(transactions.saved, isEmpty);
    expect(find.text('Replaced. New txid: new'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a note that did not save shows, and the bump is still done', (tester) async {
    transactions.saveError = Exception('bitwindowd is down');
    await replace(tester);

    expect(find.text('Replaced, but the note did not save. New txid: new'), findsOneWidget);
    expect(find.byType(BumpFeeDialog), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  Future<void> cancel(WidgetTester tester) async {
    await tester.pumpSailPage(
      Builder(
        builder: (context) => SailButton(
          label: 'Open',
          onPressed: () async => showThemedDialog<void>(
            context: context,
            builder: (context) => const BumpFeeDialog(txid: 'old'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(SailRowMenuButton));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Cancel transaction').last);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.widgetWithText(SailButton, 'Cancel transaction'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the cancel keeps the note', (tester) async {
    orchestrator.wallet.onBump = transactions.notes.clear;
    await cancel(tester);

    expect(transactions.saved, [('wallet-1', 'cancel', 'Rent')]);
    expect(find.text('Cancelled. New txid: cancel'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a note that did not save on a cancel shows, and the cancel is still done', (tester) async {
    transactions.saveError = Exception('bitwindowd is down');
    await cancel(tester);

    expect(find.text('Cancelled, but the note did not save. New txid: cancel'), findsOneWidget);
    expect(find.byType(BumpFeeDialog), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
