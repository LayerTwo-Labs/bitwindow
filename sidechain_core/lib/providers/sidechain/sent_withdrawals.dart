import 'dart:convert';

import 'package:get_it/get_it.dart';
import 'package:sidechain_core/sidechain_core.dart';

/// The txids of the withdrawals that wait for their first sidechain block, by "network:walletId:chain key".
class SentWithdrawalsSetting extends SettingValue<Map<String, List<String>>> {
  @override
  String get key => 'sent_withdrawals';

  SentWithdrawalsSetting({super.newValue});

  @override
  Map<String, List<String>> defaultValue() => {};

  @override
  Map<String, List<String>>? fromJson(String jsonString) {
    try {
      final raw = json.decode(jsonString) as Map<String, dynamic>;
      return {for (final MapEntry(:key, :value) in raw.entries) key: (value as List<dynamic>).cast<String>().toList()};
    } catch (e) {
      return null;
    }
  }

  @override
  String toJson() => json.encode(value);

  @override
  SettingValue<Map<String, List<String>>> withValue([Map<String, List<String>>? value]) =>
      SentWithdrawalsSetting(newValue: value);
}

/// [waiting] without the withdrawals that the node [listed].
List<MyWithdrawal> withoutListed(List<MyWithdrawal> waiting, List<MyWithdrawal> listed) {
  final outpoints = {for (final w in listed) w.outpoint};
  return [
    for (final w in waiting)
      if (!outpoints.contains(w.outpoint)) w,
  ];
}

/// Follows the withdrawals of a wallet from the send to the first sidechain block. A node lists a withdrawal only
/// after a block takes it.
class SentWithdrawals {
  final SidechainRPC rpc;
  final String walletId;

  const SentWithdrawals(this.rpc, this.walletId);

  ClientSettings get _settings => GetIt.I.get<ClientSettings>();

  String get _key => '${GetIt.I.get<BitcoinConfProvider>().network.name}:$walletId:${rpc.chain.registryKey}';

  Future<void> add(String txid) async {
    if (rpc.findsTransactions) {
      await _settings.mergeValue(
        SentWithdrawalsSetting(),
        (all) => {
          ...all,
          _key: {...?all[_key], txid}.toList(),
        },
      );
    }
  }

  /// The withdrawals that no block holds. It forgets each one that a block took or that the node dropped.
  Future<List<MyWithdrawal>> waiting() async {
    final key = _key;
    final sent = (await _settings.getValue(SentWithdrawalsSetting())).value[key] ?? const [];
    final out = <MyWithdrawal>[];
    final done = <String>{};
    for (final txid in sent) {
      final transaction = await _unconfirmed(txid);
      if (transaction == null) {
        done.add(txid);
      } else {
        out.addAll(withdrawalsOf(txid, transaction));
      }
    }
    if (done.isNotEmpty) {
      await _settings.mergeValue(SentWithdrawalsSetting(), (all) {
        final left = [...?all[key]]..removeWhere(done.contains);
        return {...all, key: left}..removeWhere((_, txids) => txids.isEmpty);
      });
    }
    return out;
  }

  /// The transaction, or null when a block holds it or the node does not know it.
  Future<Map<String, dynamic>?> _unconfirmed(String txid) async {
    final reply = await rpc.callRAW('get_transaction', [txid]) as Map<String, dynamic>?;
    if (reply == null) {
      return null;
    }
    if (reply['tx'] case final Map<String, dynamic> transaction) {
      return reply['block_hash'] == null ? transaction : null;
    }
    // BitAssets answers with the transaction alone.
    final info = await rpc.callRAW('get_transaction_info', [txid]) as Map<String, dynamic>?;
    return info?['confirmations'] == null ? reply : null;
  }
}
