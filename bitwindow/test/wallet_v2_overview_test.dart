import 'dart:io';
import 'dart:ui' as ui;

import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _Stats extends MockWalletAPI {
  @override
  Future<GetStatsResponse> getStats(String walletId) async => GetStatsResponse(
    utxosCurrent: Int64(6),
    utxosUniqueAddresses: Int64(5),
    totalFeesSats: Int64(12840),
    sidechainDepositVolumeLast30Days: Int64(5000000),
    transactionCountTotal: Int64(14),
  );
}

class _Bitwindow extends MockAPI {
  _Bitwindow() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _Stats _stats = _Stats();

  @override
  _Stats get wallet => _stats;
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  bool historyRead = true;

  @override
  String? error;

  @override
  List<WalletTransaction> walletTransactions = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OrchestratorWallet implements OrchestratorWalletRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm implements OrchestratorBmmRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet = _OrchestratorWallet();

  @override
  final OrchestratorBmmRPC bmm = _Bmm();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'qa';

  @override
  WalletData? get activeWallet => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  bool networkSupportsSidechains = true;

  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  String currentNetworkOptionId = '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements BalanceProvider {
  @override
  double balance = 50;

  @override
  double pendingBalance = 0;

  @override
  double maturingBalance = 0;

  @override
  bool initialized = true;

  @override
  String? error;

  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WalletTransaction _tx(String txid, {int received = 0, int sent = 0, int confirmations = 3, String note = ''}) =>
    WalletTransaction(
      txid: txid,
      receivedSatoshi: Int64(received),
      sentSatoshi: Int64(sent),
      feeSats: Int64(226),
      address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
      note: note,
      confirmations: confirmations,
      confirmationTime: Confirmation(height: 900, timestamp: Timestamp.fromDateTime(DateTime(2026, 10, 31, 18, 42))),
    );

/// Writes a PNG of the page when WALLET_SHOT_DIR is set, for a look by eye.
Future<void> _shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['WALLET_SHOT_DIR'];
  if (dir == null) {
    return;
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  late _Transactions transactions;
  late _Balance balance;

  setUp(() async {
    await GetIt.I.reset();
    transactions = _Transactions();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
    GetIt.I.registerSingleton<BitwindowRPC>(_Bitwindow());
    GetIt.I.registerSingleton<TransactionProvider>(transactions);
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
    balance = _Balance();
    GetIt.I.registerSingleton<BalanceProvider>(balance);
    await registerTestDependencies();
    GetIt.I.registerSingleton<AddressBookProvider>(AddressBookProvider());
  });

  tearDown(() => GetIt.I.reset());

  Future<OverviewViewModel> pumpOverview(WidgetTester tester, {Size size = const Size(1416, 820)}) async {
    await loadBundledFonts();
    final model = OverviewViewModel();
    await tester.runAsync(model.getStats);
    await tester.pumpSailPage(
      Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: const ValueKey('shot'),
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: ViewModelBuilder<OverviewViewModel>.reactive(
              viewModelBuilder: () => model,
              disposeViewModel: false,
              builder: (context, model, child) => WalletOverviewDesktop(model: model),
            ),
          ),
        ),
      ),
    );
    await tester.binding.setSurfaceSize(Size(size.width + 24, size.height + 40));
    await tester.pump();
    return model;
  }

  testWidgets('the Overview fits the height the wallet page keeps for its tabs', (tester) async {
    // The tab bar and its padding take 60 of the kept height.
    final model = await pumpOverview(tester, size: const Size(1176, walletTabsMinHeight - 60));

    expect(tester.takeException(), isNull);
    model.dispose();
  });

  test('the claim card leaves the tabs their height, and keeps its own on a short window', () {
    expect(claimCardMaxHeight(500), 180);
    expect(claimCardMaxHeight(400), claimCardMinHeight);
    expect(claimCardMaxHeight(100), 100);
    expect(claimCardMaxHeight(double.infinity), double.infinity);
  });

  testWidgets('the strip shows the stats and the Send and Receive buttons', (tester) async {
    final model = await pumpOverview(tester);

    expect(find.text('Balance'), findsOneWidget);
    expect(find.text('Unconfirmed'), findsOneWidget);
    expect(find.text('Lifetime fees'), findsOneWidget);
    expect(find.text('6 on 5 addresses'), findsOneWidget);
    expect(find.text('Sidechain deposits, 30 days'), findsOneWidget);
    expect(find.text(walletAmountText(5000000)), findsOneWidget);
    expect(find.text('Last activity'), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Send'), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Receive'), findsOneWidget);
    model.dispose();
  });

  testWidgets('a balance change alone updates the strip', (tester) async {
    final model = await pumpOverview(tester);
    balance.changed();
    await tester.pump();
    expect(find.text('5 000 000 000 sats'), findsOneWidget);

    balance
      ..balance = 49.5
      ..pendingBalance = 0.25
      ..changed();
    await tester.pump();

    expect(find.text('4 950 000 000 sats'), findsOneWidget);
    expect(find.text(walletAmountText(25000000)), findsOneWidget);
    model.dispose();
  });

  testWidgets('the strip shows maturing coins only when the wallet holds some', (tester) async {
    final model = await pumpOverview(tester);
    balance.changed();
    await tester.pump();
    expect(find.text('Maturing'), findsNothing);

    balance
      ..maturingBalance = 4900
      ..changed();
    await tester.pump();

    expect(find.text('Maturing'), findsOneWidget);
    expect(find.text(walletAmountText(490000000000)), findsOneWidget);
    model.dispose();
  });

  testWidgets('a failed balance read shows no old balance, and says why', (tester) async {
    balance.maturingBalance = 4900;
    final model = await pumpOverview(tester);

    balance
      ..error = 'connection refused'
      ..changed();
    await tester.pump();

    expect(find.text('5 000 000 000 sats'), findsNothing);
    expect(find.text('Maturing'), findsNothing);
    expect(find.text('-'), findsNWidgets(2), reason: 'the balance and the unconfirmed balance');
    expect(find.text('Could not read the wallet: connection refused'), findsOneWidget);
    expect(find.text('6 on 5 addresses'), findsOneWidget);
    model.dispose();
  });

  testWidgets('a wallet with no read yet shows no zero and no empty history', (tester) async {
    balance.initialized = false;
    transactions.historyRead = false;
    final model = await pumpOverview(tester);

    expect(model.balanceLoading, isTrue);
    expect(model.historyLoading, isTrue);
    expect(find.text('No transactions yet'), findsNothing);
    final loading = tester.widgetList<SailSkeletonizer>(find.byType(SailSkeletonizer)).where((s) => s.enabled);
    expect(loading, hasLength(3), reason: 'the balance, the unconfirmed balance and the history');
    final export = tester.widget<SailButton>(find.widgetWithText(SailButton, 'Export CSV'));
    expect(export.disabled, isTrue, reason: 'the rows are placeholders');

    transactions.historyRead = true;
    transactions.notifyListeners();
    await tester.pump();
    expect(find.text('No transactions yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });

  testWidgets('a failed first history read does not say that the wallet is empty', (tester) async {
    transactions
      ..historyRead = false
      ..error = 'connection refused';
    final model = await pumpOverview(tester);

    expect(find.text('No transactions yet'), findsNothing);
    expect(find.text('Could not read the wallet: connection refused'), findsOneWidget);
    model.dispose();
  });

  testWidgets('Send and Receive in the strip open their tabs', (tester) async {
    final model = await pumpOverview(tester);

    await tester.tap(find.widgetWithText(SailButton, 'Receive'));
    await tester.pump();
    expect(WalletPage.pendingSubtab, 'Receive');

    await tester.tap(find.widgetWithText(SailButton, 'Send'));
    await tester.pump();
    expect(WalletPage.pendingSubtab, 'Send');
    model.dispose();
  });

  testWidgets('a row click opens the side panel, and the × closes it', (tester) async {
    transactions.walletTransactions = [
      _tx('7c1e${'a' * 56}9f03', sent: 25000000, confirmations: 0, note: 'Rent'),
      _tx('3f9a${'b' * 56}c21e', received: 50000000, confirmations: 1204),
    ];
    final model = await pumpOverview(tester);
    expect(find.byType(SailSidePanel), findsNothing);
    await _shot(tester, 'overview');

    await tester.tap(find.text('Rent'));
    await tester.pump();

    expect(find.byType(SailSidePanel), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Bump fee'), findsOneWidget);
    expect(find.text('Unconfirmed · 0 confirmations'), findsOneWidget);
    await _shot(tester, 'overview-panel');

    await tester.tap(find.byWidgetPredicate((w) => w is SailIconBoxButton && w.icon == SailSVGAsset.x));
    await tester.pump();
    expect(find.byType(SailSidePanel), findsNothing);
    model.dispose();
  });

  testWidgets('a confirmed payment opens a panel with no main action', (tester) async {
    transactions.walletTransactions = [_tx('3f9a${'b' * 56}c21e', received: 50000000, confirmations: 1204)];
    final model = await pumpOverview(tester);

    await tester.tap(find.text('Received'));
    await tester.pump();

    expect(find.byType(SailSidePanel), findsOneWidget);
    expect(find.text('Confirmed · 1 204 confirmations'), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Bump fee'), findsNothing);
    model.dispose();
  });

  testWidgets('the Transaction column does not grow when the side panel opens', (tester) async {
    transactions.walletTransactions = [_tx('3f9a${'b' * 56}c21e', received: 50000000, confirmations: 1204)];
    final model = await pumpOverview(tester);
    Rect titleHeader() =>
        tester.getRect(find.byWidgetPredicate((w) => w is SailTableHeaderCell && w.name == 'Transaction'));
    final before = titleHeader().width;

    await tester.tap(find.text('Received'));
    await tester.pumpAndSettle();

    expect(find.byType(SailSidePanel), findsOneWidget);
    expect(titleHeader().width, lessThanOrEqualTo(before));
    model.dispose();
  });

  const longNote = 'Second half of the invoice from the print shop for the conference posters and the two banners';

  for (final (name, width, note) in [
    ('1024 px', 1000.0, 'Rent'),
    ('1024 px and a long note', 1000.0, longNote),
    ('1280 px and a long note', 1256.0, longNote),
  ]) {
    testWidgets('the amount stays in view beside the side panel at $name', (tester) async {
      transactions.walletTransactions = [
        _tx('7c1e${'a' * 56}9f03', sent: 500000000, confirmations: 0, note: note),
        _tx('3f9a${'b' * 56}c21e', received: 5000000000, confirmations: 4)..immature = true,
      ];
      final model = await pumpOverview(tester, size: Size(width, 520));
      await tester.tap(find.text(note));
      await tester.pumpAndSettle();
      await _shot(tester, 'overview-panel-$name');

      expect(find.byType(SailSidePanel), findsOneWidget);
      final table = tester.getRect(find.byType(SailTable));
      for (final sats in [500000226, 4999999774]) {
        final amount = find.descendant(
          of: find.byType(SailTable),
          matching: find.textContaining(walletAmountText(sats)),
        );
        expect(tester.getRect(amount).right, lessThanOrEqualTo(table.right));
      }
      final status = find.descendant(of: find.byType(SailTable), matching: find.textContaining('Maturing'));
      expect(tester.renderObject<RenderParagraph>(status).didExceedMaxLines, isFalse);
      model.dispose();
    });
  }

  testWidgets('deposit, maturing and bid rows beside the side panel at 1024 px show each amount whole', (tester) async {
    final deposit = _tx('eee4${'c' * 56}ede9', sent: 5000000, confirmations: 0)
      ..depositRequest = DepositRequest(slot: 9, destination: '2jGjkPVdqwu5LxrTL8SopcWB5iRa');
    final bid = _tx('514c${'d' * 56}346d', sent: 774, confirmations: 1)
      ..bmmBid = BmmBid(slot: 9, criticalHash: 'aa', prevMainHash: 'bb');
    final coinbase = _tx('2061${'e' * 56}07f2', received: 2500001226, confirmations: 1)
      ..immature = true
      ..maturityConfirmations = 101;
    transactions.walletTransactions = [deposit, bid, coinbase];
    final model = await pumpOverview(tester, size: const Size(1000, 520));
    await tester.tap(find.text(walletShortId(deposit.txid)));
    await tester.pumpAndSettle();
    await _shot(tester, 'overview-panel-deposit-1024');

    final card = tester.getRect(find.byType(WalletTableCard));
    final amountHeader = find.byWidgetPredicate((w) => w is SailTableHeaderCell && w.name == 'Amount');
    expect(tester.getRect(amountHeader).right, lessThanOrEqualTo(card.right));
    for (final sats in [5000226, 1000, 2500001000]) {
      final amount = find.descendant(
        of: find.byType(SailTable),
        matching: find.textContaining(walletAmountText(sats)),
      );
      expect(tester.getRect(amount).right, lessThanOrEqualTo(card.right), reason: walletAmountText(sats));
    }
    model.dispose();
  });

  test('a narrow history leaves out the address', () {
    expect(visibleTransactionColumns(584), isNot(contains('address')));
    expect(visibleTransactionColumns(840), desktopTransactionColumns);
  });
}
