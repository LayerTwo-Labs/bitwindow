import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  String? get detectedDataDir => '/qa/core';

  @override
  String? configPath = '/qa/bitwindow/bitwindow-bitcoin.conf';

  @override
  int rpcPort = 18543;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Orchestrator implements OrchestratorRPC {
  final reported = <String>[];
  Object? failure;

  @override
  Future<void> reportCoreCall(String method) async {
    if (failure case final error?) {
      throw error;
    }
    reported.add(method);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Orchestrator orchestrator;
  late Directory dir;
  late String cli;

  setUp(() {
    orchestrator = _Orchestrator();
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    dir = Directory.systemTemp.createTempSync('cli_console_report');
    cli = '${dir.path}/fake-cli';
    File(cli).writeAsStringSync('#!/bin/sh\necho done\n');
    Process.runSync('chmod', ['+x', cli]);
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
    return GetIt.I.reset();
  });

  test('a bitcoin-cli call goes to the orchestrator', () async {
    final output = await CLIConsole.runCLI('bitcoin-cli', cli, ['-named', 'abandontransaction', 'txid=aa']);

    expect(output.trim(), 'done');
    expect(orchestrator.reported, ['abandontransaction']);
  });

  test('a bitcoin-cli option with no method reports nothing', () async {
    await CLIConsole.runCLI('bitcoin-cli', cli, ['-getinfo']);

    expect(orchestrator.reported, isEmpty);
  });

  test('another CLI reports nothing', () async {
    await CLIConsole.runCLI('thunder-cli', cli, ['balance']);

    expect(orchestrator.reported, isEmpty);
  });

  test('a failed report shows under the output', () async {
    orchestrator.failure = Exception('orchestrator down');

    final output = await CLIConsole.runCLI('bitcoin-cli', cli, ['lockunspent', 'true']);

    expect(output, contains('done'));
    expect(output, contains('orchestrator down'));
  });
}
