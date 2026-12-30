import 'dart:async';

import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/widgets/modern_bump_fee.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';
import 'modern_panel_host.dart';
import 'test_utils.dart';

final _txid = '77d0${'0' * 56}a9e4';
const _changeAddress = 'bc1q7v4k2hrtdrmsx54zqmkl4hs8mpc4lqyw7q9ttj';
const _paidAddress = 'bc1qmx0hrtdrmsx54zqmkl4hs8mpc4lqyw76vme2vd';

class _Wallet implements OrchestratorWalletRPC {
  final previews = <(int?, int?)>[];
  final bumps = <(String, int?, int?)>[];
  final cancels = <(String, int)>[];
  final children = <(String, int, int)>[];
  Completer<void>? gate;
  Object? previewError;
  Object? sendError;
  bool noEstimate = false;
  void Function(wmpb.PreviewBumpFeeResponse preview)? change;
  String cpfpReason = '';

  @override
  Future<double?> estimateFee(int confTarget, {String? walletId}) async =>
      noEstimate ? null : const {1: 11.2, 3: 8.0, 6: 4.0}[confTarget];

  @override
  Future<wmpb.PreviewBumpFeeResponse> previewBumpFee({
    required String walletId,
    required String txid,
    int? newFeeRate,
    int? feeFromVout,
  }) async {
    previews.add((newFeeRate, feeFromVout));
    await gate?.future;
    if (previewError case final error?) {
      throw error;
    }
    final rate = newFeeRate ?? 12;
    final preview = wmpb.PreviewBumpFeeResponse(
      canReplace: true,
      suggestedFeeRate: Int64(12),
      inputCount: 2,
      vsizeVbytes: Int64(140),
      oldFeeSats: Int64(420),
      oldFeeRateSatVb: 3,
      outputs: [
        wmpb.BumpFeeOutput(vout: 0, address: _paidAddress, amountSats: Int64(25000000)),
        wmpb.BumpFeeOutput(vout: 1, address: _changeAddress, amountSats: Int64(12000000), isMine: true, isChange: true),
      ],
      plan: wmpb.BumpFeePlan(
        newFeeSats: Int64(140 * rate),
        newFeeRateSatVb: rate.toDouble(),
        extraFeeSats: Int64(140 * rate - 420),
        feeFromVout: feeFromVout ?? 1,
        reducesPayment: feeFromVout == 0,
        amountBeforeSats: Int64(12000000),
        amountAfterSats: Int64(12000000 - 140 * rate + 420),
      ),
      cancel: wmpb.CancelPlan(recoveredSats: Int64(36998000), feeSats: Int64(2000)),
    );
    change?.call(preview);
    return preview;
  }

  @override
  Future<wmpb.BumpFeeResponse> bumpFee({
    required String walletId,
    required String txid,
    int? newFeeRate,
    int? feeFromVout,
  }) async {
    bumps.add((txid, newFeeRate, feeFromVout));
    await gate?.future;
    if (sendError case final error?) {
      throw error;
    }
    return wmpb.BumpFeeResponse(newTxid: 'bumped');
  }

  @override
  Future<wmpb.CancelTransactionResponse> cancelTransaction({
    required String walletId,
    required String txid,
    required int maxFeeSats,
  }) async {
    cancels.add((txid, maxFeeSats));
    if (sendError case final error?) {
      throw error;
    }
    return wmpb.CancelTransactionResponse(replacementTxid: 'cancelled');
  }

  @override
  Future<wmpb.PreviewCpfpResponse> previewCpfp({
    required String walletId,
    required String parentTxid,
    int? targetFeeRate,
  }) async {
    final rate = targetFeeRate ?? 11;
    return wmpb.PreviewCpfpResponse(
      parentVout: 1,
      childVsizeVbytes: Int64(110),
      childFeeSats: Int64(rate * 526 - 416),
      amountBackSats: Int64(20000000),
      paidForCount: 2,
      paidForFeeSats: Int64(416),
      paidForVsizeVbytes: Int64(416),
      packageFeeRateSatVb: rate.toDouble(),
      targetFeeRate: Int64(rate),
      suggestedFeeRate: Int64(11),
      reason: cpfpReason,
    );
  }

  @override
  Future<wmpb.CreateCpfpResponse> createCpfp({
    required String walletId,
    required String parentTxid,
    required int parentVout,
    required int targetFeeRate,
  }) async {
    children.add((parentTxid, parentVout, targetFeeRate));
    if (sendError case final error?) {
      throw error;
    }
    return wmpb.CreateCpfpResponse(childTxid: 'child');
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

class _Transactions extends FakeTransactions {
  final notes = <(String, String)>[];
  int fetches = 0;

  @override
  Future<void> fetch() async => fetches++;

  @override
  String noteOf(String txid) => 'rent';

  @override
  Future<void> saveNote(String txid, String note, {String? walletId}) async => notes.add((txid, note));
}

class _Consolidation extends ChangeNotifier implements ConsolidationProvider {
  final followed = <(String, String)>[];

  @override
  Future<void> followReplacement({
    required String walletId,
    required String oldTxid,
    required String newTxid,
  }) async => followed.add((oldTxid, newTxid));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Wallet wallet;
  late _Transactions transactions;
  late _Consolidation consolidation;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final orchestrator = _Orchestrator();
    wallet = orchestrator.wallet;
    transactions = _Transactions();
    consolidation = _Consolidation();
    GetIt.I
      ..unregister<TransactionProvider>()
      ..registerSingleton<TransactionProvider>(transactions)
      ..registerSingleton<ConsolidationProvider>(consolidation)
      ..registerSingleton<OrchestratorRPC>(orchestrator);
  });

  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> bump(WidgetTester tester, {String at = ''}) =>
      pumpModernPanel(tester, (context) => showBumpFee(context, _txid), at: at);
  Future<void> cpfp(WidgetTester tester, {String at = ''}) =>
      pumpModernPanel(tester, (context) => showCpfp(context, _txid), at: at);
  String rate(WidgetTester tester) => tester.widget<ModernField>(key('fee_rate')).controller.text;
  bool selected(WidgetTester tester, int target) => tester.widget<ModernChoiceRow>(key('fee_target_$target')).selected;

  for (final at in panelSizes.keys) {
    testWidgets('Replace sends the rate that the panel shows$at', (tester) async {
      await bump(tester, at: at);
      expect(rate(tester), '12');
      expect(selected(tester, 1), isTrue);
      expect(tester.takeException(), isNull);
      await modernShot('bump$at');

      await tapModern(tester, key('fee_target_3'));
      expect(rate(tester), '8');
      expect(selected(tester, 3), isTrue);
      await tapModern(tester, modernButton('Replace Transaction'));

      expect(wallet.bumps, [(_txid, 8, null)]);
      expect(consolidation.followed, [(_txid, 'bumped')]);
      expect(transactions.notes, [('bumped', 'rent')]);
      expect(transactions.fetches, 1);
      expect(find.text('Replaced. New txid: bumped'), findsOneWidget);
      expect(key('bump_fee_panel'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('CPFP sends the target rate$at', (tester) async {
      await cpfp(tester, at: at);
      expect(tester.takeException(), isNull);
      await modernShot('cpfp$at');
      await typeModern(tester, 'fee_rate', '20');
      await tapModern(tester, modernButton('Accelerate'));

      expect(wallet.children, [(_txid, 1, 20)]);
      expect(find.text('Accelerated! Child txid: child'), findsOneWidget);
      expect(key('cpfp_panel'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('an open panel follows the unit setting', (tester) async {
    final settings = GetIt.I.get<SettingsProvider>();
    await settings.updateBitcoinUnit(BitcoinUnit.sats);
    await bump(tester);
    String fee() => tester.widget<ModernValueRow>(find.widgetWithText(ModernValueRow, 'Fee Now')).value;
    expect(fee(), contains(BitcoinUnit.sats.symbol));
    await settings.updateBitcoinUnit(BitcoinUnit.btc);
    await settleModern(tester);
    expect(fee(), contains(BitcoinUnit.btc.symbol));
  });

  testWidgets('the panel waits for its preview, and holds while it sends', (tester) async {
    wallet.gate = Completer();
    await bump(tester);
    expect(find.byType(ModernSkeletonRows), findsOneWidget);
    expect(modernButtonOn(tester, 'Replace Transaction'), isFalse);
    await modernShot('bump_loading');
    wallet.gate!.complete();
    await settleModern(tester);

    wallet.gate = Completer();
    await tapModern(tester, modernButton('Replace Transaction'));
    expect(tester.widget<ModernPanel>(key('bump_fee_panel')).busy, isTrue);
    await tester.tap(key('modern_panel_close'));
    await settleModern(tester);
    expect(key('bump_fee_panel'), findsOneWidget);

    wallet.gate!.complete();
    await settleModern(tester);
    expect(key('bump_fee_panel'), findsNothing);
    expect(wallet.bumps, hasLength(1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a wrong rate and a failed preview block Replace', (tester) async {
    await bump(tester);
    await typeModern(tester, 'fee_rate', '0');
    expect(tester.widget<ModernField>(key('fee_rate')).error, isNotNull);
    expect(modernButtonOn(tester, 'Replace Transaction'), isFalse);

    wallet.previewError = Exception('mempool is gone');
    await typeModern(tester, 'fee_rate', '9');
    expect(find.textContaining('Mempool is gone'), findsOneWidget);
    expect(find.text('New Fee'), findsNothing);
    expect(find.text('You Pay More'), findsNothing);
    expect(modernButtonOn(tester, 'Replace Transaction'), isFalse);
    expect(modernButtonOn(tester, 'Cancel the Transaction'), isFalse);
    await modernShot('bump_error');
  });

  testWidgets('a failed first preview shows its error', (tester) async {
    wallet.previewError = Exception('mempool is gone');
    await bump(tester);
    expect(find.textContaining('Mempool is gone'), findsOneWidget);
    expect(modernButtonOn(tester, 'Replace Transaction'), isFalse);
  });

  testWidgets('no estimate shows the error and keeps the typed rate', (tester) async {
    wallet.noEstimate = true;
    await bump(tester);
    await tapModern(tester, key('fee_target_1'));
    expect(find.text('No fee estimate for 1 blocks. Type a rate instead.'), findsOneWidget);
    expect(rate(tester), '12');
    expect(modernButtonOn(tester, 'Replace Transaction'), isFalse);
  });

  testWidgets('a failed replacement keeps the panel with the error', (tester) async {
    wallet.sendError = Exception('fee is too low');
    await bump(tester);
    await tapModern(tester, modernButton('Replace Transaction'));
    expect(find.textContaining('Fee is too low'), findsOneWidget);
    expect(modernButtonOn(tester, 'Replace Transaction'), isTrue);
    expect(transactions.fetches, 0);
  });

  testWidgets('no change output lets the user select the payment that pays', (tester) async {
    wallet.change = (preview) {
      preview.outputs[1].isChange = false;
      preview.outputs[1].isMine = false;
    };
    await bump(tester);
    await tapModern(tester, key('modern_panel_menu'));
    await tapModern(tester, find.text('I Want to RBF It'));
    await tapModern(tester, key('bump_output_0'));
    expect(wallet.previews.last, (12, 0));
    expect(find.textContaining('The recipient of output 0 gets'), findsOneWidget);
    await modernShot('bump_outputs');

    await tapModern(tester, modernButton('Replace Transaction'));
    expect(wallet.bumps, [(_txid, 12, 0)]);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Cancel shows what comes back and what it also cancels', (tester) async {
    wallet.change = (preview) => preview.cancel.alsoCancels.add(
      wmpb.CancelledTransaction(txid: 'cc' * 32, inWallet: true, netSats: Int64(5000)),
    );
    await bump(tester);
    await tapModern(tester, modernButton('Cancel the Transaction'));
    expect(find.text('Returns to this wallet'), findsOneWidget);
    expect(find.textContaining('This also cancels 1 later transaction'), findsOneWidget);
    await modernShot('bump_cancel');

    await tapModern(tester, modernButton('Cancel Transaction'));
    expect(wallet.cancels, [(_txid, 2000)]);
    expect(consolidation.followed, [(_txid, 'cancelled')]);
    expect(transactions.notes, [('cancelled', 'rent')]);
    expect(find.text('Cancelled. New txid: cancelled'), findsOneWidget);
    expect(key('bump_cancel_panel'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a wallet that cannot cancel says why', (tester) async {
    wallet.change = (preview) => preview
      ..clearCancel()
      ..cancelReason = 'a later transaction is final';
    await bump(tester);
    await tapModern(tester, modernButton('Cancel the Transaction'));
    expect(find.text('A later transaction is final.'), findsOneWidget);
    expect(modernButtonOn(tester, 'Cancel Transaction'), isFalse);
  });

  testWidgets('a transaction that cannot be replaced offers CPFP in the same panel', (tester) async {
    wallet.change = (preview) => preview
      ..canReplace = false
      ..reason = 'the transaction is final'
      ..clearCancel()
      ..clearPlan();
    await bump(tester);
    expect(find.text('The transaction is final. We suggest CPFP instead.'), findsOneWidget);
    expect(modernButton('Replace Transaction'), findsNothing);
    await modernShot('bump_accelerate');
    await tapModern(tester, modernButton('Accelerate (CPFP)'));
    await tapModern(tester, modernButton('Accelerate'));
    expect(wallet.children, [(_txid, 1, 11)]);
    expect(key('bump_fee_panel'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('CPFP shows why it cannot, and a failure', (tester) async {
    wallet.cpfpReason = 'the output is too small';
    await cpfp(tester);
    expect(find.text('The output is too small.'), findsOneWidget);
    expect(modernButtonOn(tester, 'Accelerate'), isFalse);

    wallet
      ..cpfpReason = ''
      ..sendError = Exception('no peers');
    await typeModern(tester, 'fee_rate', '20');
    await tapModern(tester, modernButton('Accelerate'));
    expect(find.textContaining('No peers'), findsOneWidget);
    expect(key('cpfp_panel'), findsOneWidget);
  });
}
