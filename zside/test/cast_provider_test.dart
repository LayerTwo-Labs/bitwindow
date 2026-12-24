import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/zside_provider.dart';

import 'mocks/rpc_mock_zside.dart';

class _CastRPC extends MockZSideRPC {
  final deshielded = <double>[];
  Object? fault;
  Completer<void>? hold;

  @override
  Future<String> deshield(ShieldedUTXO utxo, double amount) async {
    deshielded.add(amount);
    await hold?.future;
    if (fault != null) {
      throw fault!;
    }
    return 'txid';
  }
}

ShieldedUTXO _note() => ShieldedUTXO(
  txid: 'note',
  pool: 'orchard',
  type: 'note',
  outindex: 0,
  confirmations: 3,
  spendable: true,
  address: 'shld1a',
  amount: 1,
  amountZat: 100000000,
  memo: '',
  change: false,
  raw: 'note',
);

void main() {
  late _CastRPC rpc;
  late NotificationProvider notifications;
  late CastProvider casts;

  setUp(() async {
    await GetIt.I.reset();
    rpc = _CastRPC();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    notifications = NotificationProvider();
    GetIt.I.registerSingleton<ZSideRPC>(rpc);
    GetIt.I.registerSingleton<BitcoindConnection>(MockBitcoindConnection());
    GetIt.I.registerSingleton<SyncProvider>(SyncProvider(startTimer: false));
    GetIt.I.registerSingleton<NotificationProvider>(notifications);
    GetIt.I.registerSingleton<ZSideProvider>(ZSideProvider());
    casts = CastProvider();
    await pumpEventQueue();
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  void schedule(List<int> powers) {
    final utxo = _note();
    casts.addPendingUTXO([for (final pow in powers) PendingDeshield(pow: pow, fromUTXO: utxo)], utxo: utxo);
  }

  test('a cast deshields each pending bill and leaves nothing scheduled', () async {
    schedule([20, 20]);
    await casts.executeCast(20);

    expect(rpc.deshielded, hasLength(2));
    expect(casts.scheduled, isEmpty);
    expect(notifications.history, isEmpty);
  });

  test('a failed deshield stops the cast and tells the user', () async {
    rpc.fault = Exception('not enough funds');
    schedule([20, 20]);
    await casts.executeCast(20);

    expect(rpc.deshielded, hasLength(1), reason: 'the second bill must not deshield');
    expect(casts.scheduled, isEmpty);
    expect(notifications.history.single.title, 'Cast stopped');
    expect(notifications.history.single.content, contains('not enough funds'));
  });

  test('cancel during a cast stops it after the running deshield', () async {
    rpc.hold = Completer<void>();
    schedule([20, 20, 20]);
    final cast = casts.executeCast(20);
    await pumpEventQueue();

    casts.cancelAll();
    rpc.hold!.complete();
    await cast;

    expect(rpc.deshielded, hasLength(1));
    expect(casts.scheduled, isEmpty);
    expect(notifications.history, isEmpty);
  });
}
