import 'package:bitwindow/dialogs/network_statistics_dialog.dart';
import 'package:bitwindow/models/bandwidth_data.dart';
import 'package:bitwindow/providers/network_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'test_utils.dart';

class _Network extends ChangeNotifier implements NetworkProvider {
  int reads = 0;

  @override
  GetNetworkStatsResponse? stats = GetNetworkStatsResponse(
    blockHeight: Int64(958422),
    avgBlockTime: 588,
    difficulty: 148.2e12,
    networkHashrate: 1.06e21,
    peerCount: 10,
    connectionsIn: 2,
    connectionsOut: 8,
    networkVersion: 320100,
    subversion: '/Satoshi:32.1.0/',
    totalBytesReceived: Int64(4509715660),
    totalBytesSent: Int64(1181116006),
    bitcoindBandwidth: ProcessBandwidth(pid: 58524, connectionCount: 14),
    enforcerBandwidth: ProcessBandwidth(pid: 58540, connectionCount: 5),
  );

  @override
  List<BandwidthDataPoint> bandwidthHistory = [
    for (var i = 0; i < 60; i++)
      BandwidthDataPoint(
        time: DateTime(2026, 12, 25, 12).add(Duration(seconds: 5 * i)),
        totalRxBytes: 0,
        totalTxBytes: 0,
        rxBytesPerSec: 20000.0 + i * 900 + (i % 9) * 3000,
        txBytesPerSec: 8000.0 + (i % 5) * 1500,
      ),
  ];

  @override
  String? error;

  @override
  Future<void> fetch() async {
    reads++;
    error = null;
    notifyListeners();
  }

  void change(void Function() change) {
    change();
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Network network;

  setUpAll(loadBundledFonts);
  setUp(() => GetIt.I.registerSingleton<NetworkProvider>(network = _Network()));
  tearDown(() async {
    SailStyleValues.phoneLayoutOverride = null;
    await GetIt.I.reset();
  });

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool dark = false,
    bool pushed = false,
  }) => pumpModern(
    tester,
    NetworkStatisticsPage(embedded: !pushed),
    size: size,
    phone: size.width < 500,
    dark: dark,
  );

  testWidgets('shows the bandwidth, the chain, the peers and the processes', (tester) async {
    await show(tester);

    for (final text in [
      '4.20 GB',
      '1.10 GB',
      formatWithThousandSpacers(958422),
      '148.20T',
      '1.06 ZH/s',
      '8 out, 2 in',
      '320100',
      '/Satoshi:32.1.0/',
      'PID 58524 · 14 connections',
      'PID 58540 · 5 connections',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(tester.widget<ModernBars>(find.byType(ModernBars)).bars, hasLength(16));
    await modernShot('stats');
  });

  testWidgets('shows a new read at once', (tester) async {
    await show(tester);
    network.change(() => network.stats = network.stats!.deepCopy()..connectionsIn = 5);
    await tester.pump();

    expect(find.text('8 out, 5 in'), findsOneWidget);
  });

  testWidgets('loads with grey rows, and has no graph before the second sample', (tester) async {
    network.stats = null;
    network.bandwidthHistory = [];
    await show(tester);
    expect(find.byType(ModernSkeletonRows), findsOneWidget);

    network.change(() => network.stats = GetNetworkStatsResponse());
    await tester.pump();
    expect(find.byType(ModernSkeletonRows), findsNothing);
    expect(find.byType(ModernBars), findsNothing);
    expect(find.text('Auto-refreshing every 5s'), findsOneWidget);
    expect(find.text('N/A'), findsNWidgets(5));
    expect(find.text('Processes'), findsNothing);
  });

  testWidgets('an error keeps the last values, and Retry reads again', (tester) async {
    network.error = 'connection refused';
    await show(tester);

    expect(find.text('Error loading network statistics. Connection refused'), findsOneWidget);
    expect(find.text(formatWithThousandSpacers(958422)), findsOneWidget);
    await modernShot('stats-error');
    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(network.reads, 1);
    expect(find.textContaining('connection refused'), findsNothing);
  });

  for (final (name, size, dark, pushed) in [
    ('stats-wide', const Size(1920, 1080), false, false),
    ('stats-narrow-dark', const Size(760, 900), true, false),
    ('stats-phone', const Size(390, 844), false, false),
    ('stats-pushed', const Size(1256, 900), false, true),
  ]) {
    testWidgets('fits: $name', (tester) async {
      await show(tester, size: size, dark: dark, pushed: pushed);
      expect(tester.takeException(), isNull);
      await modernShot(name);
    });
  }
}
