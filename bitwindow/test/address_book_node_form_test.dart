import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

const _node = 'bcrt1q2xtuqnwm4f0m4kfjkyexdmrt3m7kjgv59j4nlf';
const _shown = 'bc1q2xtuqnwm4f0m4kfjkyexdmrt3m7kjgv5dahdnn';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BookAPI extends MockBitwindowdAPI {
  final saved = <String>[];

  @override
  Future<void> createAddressBookEntry(String label, String address, Direction direction) async {
    saved.add(address);
  }

  @override
  Future<List<AddressBookEntry>> listAddressBook() async => [];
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
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
  });
  tearDown(() => GetIt.I.reset());

  test('the book saves an address in the form shown as the node reads it', () async {
    final rpc = _API();
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader());
    final provider = AddressBookProvider();
    addTearDown(provider.dispose);

    await provider.createEntry('Shop', _shown, Direction.DIRECTION_SEND);

    expect(rpc.book.saved, [_node]);
  });

  testWidgets('Send offers no Save for an address the book holds in the form of the node', (tester) async {
    await tester.pumpSailPage(
      Center(
        child: AddressBookButton(
          entries: [AddressBookEntry(id: Int64(1), label: 'Shop', address: _node, direction: Direction.DIRECTION_SEND)],
          address: _shown,
          onPick: (_) {},
          onSave: (_) async {},
        ),
      ),
    );
    await tester.tap(find.byType(AddressBookButton));
    await tester.pumpAndSettle();

    final save = tester.widget<SailMenuItem>(
      find.ancestor(of: find.text('Save to address book'), matching: find.byType(SailMenuItem)),
    );
    expect(save.onSelected, isNull);
  });
}
