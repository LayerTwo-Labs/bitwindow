import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:flutter/foundation.dart';

/// The address book of a test wallet, with the label the user gave each receive address.
class FakeAddressBook extends ChangeNotifier implements AddressBookProvider {
  Map<String, String> labels;

  FakeAddressBook([this.labels = const {}]);

  @override
  String receiveLabel(String address) => labels[address] ?? '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
