import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/providers/check_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'mocks/api_mock.dart';

const _checkAddress = 'bcrt1qcheck';
const _walletAddress = 'bcrt1qwallet';
const _key = 'cWifOfTheCheck';
const _fundingTxid = 'aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11aa11';
const _sweepTxid = 'bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22bb22';

Cheque _funded() => Cheque(
  id: Int64(1),
  address: _checkAddress,
  expectedAmountSats: Int64(120000),
  funded: true,
  actualAmountSats: Int64(120000),
  fundedTxids: [_fundingTxid],
  onCheckSats: Int64(120000),
  privateKeyWif: _key,
);

Cheque _swept() => _funded()
  ..sweptTxid = _sweepTxid
  ..cashedSats = Int64(120000)
  ..onCheckSats = Int64.ZERO;

/// The server side of one check: a sweep of its key marks it swept.
class _WalletAPI extends MockWalletAPI {
  Cheque stored = _funded();

  @override
  Future<ListChequesResponse> listCheques(String walletId) async => ListChequesResponse(cheques: [stored]);

  @override
  Future<CheckChequeFundingResponse> checkChequeFunding(String walletId, int id) async =>
      CheckChequeFundingResponse(cheque: stored);

  @override
  Future<SweepPreview> previewSweep(
    String privateKeyWif, {
    int feeSatPerVbyte = 0,
    String destinationAddress = '',
  }) async => SweepPreview(
    address: _checkAddress,
    addressKind: SweepAddressKind.SWEEP_ADDRESS_KIND_P2WPKH,
    amountSats: 120000,
    outputCount: 1,
    feeSatPerVbyte: 2,
    feeSats: 220,
    receiveSats: 119780,
    invalidReason: '',
  );

  @override
  Future<SweepChequeResult> sweepCheque(
    String walletId,
    String privateKeyWif,
    String destinationAddress,
    int feeSatPerVbyte,
  ) async {
    stored = _swept();
    return SweepChequeResult(txid: _sweepTxid, amountSats: 120000, receiveSats: 119780);
  }
}

class _BitwindowRPC implements BitwindowRPC {
  @override
  final _WalletAPI wallet = _WalletAPI();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OrchestratorWallet implements OrchestratorWalletRPC {
  @override
  Future<wmpb.GetNewAddressResponse> getNewAddress(String walletId, {wmpb.AddressType? addressType}) async =>
      wmpb.GetNewAddressResponse(address: _walletAddress);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  OrchestratorWalletRPC wallet = _OrchestratorWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SyncProvider extends ChangeNotifier implements SyncProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CashCheckRouter extends AppRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(path: '/', page: CashCheckRoute.page),
    AutoRoute(path: '/cash-check-success/:txid', page: CashCheckSuccessRoute.page),
  ];
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<BitwindowRPC>(_BitwindowRPC());
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    GetIt.I.registerSingleton<SyncProvider>(_SyncProvider());
  });

  tearDown(() => GetIt.I.reset());

  testWidgets('cashing the key of an own check shows that check swept without a new block', (tester) async {
    final checks = CheckProvider();
    GetIt.I.registerSingleton<CheckProvider>(checks);
    await tester.pump();
    expect(checks.checks.single.sweptTxid, isEmpty);

    final router = _CashCheckRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
        child: MaterialApp.router(routerConfig: router.config()),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(EditableText), _key);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.tap(find.byWidgetPredicate((widget) => widget is SailButton && widget.label == 'Cash Check'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Your Check was Cashed'), findsOneWidget);
    final check = checks.checks.single;
    expect(check.sweptTxid, _sweepTxid);
    expect(check.onCheckSats, Int64.ZERO);
    checks.dispose();
  });
}
