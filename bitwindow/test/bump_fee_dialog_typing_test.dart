import 'dart:async';

import 'package:bitwindow/pages/wallet/bump_fee_dialog.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

class _FakeWallet implements OrchestratorWalletRPC {
  final rates = <int?>[];
  final replies = <Completer<wmpb.PreviewBumpFeeResponse>>[];
  Completer<double?>? estimate;

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) => (estimate = Completer<double?>()).future;

  @override
  Future<wmpb.PreviewBumpFeeResponse> previewBumpFee({
    required String walletId,
    required String txid,
    int? newFeeRate,
    int? feeFromVout,
  }) {
    rates.add(newFeeRate);
    final reply = Completer<wmpb.PreviewBumpFeeResponse>();
    replies.add(reply);
    return reply.future;
  }

  @override
  Future<wmpb.BumpFeeResponse> bumpFee({
    required String walletId,
    required String txid,
    int? newFeeRate,
    int? feeFromVout,
  }) async => wmpb.BumpFeeResponse(newTxid: 'bumped');

  @override
  Future<wmpb.CancelTransactionResponse> cancelTransaction({
    required String walletId,
    required String txid,
    required int maxFeeSats,
  }) async => wmpb.CancelTransactionResponse(replacementTxid: 'cancelled');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConsolidation extends ChangeNotifier implements ConsolidationProvider {
  final followed = <(String, String, String)>[];

  @override
  Future<void> followReplacement({
    required String walletId,
    required String oldTxid,
    required String newTxid,
  }) async => followed.add((walletId, oldTxid, newTxid));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet = _FakeWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  Future<void> fetch() async {}

  @override
  String noteOf(String txid) => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

wmpb.PreviewBumpFeeResponse _preview() => wmpb.PreviewBumpFeeResponse(suggestedFeeRate: Int64(5), canReplace: true);

void main() {
  setUp(() async {
    await GetIt.I.reset();
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  testWidgets('the fee preview points to Daemon Status when Core stops', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.completeError(
      ConnectException(Code.failedPrecondition, 'Transaction waits in no mempool: connection refused'),
    );
    await tester.pump();

    expect(find.text('Could not read the mempool. Check Daemon Status, then try again.'), findsOneWidget);
    expect(find.byType(LoadingIndicator), findsNothing);
    final replace = tester.widget<SailButton>(
      find.byWidgetPredicate((w) => w is SailButton && w.label == 'Replace transaction'),
    );
    expect(replace.disabled, isTrue);
  });

  testWidgets('a typed rate asks for its preview at once', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(_preview());
    await tester.pump();

    await tester.enterText(find.byType(TextField), '9');
    await tester.pump();

    expect(wallet.rates, [null, 9]);
  });

  testWidgets('each typed rate asks for its own preview', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(_preview());
    await tester.pump();

    final field = find.byType(TextField);
    await tester.enterText(field, '9');
    await tester.enterText(field, '8');
    await tester.enterText(field, '9');
    await tester.pump();

    expect(wallet.rates, [null, 9, 8, 9]);
  });

  testWidgets('a rate typed while an estimate runs stays when the estimate answers', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(_preview());
    await tester.pump();

    tester.widget<SailDropdownButton<int>>(find.byType(SailDropdownButton<int>)).onChanged(3);
    await tester.pump();
    await tester.enterText(find.byType(TextField), '9');
    await tester.pump();
    wallet.estimate!.complete(2);
    await tester.pump();

    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '9');
    expect(wallet.rates, [null, 9]);
  });

  testWidgets('a typed rate shows a spinner under the plan while its preview loads', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(_preview());
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsNothing);

    await tester.enterText(find.byType(TextField), '9');
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    wallet.replies.last.complete(_preview());
    await tester.pump();
    expect(find.byType(LoadingIndicator), findsNothing);
  });

  testWidgets('the reason no replacement works reads as an inline error', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(
      wmpb.PreviewBumpFeeResponse(
        suggestedFeeRate: Int64(5),
        reason: 'this transaction does not signal replacement, so no replacement can follow it',
      ),
    );
    await tester.pump();

    expect(
      find.descendant(
        of: find.byType(SailInlineError),
        matching: find.textContaining('This transaction does not signal replacement'),
      ),
      findsOneWidget,
    );
  });

  group('a consolidation run follows', () {
    Future<_FakeConsolidation> open(WidgetTester tester) async {
      final orchestrator = _FakeOrchestrator();
      final consolidation = _FakeConsolidation();
      GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
      GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
      GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());
      GetIt.I.registerSingleton<ConsolidationProvider>(consolidation);

      await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
      (orchestrator.wallet as _FakeWallet).replies.single.complete(
        _preview()
          ..addsInputs = true
          ..cancel = wmpb.CancelPlan(recoveredSats: Int64(900), feeSats: Int64(100)),
      );
      await tester.pump();
      return consolidation;
    }

    Finder button(String label) => find.byWidgetPredicate((w) => w is SailButton && w.label == label);

    testWidgets('the replacement', (tester) async {
      final consolidation = await open(tester);
      await tester.tap(button('Replace transaction'));
      await tester.pump();

      expect(consolidation.followed, [('wallet-1', 'aa', 'bumped')]);
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });
  });

  testWidgets('a cancel the wallet cannot build shows the reason and starts nothing', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(
      wmpb.PreviewBumpFeeResponse(
        suggestedFeeRate: Int64(3),
        canReplace: true,
        reason: 'transaction has no change output, so the higher fee has no output to come from',
        cancelReason: 'the inputs of this wallet hold 700 sats, under the 252 sat cancel fee plus dust',
        outputs: [wmpb.BumpFeeOutput(vout: 0, address: 'bcrt1qpayee', amountSats: Int64(590))],
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(SailRowMenuButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel transaction').last);
    await tester.pumpAndSettle();

    expect(find.text('Cancel the transaction'), findsOneWidget);
    expect(
      find.text('The inputs of this wallet hold 700 sats, under the 252 sat cancel fee plus dust.'),
      findsOneWidget,
    );
    expect(find.text('Returns to this wallet'), findsNothing);
    final button = tester.widget<SailButton>(
      find.byWidgetPredicate((w) => w is SailButton && w.label == 'Cancel transaction'),
    );
    expect(button.disabled, isTrue);
  });

  testWidgets('a payment the recipient spends offers CPFP from the change', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(
      wmpb.PreviewBumpFeeResponse(
        suggestedFeeRate: Int64(3),
        hasChild: true,
        reason: 'the recipient already spends this payment, so it has no replacement',
        cancel: wmpb.CancelPlan(recoveredSats: Int64(4479998295), feeSats: Int64(1000)),
        outputs: [
          wmpb.BumpFeeOutput(
            vout: 0,
            address: 'bcrt1qchange',
            amountSats: Int64(4439999154),
            isMine: true,
            isChange: true,
          ),
          wmpb.BumpFeeOutput(vout: 1, address: 'bcrt1qpayee', amountSats: Int64(40000000)),
        ],
      ),
    );
    await tester.pump();

    expect(
      find.text('The recipient already spends this payment, so it has no replacement. We suggest CPFP instead.'),
      findsOneWidget,
    );
    final accelerate = tester.widget<SailButton>(
      find.byWidgetPredicate((w) => w is SailButton && w.label == 'Accelerate (CPFP)'),
    );
    expect(accelerate.disabled, isFalse);
  });

  testWidgets('a rate of 0 shows a field error, asks for no preview and broadcasts nothing', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(_preview()..plan = wmpb.BumpFeePlan(feeFromVout: 0, newFeeRateSatVb: 5));
    await tester.pump();
    Finder replace() => find.byWidgetPredicate((w) => w is SailButton && w.label == 'Replace transaction');
    expect(tester.widget<SailButton>(replace()).disabled, isFalse);

    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();

    expect(wallet.rates, [null]);
    expect(find.text('Type a fee rate of 1 ${activeTicker.feeRate} or more.'), findsOneWidget);
    expect(find.text('You pay more'), findsNothing);
    expect(tester.widget<SailButton>(replace()).disabled, isTrue);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    expect(wallet.rates, [null, null]);
    expect(find.textContaining('Type a fee rate'), findsNothing);
  });

  testWidgets('a backend with no estimate leaves the field empty and shows its reason', (tester) async {
    final orchestrator = _FakeOrchestrator();
    final wallet = orchestrator.wallet as _FakeWallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(_FakeTransactions());
    GetIt.I.registerSingleton<WalletReaderProvider>(_FakeWalletReader());

    await tester.pumpSailPage(const BumpFeeDialog(txid: 'aa'));
    wallet.replies.single.complete(
      wmpb.PreviewBumpFeeResponse(canReplace: true, reason: 'no fee estimate for 6 blocks: no data'),
    );
    await tester.pump();

    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.text('No fee estimate for 6 blocks: no data.'), findsOneWidget);
    expect(find.textContaining('Type a fee rate'), findsNothing);
  });
}
