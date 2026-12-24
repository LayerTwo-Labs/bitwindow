import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

class _Explorer extends Fake implements OrchestratorExplorerRPC {
  @override
  Future<pb.GetOverviewResponse> getOverview(String chain) async => pb.GetOverviewResponse(
    blocks: [pb.Block(height: 1284, hash: 'hash1284', mainchainHeight: 974511)],
  );

  @override
  Future<List<pb.Block>> listBlocks(String chain, {int? beforeHeight, int limit = 20}) async => [];
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final OrchestratorExplorerRPC explorer = _Explorer();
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

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm extends ChangeNotifier implements SidechainBMMProvider {
  @override
  final SidechainRPC sidechainRPC = MockThunderRPC();

  @override
  bmmpb.Round? current;

  @override
  double maxBidAmount = 0.0002;

  @override
  int get suggestedBidSats => 188;

  @override
  bool get boundsPushPending => false;

  @override
  List<bmmpb.Bid> get currentBids => [...?current?.ourBids]..sort((a, b) => b.bidSats.compareTo(a.bidSats));

  void show(bmmpb.Round? round) {
    current = round;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bmmpb.Round _round(List<bmmpb.Bid> bids) => bmmpb.Round(prevMainHash: 'tip', prevMainHeight: 974512, ourBids: bids);

bmmpb.Bid _bid(String txid, String state, int sats) =>
    bmmpb.Bid(txid: '$txid${'0' * 48}', state: state, bidSats: Int64(sats), isOurs: true);

Finder get _next => find.ancestor(of: find.text('Next'), matching: find.byType(SailTappable)).first;

void main() {
  late _Bmm bmm;
  late SyncProvider sync;

  setUp(() async {
    await GetIt.I.reset();
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    GetIt.I.registerSingleton<SidechainRPC>(MockThunderRPC());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
    sync = SyncProvider(startTimer: false);
    GetIt.I.registerSingleton<SyncProvider>(sync);
    bmm = _Bmm();
    GetIt.I.registerSingleton<SidechainBMMProvider>(bmm);
  });

  tearDown(() async {
    sync.dispose();
    await GetIt.I.reset();
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1416, 860));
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
        home: const Scaffold(body: ChainExplorerTab()),
      ),
    );
    await tester.pump();
  }

  testWidgets('with no bid the next block waits for one and names no attempts', (tester) async {
    await pump(tester);

    expect(find.text('Waits for a bid'), findsOneWidget);
    expect(find.textContaining('attempt'), findsNothing);
  });

  testWidgets('a live bid names the tip it builds on and the attempts', (tester) async {
    await pump(tester);
    bmm.show(_round([_bid('aa', 'replaced', 1000), _bid('bb', 'live', 1500)]));
    await tester.pump();

    expect(find.text('Bid at 974\u2009512'), findsOneWidget);
    expect(find.text('2 attempts'), findsOneWidget);
    expect(find.text('Waits for a bid'), findsNothing);
  });

  testWidgets('a failed bid shows as failed', (tester) async {
    bmm.current = _round([_bid('cc', 'failed', 1200)]);
    await pump(tester);

    expect(find.text('Bid failed'), findsOneWidget);
    expect(find.text('1 attempt'), findsOneWidget);
  });

  testWidgets('a tap on the next block opens its bids', (tester) async {
    bmm.current = _round([_bid('dd', 'live', 1500)]);
    await pump(tester);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_next));
    await tester.pump();
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.click);

    await tester.tap(_next);
    await tester.pumpAndSettle();

    expect(find.text('Bids on next block'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Leading'), findsOneWidget);
  });
}
