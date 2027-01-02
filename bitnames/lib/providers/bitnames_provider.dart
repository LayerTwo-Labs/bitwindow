import 'dart:async';
import 'dart:convert';

import 'package:bitnames/utils/bitnames_letter.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/rpcs/bitnames_rpc.dart';
import 'package:sidechain_core/rpcs/thunder_utxo.dart' show OutpointType;
import 'package:sidechain_core/settings/client_settings.dart';
import 'package:sidechain_core/settings/hash_plaintext_settings.dart';
import 'package:sidechain_core/sidechain_core.dart' show BinaryType, SidechainTipWatch, SidechainType;
import 'package:sidechain_core/utils/lock.dart';
import 'package:thirds/blake3.dart';

/// The chain that [rpc] reads, as sync reports name it.
SidechainType bitnamesChainType(BitnamesRPC rpc) => rpc.binaryType == BinaryType.BINARY_TYPE_BITNAMES2
    ? SidechainType.SIDECHAIN_TYPE_BITNAMES2
    : SidechainType.SIDECHAIN_TYPE_BITNAMES;

class BitnamesProvider extends ChangeNotifier {
  BitnamesRPC get rpc => GetIt.I.get<BitnamesRPC>();
  BitwindowClientSettings get nameSettings => HashNameMappingSetting.settings;

  List<BitnameEntry> entries = [];
  Set<String> ownedHashes = {};

  /// Reservations this wallet holds that no registration spent yet.
  int reservations = 0;

  /// Spendable sats in this wallet.
  int balanceSats = 0;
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
    _tipWatch = SidechainTipWatch(bitnamesChainType(rpc), () => unawaited(fetch()));
    fetch();
  }

  /// The hash that the chain keeps for [name].
  String hashOf(String name) => blake3Hex(utf8.encode(rpc.canonicalName(name)));

  /// Save a new hash-name mapping
  Future<void> saveHashNameMapping(String name) async {
    await _nameSaveLock.synchronized(() async {
      final hash = hashOf(name);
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

  /// The names this wallet holds whose plaintext is known, with the keys that decrypt for them.
  List<BitNameKey> get myKeys => _keys((d) => d.xpubkey);

  /// The names this wallet can sign for, with the keys that sign.
  List<BitNameKey> get signingKeys => _keys((d) => d.signingKey);

  List<BitNameKey> _keys(String? Function(BitnameDetails) keyOf) => [
    for (final e in myEntries)
      if ((e.plaintextName, keyOf(e.details)) case (final name?, final key?)) (name: name, xpubkey: key),
  ];

  /// The plaintext of [hash], or its first 10 characters.
  String label(String hash) => byHash(hash)?.plaintextName ?? getFriendlyName(hash) ?? '${hash.substring(0, 10)}…';

  BitnameEntry? byHash(String hash) => entries.firstWhereOrNull((e) => e.hash == hash.toLowerCase());

  /// The name a plaintext, a hash, or a phone number (XXXX-XXXX) names.
  BitnameEntry? find(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return null;
    return byHash(q) ??
        byHash(hashOf(q)) ??
        entries.firstWhereOrNull((e) => e.details.seqId.toLowerCase() == q || e.details.seqId.replaceAll('-', '') == q);
  }

  /// The key that signs for [name] on the chain.
  Future<String?> keyOf(String name) async => find(name)?.details.signingKey;

  /// The address that holds each name, or the ID that payments to it go to, by hash.
  final Map<String, String> owners = {};

  /// The name an address holds, if any.
  String? nameAt(String address) => owners.entries.firstWhereOrNull((e) => e.value == address)?.key;

  Future<void> _readOwners() async {
    for (final entry in entries) {
      if (owners.containsKey(entry.hash)) continue;
      try {
        owners[entry.hash] = entry.details.payTo ?? await rpc.getBitNameOwner(entry.hash);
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
      final owned = await rpc.ownedNames();
      entries = listed;
      ownedHashes = owned;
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
