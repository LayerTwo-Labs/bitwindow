import 'package:bitwindow/models/bandwidth_data.dart';
import 'package:bitwindow/providers/peers_provider.dart';
import 'package:bitwindow/widgets/peers_table_widget.dart';
import 'package:bitwindow/widgets/traffic_graph_widget.dart';
import 'package:fixnum/fixnum.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/duration.pb.dart' as pb;
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sidechain_core/gen/bitcoin/bitcoind/v1alpha/bitcoin.pb.dart';

import 'test_utils.dart';

class _Peers extends ChangeNotifier implements PeersProvider {
  _Peers(this.peers);

  @override
  List<Peer> peers;

  @override
  String? get error => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Peer _peer(String addr, {required int pingMicros, required DateTime connectedAt}) => Peer(
  addr: addr,
  pingTime: pb.Duration(seconds: Int64(pingMicros ~/ 1000000), nanos: (pingMicros % 1000000) * 1000),
  connectedAt: Timestamp.fromDateTime(connectedAt),
);

List<String> _addresses(WidgetTester tester) => find
    .textContaining('127.0.0.1:')
    .evaluate()
    .map((e) => (e.widget as Text).data ?? '')
    .where((t) => t.isNotEmpty)
    .toList();

List<BandwidthDataPoint> _history(List<double> rates) => [
  for (var i = 0; i < rates.length; i++)
    BandwidthDataPoint(
      time: DateTime(2026, 1, 1, 0, 0, i * 5),
      totalRxBytes: 0,
      totalTxBytes: 0,
      rxBytesPerSec: rates[i],
      txBytesPerSec: rates[i],
    ),
];

int _connectedSeconds() {
  final text = find.textContaining(RegExp(r'^\d+s$')).evaluate().single.widget as Text;
  return int.parse(text.data!.replaceAll('s', ''));
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  testWidgets('sorts the peers by ping', (tester) async {
    final now = DateTime.now();
    GetIt.I.registerSingleton<PeersProvider>(
      _Peers([
        _peer('127.0.0.1:1', pingMicros: 2500000, connectedAt: now),
        _peer('127.0.0.1:2', pingMicros: 100, connectedAt: now),
        _peer('127.0.0.1:3', pingMicros: 42000, connectedAt: now),
      ]),
    );
    await tester.pumpSailPage(const SizedBox(width: 1000, child: PeersTableWidget()));
    await tester.pump();

    await tester.tap(find.text('Ping'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(_addresses(tester), ['127.0.0.1:2', '127.0.0.1:3', '127.0.0.1:1']);
    expect(find.text('100 µs'), findsOneWidget);
    expect(find.text('42 ms'), findsOneWidget);
    expect(find.text('2.50 s'), findsOneWidget);

    await tester.tap(find.text('Ping'));
    await tester.pump();

    expect(_addresses(tester), ['127.0.0.1:1', '127.0.0.1:3', '127.0.0.1:2']);
  });

  testWidgets('the connected time counts up with no new peer list', (tester) async {
    GetIt.I.registerSingleton<PeersProvider>(
      _Peers([
        _peer('127.0.0.1:1', pingMicros: 100, connectedAt: DateTime.now().subtract(const Duration(seconds: 10))),
      ]),
    );
    await tester.pumpSailPage(const SizedBox(width: 1000, child: PeersTableWidget()));
    await tester.pump();
    final before = _connectedSeconds();
    expect(before, inInclusiveRange(10, 11));

    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump(const Duration(seconds: 1));

    expect(_connectedSeconds(), inInclusiveRange(before + 2, before + 3));
  });

  testWidgets('the traffic graph draws no rate below zero', (tester) async {
    await tester.pumpSailPage(
      SizedBox(
        width: 560,
        child: TrafficGraphContent(
          bandwidthHistory: _history([0, 0, 0, 15000, 2000, 0, 0, 0]),
          currentRxRate: 0,
          currentTxRate: 0,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final chart = tester.widget<LineChart>(find.byType(LineChart));
    for (final bar in chart.data.lineBarsData) {
      expect(bar.isCurved, isFalse);
    }
  });

  testWidgets('the newest traffic sample is at now', (tester) async {
    await tester.pumpSailPage(
      SizedBox(
        width: 560,
        child: TrafficGraphContent(
          bandwidthHistory: _history(List.filled(13, 100)),
          currentRxRate: 100,
          currentTxRate: 100,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final labels = find
        .descendant(of: find.byType(LineChart), matching: find.byType(Text))
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .where((t) => t != null && !t.endsWith('/s'))
        .toList();

    expect(labels.last, 'now');
    expect(labels, contains('-1m'));
    expect(labels, isNot(contains('-1m05s')));
  });
}
