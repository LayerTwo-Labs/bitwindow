import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/sidechain_core.dart';

class _Orchestrator implements OrchestratorRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => GetIt.I.registerSingleton<Logger>(Logger(level: Level.off)));
  tearDown(() => GetIt.I.reset());

  test('each BitNames chain reaches its own client while BitNames II stands as BitnamesRPC', () async {
    final one = BitnamesLive();
    final two = Bitnames2Live();
    GetIt.I.registerSingleton<BitnamesRPC>(one);
    GetIt.I.registerSingleton<Bitnames2Live>(two);
    // The view scope of BitNames II, on top.
    GetIt.I.pushNewScope(scopeName: 'view', init: (getIt) => getIt.registerSingleton<BitnamesRPC>(two));

    expect(GetIt.I.get<BitnamesRPC>(), same(two));
    expect(bitnamesClient(BinaryType.BINARY_TYPE_BITNAMES), same(one));
    expect(bitnamesClient(BinaryType.BINARY_TYPE_BITNAMES2), same(two));

    final backend = BackendStateProvider(_Orchestrator());
    backend.applyWatchFrame(WatchBinariesResponse(binaries: [BinaryStatusMsg(name: 'bitnames2', connected: true)]));
    expect(two.connected, isTrue);
    expect(one.connected, isFalse);

    backend.applyWatchFrame(WatchBinariesResponse(binaries: [BinaryStatusMsg(name: 'bitnames', connected: false)]));
    expect(two.connected, isTrue, reason: 'the BitNames status leaves BitNames II alone');
  });
}
