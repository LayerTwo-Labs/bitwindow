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

  test('a label that another window saves shows from the stream', () async {
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);
    await settle();
    expect(labels(provider), isEmpty);

    provider.applyWatchFrame(WatchAddressBookResponse(walletId: 'wallet-a', entries: [_entry('Rent')]));

    expect(labels(provider), ['Rent']);
  });

  test('a stream frame of another wallet does not show', () async {
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);
    await settle();

    provider.applyWatchFrame(
      WatchAddressBookResponse(
        walletId: 'wallet-b',
        entries: [_entry('Rent', walletId: 'wallet-b')],
      ),
    );
    provider.applyWatchFrame(WatchAddressBookResponse(heartbeat: true));

    expect(labels(provider), isEmpty);
  });

  test('a read that a stream frame overtook does not undo the frame', () async {
    rpc.book.hold = Completer<void>();
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);
    await settle();

    rpc.book.stored = [_entry('Rent')];
    provider.applyWatchFrame(WatchAddressBookResponse(walletId: 'wallet-a', entries: [_entry('Rent')]));
    final hold = rpc.book.hold!;
    rpc.book.hold = null;
    hold.complete();
    await settle();
    await settle();

    expect(labels(provider), ['Rent']);
  });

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

  test('a save ends with the new label when an old stream frame overtakes its read', () async {
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);
    await settle();

    rpc.book.hold = Completer<void>();
    final saved = provider.createEntry('Rent', _address, Direction.DIRECTION_RECEIVE);
    await settle();
    provider.applyWatchFrame(WatchAddressBookResponse(walletId: 'wallet-a'));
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

  test('the receive label of an address follows the entries and clears on a wallet switch', () async {
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);
    await settle();

    provider.applyWatchFrame(
      WatchAddressBookResponse(
        walletId: 'wallet-a',
        entries: [
          _entry('Savings'),
          AddressBookEntry(id: Int64(2), label: 'Shop', address: 'bcrt1qsend', direction: Direction.DIRECTION_SEND),
        ],
      ),
    );

    expect(provider.receiveLabel(_address), 'Savings');
    expect(provider.receiveLabel('bcrt1qsend'), '');

    provider.clear();

    expect(provider.receiveLabel(_address), '');
  });
}
