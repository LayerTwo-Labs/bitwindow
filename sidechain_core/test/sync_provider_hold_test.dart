import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/gen/orchestrator/v1/orchestrator.pb.dart' as orch_pb;
import 'package:sidechain_core/providers/sync_provider.dart';

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  orch_pb.WatchSyncStatusResponse frame({
    required int core,
    required int enforcer,
    int? headers,
  }) => orch_pb.WatchSyncStatusResponse(
    status: orch_pb.GetSyncStatusResponse(
      mainchain: orch_pb.ChainSync(blocks: core, headers: headers ?? core),
      enforcer: orch_pb.ChainSync(blocks: enforcer, headers: headers ?? core),
    ),
  );

  test('a synced enforcer stays synced while Core is one block ahead', () {
    final sync = SyncProvider(startTimer: false);

    sync.applyWatchFrame(frame(core: 111, enforcer: 111));
    expect(sync.enforcerSyncInfo!.isSynced, isTrue);

    sync.applyWatchFrame(frame(core: 112, enforcer: 111));
    expect(sync.enforcerSyncInfo!.isSynced, isTrue);
    expect(sync.isSynced, isTrue);

    sync.applyWatchFrame(frame(core: 112, enforcer: 112));
    expect(sync.enforcerSyncInfo!.isSynced, isTrue);
  });

  test('a synced chain that falls two blocks behind syncs', () {
    final sync = SyncProvider(startTimer: false);

    sync.applyWatchFrame(frame(core: 111, enforcer: 111));
    sync.applyWatchFrame(frame(core: 112, enforcer: 111));
    sync.applyWatchFrame(frame(core: 113, enforcer: 111));
    expect(sync.enforcerSyncInfo!.isSynced, isFalse);

    sync.applyWatchFrame(frame(core: 113, enforcer: 112));
    expect(sync.enforcerSyncInfo!.isSynced, isFalse);

    sync.applyWatchFrame(frame(core: 113, enforcer: 113));
    expect(sync.enforcerSyncInfo!.isSynced, isTrue);
  });

  test('a chain that starts behind syncs until it reaches the goal', () {
    final sync = SyncProvider(startTimer: false);

    sync.applyWatchFrame(frame(core: 1000, enforcer: 999));
    expect(sync.enforcerSyncInfo!.isSynced, isFalse);

    sync.applyWatchFrame(frame(core: 500, enforcer: 0, headers: 1000));
    expect(sync.mainchainSyncInfo!.isSynced, isFalse);
    expect(sync.enforcerSyncInfo!.isSynced, isFalse);
  });

  test('a synced Core stays synced while its headers are one block ahead', () {
    final sync = SyncProvider(startTimer: false);

    sync.applyWatchFrame(frame(core: 111, enforcer: 111));
    sync.applyWatchFrame(frame(core: 111, enforcer: 111, headers: 112));
    expect(sync.mainchainSyncInfo!.isSynced, isTrue);
  });

  test('a network swap forgets the synced state', () {
    final sync = SyncProvider(startTimer: false);

    sync.applyWatchFrame(frame(core: 111, enforcer: 111));
    sync.reset();
    sync.applyWatchFrame(frame(core: 112, enforcer: 111));
    expect(sync.enforcerSyncInfo!.isSynced, isFalse);
  });
}
