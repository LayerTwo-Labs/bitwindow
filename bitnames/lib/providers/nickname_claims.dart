import 'dart:async';
import 'dart:convert';

import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/utils/nickname.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/providers/sync_provider.dart';
import 'package:sidechain_core/rpcs/bitnames_rpc.dart';
import 'package:sidechain_core/settings/client_settings.dart';
import 'package:sidechain_core/settings/hash_plaintext_settings.dart';
import 'package:thirds/blake3.dart';

/// The nickname claims of the wallet. It registers each claim after a block holds its reservation.
class NicknameClaims extends ChangeNotifier {
  final BitnamesProvider names = GetIt.I.get<BitnamesProvider>();
  BitnamesRPC get rpc => GetIt.I.get<BitnamesRPC>();
  BitwindowClientSettings get _settings => HashNameMappingSetting.settings;

  List<NicknameClaim> claims = [];

  /// Why the last registration or read failed, or null.
  String? error;

  final Set<String> _sending = {};
  final DateTime Function() now;

  /// The L1 tip, or null while it is not known.
  final int? Function() l1Tip;

  NicknameClaims({DateTime Function()? now, int? Function()? l1Tip})
    : now = now ?? DateTime.now,
      l1Tip = l1Tip ?? _syncedL1Tip {
    names.addListener(_keep);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      claims = (await _settings.getValue(NicknameClaimsSetting())).value;
    } catch (e) {
      error = 'Could not read the nickname claims: $e';
    }
    notifyListeners();
    _keep();
  }

  NicknameClaim? claimOf(String hash) => claims.firstWhereOrNull((c) => nameHash(c.name) == hash);

  ClaimState stateOf(NicknameClaim claim) {
    final hash = nameHash(claim.name);
    return claimState(
      claim,
      taken: names.byHash(hash) != null,
      owned: names.ownedHashes.contains(hash),
      reservationMined: names.reservationTxids.contains(claim.reservationTxid),
      l1Tip: l1Tip(),
      now: now(),
    );
  }

  /// Reserves [name]. The registration sets [postageSats], or no postage when null.
  Future<NicknameClaim> claim(String name, int? postageSats) async {
    final txid = await rpc.reserveBitName(name);
    final claim = NicknameClaim(name: name, reservationTxid: txid, reservedAt: now(), postageSats: postageSats);
    await _save((current) => [...current.where((c) => c.name != name), claim]);
    await names.saveHashNameMapping(name);
    return claim;
  }

  Future<void> _save(List<NicknameClaim> Function(List<NicknameClaim> current) change) async {
    claims = (await _settings.mergeValue(NicknameClaimsSetting(), change)).value;
    notifyListeners();
  }

  void _keep() {
    final tip = l1Tip();
    for (final claim in claims) {
      final mined = names.reservationTxids.contains(claim.reservationTxid);
      if (mined && claim.reservationL1Height == null && tip != null) {
        unawaited(_update(claim, (c) => c.copyWith(reservationL1Height: tip)));
      }
      final due = claim.registrationTxid == null && !claim.lost && mined;
      if (due && _sending.add(claim.reservationTxid)) {
        unawaited(_register(claim));
      }
    }
  }

  Future<void> _update(NicknameClaim claim, NicknameClaim Function(NicknameClaim c) change) => _save(
    (current) => [for (final c in current) c.reservationTxid == claim.reservationTxid ? change(c) : c],
  );

  Future<void> _register(NicknameClaim claim) async {
    try {
      final xpubkey = await rpc.getNewXpubkey();
      final txid = await rpc.registerBitName(
        claim.name,
        BitNameData(xpubkey: xpubkey, paymailFeeSats: claim.postageSats),
      );
      await _update(claim, (c) => c.copyWith(registrationTxid: txid));
      error = null;
    } catch (e) {
      final hash = nameHash(claim.name);
      if (names.byHash(hash) != null && !names.ownedHashes.contains(hash)) {
        await _update(claim, (c) => c.copyWith(lost: true));
      } else {
        error = 'Could not register ${claim.name}: $e';
        notifyListeners();
      }
    } finally {
      _sending.remove(claim.reservationTxid);
    }
  }

  @override
  void dispose() {
    names.removeListener(_keep);
    super.dispose();
  }
}

int? _syncedL1Tip() => GetIt.I.isRegistered<SyncProvider>()
    ? GetIt.I.get<SyncProvider>().mainchainSyncInfo?.progressCurrent.toInt()
    : null;

/// The hash that the chain keeps for [name].
String nameHash(String name) => blake3Hex(utf8.encode(name));

class NicknameClaimsSetting extends SettingValue<List<NicknameClaim>> {
  NicknameClaimsSetting({super.newValue});

  @override
  String get key => 'bitnames_nickname_claims';

  @override
  List<NicknameClaim> defaultValue() => [];

  @override
  String toJson() => jsonEncode([for (final c in value) c.toJson()]);

  @override
  List<NicknameClaim>? fromJson(String jsonString) => [
    for (final e in jsonDecode(jsonString) as List<dynamic>) NicknameClaim.fromJson(e as Map<String, dynamic>),
  ];

  @override
  SettingValue<List<NicknameClaim>> withValue([List<NicknameClaim>? value]) => NicknameClaimsSetting(newValue: value);
}
