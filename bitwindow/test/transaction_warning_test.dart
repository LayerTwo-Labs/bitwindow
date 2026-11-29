import 'dart:async';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart' hide DetailRow;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as walletpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

const _warning = 'This transaction burns Betanet coins for a claim of real ECX.';
final _messages = {'backend text': _warning, 'no warning': '', 'long warning': List.filled(4, _warning).join(' ')};

class _WalletRPC implements OrchestratorWalletRPC {
  String warningMessage = '';
  List<wmpb.TransactionEntry> transactions = [];
  final decodedBlockHashes = <String>[];
  Exception? decodeError;

  walletpb.GetTransactionDetailsResponse get details => walletpb.GetTransactionDetailsResponse(
    txid: 'ab' * 32,
    warningMessage: warningMessage,
  );

  @override
  Future<DecodedTransaction> getTransactionDetails({
    required String walletId,
    required String txid,
  }) async => DecodedTransaction(
    form: wmpb.DecodedForm.DECODED_FORM_TXID,
    isPsbt: false,
    signedInputs: 0,
    hasFee: true,
    hasTotalInput: true,
    details: details,
  );

  @override
  Future<DecodedTransaction> decodeTransaction({
    required String input,
    String walletId = '',
    String blockHash = '',
    bool checkOwnership = false,
  }) async {
    decodedBlockHashes.add(blockHash);
    final error = decodeError;
    if (error != null) {
      throw error;
    }
    return DecodedTransaction(
      form: wmpb.DecodedForm.DECODED_FORM_PSBT,
      isPsbt: true,
      signedInputs: 0,
      hasFee: false,
      hasTotalInput: false,
      changeOutputIndexes: {},
      details: details,
    );
  }

  @override
  Future<wmpb.ListTransactionsResponse> listTransactions({required String walletId, int count = 100}) async =>
      wmpb.ListTransactionsResponse(transactions: transactions);

  @override
  Future<wmpb.ListUnspentResponse> listUnspent(String walletId) async => wmpb.ListUnspentResponse();

  @override
  Future<wmpb.ListReceiveAddressesResponse> listReceiveAddresses(String walletId) async =>
      wmpb.ListReceiveAddressesResponse();

  @override
  Future<wmpb.GetBalanceResponse> getBalance(String walletId) async => wmpb.GetBalanceResponse();

  @override
  Future<wmpb.GetNewAddressResponse> getNewAddress(String walletId, {wmpb.AddressType? addressType}) async =>
      wmpb.GetNewAddressResponse(address: 'wallet-address');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _WalletRPC wallet = _WalletRPC();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  @override
  WalletData? get activeWallet => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements BalanceProvider {
  @override
  final newestTransactions = ValueNotifier<List<wmpb.TransactionEntry>?>(null);

  @override
  void setBalance(RPCConnection rpc, double confirmed, double pending) {}

  @override
  bool streams(RPCConnection rpc) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Blockchain extends ChangeNotifier implements BlockchainProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  bool get historyRead => true;

  @override
  List<walletpb.WalletTransaction> walletTransactions = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Overview extends ChangeNotifier implements OverviewViewModel {
  @override
  final List<walletpb.WalletTransaction> entries;

  _Overview(this.entries);

  @override
  bool get loading => false;

  @override
  String? get historyError => null;

  @override
  bool get historyRead => true;

  @override
  bool get historyLoading => loading;

  @override
  ({DateTime start, DateTime end})? get dateRange => null;

  @override
  bool get filtered => false;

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
    GetIt.I.registerSingleton<BalanceProvider>(_Balance());
    GetIt.I.registerSingleton<BlockchainProvider>(_Blockchain());
    await registerTestDependencies();
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  void checkAlert(WidgetTester tester, String message) {
    final alerts = tester.widgetList<SailAlert>(find.byType(SailAlert));
    if (message.trim().isEmpty) {
      expect(alerts.where((alert) => alert.variant == SailAlertVariant.warning), isEmpty);
    } else {
      final alert = alerts.singleWhere((alert) => alert.variant == SailAlertVariant.warning);
      expect(alert.description, message);
      expect(find.text(message), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  }

  for (final message in {..._messages, 'blank warning': ' \n '}.entries) {
    testWidgets('the decoded transaction shows the RPC warning: ${message.key}', (tester) async {
      orchestrator.wallet.warningMessage = message.value;
      await tester.pumpSailPage(
        const Center(child: SizedBox(width: 900, height: 650, child: LoadTransactionDialog())),
      );
      await tester.enterText(find.byType(EditableText), 'psbt');
      await tester.tap(find.byWidgetPredicate((widget) => widget is SailButton && widget.label == 'Decode'));
      await tester.pumpAndSettle();

      checkAlert(tester, message.value);
      await tester.tap(find.text('Inputs (0)'));
      await tester.pumpAndSettle();
      checkAlert(tester, message.value);
    });

    testWidgets('the transaction details show the RPC warning: ${message.key}', (tester) async {
      orchestrator.wallet.warningMessage = message.value;
      await tester.pumpSailPage(
        Center(
          child: SizedBox(width: 900, height: 650, child: TransactionDetailsDialog(txid: 'ab' * 32)),
        ),
      );
      await tester.pumpAndSettle();

      checkAlert(tester, message.value);
      await tester.tap(find.text('Inputs (0)'));
      await tester.pumpAndSettle();
      checkAlert(tester, message.value);
    });

    testWidgets('the history marker keeps the RPC text and status: ${message.key}', (tester) async {
      final entry = walletpb.WalletTransaction(
        txid: 'ab' * 32,
        warningMessage: message.value,
        confirmations: 1,
        confirmationTime: walletpb.Confirmation(height: 6),
        receivedSatoshi: Int64(10000),
      );
      await tester.pumpSailPage(TransactionTable(searchWidget: const SizedBox.shrink(), model: _Overview([entry])));
      await tester.pumpAndSettle();

      expect(find.text('Confirmed'), findsOneWidget);
      expect(
        tester.widgetList<SailTableHeaderCell>(find.byType(SailTableHeaderCell)),
        hasLength(desktopTransactionColumns.length),
      );
      final warnings = tester
          .widgetList<SailTooltip>(find.byType(SailTooltip))
          .where((tooltip) => tooltip.message == message.value);
      expect(warnings, message.value.trim().isEmpty ? isEmpty : hasLength(1));
      if (message.value.trim().isNotEmpty) {
        final marker = find.byWidgetPredicate((widget) => widget is SailTooltip && widget.message == message.value);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer();
        await mouse.moveTo(tester.getCenter(marker));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text(message.value), findsOneWidget);
        final textBounds = tester.getRect(find.text(message.value));
        expect(textBounds.left, greaterThanOrEqualTo(0));
        expect(textBounds.right, lessThanOrEqualTo(1200));
        await mouse.removePointer();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> pumpDetails(WidgetTester tester) async {
    await tester.pumpSailPage(
      Center(
        child: SizedBox(width: 900, height: 650, child: TransactionDetailsDialog(txid: 'ab' * 32)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder rowFinder(String label) => find.byWidgetPredicate(
    (widget) => (widget is DetailRow && widget.label == label) || (widget is SailDetailLine && widget.label == label),
  );

  String rowValue(WidgetTester tester, String label) => switch (tester.widget(rowFinder(label))) {
    final DetailRow row => row.value,
    final SailDetailLine row => row.value!,
    final other => throw StateError('not a detail row: $other'),
  };

  testWidgets('the details of a wallet transaction show what it did to the wallet', (tester) async {
    final time = DateTime(2026, 11, 27, 7, 13);
    transactions.walletTransactions = [
      walletpb.WalletTransaction(
        txid: 'ab' * 32,
        sentSatoshi: Int64(150000000),
        feeSats: Int64(423),
        address: 'bcrt1qsecond',
        payments: [
          walletpb.TransactionPayment(address: 'bcrt1qsecond', amountSats: Int64(100000000)),
          walletpb.TransactionPayment(address: 'bcrt1qfirst', amountSats: Int64(50000000)),
        ],
        note: 'Rent for November',
        confirmations: 1,
        confirmationTime: walletpb.Confirmation(height: 102, timestamp: Timestamp.fromDateTime(time)),
      ),
    ];
    await pumpDetails(tester);

    final formatter = GetIt.I<FormatterProvider>();
    expect(find.text('In this wallet'), findsOneWidget);
    expect(rowValue(tester, 'Date'), formatDate(time));
    expect(rowValue(tester, 'Status'), 'Confirmed');
    expect(rowValue(tester, 'Amount'), '-${formatter.formatSats(150000423)}');
    expect(rowValue(tester, 'Addresses'), 'bcrt1qsecond\nbcrt1qfirst');
    expect(rowValue(tester, 'Note'), 'Rent for November');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the wallet group follows the history row and shows no empty note', (tester) async {
    final row = walletpb.WalletTransaction(
      txid: 'ab' * 32,
      receivedSatoshi: Int64(50000000),
      address: 'bcrt1qown',
      payments: [walletpb.TransactionPayment(address: 'bcrt1qown', amountSats: Int64(50000000))],
    );
    transactions.walletTransactions = [row];
    await pumpDetails(tester);

    expect(rowValue(tester, 'Status'), 'Unconfirmed');
    expect(rowValue(tester, 'Amount'), '+${GetIt.I<FormatterProvider>().formatSats(50000000)}');
    expect(rowValue(tester, 'Address'), 'bcrt1qown');
    expect(rowFinder('Note'), findsNothing);

    transactions.walletTransactions = [row.deepCopy()..confirmations = 1];
    transactions.notifyListeners();
    await tester.pumpAndSettle();
    expect(rowValue(tester, 'Status'), 'Confirmed');
  });

  testWidgets('the details of a transaction outside the wallet show no wallet group', (tester) async {
    await pumpDetails(tester);

    expect(find.text('Transaction Info'), findsOneWidget);
    expect(find.text('In this wallet'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an abandoned row says so, and offers no fee bump', (tester) async {
    final entry = walletpb.WalletTransaction(
      txid: 'ab' * 32,
      sentSatoshi: Int64(300000000),
      feeSats: Int64(705),
      abandoned: true,
    );
    await tester.pumpSailPage(TransactionTable(searchWidget: const SizedBox.shrink(), model: _Overview([entry])));
    await tester.pumpAndSettle();

    expect(find.text('Abandoned'), findsOneWidget);
    expect(find.text('Unconfirmed'), findsNothing);
    expect(find.text('Bump fee'), findsNothing);
    final hints = tester.widgetList<SailTooltip>(find.byType(SailTooltip)).where((t) => t.message == abandonedHint);
    expect(hints, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  final notFound = {
    'with no txindex':
        'This node keeps no transaction index, so it finds only wallet and mempool txids. '
        'Paste the raw transaction hex instead.',
    'with a txindex': 'That txid was not found in the active wallet or on chain.',
  };
  final notFoundErrors = {
    'with no txindex':
        '[not_found] transaction ${'ab' * 32} not found: not in the wallet or the mempool, '
        'and the node keeps no txindex: this chain source cannot look up an arbitrary transaction',
    'with a txindex': '[not_found] transaction ${'ab' * 32} not found',
  };
  for (final entry in notFound.entries) {
    testWidgets('a txid that does not load says why: ${entry.key}', (tester) async {
      orchestrator.wallet.decodeError = Exception(notFoundErrors[entry.key]);
      await tester.pumpSailPage(
        const Center(child: SizedBox(width: 900, height: 650, child: LoadTransactionDialog())),
      );
      await tester.enterText(find.byType(EditableText), 'ab' * 32);
      await tester.tap(find.byWidgetPredicate((widget) => widget is SailButton && widget.label == 'Decode'));
      await tester.pumpAndSettle();

      expect(find.text(entry.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a txid from a block decodes with its block hash', (tester) async {
    await tester.pumpSailPage(
      Center(
        child: SizedBox(
          width: 900,
          height: 650,
          child: LoadTransactionDialog(txid: 'ab' * 32, blockHash: 'cd' * 32),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(orchestrator.wallet.decodedBlockHashes, ['cd' * 32]);
  });

  testWidgets('a maturing coinbase shows its confirmations and an hourglass, never Confirmed', (tester) async {
    final entry = walletpb.WalletTransaction(
      txid: 'cd' * 32,
      immature: true,
      maturityConfirmations: 101,
      confirmations: 10,
      confirmationTime: walletpb.Confirmation(height: 191),
      receivedSatoshi: Int64(312500000),
    );
    await tester.pumpSailPage(TransactionTable(searchWidget: const SizedBox.shrink(), model: _Overview([entry])));
    await tester.pumpAndSettle();

    expect(find.text('Maturing (10/101)'), findsOneWidget);
    expect(find.text('Confirmed'), findsNothing);
    final statusRow = find.ancestor(of: find.text('Maturing (10/101)'), matching: find.byType(Row)).first;
    expect(
      find.descendant(of: statusRow, matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'SvgPicture')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test('the transaction provider marks an immature coinbase', () async {
    orchestrator.wallet.transactions = [
      wmpb.TransactionEntry(
        txid: 'maturing',
        category: 'immature',
        confirmations: 10,
        maturityConfirmations: 101,
        amountSats: Int64(1000),
      ),
      wmpb.TransactionEntry(txid: 'mature', category: 'generate', confirmations: 150, amountSats: Int64(1000)),
      wmpb.TransactionEntry(txid: 'payment', category: 'receive', confirmations: 3, amountSats: Int64(1000)),
    ];
    final provider = TransactionProvider();
    addTearDown(provider.dispose);
    final loaded = Completer<void>();
    provider.addListener(() {
      if ((provider.initialized || provider.error != null) && !loaded.isCompleted) {
        loaded.complete();
      }
    });
    await loaded.future;

    expect(provider.error, isNull);
    expect(
      {for (final transaction in provider.walletTransactions) transaction.txid: transaction.immature},
      {'maturing': true, 'mature': false, 'payment': false},
    );
    expect(
      {for (final transaction in provider.walletTransactions) transaction.txid: transaction.maturityConfirmations},
      {'maturing': 101, 'mature': 0, 'payment': 0},
    );
  });

  test('the transaction provider keeps the RPC warning in history', () async {
    orchestrator.wallet.transactions = [
      for (final message in _messages.entries)
        wmpb.TransactionEntry(txid: message.key, warningMessage: message.value, amountSats: Int64(1000)),
    ];
    final provider = TransactionProvider();
    addTearDown(provider.dispose);
    final loaded = Completer<void>();
    provider.addListener(() {
      if ((provider.initialized || provider.error != null) && !loaded.isCompleted) {
        loaded.complete();
      }
    });
    await loaded.future;

    expect(provider.error, isNull);
    expect(
      {for (final transaction in provider.walletTransactions) transaction.txid: transaction.warningMessage},
      _messages,
    );
    expect(provider.walletTransactions.every((transaction) => transaction.note.isEmpty), isTrue);
  });

  test('a conflicted transaction leaves the rest of the history', () async {
    orchestrator.wallet.transactions = [
      wmpb.TransactionEntry(txid: 'replaced', confirmations: -1, amountSats: Int64(1000)),
      wmpb.TransactionEntry(txid: 'kept', confirmations: 3, amountSats: Int64(1000)),
    ];
    final provider = TransactionProvider();
    addTearDown(provider.dispose);
    final loaded = Completer<void>();
    provider.addListener(() {
      if ((provider.initialized || provider.error != null) && !loaded.isCompleted) {
        loaded.complete();
      }
    });
    await loaded.future;

    expect(provider.error, isNull);
    expect(provider.walletTransactions.map((transaction) => transaction.txid), ['kept']);
  });

  test('a replaced transaction leaves the history', () async {
    orchestrator.wallet.transactions = [
      wmpb.TransactionEntry(txid: 'replaced', confirmations: 0, replacedByTxid: true, amountSats: Int64(-1000)),
      wmpb.TransactionEntry(txid: 'replacement', confirmations: 0, amountSats: Int64(-1000)),
    ];
    final provider = TransactionProvider();
    addTearDown(provider.dispose);
    final loaded = Completer<void>();
    provider.addListener(() {
      if ((provider.initialized || provider.error != null) && !loaded.isCompleted) {
        loaded.complete();
      }
    });
    await loaded.future;

    expect(provider.error, isNull);
    expect(provider.walletTransactions.map((transaction) => transaction.txid), ['replacement']);
  });
}
