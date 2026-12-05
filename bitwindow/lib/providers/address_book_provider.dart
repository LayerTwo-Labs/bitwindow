import 'dart:async';

import 'package:sidechain_core/providers/network_scoped.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/bitwindowd/v1/bitwindowd.pb.dart';
import 'package:sidechain_core/providers/wallet_reader_provider.dart';
import 'package:sidechain_core/rpcs/bitwindow_api.dart';

/// The label of each address in [entries]. The first entry with a label wins.
Map<String, String> labelsByAddress(Iterable<AddressBookEntry> entries) {
  final labels = <String, String>{};
  for (final entry in entries.where((e) => e.label.isNotEmpty)) {
    labels.putIfAbsent(entry.address, () => entry.label);
  }
  return labels;
}

class AddressBookProvider extends ChangeNotifier implements NetworkScoped {
  @override
  Future<void> onNetworkChanged() async {
    clear();
  }

  BitwindowRPC get bitwindowd => GetIt.I.get<BitwindowRPC>();
  final WalletReaderProvider _walletReader = GetIt.I.get<WalletReaderProvider>();

  List<AddressBookEntry> _entries = [];
  List<AddressBookEntry> get entries => _entries;
  List<AddressBookEntry> get sendEntries =>
      _entries.where((entry) => entry.direction == Direction.DIRECTION_SEND).toList();
  List<AddressBookEntry> get receiveEntries =>
      _entries.where((entry) => entry.direction == Direction.DIRECTION_RECEIVE).toList();

  String? error;
  bool _isFetching = false;
  bool _fetchAgain = false;

  /// The receive entries belong to this wallet.
  String? _walletId;

  AddressBookProvider() {
    _walletId = _walletReader.activeWalletId;
    bitwindowd.addListener(fetch);
    _walletReader.addListener(_onWalletChanged);
    fetch();
  }

  void _onWalletChanged() {
    if (_walletReader.activeWalletId == _walletId) {
      return;
    }
    _walletId = _walletReader.activeWalletId;
    clear();
    unawaited(fetch());
  }

  Future<void> fetch() async {
    if (_isFetching) {
      _fetchAgain = true;
      return;
    }
    _isFetching = true;
    final walletId = _walletId;

    try {
      final response = await bitwindowd.bitwindowd.listAddressBook();
      if (walletId != _walletId) {
        return;
      }

      if (_dataHasChanged(response)) {
        _entries = response;
        notifyListeners();
      }
    } catch (e) {
      if (e.toString() != error) {
        error = e.toString();
        notifyListeners();
      }
    } finally {
      _isFetching = false;
      if (_fetchAgain) {
        _fetchAgain = false;
        unawaited(fetch());
      }
    }
  }

  bool _dataHasChanged(List<AddressBookEntry> newEntries) {
    return !listEquals(entries, newEntries);
  }

  /// Wipe cached entries on network swap; next fetch repopulates from
  /// the new network's bitwindowd database.
  void clear() {
    _entries = [];
    error = null;
    notifyListeners();
  }

  Future<void> createEntry(String label, String address, Direction direction) async {
    await bitwindowd.bitwindowd.createAddressBookEntry(label, address, direction);
    await fetch();
    notifyListeners();
  }

  Future<void> updateLabel(Int64 id, String newLabel) async {
    await bitwindowd.bitwindowd.updateAddressBookEntry(id, newLabel);
    await fetch();
  }

  Future<void> deleteEntry(Int64 id) async {
    await bitwindowd.bitwindowd.deleteAddressBookEntry(id);
    await fetch();
  }

  Future<String> exportLabels() async {
    return bitwindowd.bitwindowd.exportLabels();
  }

  Future<ImportLabelsResponse> importLabels(String jsonl) async {
    final result = await bitwindowd.bitwindowd.importLabels(jsonl);
    await fetch();
    return result;
  }

  @override
  void dispose() {
    bitwindowd.removeListener(fetch);
    _walletReader.removeListener(_onWalletChanged);
    super.dispose();
  }
}
