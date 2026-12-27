import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

class _Rpc implements SidechainRPC {
  final List<(String, List<dynamic>?)> calls = [];
  Object? failure;
  int reads = 0;

  @override
  bool connected = true;

  @override
  Future<BlockchainInfo> getBlockchainInfo() async {
    reads++;
    if (failure case final failure?) {
      throw failure;
    }
    return BlockchainInfo(
      chain: 'signet',
      blocks: 21408,
      headers: 21410,
      bestBlockHash: '0000${'ab' * 30}',
      difficulty: 1,
      time: 0,
      medianTime: 0,
      verificationProgress: 0.99,
      initialBlockDownload: false,
      chainWork: '',
      sizeOnDisk: 0,
      pruned: false,
      warnings: const [],
    );
  }

  @override
  Future<(double, double)> balance() async => (1.5, 0.25);

  @override
  List<String> getMethods() => const ['mine', 'balance', 'connect_peer', 'list_peers', 'get_block'];

  @override
  Future<dynamic> callRAW(String method, [List<dynamic>? params]) async {
    calls.add((method, params));
    if (failure case final failure?) {
      throw failure;
    }
    return switch (method) {
      'list_peers' => [
        {'address': '203.0.113.7:4009', 'status': 'Connected'},
        {'address': '198.51.100.4:4009', 'status': 'Pending'},
      ],
      'sidechain_wealth' => 1250000000,
      'balance' => {'total_sats': 175000000, 'available_sats': 150000000},
      _ => null,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Rpc rpc;

  setUpAll(loadModernFonts);
  setUp(() {
    rpc = _Rpc();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BinaryProvider>(
      BinaryProvider.test(appDir: Directory.systemTemp, binaries: [BitcoinCore(), Enforcer()]),
    );
  });
  tearDown(() async => GetIt.I.reset());

  Future<void> show(
    WidgetTester tester, {
    String tab = 'Information',
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      QtPage(
        child: SidechainDebugWindow(rpc: rpc, sidechainName: 'Thunder'),
      ),
      size: size,
      phone: phone,
      dark: dark,
      shell: true,
      onBack: () async {},
    );
    await tester.tap(find.text(tab));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('Information shows the chain and the wallet', (tester) async {
    await show(tester);

    expect(find.text('Debug'), findsOneWidget);
    for (final text in [
      'signet',
      '21 408',
      '21 410',
      '99%',
      'Total Sidechain Wealth',
      '1.5000,0000 BTC',
      '1.7500,0000 BTC',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await modernShot('chain-debug');
  });

  testWidgets('a failed read keeps the last values, and Refresh reads again', (tester) async {
    await show(tester);
    rpc.failure = 'offline';
    await tester.tap(find.bySemanticsLabel('Refresh'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Failed to load information. Offline.'), findsOneWidget);
    expect(find.text('21 408'), findsOneWidget);

    rpc.failure = null;
    await tester.tap(find.bySemanticsLabel('Refresh'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('offline'), findsNothing);
  });

  testWidgets('Auto-refresh reads every 5 seconds until its pill goes away', (tester) async {
    await show(tester);
    final before = rpc.reads;
    await tester.tap(find.byKey(const ValueKey('tool_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto-Refresh'));
    await tester.pumpAndSettle();
    expect(find.byType(ModernFilterPill), findsOneWidget);

    await tester.pump(const Duration(seconds: 11));
    expect(rpc.reads, before + 2);
    await tester.tap(find.byType(ModernFilterPill));
    await tester.pump(const Duration(seconds: 11));
    expect(rpc.reads, before + 2);
  });

  testWidgets('Processes shows the state of each binary', (tester) async {
    await show(tester, tab: 'Processes');
    expect(find.byType(ModernStateRow), findsNWidgets(2));
    expect(find.text('Disconnected'), findsNWidgets(2));
    await modernShot('chain-debug-processes');
  });

  testWidgets('Peers connects to a new peer in a panel', (tester) async {
    await show(tester, tab: 'Peers');
    expect(find.text('203.0.113.7:4009'), findsOneWidget);
    expect(find.text('1 connected'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Connect Peer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.text('Please enter a peer address'), findsOneWidget);
    await modernShot('chain-debug-connect');

    await tester.enterText(find.byType(TextField), '192.0.2.1:4009');
    rpc.failure = 'refused';
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Failed to connect: refused'), findsOneWidget);

    rpc.failure = null;
    rpc.calls.clear();
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(rpc.calls.first.$1, 'connect_peer');
    expect(rpc.calls.first.$2, ['192.0.2.1:4009']);
    expect(rpc.calls.last.$1, 'list_peers');
    expect(find.byType(ConnectPeerPanel), findsNothing);
  });

  testWidgets('RPC Methods finds a method, calls it and copies the result', (tester) async {
    final copied = watchClipboard(tester);
    await show(tester, tab: 'RPC Methods');
    expect(find.text('5 methods'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'BAL');
    await tester.pump();
    expect(find.text('1 method'), findsOneWidget);

    await tester.tap(find.text('balance'));
    await tester.pumpAndSettle();
    rpc.calls.clear();
    await tester.enterText(find.byType(TextField).last, '[1, "two", true]');
    await tester.tap(find.text('Execute'));
    await tester.pumpAndSettle();
    expect(rpc.calls.single.$2, [1, 'two', true]);
    expect(find.textContaining('"total_sats": 175000000'), findsOneWidget);
    await modernShot('chain-debug-method');

    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(copied.single, contains('available_sats'));

    rpc.failure = 'bad params';
    await tester.tap(find.text('Execute'));
    await tester.pumpAndSettle();
    expect(find.text('Bad params'), findsOneWidget);
  });

  modernWindows.forEach((suffix, window) {
    for (final tab in ['Information', 'Peers']) {
      testWidgets('fits: ${tab}_$suffix', (tester) async {
        await show(tester, tab: tab, size: window.size, phone: window.phone, dark: window.dark);
        expect(tester.takeException(), isNull);
        await modernShot('chain-debug-fit-${tab}_$suffix');
      });
    }
  });
}
