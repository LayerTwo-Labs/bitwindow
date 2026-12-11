import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/sidechain_core.dart';

// A relaunched app that keeps the running bitwindowd must read it as connected.
void main() {
  late Directory dir;
  late ProcessManager processes;
  late _Bitwindow rpc;
  final bitwindow = BitWindow();

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<LogProvider>(LogProvider());
    rpc = _Bitwindow();
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    dir = await Directory.systemTemp.createTemp('kept_daemon');
    processes = ProcessManager(
      appDir: dir,
      pidFileManager: PidFileManager(pidDir: Directory('${dir.path}/pids')),
    );
  });

  tearDown(() async {
    await dir.delete(recursive: true);
    await GetIt.I.reset();
  });

  test('starting an adopted bitwindowd marks it connected', () async {
    processes.adopt(bitwindow, pid);
    final provider = BinaryProvider.test(appDir: dir, binaries: [bitwindow], processManager: processes);
    addTearDown(provider.dispose);

    await provider.start(bitwindow);

    expect(rpc.connected, isTrue);
  });
}

class _Bitwindow extends MockBitwindowRPC {
  @override
  bool connected = false;
}
