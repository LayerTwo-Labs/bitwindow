import 'dart:async';

import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';

const _address = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';

AddressBookEntry _entry(String label, {String walletId = 'wallet-a'}) => AddressBookEntry(
  id: Int64(1),
  label: label,
  address: _address,
  direction: Direction.DIRECTION_RECEIVE,
  walletId: walletId,
);

/// Holds the saved entries. A held read returns the entries of the moment it started.
class _BookAPI extends MockBitwindowdAPI {
  List<AddressBookEntry> stored = [];
  Completer<void>? hold;
  Object? failure;

  @override
  Future<List<AddressBookEntry>> listAddressBook() async {
    final snapshot = [...stored];
    await hold?.future;
    if (failure case final error?) {
      throw error;
    }
    return snapshot;
  }

  @override
  Future<void> createAddressBookEntry(String label, String address, Direction direction) async {
    stored = [_entry(label)];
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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _API rpc;

  setUp(() async {
    await GetIt.I.reset();
    rpc = _API();
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
  });

  tearDown(() => GetIt.I.reset());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  List<String> labels(AddressBookProvider provider) => provider.receiveEntries.map((e) => e.label).toList();

  test('a save during a read ends after a read that holds the new label', () async {
    rpc.book.hold = Completer<void>();
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);

    final saved = provider.createEntry('Rent', _address, Direction.DIRECTION_RECEIVE);
    await settle();
    final hold = rpc.book.hold!;
    rpc.book.hold = null;
    hold.complete();
    await saved;

    expect(labels(provider), ['Rent']);
  });

  test('a good read clears the error of a failed read', () async {
    rpc.book.failure = Exception('bitwindowd down');
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);
    await settle();
    expect(provider.error, contains('bitwindowd down'));

    rpc.book.failure = null;
    await provider.fetch();

    expect(provider.error, isNull);
  });
}
