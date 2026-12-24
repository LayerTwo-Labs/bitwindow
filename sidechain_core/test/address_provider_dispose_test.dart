import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/providers/sidechain/address_provider.dart';
import 'package:sidechain_core/rpcs/rpc_sidechain.dart';

class _SlowRPC implements SidechainRPC {
  final sideAddress = Completer<String>();
  final depositAddress = Completer<String>();

  @override
  bool get connected => true;

  @override
  Future<String> getSideAddress() => sideAddress.future;

  @override
  Future<String> getDepositAddress() => depositAddress.future;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('an address that arrives after dispose tells no listener', () async {
    final rpc = _SlowRPC();
    final provider = AddressProvider(rpc: rpc);
    provider.dispose();

    rpc.sideAddress.complete('side');
    rpc.depositAddress.complete('deposit');
    await pumpEventQueue();

    expect(provider.receiveAddress, 'side');
    expect(provider.depositAddress, 'deposit');
  });
}
