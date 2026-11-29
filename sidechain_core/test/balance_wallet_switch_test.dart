import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/sidechain_core.dart';

class _Reader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'first';

  void select(String id) {
    activeWalletId = id;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HeldMainchain extends MockBitwindowRPC {
  final reads = <Completer<(double, double, double)>>[];

  @override
  Future<(double, double, double)> balances() {
    final read = Completer<(double, double, double)>();
    reads.add(read);
    return read.future;
  }
}

void main() {
  late _Reader reader;
  late _HeldMainchain mainchain;
  late BalanceProvider provider;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    reader = _Reader();
    GetIt.I.registerSingleton<WalletReaderProvider>(reader);
    mainchain = _HeldMainchain()..setConnected(true);
    provider = BalanceProvider(connections: [mainchain]);
    await pumpEventQueue();
  });

  tearDown(() async {
    provider.dispose();
    await GetIt.I.reset();
  });

  test('a balance read of the last wallet is not shown for the next one', () async {
    expect(mainchain.reads, hasLength(1));
    reader.select('second');
    mainchain.reads.first.complete((5.0, 1.0, 2.0));
    await pumpEventQueue();

    expect(provider.initialized, isFalse);
    expect(provider.balance, 0);
    expect(mainchain.reads, hasLength(2), reason: 'the next wallet reads at once');

    mainchain.reads.last.complete((0.5, 0.0, 0.0));
    await pumpEventQueue();
    expect(provider.initialized, isTrue);
    expect(provider.balance, 0.5);
  });

  test('a failed read of the last wallet is no error of the next one', () async {
    reader.select('second');
    mainchain.reads.first.completeError(Exception('old wallet is locked'));
    await pumpEventQueue();

    expect(provider.error, isNull);
    expect(mainchain.reads, hasLength(2));
  });
}
