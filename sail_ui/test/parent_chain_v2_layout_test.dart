import 'dart:io';
import 'dart:ui' as ui;

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

class _Rpc extends MockThunderRPC {
  int addressCount = 0;
  Object? depositFailure;

  @override
  Future<int> getBlockCount() async => 900;

  @override
  Future<String> getDepositAddress() async {
    if (depositFailure != null) {
      throw depositFailure!;
    }
    return 's9_address${++addressCount}_abcdef';
  }
}

class _Explorer extends Fake implements OrchestratorExplorerRPC {
  pb.GetWithdrawalsResponse response = pb.GetWithdrawalsResponse(
    bundle: pb.WithdrawalBundle(present: true, heightCreated: 812, totalValueSats: Int64(5000)),
  );

  Object? failure;

  @override
  Future<pb.GetWithdrawalsResponse> getWithdrawals(String chain, {String? m6id}) async {
    if (failure != null) {
      throw failure!;
    }
    return response;
  }
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final OrchestratorExplorerRPC explorer;

  _Orchestrator(this.explorer);
}

class _Store implements KeyValueStore {
  final _values = <String, String>{};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<void> update(String key, String Function(String? current) change) async {
    await setString(key, change(await getString(key)));
  }
}

const _screenKey = ValueKey('parent-chain-screen');
const _screenDir = String.fromEnvironment('QA_SCREEN_DIR');

Future<void> _capture(WidgetTester tester, String name) async {
  if (_screenDir.isEmpty) {
    return;
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screenKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(_screenDir).create(recursive: true);
      await File('$_screenDir/$name.png').writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  late AddressProvider addresses;
  late SidechainTransactionsProvider transactions;
  late SidechainBalanceProvider balance;
  late _Rpc rpc;
  late _Explorer explorer;

  setUpAll(() async {
    final loader = FontLoader(SailFonts.specialGothic);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/SpecialGothic-$weight.ttf'));
    }
    await loader.load();
    if (_screenDir.isNotEmpty) {
      for (final (family, file) in [('Roboto', 'Inter'), (SailFonts.inter, 'Inter'), (SailFonts.mono, 'IBMPlexMono')]) {
        final loader = FontLoader(family);
        for (final weight in ['Light', 'Regular', 'Medium', 'Bold']) {
          loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/$file-$weight.ttf'));
        }
        await loader.load();
      }
    }
  });

  setUp(() async {
    await GetIt.I.reset();
    rpc = _Rpc();
    explorer = _Explorer();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(explorer));
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    GetIt.I.registerSingleton<SidechainRPC>(rpc);
    addresses = AddressProvider(rpc: rpc);
    transactions = SidechainTransactionsProvider(rpc: rpc);
    balance = SidechainBalanceProvider(sidechain: rpc);
    GetIt.I.registerSingleton<AddressProvider>(addresses);
    GetIt.I.registerSingleton<SidechainTransactionsProvider>(transactions);
    GetIt.I.registerSingleton<SidechainBalanceProvider>(balance);
  });

  tearDown(() async {
    addresses.dispose();
    balance.dispose();
    await GetIt.I.reset();
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1416, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: child!,
        ),
        debugShowCheckedModeBanner: false,
        home: const RepaintBoundary(
          key: _screenKey,
          child: Scaffold(body: ParentChainPage()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('deposit and withdraw sit side by side, each half the width', (tester) async {
    await pump(tester);

    final deposit = tester.getTopLeft(find.text('Deposit from Parent Chain'));
    final withdraw = tester.getTopLeft(find.text('Withdraw to Parent Chain'));
    expect(deposit.dy, withdraw.dy);
    expect(withdraw.dx, greaterThan(700));
    expect(find.text('Scan QR code or copy address below:'), findsNothing);
    await unmount(tester);
  });

  testWidgets('Withdraw is the one full-width button, and Clear All moved into the "…" menu', (tester) async {
    await pump(tester);

    final send = find.byWidgetPredicate((w) => w is SailButton && w.label == 'Withdraw');
    expect(send, findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Clear All'), findsNothing);
    final fieldWidth = tester.getSize(find.byType(TextField).at(1)).width;
    expect(tester.getSize(send).width, greaterThanOrEqualTo(fieldWidth));

    await tester.enterText(find.byType(TextField).at(1), 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh');
    await tester.enterText(find.byType(TextField).last, 'rent');
    await tester.tap(find.byType(SailRowMenuButton));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Clear All'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh'), findsNothing);
    expect(find.text('rent'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the fee rows stay, with the total last', (tester) async {
    await pump(tester);

    for (final label in ['Withdrawal Amount', 'Sidechain Fee', 'Mainchain Fee', 'Total Cost']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(
      tester.getTopLeft(find.text('Total Cost')).dy,
      greaterThan(tester.getTopLeft(find.text('Mainchain Fee')).dy),
    );
    await unmount(tester);
  });

  testWidgets('the strip shows the balance and the pending bundle', (tester) async {
    await pump(tester);

    balance.setBalance(rpc, 1.25, 0);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Your sidechain balance'), findsOneWidget);
    expect(find.text(formatBitcoin(1.25)), findsOneWidget);
    expect(find.text('Next withdrawal bundle'), findsOneWidget);
    expect(find.text('Pending since height 812'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Your sidechain balance')).dy,
      lessThan(tester.getTopLeft(find.text('Deposit from Parent Chain')).dy),
    );
    await unmount(tester);
  });

  testWidgets('after a failed bundle the strip counts the blocks to the next one', (tester) async {
    explorer.response = pb.GetWithdrawalsResponse(bundle: pb.WithdrawalBundle(), lastFailedHeight: 898);
    await pump(tester);

    expect(find.text('In 3 blocks'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('with no bundle and no failure the strip waits for withdrawals', (tester) async {
    explorer.response = pb.GetWithdrawalsResponse();
    await pump(tester);

    expect(find.text('Waiting for withdrawals'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the strip shows a read error, not a number', (tester) async {
    explorer.failure = StateError('the index is down');
    await pump(tester);

    expect(find.text('Cannot read'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Tooltip && w.message!.contains('the index is down')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('New gives a new deposit address with its QR code', (tester) async {
    await pump(tester);

    expect(find.text('Deposit to this address from the mainchain.'), findsOneWidget);
    expect(find.textContaining('collect a fee'), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
    final first = addresses.depositAddress!;
    expect(find.byWidgetPredicate((w) => w is QrImageView), findsOneWidget);

    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'New'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(addresses.depositAddress, isNot(first));
    expect(find.text(addresses.depositAddress!), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a failed New shows the error in the deposit card', (tester) async {
    await pump(tester);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));

    rpc.setConnected(true);
    rpc.depositFailure = StateError('the node refused a new address');
    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'New'));
    await tester.pump(const Duration(milliseconds: 100));
    await _capture(tester, 'deposit-new-error');

    expect(find.textContaining('the node refused a new address'), findsOneWidget);
    await unmount(tester);
  });
}
