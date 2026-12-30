import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sidechain_core/settings/client_settings.dart';
import 'package:sidechain_core/settings/hash_plaintext_settings.dart';
import 'package:sidechain_core/utils/lock.dart';

/// A BitName on your shortlist, with your notes on who it is.
class Contact {
  final String name;
  final String notes;

  const Contact({required this.name, this.notes = ''});

  Map<String, dynamic> toJson() => {'name': name, 'notes': notes};

  factory Contact.fromJson(Map<String, dynamic> json) =>
      Contact(name: json['name'] as String, notes: json['notes'] as String? ?? '');
}

/// Contacts by name hash, in the bitwindow store.
class AddressBookSetting extends SettingValue<Map<String, Contact>> {
  AddressBookSetting({super.newValue});

  @override
  String get key => 'bitnames_address_book';

  @override
  Map<String, Contact> defaultValue() => {};

  @override
  String toJson() => jsonEncode({for (final e in value.entries) e.key: e.value.toJson()});

  @override
  Map<String, Contact>? fromJson(String jsonString) {
    try {
      final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
      return {for (final e in decoded.entries) e.key: Contact.fromJson(e.value as Map<String, dynamic>)};
    } catch (_) {
      return null;
    }
  }

  @override
  SettingValue<Map<String, Contact>> withValue([Map<String, Contact>? value]) => AddressBookSetting(newValue: value);
}

/// Your shortlist of BitNames.
class AddressBook extends ChangeNotifier {
  BitwindowClientSettings get _settings => HashNameMappingSetting.settings;

  Map<String, Contact> contacts = {};

  AddressBook() {
    load();
  }

  Future<void> load() async {
    contacts = (await _settings.getValue(AddressBookSetting())).value;
    notifyListeners();
  }

  bool contains(String hash) => contacts.containsKey(hash);

  Future<void> add(String hash, String name) => _change((c) => {...c, hash: c[hash] ?? Contact(name: name)});

  Future<void> remove(String hash) => _change((c) => {...c}..remove(hash));

  Future<void> setNotes(String hash, String notes) => _change((c) {
    final contact = c[hash];
    return contact == null ? c : {...c, hash: Contact(name: contact.name, notes: notes)};
  });

  final _lock = Lock();

  /// One change at a time, so fast typing saves in order.
  Future<void> _change(Map<String, Contact> Function(Map<String, Contact>) change) => _lock.synchronized(() async {
    contacts = (await _settings.mergeValue(AddressBookSetting(), change)).value;
    notifyListeners();
  });
}
