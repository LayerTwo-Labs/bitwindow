import 'dart:io';

import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as walletpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

class _Wallet implements OrchestratorWalletRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm implements OrchestratorBmmRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet = _Wallet();

  @override
  final OrchestratorBmmRPC bmm = _Bmm();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WalletData _wallet({bool watchOnly = false, wmpb.MultisigInfo? multisig}) => WalletData(
  version: 1,
  master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
  l1: L1Wallet(mnemonic: ''),
  sidechains: const [],
  id: 'wallet-1',
  name: 'wallet',
  gradient: WalletGradient.fromWalletId('wallet-1'),
  createdAt: DateTime(2026),
  walletType: BinaryType.BINARY_TYPE_BITCOIND,
  isWatchOnly: watchOnly,
  multisig: multisig,
);

wmpb.MultisigInfo _twoOfThree({required int held}) => wmpb.MultisigInfo(
  m: 2,
  n: 3,
  cosigners: [for (var i = 0; i < 3; i++) wmpb.MultisigCosignerInfo(held: i < held)],
);

walletpb.WalletTransaction _incoming() => walletpb.WalletTransaction(
  txid: 'aa',
  receivedSatoshi: Int64(70000000),
  address: 'bcrt1qmine',
  confirmationTime: walletpb.Confirmation(timestamp: Timestamp(seconds: Int64(1))),
);

void main() {
  late WalletReaderProvider walletReader;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
    GetIt.I.registerSingleton<TransactionProvider>(_Transactions());
    await registerTestDependencies();
    walletReader = WalletReaderProvider(Directory.systemTemp)..activeWalletId = 'wallet-1';
    GetIt.I.registerSingleton<WalletReaderProvider>(walletReader);
    GetIt.I.registerSingleton<AddressBookProvider>(AddressBookProvider());
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  group('signsAlone', () {
    test('a wallet with its own key signs alone', () {
      expect(_wallet().signsAlone, isTrue);
    });

    test('a watch-only wallet does not', () {
      expect(_wallet(watchOnly: true).signsAlone, isFalse);
    });

    test('a multisig signs alone only with keys for its threshold', () {
      expect(_wallet(multisig: _twoOfThree(held: 1)).signsAlone, isFalse);
      expect(_wallet(multisig: _twoOfThree(held: 2)).signsAlone, isTrue);
    });
  });

  Future<void> pumpPanelAndMenu(WidgetTester tester, OverviewViewModel model) => tester.pumpSailPage(
    ListenableBuilder(
      listenable: model,
      builder: (context, _) => Row(
        children: [
          Expanded(
            child: TransactionSidePanel(tx: _incoming(), model: model, onClose: () async {}),
          ),
          Column(
            children: transactionMenuItems(
              context,
              model,
              _incoming(),
            ).whereType<SailMenuItem>().map((item) => item.child).toList(),
          ),
        ],
      ),
    ),
  );

  for (final (name, wallet) in [
    ('a watch-only wallet', _wallet(watchOnly: true)),
    ('a multisig with one key of two', _wallet(multisig: _twoOfThree(held: 1))),
  ]) {
    testWidgets('$name offers no bump and no CPFP for an unconfirmed payment', (tester) async {
      walletReader.wallets = [wallet];
      final model = OverviewViewModel();
      await pumpPanelAndMenu(tester, model);
      await tester.pump();

      expect(find.text('Bump fee'), findsNothing);
      expect(find.text('Accelerate (CPFP)'), findsNothing);
      expect(find.text('Show Details'), findsOneWidget);
      model.dispose();
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('a wallet that signs keeps the bump and the CPFP', (tester) async {
    walletReader.wallets = [_wallet()];
    final model = OverviewViewModel();
    await pumpPanelAndMenu(tester, model);
    await tester.pump();

    expect(find.text('Bump fee'), findsNWidgets(2), reason: 'the panel button and the row menu');
    expect(find.text('Accelerate (CPFP)'), findsOneWidget);
    model.dispose();
    await tester.pump(const Duration(seconds: 10));
  });
}
