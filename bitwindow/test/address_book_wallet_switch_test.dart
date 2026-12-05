import 'dart:async';

import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';

AddressBookEntry _receive(String walletId, String label) => AddressBookEntry(
  id: Int64(walletId.hashCode),
  label: label,
  address: 'bcrt1q$walletId',
  direction: Direction.DIRECTION_RECEIVE,
  walletId: walletId,
);

/// Answers with the receive entries of the wallet that the server has open.
class _BookAPI extends MockBitwindowdAPI {
  String serverWallet = 'wallet-a';
  Completer<void>? hold;

  @override
  Future<List<AddressBookEntry>> listAddressBook() async {
    final wallet = serverWallet;
    await hold?.future;
    return [_receive(wallet, 'Rent')];
  }
}

class _API extends MockAPI {
  _API() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _BookAPI book = _BookAPI();

  @override
  _BookAPI get bitwindowd => book;
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-a';

  void switchTo(String id) {
    activeWalletId = id;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _API rpc;
  late _WalletReader reader;

  setUp(() async {
    await GetIt.I.reset();
    rpc = _API();
    reader = _WalletReader();
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    GetIt.I.registerSingleton<WalletReaderProvider>(reader);
  });

  tearDown(() => GetIt.I.reset());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('a wallet switch reads the entries of the new wallet', () async {
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);
    await settle();
    expect(provider.receiveEntries.map((e) => e.walletId), ['wallet-a']);

    rpc.book.serverWallet = 'wallet-b';
    reader.switchTo('wallet-b');
    await settle();

    expect(provider.receiveEntries.map((e) => e.walletId), ['wallet-b']);
  });

  test('a read of the old wallet that ends after the switch does not show', () async {
    rpc.book.hold = Completer<void>();
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);

    rpc.book.serverWallet = 'wallet-b';
    reader.switchTo('wallet-b');
    rpc.book.hold!.complete();
    rpc.book.hold = null;
    await settle();
    await settle();

    expect(provider.receiveEntries.map((e) => e.walletId), ['wallet-b']);
  });
}
