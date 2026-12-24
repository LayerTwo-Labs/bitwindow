import 'dart:io';

import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as walletpb;
import 'package:sidechain_core/utils/bitcoin_address.dart';

import 'test_utils.dart';

const _dropped = 'aa';

class _Wallet implements OrchestratorWalletRPC {
  final sent = <(String, String)>[];
  Object? sendError;

  @override
  Future<void> sendAgain({required String walletId, required String txid}) async {
    sent.add((walletId, txid));
    if (sendError case final error?) {
      throw error;
    }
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

walletpb.WalletTransaction _droppedSend() => walletpb.WalletTransaction(
  txid: _dropped,
  sentSatoshi: Int64(100000141),
  feeSats: Int64(141),
  address: 'bcrt1qother',
  notInMempool: true,
  confirmationTime: walletpb.Confirmation(timestamp: Timestamp(seconds: Int64(1))),
);

void main() {
  late _Orchestrator orchestrator;
  late _Transactions transactions;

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

  Future<OverviewViewModel> pumpPanel(WidgetTester tester) async {
    final model = OverviewViewModel();
    await tester.pumpSailPage(
      ListenableBuilder(
        listenable: model,
        builder: (context, _) => TransactionSidePanel(tx: _droppedSend(), model: model, onClose: () async {}),
      ),
    );
    await tester.pump();
    return model;
  }

  testWidgets('a send the node dropped says so, and offers Send again as its button', (tester) async {
    final model = await pumpPanel(tester);

    expect(find.text('Not in mempool · Not in balance'), findsOneWidget);
    expect(find.text(notInMempoolHint), findsOneWidget);
    expect(find.text('Bump fee'), findsNothing);

    await tester.tap(find.text('Send again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(orchestrator.wallet.sent, [('wallet-1', _dropped)]);
    expect(transactions.fetches, 1);
    model.dispose();
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Send again shows why the node refused the transaction', (tester) async {
    orchestrator.wallet.sendError = ConnectException(
      Code.failedPrecondition,
      'could not send it again: min relay fee not met, 141 < 142',
    );
    final model = await pumpPanel(tester);

    await tester.tap(find.text('Send again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('could not send it again: min relay fee not met, 141 < 142'), findsOneWidget);
    expect(transactions.fetches, 0);
    model.dispose();
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the panel shows the address in the form the history row shows', (tester) async {
    const address = 'bcrt1qhd4cfqjafyun28mpktu3te85pf9njwpu4v5jr5';
    final model = OverviewViewModel();
    await tester.pumpSailPage(
      TransactionSidePanel(tx: _droppedSend()..address = address, model: model, onClose: () async {}),
    );
    await tester.pump();

    expect(find.text(middleEllipsisAddress(displayAddress(address))), findsOneWidget);
    expect(find.text(middleEllipsisAddress(address)), findsNothing);
    model.dispose();
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the row menu offers Send again where no panel shows it, and Bump fee', (tester) async {
    final model = OverviewViewModel();
    Future<void> pumpMenu(TransactionPrimary? skip) => tester.pumpSailPage(
      Builder(
        builder: (context) => Column(
          children: transactionMenuItems(
            context,
            model,
            _droppedSend(),
            skip: skip,
          ).whereType<SailMenuItem>().map((item) => item.child).toList(),
        ),
      ),
    );

    await pumpMenu(null);
    expect(find.text('Send again'), findsOneWidget);
    expect(find.text('Bump fee'), findsOneWidget);
    expect(find.text('Accelerate (CPFP)'), findsNothing);

    await pumpMenu(TransactionPrimary.sendAgain);
    expect(find.text('Send again'), findsNothing);
    expect(find.text('Bump fee'), findsOneWidget);
    model.dispose();
    await tester.pump(const Duration(seconds: 10));
  });
}
