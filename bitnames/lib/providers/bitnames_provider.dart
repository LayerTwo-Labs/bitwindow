import 'dart:async';
import 'dart:convert';

import 'package:bitnames/utils/bitnames_letter.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/rpcs/bitnames_rpc.dart';
import 'package:sidechain_core/rpcs/thunder_utxo.dart';
import 'package:sidechain_core/settings/client_settings.dart';
import 'package:sidechain_core/settings/hash_plaintext_settings.dart';
import 'package:sidechain_core/sidechain_core.dart' show SidechainTipWatch, SidechainType;
import 'package:sidechain_core/utils/lock.dart';
import 'package:thirds/blake3.dart';

class BitnamesProvider extends ChangeNotifier {
  BitnamesRPC get rpc => GetIt.I.get<BitnamesRPC>();
  BitwindowClientSettings get nameSettings => HashNameMappingSetting.settings;

  List<BitnameEntry> entries = [];
  Set<String> ownedHashes = {};

  /// Reservations this wallet holds that no registration spent yet.
  int reservations = 0;

  /// Spendable sats in this wallet.
  int balanceSats = 0;

  /// The sats that the wallet can spend now.
  int availableSats = 0;

  /// The transactions of the reservations that a block holds.
  Set<String> reservationTxids = {};

  /// The addresses of this wallet.
  Set<String> walletAddresses = {};
  bool initialized = false;
  bool _isFetching = false;
  final _nameSaveLock = Lock();
  String? error;

  bool get isLoading => _isFetching && !initialized;

  HashNameMappingSetting hashNameMapping = HashNameMappingSetting();

  /// A new name shows only after the block that confirms it.
  late final SidechainTipWatch _tipWatch;

  BitnamesProvider() {
    rpc.addListener(fetch);
    _tipWatch = SidechainTipWatch(SidechainType.SIDECHAIN_TYPE_BITNAMES, () => unawaited(fetch()));
    fetch();
  }

  /// Save a new hash-name mapping
  Future<void> saveHashNameMapping(String name) async {
    await _nameSaveLock.synchronized(() async {
      final hash = blake3Hex(utf8.encode(name));
      final saved = await nameSettings.mergeValue(
        HashNameMappingSetting(),
        (current) => {...current, hash: HashMapping(name: name)},
      );
      hashNameMapping = HashNameMappingSetting(newValue: saved.value);
    });
    notifyListeners();
    await fetch(); // refetch to set the name in the list
  }

  /// Get friendly name for a hash
  String? getFriendlyName(String hash) {
    return hashNameMapping.nameFromHash(hash);
  }

  /// The names this wallet holds.
  List<BitnameEntry> get myEntries => entries.where((e) => ownedHashes.contains(e.hash)).toList();

  /// The names this wallet holds whose plaintext and key are known.
  List<BitNameKey> get myKeys => [
    for (final e in myEntries)
      if (e.plaintextName != null && e.details.xpubkey != null) (name: e.plaintextName!, xpubkey: e.details.xpubkey!),
  ];

  /// The plaintext of [hash], or its first 10 characters.
  String label(String hash) => getFriendlyName(hash) ?? '${hash.substring(0, 10)}…';

  BitnameEntry? byHash(String hash) => entries.firstWhereOrNull((e) => e.hash == hash.toLowerCase());

  /// The name a plaintext, a hash, or a phone number (XXXX-XXXX) names.
  BitnameEntry? find(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return null;
    return byHash(q) ??
        byHash(blake3Hex(utf8.encode(q))) ??
        entries.firstWhereOrNull((e) => e.details.seqId.toLowerCase() == q || e.details.seqId.replaceAll('-', '') == q);
  }

  /// The key [name] holds on the chain.
  Future<String?> keyOf(String name) async => find(name)?.details.xpubkey;

  /// The address that holds each name, by hash.
  final Map<String, String> owners = {};

  /// The name an address holds, if any.
  String? nameAt(String address) => owners.entries.firstWhereOrNull((e) => e.value == address)?.key;

  Future<void> _readOwners() async {
    for (final entry in entries) {
      if (owners.containsKey(entry.hash)) continue;
      try {
        owners[entry.hash] = await rpc.getBitNameOwner(entry.hash);
      } catch (_) {
        // A name in the mempool has no owner yet.
      }
    }
    notifyListeners();
  }

  Future<void> fetch() async {
    if (_isFetching) return;
    _isFetching = true;
    error = null;
    notifyListeners();

    try {
      final saved = await nameSettings.getValue(HashNameMappingSetting());
      hashNameMapping = HashNameMappingSetting(newValue: saved.value);
      final listed = await rpc.listBitNames();
      final utxos = await rpc.listUTXOs();
      final balance = await rpc.getBalance();
      final addresses = await rpc.getWalletAddresses();
      entries = listed;
      availableSats = balance.availableSats;
      walletAddresses = addresses.toSet();
      reservationTxids = {
        for (final u in utxos)
          if (u.type == OutpointType.bitnameReservation) u.outpoint.split(':').first,
      };
      ownedHashes = ownedBitNames(utxos);
      reservations = utxos.where((u) => u.type == OutpointType.bitnameReservation).length;
      balanceSats = utxos.fold(0, (sum, u) => sum + u.valueSats);
      initialized = true;
      unawaited(_readOwners());
    } catch (err) {
      error = 'Could not load BitNames: $err';
    } finally {
      _isFetching = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    rpc.removeListener(fetch);
    _tipWatch.dispose();
    super.dispose();
  }
}
