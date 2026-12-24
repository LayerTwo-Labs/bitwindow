import 'dart:async';

import 'package:logger/logger.dart';
import 'package:sidechain_core/env.dart';
import 'package:sidechain_core/providers/network_scoped.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/bitwindowd/v1/bitwindowd.pb.dart';
import 'package:sidechain_core/providers/wallet_reader_provider.dart';
import 'package:sidechain_core/rpcs/bitwindow_api.dart';
import 'package:sidechain_core/rpcs/stream_supervisor.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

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

  Map<String, String> _receiveLabels = {};

  /// The label the user gave the wallet address [address], or '' when it has none.
  String receiveLabel(String address) => _receiveLabels[address] ?? '';

  String? error;

  /// The running read, which ends after each read that a [fetch] call asked for.
  Future<void>? _reading;
  bool _readAgain = false;

  /// The receive entries belong to this wallet.
  String? _walletId;

  StreamSupervisor<WatchAddressBookResponse>? _watch;

  /// Counts the stream frames. A read that a frame overtook can be older than the frame, so it reads again.
  int _frames = 0;

  AddressBookProvider() {
    _walletId = _walletReader.activeWalletId;
    bitwindowd.addListener(fetch);
    _walletReader.addListener(_onWalletChanged);
    fetch();
    if (!Environment.isInTest) {
      _watch = StreamSupervisor<WatchAddressBookResponse>(
        // A recreated connection replaces bitwindowd.bitwindowd, so resolve it per call.
        subscribe: () => bitwindowd.bitwindowd.watchAddressBook(),
        onEvent: applyWatchFrame,
        onTransportDeath: () {},
        logger: GetIt.I.get<Logger>(),
        tag: 'AddressBookProvider',
      )..start();
    }
  }

  void _onWalletChanged() {
    if (_walletReader.activeWalletId == _walletId) {
      return;
    }
    _walletId = _walletReader.activeWalletId;
    clear();
    unawaited(fetch());
  }

  /// Applies one WatchAddressBook frame. Another window can change the entries.
  @visibleForTesting
  void applyWatchFrame(WatchAddressBookResponse frame) {
    if (frame.heartbeat) {
      return;
    }
    _frames++;
    _apply(frame.walletId, frame.entries);
  }

  /// Reads the entries. The future ends after a read that started after this call.
  Future<void> fetch() {
    if (_reading case final reading?) {
      _readAgain = true;
      return reading;
    }
    return _reading = _readUntilCurrent();
  }

  Future<void> _readUntilCurrent() async {
    try {
      do {
        _readAgain = false;
        await _read();
      } while (_readAgain);
    } finally {
      _reading = null;
    }
  }

  Future<void> _read() async {
    final walletId = _walletId;
    final frames = _frames;
    try {
      final entries = await bitwindowd.bitwindowd.listAddressBook();
      if (frames != _frames) {
        _readAgain = true;
        return;
      }
      _apply(walletId, entries);
    } catch (e) {
      if (walletId == _walletId && e.toString() != error) {
        error = e.toString();
        notifyListeners();
      }
    }
  }

  /// Shows [entries] when they belong to the wallet that is active now.
  void _apply(String? walletId, List<AddressBookEntry> entries) {
    if (walletId != _walletId) {
      return;
    }
    if (error == null && listEquals(_entries, entries)) {
      return;
    }
    error = null;
    _entries = entries;
    _receiveLabels = labelsByAddress(receiveEntries);
    notifyListeners();
  }

  /// Wipe cached entries on network swap; next fetch repopulates from
  /// the new network's bitwindowd database.
  void clear() {
    _entries = [];
    _receiveLabels = {};
    error = null;
    notifyListeners();
  }

  /// Saves [address] in the form the node reads, so the labels of the wallet find it.
  Future<void> createEntry(
    String label,
    String address,
    Direction direction,
  ) async {
    await bitwindowd.bitwindowd.createAddressBookEntry(
      label,
      nodeAddressOfNode(address),
      direction,
    );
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
    unawaited(_watch?.dispose());
    bitwindowd.removeListener(fetch);
    _walletReader.removeListener(_onWalletChanged);
    super.dispose();
  }
}
