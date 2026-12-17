import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

class _Wallet extends Fake implements OrchestratorWalletRPC {
  final Map<String, StreamController<wmpb.WatchBalanceResponse>> streams = {};
  final List<String> subscribed = [];

  @override
  Stream<wmpb.WatchBalanceResponse> watchBalance({String walletId = ''}) {
    subscribed.add(walletId);
    final controller = StreamController<wmpb.WatchBalanceResponse>();
    streams[walletId] = controller;
    return controller.stream;
  }

  void send(String walletId, wmpb.WatchBalanceResponse frame) => streams[walletId]!.add(frame);
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final _Wallet wallet;

  _Orchestrator(this.wallet);

  @override
  void recreateConnection() {}
}

wmpb.WatchBalanceResponse _balance(String walletId, int sats) => wmpb.WatchBalanceResponse(
  walletId: walletId,
  balance: wmpb.GetBalanceResponse(confirmedSats: sats.toDouble()),
);

void main() {
  late _Wallet wallet;
  late FundingWalletBalances balances;

  setUp(() {
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    wallet = _Wallet();
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(wallet));
    balances = FundingWalletBalances();
  });

  tearDown(() async {
    balances.dispose();
    await GetIt.I.reset();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('each wallet streams its own balance', () async {
    balances.follow(['alpha', 'beta']);
    await settle();
    expect(wallet.subscribed, unorderedEquals(['alpha', 'beta']));

    wallet.send('alpha', _balance('alpha', 9874997039));
    wallet.send('beta', _balance('beta', 125000000));
    await settle();

    expect(balances.satsFor('alpha'), 9874997039);
    expect(balances.satsFor('beta'), 125000000);
  });

  test('a payment to a wallet shows at its next frame, with no poll', () async {
    balances.follow(['beta']);
    wallet.send('beta', _balance('beta', 125000000));
    await settle();

    wallet.send('beta', _balance('beta', 175000000));
    await settle();

    expect(balances.satsFor('beta'), 175000000);
  });

  test('a frame with a read error removes the balance', () async {
    balances.follow(['beta']);
    wallet.send('beta', _balance('beta', 195000000));
    await settle();

    wallet.send('beta', wmpb.WatchBalanceResponse(walletId: 'beta', error: 'Bitcoin Core does not answer'));
    await settle();

    expect(balances.satsFor('beta'), isNull);
  });

  test('a failed stream removes the balance until a new frame comes', () async {
    balances.follow(['beta']);
    wallet.send('beta', _balance('beta', 195000000));
    await settle();

    wallet.streams['beta']!.addError(Exception('stream reset'));
    await settle();
    await settle();

    expect(balances.satsFor('beta'), isNull);
  });

  test('a heartbeat keeps the balance', () async {
    balances.follow(['beta']);
    wallet.send('beta', _balance('beta', 195000000));
    await settle();

    wallet.send('beta', wmpb.WatchBalanceResponse(heartbeat: true));
    await settle();

    expect(balances.satsFor('beta'), 195000000);
  });

  test('a wallet that leaves the set stops its stream and loses its old balance', () async {
    balances.follow(['alpha', 'beta']);
    wallet.send('beta', _balance('beta', 175000000));
    await settle();

    balances.follow(['alpha']);
    await settle();
    expect(balances.satsFor('beta'), isNull);
    expect(wallet.streams['beta']!.hasListener, isFalse);

    balances.follow(['alpha', 'beta']);
    await settle();
    expect(balances.satsFor('beta'), isNull);
    expect(wallet.subscribed.where((id) => id == 'beta'), hasLength(2));
  });
}
