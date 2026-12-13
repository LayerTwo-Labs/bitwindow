import 'dart:async';
import 'dart:io';

import 'package:bitwindow/pages/wallet/cpfp_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as walletpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

const _parent = 'aa';

wmpb.PreviewCpfpResponse _plan(int rate) => wmpb.PreviewCpfpResponse(
  parentVout: 1,
  parentValueSats: Int64(20000000),
  childVsizeVbytes: Int64(110),
  childFeeSats: Int64(rate * 526 - 416),
  amountBackSats: Int64(20000000 - (rate * 526 - 416)),
  paidForCount: 2,
  paidForFeeSats: Int64(416),
  paidForVsizeVbytes: Int64(416),
  packageFeeRateSatVb: rate.toDouble(),
  targetFeeRate: Int64(rate),
  suggestedFeeRate: Int64(2),
);

class _Wallet implements OrchestratorWalletRPC {
  final previewRates = <int?>[];
  final created = <(String, int, int)>[];
  Object? previewError;
  String reason = '';
  Completer<double?>? estimate;
  final estimateWallets = <String?>[];

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) {
    estimateWallets.add(walletId);
    return (estimate = Completer<double?>()).future;
  }

  @override
  Future<wmpb.PreviewCpfpResponse> previewCpfp({
    required String walletId,
    required String parentTxid,
    int? targetFeeRate,
  }) async {
    previewRates.add(targetFeeRate);
    if (previewError case final error?) {
      throw error;
    }
    return _plan(targetFeeRate ?? 2)..reason = reason;
  }

  @override
  Future<wmpb.CreateCpfpResponse> createCpfp({
    required String walletId,
    required String parentTxid,
    required int parentVout,
    required int targetFeeRate,
  }) async {
    created.add((parentTxid, parentVout, targetFeeRate));
    return wmpb.CreateCpfpResponse(childTxid: 'bb');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm implements OrchestratorBmmRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Wallet wallet = _Wallet();

  @override
  final OrchestratorBmmRPC bmm = _Bmm();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  int fetches = 0;

  @override
  Future<void> fetch() async => fetches++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _button(String label) => find.byWidgetPredicate((w) => w is SailButton && w.label == label);

void main() {
  late _Orchestrator orchestrator;
  late _Transactions transactions;
  late OverviewViewModel model;

  setUp(() async {
    await GetIt.I.reset();
    orchestrator = _Orchestrator();
    transactions = _Transactions();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    GetIt.I.registerSingleton<TransactionProvider>(transactions);
    await registerTestDependencies();
    final walletReader = WalletReaderProvider(Directory.systemTemp)..activeWalletId = 'wallet-1';
    GetIt.I.registerSingleton<WalletReaderProvider>(walletReader);
    GetIt.I.registerSingleton<AddressBookProvider>(AddressBookProvider());
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  Future<void> open(WidgetTester tester) async {
    model = OverviewViewModel();
    final tx = walletpb.WalletTransaction(txid: _parent);
    await tester.pumpSailPage(
      Builder(
        builder: (context) => SailButton(label: 'Open', onPressed: () => model.accelerateCpfp(context, tx)),
      ),
    );
    await tester.tap(_button('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> close(WidgetTester tester) async {
    model.dispose();
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('shows the child fee, what comes back and the chain it pays for before the broadcast', (tester) async {
    await open(tester);

    expect(find.byType(CpfpDialog), findsOneWidget);
    expect(orchestrator.wallet.previewRates, [null]);
    final formatter = GetIt.I<FormatterProvider>();
    expect(find.text('2 unconfirmed transactions · 416 vB'), findsOneWidget);
    expect(find.text('${formatter.formatSats(2 * 526 - 416)} · 110 vB'), findsOneWidget);
    expect(find.text(formatter.formatSats(20000000 - (2 * 526 - 416))), findsOneWidget);
    expect(find.text('2.0 ${activeTicker.feeRate}'), findsOneWidget);
    expect(tester.widget<SailTextField>(find.byType(SailTextField)).controller.text, '2');
    expect(orchestrator.wallet.created, isEmpty);
    await close(tester);
  });

  testWidgets('a typed rate prices the child again, and Accelerate sends the output and rate on screen', (
    tester,
  ) async {
    await open(tester);

    await tester.enterText(find.byType(EditableText), '20');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(orchestrator.wallet.previewRates, [null, 20]);
    expect(find.text('${GetIt.I<FormatterProvider>().formatSats(20 * 526 - 416)} · 110 vB'), findsOneWidget);

    await tester.tap(_button('Accelerate'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(orchestrator.wallet.created, [(_parent, 1, 20)]);
    expect(find.byType(CpfpDialog), findsNothing);
    expect(transactions.fetches, 1);
    await close(tester);
  });

  testWidgets('a rate typed while an estimate runs stays when the estimate answers', (tester) async {
    await open(tester);

    final dropdown = tester.widget<SailDropdownButton<int>>(find.byType(SailDropdownButton<int>));
    dropdown.onChanged(3);
    await tester.pump();
    await tester.enterText(find.byType(EditableText), '20');
    await tester.pump(const Duration(seconds: 1));
    orchestrator.wallet.estimate!.complete(5);
    await tester.pump(const Duration(seconds: 1));

    expect(tester.widget<SailTextField>(find.byType(SailTextField)).controller.text, '20');
    expect(orchestrator.wallet.previewRates, [null, 20]);
    expect(tester.widget<SailButton>(_button('Accelerate')).disabled, isFalse);
    await close(tester);
  });

  testWidgets('a failed estimate of the wallet backend shows the failure', (tester) async {
    await open(tester);

    final dropdown = tester.widget<SailDropdownButton<int>>(find.byType(SailDropdownButton<int>));
    dropdown.onChanged(3);
    await tester.pump();
    orchestrator.wallet.estimate!.completeError(Exception('chain source down'));
    await tester.pump(const Duration(seconds: 1));

    expect(orchestrator.wallet.estimateWallets, ['wallet-1']);
    expect(
      find.textContaining('Could not estimate the fee for 3 blocks: Exception: chain source down'),
      findsOneWidget,
    );
    expect(find.textContaining('No fee estimate'), findsNothing);
    await close(tester);
  });

  testWidgets('a rate the chain pays already shows the reason and broadcasts nothing', (tester) async {
    orchestrator.wallet.reason = 'with its unconfirmed parents, it pays 25.0 sat/vB already';
    await open(tester);

    expect(find.text('With its unconfirmed parents, it pays 25.0 sat/vB already.'), findsOneWidget);
    expect(find.text('Child fee'), findsNothing);
    expect(tester.widget<SailButton>(_button('Accelerate')).disabled, isTrue);
    await tester.tap(_button('Accelerate'));
    await tester.pump();
    expect(orchestrator.wallet.created, isEmpty);
    await close(tester);
  });

  testWidgets('points to Daemon Status when Core stops', (tester) async {
    orchestrator.wallet.previewError = ConnectException(Code.internal, 'getmempoolentry call: connection refused');
    await open(tester);

    expect(find.text('Could not accelerate the transaction. Check Daemon Status, then try again.'), findsOneWidget);
    expect(tester.widget<SailButton>(_button('Accelerate')).disabled, isTrue);
    expect(orchestrator.wallet.created, isEmpty);
    await close(tester);
  });

  testWidgets('a rate of 0 shows a field error, and an empty field accelerates at the suggested rate', (tester) async {
    await open(tester);

    await tester.enterText(find.byType(EditableText), '0');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(orchestrator.wallet.previewRates, [null]);
    expect(find.text('Type a fee rate of 1 ${activeTicker.feeRate} or more.'), findsOneWidget);
    expect(find.text('Child fee'), findsNothing);
    expect(tester.widget<SailButton>(_button('Accelerate')).disabled, isTrue);

    await tester.enterText(find.byType(EditableText), '');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(orchestrator.wallet.previewRates, [null, null]);
    expect(find.textContaining('Type a fee rate'), findsNothing);
    expect(tester.widget<SailButton>(_button('Accelerate')).disabled, isFalse);

    await tester.tap(_button('Accelerate'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(orchestrator.wallet.created, [(_parent, 1, 2)]);
    await close(tester);
  });
}
