import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/widgets/modern_graffiti.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as bwpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_page.dart';
import 'test_utils.dart';

OPReturn _row(int id, String message, {int height = 902118, int fee = 420, DateTime? time}) => OPReturn(
  id: Int64(id),
  message: message,
  txid: '77d$id${'0' * 56}a9e4',
  height: height,
  feeSats: Int64(fee),
  createTime: Timestamp.fromDateTime(time ?? DateTime(2026, 11, 12, 9, 12)),
);

class _Misc extends MockMiscAPI {
  List<OPReturn> rows = [
    _row(1, 'Vote for slot 13'),
    _row(2, 'Hello from Oslo', height: 902104),
    _row(3, 'gm', height: 0, fee: 0, time: DateTime.now()),
  ];
  String? failure;
  final requests = <ListOPReturnRequest>[];

  @override
  Future<List<OPReturn>> listOPReturns(ListOPReturnRequest request) async {
    requests.add(request);
    if (failure case final failure?) {
      throw BitwindowException(failure);
    }
    return rows;
  }
}

class _Api extends MockAPI {
  _Api() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _misc = _Misc();

  @override
  _Misc get misc => _misc;
}

class _Wallet implements OrchestratorWalletRPC {
  final sent = <String?>[];
  String? failure;

  @override
  Future<wmpb.GetNewAddressResponse> issueAddress(String walletId, {wmpb.AddressType? addressType}) async =>
      wmpb.GetNewAddressResponse(address: 'own');

  @override
  Future<wmpb.SendTransactionResponse> sendTransaction({
    required String walletId,
    required Map<String, int> destinations,
    double? feeRateSatPerVbyte,
    int? fixedFeeSats,
    bool subtractFeeFromAmount = false,
    String subtractFeeFromAddress = '',
    String? opReturnMessage,
    String? opReturnHex,
    List<bwpb.UnspentOutput>? requiredInputs,
    bwpb.UnspentOutput? notificationInput,
    bool allowReplay = false,
  }) async {
    if (failure case final failure?) {
      throw failure;
    }
    sent.add(opReturnMessage);
    return wmpb.SendTransactionResponse(txid: 'f' * 64);
  }

  final decoded = <String>[];

  @override
  Future<DecodedTransaction> decodeTransaction({
    required String input,
    String walletId = '',
    bool checkOwnership = false,
    String blockHash = '',
  }) async {
    decoded.add(input);
    throw Exception('not found');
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

class _BitcoinConf implements BitcoinConfProvider {
  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Misc api;
  late _Wallet wallet;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final rpc = _Api();
    final orchestrator = _Orchestrator();
    api = rpc.misc;
    wallet = orchestrator.wallet;
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(rpc)
      ..unregister<BlockchainProvider>()
      ..registerSingleton<BlockchainProvider>(FakeBlockchain())
      ..unregister<BitcoinConfProvider>()
      ..registerSingleton<BitcoinConfProvider>(_BitcoinConf())
      ..registerSingleton<OrchestratorRPC>(orchestrator);
  });

  Future<void> show(WidgetTester tester, {Size size = modernDesktop, bool phone = false, bool dark = false}) async {
    await pumpModernPage(tester, const GraffitiPage(), size: size, phone: phone, dark: dark);
    await settleModern(tester);
  }

  final menu = find.byKey(const ValueKey('tool_filter'));
  final message = find.descendant(of: find.byKey(const ValueKey('graffiti_message')), matching: find.byType(TextField));

  testWidgets('a row shows its block, and its panel shows each value', (tester) async {
    await show(tester);
    expect(find.text('Block 902 118'), findsOneWidget);
    expect(find.text('In mempool'), findsOneWidget);
    expect(find.text('Nov 12'), findsNWidgets(2));

    await tapModern(tester, find.text('Vote for slot 13'));
    expect(find.text('Nov 12 09:12'), findsOneWidget);
    expect(find.text('902 118'), findsOneWidget);
    expect(find.text(GetIt.I.get<FormatterProvider>().formatSats(420)), findsOneWidget);
    expect(find.text('Copy Message'), findsOneWidget);
    expect(find.text('Show Transaction'), findsOneWidget);

    await tapModern(tester, find.text('gm'));
    expect(find.text('Fee'), findsNothing, reason: 'the server does not know the fee');
  });

  testWidgets('a panel shows the transaction of any person', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('Vote for slot 13'));
    await tapModern(tester, find.text('Show Transaction'));
    expect(wallet.decoded, [api.rows.first.txid]);
  });

  testWidgets('the menu sorts and filters by date, and a pill clears the date', (tester) async {
    await show(tester);
    await tapModern(tester, menu);
    await tapModern(tester, find.text('Sort by Fee'));
    expect((api.requests.last.sort, api.requests.last.ascending), (OPReturnSort.OP_RETURN_SORT_FEE, true));

    for (final label in ['From', 'To']) {
      await tapModern(tester, menu);
      await tapModern(tester, find.text('$label Date'));
      await tapModern(tester, find.text('OK'));
      expect(find.text('$label Today'), findsOneWidget);
    }
    expect(api.requests.last.hasFrom(), isTrue);
    expect(api.requests.last.hasTo(), isTrue);
    await tapModern(tester, find.byKey(const ValueKey('filter_From Today')));
    await tapModern(tester, find.byKey(const ValueKey('filter_To Today')));
    expect(api.requests.last.hasFrom(), isFalse);
    expect(api.requests.last.hasTo(), isFalse);
  });

  testWidgets('the search asks the server, and an empty or failed read says so', (tester) async {
    await show(tester);
    await tapModern(tester, find.byKey(const ValueKey('tool_search')));
    api.rows = [];
    await tester.enterText(find.byType(TextField), 'slot');
    await tester.pump(GraffitiExplorerViewModel.searchDelay);
    await settleModern(tester);
    expect(api.requests.last.search, 'slot');
    expect(find.text('No graffiti found'), findsOneWidget);

    api.failure = 'could not list op returns';
    await tester.enterText(find.byType(TextField), 'slots');
    await tester.pump(GraffitiExplorerViewModel.searchDelay);
    await settleModern(tester);
    expect(find.textContaining('Could not list op returns'), findsOneWidget);
  });

  testWidgets('New Graffiti broadcasts the message, and a failure keeps it', (tester) async {
    await show(tester);
    await tapModern(tester, find.bySemanticsLabel('New Graffiti').first);
    final broadcast = find.widgetWithText(ModernButton, 'Broadcast');
    expect(tester.widget<ModernButton>(broadcast).onPressed, isNull);

    wallet.failure = 'insufficient funds';
    await tester.enterText(message, 'gm');
    await settleModern(tester);
    await tapModern(tester, broadcast);
    expect(find.text('Could not broadcast graffiti: insufficient funds'), findsOneWidget);
    expect(tester.widget<TextField>(message).controller!.text, 'gm');

    wallet.failure = null;
    await tapModern(tester, broadcast);
    expect(wallet.sent, ['gm']);
    expect(find.byType(ModernFormError), findsNothing);
    expect(find.text('Graffiti broadcast'), findsWidgets);
    expect(find.text('View Transaction'), findsWidgets);
    expect(tester.widget<TextField>(message).controller!.text, isEmpty);
    await modernShot('graffiti-sent');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the home card shows the newest rows and opens the page', (tester) async {
    api.rows = [for (var i = 1; i < 9; i++) _row(i, 'Row $i')];
    await pumpModernPage(tester, const SingleChildScrollView(child: GraffitiCard()));
    await settleModern(tester);
    expect(find.byType(ModernRow), findsNWidgets(5));
    await modernShot('graffiti-card');
    await tapModern(tester, find.text('See All ›'));
    expect(find.byType(GraffitiPage), findsOneWidget);
    await tapModern(tester, find.bySemanticsLabel('Back').last);
    expect(find.byType(GraffitiPage), findsNothing);
  });

  for (final MapEntry(key: name, value: look) in modernLooks.entries) {
    testWidgets('picture $name', (tester) async {
      await show(tester, size: look.size, phone: look.phone, dark: look.dark);
      await modernShot('graffiti-$name');
      expect(tester.takeException(), isNull);
      await tapModern(tester, find.text('Vote for slot 13'));
      await modernShot('graffiti-$name-panel');
      expect(tester.takeException(), isNull);
    });
  }
}
