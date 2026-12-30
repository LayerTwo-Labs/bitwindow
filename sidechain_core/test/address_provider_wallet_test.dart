import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/providers/sidechain/address_provider.dart';
import 'package:sidechain_core/rpcs/rpc_sidechain.dart';

class _Node extends ChangeNotifier implements SidechainRPC {
  String wallet = 'a';
  Completer<void>? hold;

  @override
  bool connected = true;

  void run(bool value) {
    connected = value;
    notifyListeners();
  }

  Future<String> _answer(String kind) async {
    if (!connected) {
      throw Exception('no node');
    }
    final answer = '$kind-$wallet';
    await hold?.future;
    return answer;
  }

  @override
  Future<String> getSideAddress() => _answer('side');

  @override
  Future<String> getDepositAddress() => _answer('deposit');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a node that comes back with another wallet gives its own addresses', () async {
    final node = _Node();
    final provider = AddressProvider(rpc: node);
    addTearDown(provider.dispose);
    await pumpEventQueue();
    expect((provider.receiveAddress, provider.depositAddress), ('side-a', 'deposit-a'));

    node.run(false);
    await pumpEventQueue();
    expect((provider.receiveAddress, provider.depositAddress), (null, null));

    node
      ..wallet = 'b'
      ..run(true);
    await pumpEventQueue();
    expect((provider.receiveAddress, provider.depositAddress), ('side-b', 'deposit-b'));
  });

  test('a late new address of the old wallet does not land', () async {
    final node = _Node();
    final provider = AddressProvider(rpc: node);
    addTearDown(provider.dispose);
    await pumpEventQueue();
    final hold = node.hold = Completer();
    final pending = [provider.newReceiveAddress(), provider.newDepositAddress()];
    node
      ..hold = null
      ..run(false);
    await pumpEventQueue();
    node
      ..wallet = 'b'
      ..run(true);
    await pumpEventQueue();
    hold.complete();
    await Future.wait(pending);
    expect((provider.receiveAddress, provider.depositAddress), ('side-b', 'deposit-b'));
  });

  test('an answer of the old node does not land after the restart', () async {
    final node = _Node();
    final provider = AddressProvider(rpc: node);
    addTearDown(provider.dispose);
    await pumpEventQueue();
    provider.receiveAddress = null;
    final hold = node.hold = Completer();
    unawaited(provider.fetch());
    node
      ..hold = null
      ..run(false);
    await pumpEventQueue();
    node
      ..wallet = 'b'
      ..run(true);
    hold.complete();
    await pumpEventQueue();
    expect(provider.receiveAddress, 'side-b');
  });
}
